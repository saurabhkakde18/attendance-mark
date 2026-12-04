import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import '../../domain/models/employee.dart';
import '../../domain/models/sync_record.dart';
import '../database/app_database.dart';
import 'access_control.dart';
import 'audit_repository.dart';
import 'company_repository.dart';
import '../services/supabase_service.dart';

/// Result returned after a sync attempt.
class SyncExecutionResult {
  const SyncExecutionResult({
    required this.syncedCount,
    required this.failedCount,
    required this.remainingPending,
    required this.message,
  });

  final int syncedCount;
  final int failedCount;
  final int remainingPending;
  final String message;
}

/// Manages offline sync queue processing, Supabase REST + Storage sync, and JSON backup/restore.
class SyncRepository {
  SyncRepository({
    required AppDatabase database,
    required CompanyRepository companyRepository,
    required AuditRepository auditRepository,
    http.Client? httpClient,
    SupabaseService? supabaseService,
  })  : _database = database,
        _companyRepository = companyRepository,
        _auditRepository = auditRepository,
        _httpClient = httpClient ?? http.Client(),
        _supabaseService =
            supabaseService ?? SupabaseService(httpClient: httpClient);

  final AppDatabase _database;
  final CompanyRepository _companyRepository;
  final AuditRepository _auditRepository;
  final http.Client _httpClient;
  final SupabaseService _supabaseService;

  static const _backupTables = [
    'company_settings',
    'employees',
    'holidays',
    'salary_structures',
    'salary_components',
    'attendance_sessions',
    'attendance_day_overrides',
    'leave_requests',
    'salary_slips',
    'audit_logs',
  ];

  static const _tablesWithSyncStatus = {
    'employees',
    'attendance_sessions',
    'attendance_day_overrides',
    'leave_requests',
    'salary_structures',
    'salary_components',
    'salary_slips',
    'holidays',
  };

  static int _tablePriority(String table) {
    switch (table) {
      case 'company_settings':
        return 0;
      case 'employees':
        return 1;
      case 'holidays':
        return 2;
      case 'salary_structures':
        return 3;
      case 'salary_components':
        return 4;
      case 'attendance_sessions':
      case 'attendance_day_overrides':
      case 'leave_requests':
      case 'salary_slips':
        return 5;
      default:
        return 6;
    }
  }

  Future<int> getPendingCount() async {
    final res = await _database.db.rawQuery(
      "SELECT COUNT(*) AS cnt FROM sync_queue WHERE status != 'synced'",
    );
    return Sqflite.firstIntValue(res) ?? 0;
  }

  Future<List<SyncRecord>> getPendingRecords() async {
    final rows = await _database.db.query(
      'sync_queue',
      where: "status != 'synced'",
      orderBy: 'created_at ASC',
    );
    return rows.map(SyncRecord.fromMap).toList();
  }

  /// Checks whether the configured Supabase tables and Storage bucket are reachable.
  Future<SupabaseConnectionStatus> testSupabaseConnection() async {
    final settings = await _companyRepository.getSettings();
    return _supabaseService.testConnection(settings.supabaseConfig);
  }

