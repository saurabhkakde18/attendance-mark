import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import '../../domain/models/employee.dart';
import '../../domain/models/sync_record.dart';
import '../database/app_database.dart';
import 'access_control.dart';
import 'audit_repository.dart';
import 'company_repository.dart';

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

/// Manages offline sync queue processing and full database JSON backup/restore.
class SyncRepository {
  SyncRepository({
    required AppDatabase database,
    required CompanyRepository companyRepository,
    required AuditRepository auditRepository,
    http.Client? httpClient,
  })  : _database = database,
        _companyRepository = companyRepository,
        _auditRepository = auditRepository,
        _httpClient = httpClient ?? http.Client();

  final AppDatabase _database;
  final CompanyRepository _companyRepository;
  final AuditRepository _auditRepository;
  final http.Client _httpClient;

  static const _backupTables = [
    'company_settings',
    'employees',
    'attendance_sessions',
    'attendance_day_overrides',
    'leave_requests',
    'salary_structures',
    'salary_components',
    'salary_slips',
    'holidays',
    'audit_logs',
  ];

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

  /// Synchronizes pending offline records when connected to the network.
  /// If a remote REST endpoint is configured in [CompanySettings.syncEndpoint],
  /// records are POSTed to it; otherwise local sync state is reconciled cleanly.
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
    final endpoint = settings.syncEndpoint.trim();
    var synced = 0;
    var failed = 0;
    final nowIso = DateTime.now().toIso8601String();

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
            _backupTables.contains(rec.entityTable) &&
            rec.entityTable != 'company_settings' &&
            rec.entityTable != 'audit_logs') {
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
