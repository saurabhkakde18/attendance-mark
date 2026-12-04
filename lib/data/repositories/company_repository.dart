import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/company_settings.dart';
import '../../domain/models/employee.dart';
import '../../domain/models/holiday.dart';
import '../database/app_database.dart';
import 'access_control.dart';
import 'audit_repository.dart';

/// Manages organization-wide settings, leave policy, payroll rules, and holidays.
class CompanyRepository {
  CompanyRepository({
    required AppDatabase database,
    required AuditRepository auditRepository,
  })  : _database = database,
        _auditRepository = auditRepository;

  final AppDatabase _database;
  final AuditRepository _auditRepository;
  final _uuid = const Uuid();

  Future<CompanySettings> getSettings() async {
    final rows = await _database.db.query(
      'company_settings',
      where: 'id = 1',
      limit: 1,
    );
    if (rows.isEmpty) {
      final defaults = CompanySettings.defaults();
      await _database.db.insert('company_settings', defaults.toMap());
      return defaults;
    }
    return CompanySettings.fromMap(rows.first);
  }

  Future<CompanySettings> updateSettings({
    required Employee actor,
    required CompanySettings updated,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    if (updated.paidLeavesPerMonth < 0 || updated.paidLeavesPerMonth > 31) {
      throw const ValidationException(
        'Paid leaves per month must be between 0 and 31.',
      );
    }
    if (updated.defaultPtAmount < 0 || updated.pfRatePercent < 0) {
      throw const ValidationException('Deduction rates cannot be negative.');
    }

    final current = await getSettings();
    final saved = updated.copyWith(updatedAt: DateTime.now());

    await _database.db.transaction((txn) async {
      await txn.insert(
        'company_settings',
        saved.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _auditRepository.logAction(
        actor: actor,
        actionType: 'UPDATE_COMPANY_SETTINGS',
        targetTable: 'company_settings',
        targetId: '1',
        summary:
            'Updated company & policy settings (Paid leaves: ${saved.paidLeavesPerMonth}, PT: ${saved.defaultPtAmount}, PF: ${saved.pfRatePercent}%)',
        oldValue: current.toMap(),
        newValue: saved.toMap(),
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'company_settings',
        entityId: '1',
        operation: 'upsert',
        payload: saved.toMap(),
        executor: txn,
      );
    });

    return saved;
  }

  Future<List<Holiday>> getHolidays({int? year}) async {
    final rows = year == null
        ? await _database.db.query(
            'holidays',
            orderBy: 'holiday_date ASC',
          )
        : await _database.db.query(
            'holidays',
            where: 'holiday_date LIKE ?',
            whereArgs: ['$year-%'],
            orderBy: 'holiday_date ASC',
          );
    return rows.map(Holiday.fromMap).toList();
  }

  Future<Holiday> addHoliday({
    required Employee actor,
    required String holidayDate,
    required String title,
    String description = '',
  }) async {
    AccessControlGuard.requireAdmin(actor);
    if (title.trim().isEmpty) {
      throw const ValidationException('Holiday title is required.');
    }

    final holiday = Holiday(
      id: _uuid.v4(),
      holidayDate: holidayDate,
      title: title.trim(),
      description: description.trim(),
      updatedAt: DateTime.now(),
    );

    await _database.db.transaction((txn) async {
      await txn.insert(
        'holidays',
        holiday.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _auditRepository.logAction(
        actor: actor,
        actionType: 'ADD_HOLIDAY',
        targetTable: 'holidays',
        targetId: holiday.id,
        summary: 'Added holiday "${holiday.title}" on ${holiday.holidayDate}',
        newValue: holiday.toMap(),
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'holidays',
        entityId: holiday.id,
        operation: 'upsert',
        payload: holiday.toMap(),
        executor: txn,
      );
    });

    return holiday;
  }

  Future<void> deleteHoliday({
    required Employee actor,
    required String holidayId,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    final rows = await _database.db.query(
      'holidays',
      where: 'id = ?',
      whereArgs: [holidayId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final old = Holiday.fromMap(rows.first);

    await _database.db.transaction((txn) async {
      await txn.delete('holidays', where: 'id = ?', whereArgs: [holidayId]);
      await _auditRepository.logAction(
        actor: actor,
        actionType: 'DELETE_HOLIDAY',
        targetTable: 'holidays',
        targetId: holidayId,
        summary: 'Removed holiday "${old.title}" (${old.holidayDate})',
        oldValue: old.toMap(),
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'holidays',
        entityId: holidayId,
        operation: 'delete',
        payload: {'id': holidayId},
        executor: txn,
      );
    });
  }
}
