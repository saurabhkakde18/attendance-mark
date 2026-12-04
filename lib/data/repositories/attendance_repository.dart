import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/attendance_session.dart';
import '../../domain/models/employee.dart';
import '../../domain/use_cases/attendance_calculator.dart';
import '../database/app_database.dart';
import 'access_control.dart';
import 'audit_repository.dart';
import 'company_repository.dart';
import 'leave_repository.dart';

/// Manages IN/OUT punches, multi-session tracking, monthly summaries, and audited admin corrections.
class AttendanceRepository {
  AttendanceRepository({
    required AppDatabase database,
    required AuditRepository auditRepository,
    required CompanyRepository companyRepository,
    required LeaveRepository leaveRepository,
  })  : _database = database,
        _auditRepository = auditRepository,
        _companyRepository = companyRepository,
        _leaveRepository = leaveRepository;

  final AppDatabase _database;
  final AuditRepository _auditRepository;
  final CompanyRepository _companyRepository;
  final LeaveRepository _leaveRepository;
  final _uuid = const Uuid();

  Future<AttendanceSession?> getOpenSession({
    required Employee actor,
    required String employeeId,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);
    final rows = await _database.db.query(
      'attendance_sessions',
      where: 'employee_id = ? AND out_time IS NULL',
      whereArgs: [employeeId],
      orderBy: 'in_time DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return AttendanceSession.fromMap(rows.first);
  }

  /// Marks IN for [employeeId], preventing duplicate open IN punches at both service and DB levels.
  Future<AttendanceSession> markIn({
    required Employee actor,
    required String employeeId,
    DateTime? timestamp,
    String? notes,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);

    final existingOpen = await getOpenSession(
      actor: actor,
      employeeId: employeeId,
    );
    if (existingOpen != null) {
      throw const DuplicatePunchException(
        'Already checked IN. Please mark OUT before marking IN again.',
      );
    }

    final now = timestamp ?? DateTime.now();
    final session = AttendanceSession(
      id: _uuid.v4(),
      employeeId: employeeId,
      workDate: AttendanceCalculator.toDateKey(now),
      inTime: now,
      durationSeconds: 0,
      notes: notes?.trim(),
      createdAt: now,
      updatedAt: now,
    );

    try {
      await _database.db.transaction((txn) async {
        await txn.insert('attendance_sessions', session.toMap());
        await _database.enqueueSync(
          id: _uuid.v4(),
          entityTable: 'attendance_sessions',
          entityId: session.id,
          operation: 'upsert',
          payload: session.toMap(),
          executor: txn,
        );
      });
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) {
        throw const DuplicatePunchException(
          'Duplicate IN punch prevented: an active session is already open.',
        );
      }
      rethrow;
    }

    return session;
  }

  /// Closes the currently active IN session and stores exact worked seconds.
  Future<AttendanceSession> markOut({
    required Employee actor,
    required String employeeId,
    DateTime? timestamp,
    String? notes,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);

    final open = await getOpenSession(actor: actor, employeeId: employeeId);
    if (open == null) {
      throw const ValidationException(
        'You are not currently checked IN. Please mark IN first.',
      );
    }

    final outTime = timestamp ?? DateTime.now();
    if (outTime.isBefore(open.inTime)) {
      throw const ValidationException(
        'OUT time cannot be earlier than IN time.',
      );
    }

    final durationSeconds = outTime.difference(open.inTime).inSeconds;
    final updated = open.copyWith(
      outTime: outTime,
      durationSeconds: durationSeconds,
      notes: notes?.trim().isNotEmpty == true ? notes!.trim() : open.notes,
      updatedAt: DateTime.now(),
      syncStatus: 'pending',
    );

    await _database.db.transaction((txn) async {
      await txn.update(
        'attendance_sessions',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [updated.id],
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'attendance_sessions',
        entityId: updated.id,
        operation: 'upsert',
        payload: updated.toMap(),
        executor: txn,
      );
    });

    return updated;
  }

  Future<List<AttendanceSession>> getSessionsForDate({
    required Employee actor,
    required String employeeId,
    required String dateKey,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);
    final rows = await _database.db.query(
      'attendance_sessions',
      where: 'employee_id = ? AND work_date = ?',
      whereArgs: [employeeId, dateKey],
      orderBy: 'in_time ASC',
    );
    return rows.map(AttendanceSession.fromMap).toList();
  }

  Future<List<AttendanceSession>> getSessionsForMonth({
    required Employee actor,
    required String employeeId,
    required int year,
    required int month,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);
    final prefix = '$year-${month.toString().padLeft(2, '0')}-%';
    final rows = await _database.db.query(
      'attendance_sessions',
      where: 'employee_id = ? AND work_date LIKE ?',
      whereArgs: [employeeId, prefix],
      orderBy: 'in_time ASC',
    );
    return rows.map(AttendanceSession.fromMap).toList();
  }