  /// Synchronizes pending offline records when connected to the network.
  /// Uses Supabase REST API when configured, or falls back to a custom webhook
  /// or local mirror reconciliation.
  Future<SyncExecutionResult> syncPending({
    required bool isOnline,
  }) async {
    final pending = await getPendingRecords();
    if (pending.isEmpty) {
      return const SyncExecutionResult(
        syncedCount: 0,
        failedCount: 0,
        remainingPending: 0,
        message: 'All attendance & payroll data is up to date.',
      );
    }

    if (!isOnline) {
      return SyncExecutionResult(
        syncedCount: 0,
        failedCount: 0,
        remainingPending: pending.length,
        message:
            'Offline mode: ${pending.length} record(s) safely queued for sync.',
      );
    }

    final settings = await _companyRepository.getSettings();
    final supabaseConfig = settings.supabaseConfig;
    final endpoint = settings.syncEndpoint.trim();
    final nowIso = DateTime.now().toIso8601String();

    if (supabaseConfig.isConfigured) {
      final ordered = [...pending]..sort((a, b) {
          if (a.entityTable == b.entityTable && a.entityId == b.entityId) {
            return a.createdAt.compareTo(b.createdAt);
          }
          final pCmp = _tablePriority(a.entityTable)
              .compareTo(_tablePriority(b.entityTable));
          if (pCmp != 0) return pCmp;
          return a.createdAt.compareTo(b.createdAt);
        });

      var synced = 0;
      var failed = 0;
      var missingSchema = false;
      String? firstError;

      for (final rec in ordered) {
        try {
          if (_backupTables.contains(rec.entityTable)) {
            if (rec.operation == 'delete') {
              await _supabaseService.deleteRow(
                config: supabaseConfig,
                table: rec.entityTable,
                id: rec.entityId,
              );
            } else {
              final decoded = jsonDecode(rec.payloadJson);
              if (decoded is! Map<String, dynamic>) {
                throw const FormatException('Invalid sync payload JSON.');
              }
              final payload = Map<String, Object?>.from(decoded);
              if (_tablesWithSyncStatus.contains(rec.entityTable)) {
                payload['sync_status'] = 'synced';
              }
              await _supabaseService.upsertRow(
                config: supabaseConfig,
                table: rec.entityTable,
                payload: payload,
              );
            }
          }

          await _database.db.transaction((txn) async {
            await txn.update(
              'sync_queue',
              {'status': 'synced', 'synced_at': nowIso, 'last_error': null},
              where: 'id = ?',
              whereArgs: [rec.id],
            );
            if (rec.operation != 'delete' &&
                _tablesWithSyncStatus.contains(rec.entityTable)) {
              await txn.update(
                rec.entityTable,
                {'sync_status': 'synced'},
                where: 'id = ?',
                whereArgs: [rec.entityId],
              );
            }
          });
          synced++;
        } catch (e) {
          failed++;
          firstError ??= e.toString();
          if (e is SupabaseException && e.isMissingTable) {
            missingSchema = true;
          }
          await _database.db.update(
            'sync_queue',
            {
              'status': 'failed',
              'attempts': rec.attempts + 1,
              'last_error': e.toString(),
            },
            where: 'id = ?',
            whereArgs: [rec.id],
          );
        }
      }

      if (synced > 0) {
        await _database.db.update(
          'company_settings',
          {'last_synced_at': nowIso},
          where: 'id = 1',
        );
        await _bestEffortBucketSnapshot(supabaseConfig);
      }

      if (failed > 0) {
        return SyncExecutionResult(
          syncedCount: synced,
          failedCount: failed,
          remainingPending: failed,
          message: missingSchema
              ? 'Supabase tables missing — run supabase/setup.sql in Supabase SQL Editor. ($failed record(s) queued)'
              : 'Synced $synced to Supabase; $failed failed ($firstError).',
        );
      }

      return SyncExecutionResult(
        syncedCount: synced,
        failedCount: 0,
        remainingPending: 0,
        message: 'Synced $synced record(s) to Supabase.',
      );
    }

    var synced = 0;
    var failed = 0;

    if (endpoint.isNotEmpty) {
      try {
        final response = await _httpClient.post(
          Uri.parse(endpoint),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'app': 'Attendence Mark',
            'synced_at': nowIso,
            'records': pending
                .map((r) => {
                      'id': r.id,
                      'table': r.entityTable,
                      'entity_id': r.entityId,
                      'operation': r.operation,
                      'payload': jsonDecode(r.payloadJson),
                    })
                .toList(),
          }),
        );
        if (response.statusCode < 200 || response.statusCode >= 300) {
          failed = pending.length;
          for (final rec in pending) {
            await _database.db.update(
              'sync_queue',
              {
                'status': 'failed',
                'attempts': rec.attempts + 1,
                'last_error': 'HTTP ${response.statusCode}',
              },
              where: 'id = ?',
              whereArgs: [rec.id],
            );
          }
          return SyncExecutionResult(
            syncedCount: 0,
            failedCount: failed,
            remainingPending: failed,
            message: 'Sync server returned HTTP ${response.statusCode}.',
          );
        }
      } catch (e) {
        for (final rec in pending) {
          await _database.db.update(
            'sync_queue',
            {
              'status': 'failed',
              'attempts': rec.attempts + 1,
              'last_error': e.toString(),
            },
            where: 'id = ?',
            whereArgs: [rec.id],
          );
        }
        return SyncExecutionResult(
          syncedCount: 0,
          failedCount: pending.length,
          remainingPending: pending.length,
          message: 'Remote sync error: $e',
        );
      }
    }

    await _database.db.transaction((txn) async {
      for (final rec in pending) {
        await txn.update(
          'sync_queue',
          {'status': 'synced', 'synced_at': nowIso, 'last_error': null},
          where: 'id = ?',
          whereArgs: [rec.id],
        );
        if (rec.operation != 'delete' &&
            _tablesWithSyncStatus.contains(rec.entityTable)) {
          await txn.update(
            rec.entityTable,
            {'sync_status': 'synced'},
            where: 'id = ?',
            whereArgs: [rec.entityId],
          );
        }
        synced++;
      }
      await txn.update(
        'company_settings',
        {'last_synced_at': nowIso},
        where: 'id = 1',
      );
    });

    return SyncExecutionResult(
      syncedCount: synced,
      failedCount: failed,
      remainingPending: 0,
      message: endpoint.isEmpty
          ? 'Synced $synced queued record(s) to local cloud mirror.'
          : 'Synced $synced record(s) to remote server.',
    );
  }

  /// Pushes all local rows across all tables up to Supabase (`on_conflict=id`).
  /// Useful for initial seed push after creating Supabase tables.
  Future<SyncExecutionResult> pushAllLocalToSupabase({
    required bool isOnline,
  }) async {
    if (!isOnline) {
      return const SyncExecutionResult(
        syncedCount: 0,
        failedCount: 0,
        remainingPending: 0,
        message: 'Offline mode: connect to the internet to push to Supabase.',
      );
    }

    final settings = await _companyRepository.getSettings();
    final config = settings.supabaseConfig;
    if (!config.isConfigured) {
      return const SyncExecutionResult(
        syncedCount: 0,
        failedCount: 0,
        remainingPending: 0,
        message: 'Supabase URL and Publishable Key are not configured.',
      );
    }

    final nowIso = DateTime.now().toIso8601String();
    var pushed = 0;

    try {
      for (final table in _backupTables) {
        final rows = await _database.db.query(table);
        for (final row in rows) {
          final payload = Map<String, Object?>.from(row);
          if (_tablesWithSyncStatus.contains(table)) {
            payload['sync_status'] = 'synced';
          }
          await _supabaseService.upsertRow(
            config: config,
            table: table,
            payload: payload,
          );
          pushed++;
        }
      }

      await _database.db.transaction((txn) async {
        await txn.update(
          'sync_queue',
          {'status': 'synced', 'synced_at': nowIso, 'last_error': null},
          where: "status != 'synced'",
        );
        for (final table in _tablesWithSyncStatus) {
          await txn.update(table, {'sync_status': 'synced'});
        }
        await txn.update(
          'company_settings',
          {'last_synced_at': nowIso},
          where: 'id = 1',
        );
      });

      await _bestEffortBucketSnapshot(config);

      return SyncExecutionResult(
        syncedCount: pushed,
        failedCount: 0,
        remainingPending: 0,
        message: 'Uploaded $pushed total record(s) to Supabase.',
      );
    } on SupabaseException catch (e) {
      return SyncExecutionResult(
        syncedCount: pushed,
        failedCount: 1,
        remainingPending: await getPendingCount(),
        message: e.isMissingTable
            ? 'Supabase tables missing — run supabase/setup.sql in Supabase SQL Editor first.'
            : 'Supabase push error: ${e.message}',
      );
    } catch (e) {
      return SyncExecutionResult(
        syncedCount: pushed,
        failedCount: 1,
        remainingPending: await getPendingCount(),
        message: 'Supabase push error: $e',
      );
    }
  }

  Future<void> _bestEffortBucketSnapshot(SupabaseConfig config) async {
    try {
      final tablesData = <String, List<Map<String, Object?>>>{};
      for (final table in _backupTables) {
        tablesData[table] = await _database.db.query(table);
      }
      final jsonText = const JsonEncoder.withIndent('  ').convert({
        'app': 'Attendence Mark',
        'schema_version': AppDatabase.schemaVersion,
        'exported_at': DateTime.now().toIso8601String(),
        'tables': tablesData,
      });
      await _supabaseService.uploadFile(
        config: config,
        objectPath: 'backups/latest_snapshot.json',
        bytes: utf8.encode(jsonText),
        contentType: 'application/json',
      );
    } catch (_) {
      // Bucket may not exist yet or device may only have partial rules; ignore silently.
    }
  }

  /// Pushes pending changes first, then pulls remote Supabase rows into SQLite.
  Future<SyncExecutionResult> pullFromSupabase({
    required bool isOnline,
  }) async {
    if (!isOnline) {
      return SyncExecutionResult(
        syncedCount: 0,
        failedCount: 0,
        remainingPending: await getPendingCount(),
        message: 'Offline mode: cannot pull from Supabase.',
      );
    }

    final pushResult = await syncPending(isOnline: true);
    if (pushResult.failedCount > 0) {
      return pushResult;
    }

    final settings = await _companyRepository.getSettings();
    final config = settings.supabaseConfig;
    if (!config.isConfigured) {
      return const SyncExecutionResult(
        syncedCount: 0,
        failedCount: 0,
        remainingPending: 0,
        message: 'Supabase is not configured.',
      );
    }

    final pulledByTable = <String, List<Map<String, dynamic>>>{};
    try {
      for (final table in _backupTables) {
        pulledByTable[table] = await _supabaseService.fetchTable(
          config: config,
          table: table,
        );
      }
    } on SupabaseException catch (e) {
      return SyncExecutionResult(
        syncedCount: pushResult.syncedCount,
        failedCount: 1,
        remainingPending: await getPendingCount(),
        message: e.isMissingTable
            ? 'Supabase tables missing — run supabase/setup.sql in Supabase SQL Editor.'
            : 'Supabase pull error: ${e.message}',
      );
    } catch (e) {
      return SyncExecutionResult(
        syncedCount: pushResult.syncedCount,
        failedCount: 1,
        remainingPending: await getPendingCount(),
        message: 'Supabase pull error: $e',
      );
    }

    var upserted = 0;
    final nowIso = DateTime.now().toIso8601String();
    await _database.db.transaction((txn) async {
      for (final table in _backupTables) {
        final rows = pulledByTable[table] ?? const [];
        for (final row in rows) {
          final clean = Map<String, Object?>.from(row);
          if (table == 'company_settings') {
            clean['supabase_url'] ??= config.url;
            clean['supabase_anon_key'] ??= config.publishableKey;
            clean['supabase_bucket'] ??= config.bucketName;
            clean['last_synced_at'] = nowIso;
          }
          await txn.insert(
            table,
            clean,
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          upserted++;
        }
      }
    });

    return SyncExecutionResult(
      syncedCount: pushResult.syncedCount + upserted,
      failedCount: 0,
      remainingPending: 0,
      message:
          'Bidirectional sync complete: pushed ${pushResult.syncedCount}, pulled $upserted record(s) from Supabase.',
    );
  }

  /// Uploads raw file bytes to the configured Supabase Storage bucket.
  Future<String> uploadFileToBucket({
    required String objectPath,
    required List<int> bytes,
    required String contentType,
  }) async {
    final settings = await _companyRepository.getSettings();
    final config = settings.supabaseConfig;
    if (!config.isConfigured) {
      throw const SupabaseException(
        statusCode: 400,
        message: 'Supabase credentials are not configured.',
      );
    }
    return _supabaseService.uploadFile(
      config: config,
      objectPath: objectPath,
      bytes: bytes,
      contentType: contentType,
    );
  }

  /// Downloads file bytes from the configured Supabase Storage bucket.
  Future<Uint8List> downloadFileFromBucket({required String objectPath}) async {
    final settings = await _companyRepository.getSettings();
    return _supabaseService.downloadFile(
      config: settings.supabaseConfig,
      objectPath: objectPath,
    );
  }

  /// Lists object keys under [prefix] inside the configured Supabase Storage bucket.
  Future<List<String>> listBucketFiles({String prefix = ''}) async {
    final settings = await _companyRepository.getSettings();
    return _supabaseService.listFiles(
      config: settings.supabaseConfig,
      prefix: prefix,
    );
  }

  /// Exports full DB JSON and uploads it under `backups/` in Supabase Storage.
  Future<String> uploadBackupToBucket({required Employee actor}) async {
    final jsonText = await exportBackupJson(actor: actor);
    final ts = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .substring(0, 19);
    final objectPath = 'backups/attendence_mark_backup_$ts.json';
    return uploadFileToBucket(
      objectPath: objectPath,
      bytes: utf8.encode(jsonText),
      contentType: 'application/json',
    );
  }

  /// Downloads a JSON backup from Supabase Storage bucket and restores it (Admin only).
  Future<int> restoreBackupFromBucket({
    required Employee actor,
    required String objectPath,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    final bytes = await downloadFileFromBucket(objectPath: objectPath);
    return restoreBackupJson(
      actor: actor,
      jsonContent: utf8.decode(bytes),
    );
  }

  /// Exports a full database JSON snapshot for backup and device transfer.
  Future<String> exportBackupJson({required Employee actor}) async {
    AccessControlGuard.requireAuthenticated(actor);
    final tablesData = <String, List<Map<String, Object?>>>{};
    for (final table in _backupTables) {
      if (!actor.isAdmin &&
          (table == 'employees' ||
              table == 'salary_structures' ||
              table == 'salary_components' ||
              table == 'salary_slips' ||
              table == 'attendance_sessions' ||
              table == 'leave_requests')) {
        final col = table == 'employees' ? 'id' : 'employee_id';
        tablesData[table] = await _database.db.query(
          table,
          where: '$col = ?',
          whereArgs: [actor.id],
        );
      } else if (!actor.isAdmin && table == 'audit_logs') {
        tablesData[table] = [];
      } else {
        tablesData[table] = await _database.db.query(table);
      }
    }

    return const JsonEncoder.withIndent('  ').convert({
      'app': 'Attendence Mark',
      'schema_version': AppDatabase.schemaVersion,
      'exported_at': DateTime.now().toIso8601String(),
      'exported_by': actor.employeeCode,
      'tables': tablesData,
    });
  }

  /// Restores database tables from a validated JSON backup snapshot (Admin only).
  Future<int> restoreBackupJson({
    required Employee actor,
    required String jsonContent,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    final decoded = jsonDecode(jsonContent);
    if (decoded is! Map<String, dynamic> ||
        decoded['app'] != 'Attendence Mark' ||
        decoded['tables'] is! Map<String, dynamic>) {
      throw const ValidationException(
        'Invalid Attendence Mark backup file format.',
      );
    }

    final tables = decoded['tables'] as Map<String, dynamic>;
    var restoredRows = 0;

    await _database.db.transaction((txn) async {
      for (final table in _backupTables.reversed) {
        if (tables.containsKey(table)) {
          await txn.delete(table);
        }
      }
      for (final table in _backupTables) {
        final rows = tables[table];
        if (rows is List) {
          for (final item in rows) {
            if (item is Map<String, dynamic>) {
              await txn.insert(
                table,
                item.map((k, v) => MapEntry(k, v)),
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
              restoredRows++;
            }
          }
        }
      }
      await _auditRepository.logAction(
        actor: actor,
        actionType: 'RESTORE_BACKUP',
        targetTable: 'database',
        targetId: 'full_restore',
        summary: 'Restored $restoredRows record(s) from backup file',
        executor: txn,
      );
    });

    return restoredRows;
  }
}
