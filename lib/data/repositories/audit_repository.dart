import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/audit_log.dart';
import '../../domain/models/employee.dart';
import '../database/app_database.dart';
import 'access_control.dart';

/// Persists and queries immutable audit trail records for administrative actions.
class AuditRepository {
  AuditRepository({required AppDatabase database}) : _database = database;

  final AppDatabase _database;
  final _uuid = const Uuid();

  Future<void> logAction({
    required Employee actor,
    required String actionType,
    required String targetTable,
    required String targetId,
    required String summary,
    Map<String, Object?>? oldValue,
    Map<String, Object?>? newValue,
    String? reason,
    DatabaseExecutor? executor,
  }) async {
    final target = executor ?? _database.db;
    final entry = AuditLog(
      id: _uuid.v4(),
      actorId: actor.id,
      actorName: '${actor.fullName} (${actor.employeeCode})',
      actionType: actionType,
      targetTable: targetTable,
      targetId: targetId,
      summary: summary,
      oldValueJson: oldValue != null ? jsonEncode(oldValue) : null,
      newValueJson: newValue != null ? jsonEncode(newValue) : null,
      reason: reason,
      createdAt: DateTime.now(),
    );
    final entryMap = entry.toMap();
    await target.insert('audit_logs', entryMap);
    await _database.enqueueSync(
      id: _uuid.v4(),
      entityTable: 'audit_logs',
      entityId: entry.id,
      operation: 'upsert',
      payload: entryMap,
      executor: target,
    );
  }

  Future<List<AuditLog>> getLogs({
    required Employee actor,
    int limit = 100,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    final rows = await _database.db.query(
      'audit_logs',
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(AuditLog.fromMap).toList();
  }
}
