import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/models/employee.dart';
import '../repositories/sync_repository.dart';
import 'supabase_service.dart';

/// Monitors network connectivity and orchestrates offline queue sync + backup file export.
class SyncService extends ChangeNotifier {
  SyncService({
    required SyncRepository syncRepository,
    this.autoSyncEnabled = true,
  }) : _syncRepository = syncRepository;

  final SyncRepository _syncRepository;
  final bool autoSyncEnabled;
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  Timer? _debounceTimer;

  bool _isOnline = true;
  bool get isOnline => _isOnline;

  bool _isSyncing = false;
  bool get isSyncing => _isSyncing;

  int _pendingCount = 0;
  int get pendingCount => _pendingCount;

  String _lastStatusMessage = 'Ready';
  String get lastStatusMessage => _lastStatusMessage;

  Future<void> initialize() async {
    try {
      final results = await _connectivity.checkConnectivity();
      _isOnline = results.any((r) => r != ConnectivityResult.none);
      _subscription = _connectivity.onConnectivityChanged.listen((results) {
        final nowOnline = results.any((r) => r != ConnectivityResult.none);
        if (nowOnline != _isOnline) {
          _isOnline = nowOnline;
          notifyListeners();
          if (_isOnline) {
            unawaited(syncNow());
          }
        }
      });
    } catch (_) {
      _isOnline = true;
    }
    await refreshPendingCount();
    if (autoSyncEnabled && _isOnline && _pendingCount > 0) {
      unawaited(syncNow());
    }
  }

  /// Debounced background sync triggered whenever app data is added or modified.
  void scheduleAutoSync() {
    if (!autoSyncEnabled || !_isOnline) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 800), () {
      unawaited(syncNow());
    });
  }

  Future<void> refreshPendingCount() async {
    _pendingCount = await _syncRepository.getPendingCount();
    notifyListeners();
  }

  Future<SyncExecutionResult> syncNow() async {
    if (_isSyncing) {
      return SyncExecutionResult(
        syncedCount: 0,
        failedCount: 0,
        remainingPending: _pendingCount,
        message: 'Sync already in progress.',
      );
    }
    _isSyncing = true;
    notifyListeners();
    try {
      final result = await _syncRepository.syncPending(isOnline: _isOnline);
      _pendingCount = result.remainingPending;
      _lastStatusMessage = result.message;
      return result;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<File> exportBackupFile({required Employee actor}) async {
    final jsonText = await _syncRepository.exportBackupJson(actor: actor);
    final dir = await getApplicationDocumentsDirectory();
    final backupDir = Directory(p.join(dir.path, 'attendence_mark_backups'));
    if (!await backupDir.exists()) {
      await backupDir.create(recursive: true);
    }
    final ts = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .substring(0, 19);
    final file = File(p.join(backupDir.path, 'attendence_mark_backup_$ts.json'));
    await file.writeAsString(jsonText, flush: true);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/json')],
      subject: 'Attendence Mark Database Backup',
    );
    return file;
  }

  Future<SupabaseConnectionStatus> testSupabaseConnection() {
    return _syncRepository.testSupabaseConnection();
  }

  Future<SyncExecutionResult> pushAllToSupabase() async {
    if (_isSyncing) {
      return SyncExecutionResult(
        syncedCount: 0,
        failedCount: 0,
        remainingPending: _pendingCount,
        message: 'Sync already in progress.',
      );
    }
    _isSyncing = true;
    notifyListeners();
    try {
      final result =
          await _syncRepository.pushAllLocalToSupabase(isOnline: _isOnline);
      _pendingCount = result.remainingPending;
      _lastStatusMessage = result.message;
      return result;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<SyncExecutionResult> pullAndSyncSupabase() async {
    if (_isSyncing) {
      return SyncExecutionResult(
        syncedCount: 0,
        failedCount: 0,
        remainingPending: _pendingCount,
        message: 'Sync already in progress.',
      );
    }
    _isSyncing = true;
    notifyListeners();
    try {
      final result =
          await _syncRepository.pullFromSupabase(isOnline: _isOnline);
      _pendingCount = result.remainingPending;
      _lastStatusMessage = result.message;
      return result;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<String> uploadFileToBucket({
    required String objectPath,
    required List<int> bytes,
    required String contentType,
  }) {
    return _syncRepository.uploadFileToBucket(
      objectPath: objectPath,
      bytes: bytes,
      contentType: contentType,
    );
  }

  /// Best-effort Storage upload when online; returns `null` if offline or bucket isn't ready yet.
  Future<String?> tryBestEffortBucketUpload({
    required String objectPath,
    required List<int> bytes,
    required String contentType,
  }) async {
    if (!_isOnline) return null;
    try {
      return await uploadFileToBucket(
        objectPath: objectPath,
        bytes: bytes,
        contentType: contentType,
      );
    } catch (_) {
      return null;
    }
  }

  Future<String> uploadBackupToBucket({required Employee actor}) async {
    final path = await _syncRepository.uploadBackupToBucket(actor: actor);
    _lastStatusMessage = 'Uploaded backup to bucket: $path';
    notifyListeners();
    return path;
  }

  Future<List<String>> listBucketBackups() {
    return _syncRepository.listBucketFiles(prefix: 'backups');
  }

  Future<int> restoreBackupFromBucket({
    required Employee actor,
    required String objectPath,
  }) {
    return _syncRepository.restoreBackupFromBucket(
      actor: actor,
      objectPath: objectPath,
    );
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _subscription?.cancel();
    super.dispose();
  }
}