  Future<List<AttendanceSession>> getRecentHistory({
    required Employee actor,
    required String employeeId,
    int limit = 100,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);
    final rows = await _database.db.query(
      'attendance_sessions',
      where: 'employee_id = ?',
      whereArgs: [employeeId],
      orderBy: 'in_time DESC',
      limit: limit,
    );
    return rows.map(AttendanceSession.fromMap).toList();
  }

  Future<List<AttendanceSession>> getAllSessionsForDate({
    required Employee actor,
    required String dateKey,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    final rows = await _database.db.query(
      'attendance_sessions',
      where: 'work_date = ?',
      whereArgs: [dateKey],
      orderBy: 'in_time ASC',
    );
    return rows.map(AttendanceSession.fromMap).toList();
  }

  Future<Map<String, String>> getOverridesForMonth({
    required String employeeId,
    required int year,
    required int month,
  }) async {
    final prefix = '$year-${month.toString().padLeft(2, '0')}-%';
    final rows = await _database.db.query(
      'attendance_day_overrides',
      where: 'employee_id = ? AND work_date LIKE ?',
      whereArgs: [employeeId, prefix],
    );
    return {
      for (final row in rows)
        row['work_date'] as String: row['override_status'] as String,
    };
  }

  Future<MonthlyAttendanceStats> getMonthlyStats({
    required Employee actor,
    required String employeeId,
    required int year,
    required int month,
    DateTime? referenceNow,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);
    final settings = await _companyRepository.getSettings();
    final sessions = await getSessionsForMonth(
      actor: actor,
      employeeId: employeeId,
      year: year,
      month: month,
    );
    final approvedLeaves = await _leaveRepository.getApprovedLeavesForMonth(
      actor: actor,
      employeeId: employeeId,
      year: year,
      month: month,
    );
    final allHolidays = await _companyRepository.getHolidays(year: year);
    final monthPrefix = '$year-${month.toString().padLeft(2, '0')}-';
    final holidays =
        allHolidays.where((h) => h.holidayDate.startsWith(monthPrefix)).toList();
    final overrides = await getOverridesForMonth(
      employeeId: employeeId,
      year: year,
      month: month,
    );

    return AttendanceCalculator.buildMonthStats(
      year: year,
      month: month,
      sessions: sessions,
      approvedLeaves: approvedLeaves,
      holidays: holidays,
      dayOverrides: overrides,
      settings: settings,
      referenceNow: referenceNow,
    );
  }

  /// Admin manual attendance entry with mandatory audit logging.
  Future<AttendanceSession> adminAddSession({
    required Employee actor,
    required String employeeId,
    required DateTime inTime,
    DateTime? outTime,
    required String reason,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    if (reason.trim().isEmpty) {
      throw const ValidationException(
        'An audit reason is required for manual attendance entry.',
      );
    }
    if (outTime != null && outTime.isBefore(inTime)) {
      throw const ValidationException('OUT time cannot precede IN time.');
    }
    if (outTime == null) {
      final open = await getOpenSession(actor: actor, employeeId: employeeId);
      if (open != null) {
        throw const DuplicatePunchException(
          'Employee already has an open IN session.',
        );
      }
    }

    final now = DateTime.now();
    final session = AttendanceSession(
      id: _uuid.v4(),
      employeeId: employeeId,
      workDate: AttendanceCalculator.toDateKey(inTime),
      inTime: inTime,
      outTime: outTime,
      durationSeconds:
          outTime != null ? outTime.difference(inTime).inSeconds : 0,
      isManualCorrection: true,
      notes: reason.trim(),
      createdAt: now,
      updatedAt: now,
    );

    await _database.db.transaction((txn) async {
      await txn.insert('attendance_sessions', session.toMap());
      await _auditRepository.logAction(
        actor: actor,
        actionType: 'ADMIN_ADD_ATTENDANCE',
        targetTable: 'attendance_sessions',
        targetId: session.id,
        summary:
            'Added manual punch for $employeeId on ${session.workDate}',
        newValue: session.toMap(),
        reason: reason.trim(),
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'attendance_sessions',
        entityId: session.id,
        operation: 'upsert',
        payload: session.toMap(),
        executor: txn,
      );
    });

    return session;
  }

  /// Admin correction of an existing session with mandatory before/after audit log.
  Future<AttendanceSession> adminCorrectSession({
    required Employee actor,
    required AttendanceSession original,
    required DateTime newInTime,
    DateTime? newOutTime,
    required String reason,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    if (reason.trim().isEmpty) {
      throw const ValidationException(
        'An audit reason is required for attendance corrections.',
      );
    }
    if (newOutTime != null && newOutTime.isBefore(newInTime)) {
      throw const ValidationException('OUT time cannot precede IN time.');
    }

    final updated = original.copyWith(
      workDate: AttendanceCalculator.toDateKey(newInTime),
      inTime: newInTime,
      outTime: newOutTime,
      clearOutTime: newOutTime == null,
      durationSeconds:
          newOutTime != null ? newOutTime.difference(newInTime).inSeconds : 0,
      isManualCorrection: true,
      notes: reason.trim(),
      updatedAt: DateTime.now(),
      syncStatus: 'pending',
    );

    await _database.db.transaction((txn) async {
      await txn.update(
        'attendance_sessions',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [updated.id],
      );
      await _auditRepository.logAction(
        actor: actor,
        actionType: 'ADMIN_EDIT_ATTENDANCE',
        targetTable: 'attendance_sessions',
        targetId: updated.id,
        summary:
            'Corrected attendance session on ${updated.workDate} for ${updated.employeeId}',
        oldValue: original.toMap(),
        newValue: updated.toMap(),
        reason: reason.trim(),
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'attendance_sessions',
        entityId: updated.id,
        operation: 'upsert',
        payload: updated.toMap(),
        executor: txn,
      );
    });

    return updated;
  }

  Future<void> adminDeleteSession({
    required Employee actor,
    required AttendanceSession session,
    required String reason,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    if (reason.trim().isEmpty) {
      throw const ValidationException(
        'An audit reason is required to delete an attendance record.',
      );
    }

    await _database.db.transaction((txn) async {
      await txn.delete(
        'attendance_sessions',
        where: 'id = ?',
        whereArgs: [session.id],
      );
      await _auditRepository.logAction(
        actor: actor,
        actionType: 'ADMIN_DELETE_ATTENDANCE',
        targetTable: 'attendance_sessions',
        targetId: session.id,
        summary:
            'Deleted attendance session on ${session.workDate} for ${session.employeeId}',
        oldValue: session.toMap(),
        reason: reason.trim(),
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'attendance_sessions',
        entityId: session.id,
        operation: 'delete',
        payload: {'id': session.id},
        executor: txn,
      );
    });
  }

  Future<void> adminSetDayOverride({
    required Employee actor,
    required String employeeId,
    required String dateKey,
    required String overrideStatus,
    required String reason,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    if (reason.trim().isEmpty) {
      throw const ValidationException(
        'An audit reason is required to override daily attendance status.',
      );
    }

    final existingRows = await _database.db.query(
      'attendance_day_overrides',
      where: 'employee_id = ? AND work_date = ?',
      whereArgs: [employeeId, dateKey],
      limit: 1,
    );
    final oldVal = existingRows.isEmpty ? null : existingRows.first;
    final id = (oldVal?['id'] as String?) ?? _uuid.v4();
    final newVal = {
      'id': id,
      'employee_id': employeeId,
      'work_date': dateKey,
      'override_status': overrideStatus,
      'reason': reason.trim(),
      'updated_by': actor.id,
      'updated_at': DateTime.now().toIso8601String(),
      'sync_status': 'pending',
    };

    await _database.db.transaction((txn) async {
      await txn.insert(
        'attendance_day_overrides',
        newVal,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _auditRepository.logAction(
        actor: actor,
        actionType: 'ADMIN_OVERRIDE_DAY_STATUS',
        targetTable: 'attendance_day_overrides',
        targetId: id,
        summary: 'Overrode $dateKey status to $overrideStatus for $employeeId',
        oldValue: oldVal,
        newValue: newVal,
        reason: reason.trim(),
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'attendance_day_overrides',
        entityId: id,
        operation: 'upsert',
        payload: newVal,
        executor: txn,
      );
    });
  }

  Future<void> adminClearDayOverride({
    required Employee actor,
    required String employeeId,
    required String dateKey,
    required String reason,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    final existingRows = await _database.db.query(
      'attendance_day_overrides',
      where: 'employee_id = ? AND work_date = ?',
      whereArgs: [employeeId, dateKey],
      limit: 1,
    );
    if (existingRows.isEmpty) return;

    await _database.db.transaction((txn) async {
      await txn.delete(
        'attendance_day_overrides',
        where: 'employee_id = ? AND work_date = ?',
        whereArgs: [employeeId, dateKey],
      );
      await _auditRepository.logAction(
        actor: actor,
        actionType: 'ADMIN_CLEAR_DAY_OVERRIDE',
        targetTable: 'attendance_day_overrides',
        targetId: existingRows.first['id'] as String,
        summary: 'Cleared manual day status override on $dateKey for $employeeId',
        oldValue: existingRows.first,
        reason: reason.trim().isEmpty ? 'Reverted to automatic status' : reason.trim(),
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'attendance_day_overrides',
        entityId: existingRows.first['id'] as String,
        operation: 'delete',
        payload: {'id': existingRows.first['id']},
        executor: txn,
      );
    });
  }
}
