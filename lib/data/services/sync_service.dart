import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/models/employee.dart';
import '../repositories/sync_repository.dart';

/// Monitors network connectivity and orchestrates offline queue sync + backup file export.
class SyncService extends ChangeNotifier {
  SyncService({required SyncRepository syncRepository})
      : _syncRepository = syncRepository;

  final SyncRepository _syncRepository;
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _subscription;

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

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
