import 'package:uuid/uuid.dart';

import '../../domain/models/employee.dart';
import '../../domain/models/leave_request.dart';
import '../../domain/use_cases/attendance_calculator.dart';
import '../database/app_database.dart';
import 'access_control.dart';
import 'audit_repository.dart';
import 'company_repository.dart';

/// Manages leave applications, monthly paid/unpaid leave allocation, and admin approvals.
class LeaveRepository {
  LeaveRepository({
    required AppDatabase database,
    required AuditRepository auditRepository,
    required CompanyRepository companyRepository,
  })  : _database = database,
        _auditRepository = auditRepository,
        _companyRepository = companyRepository;

  final AppDatabase _database;
  final AuditRepository _auditRepository;
  final CompanyRepository _companyRepository;
  final _uuid = const Uuid();

  Future<List<LeaveRequest>> getLeavesForEmployee({
    required Employee actor,
    required String employeeId,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);
    final rows = await _database.db.rawQuery('''
      SELECT lr.*, e.full_name AS employee_name, e.employee_code AS employee_code
      FROM leave_requests lr
      JOIN employees e ON e.id = lr.employee_id
      WHERE lr.employee_id = ?
      ORDER BY lr.start_date DESC, lr.created_at DESC
    ''', [employeeId]);
    return rows.map(LeaveRequest.fromMap).toList();
  }

  Future<List<LeaveRequest>> getAllLeaves({
    required Employee actor,
    LeaveStatus? statusFilter,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    final where = statusFilter != null ? 'WHERE lr.status = ?' : '';
    final args = statusFilter != null ? [statusFilter.value] : <Object?>[];
    final rows = await _database.db.rawQuery('''
      SELECT lr.*, e.full_name AS employee_name, e.employee_code AS employee_code
      FROM leave_requests lr
      JOIN employees e ON e.id = lr.employee_id
      $where
      ORDER BY CASE WHEN lr.status = 'pending' THEN 0 ELSE 1 END, lr.created_at DESC
    ''', args);
    return rows.map(LeaveRequest.fromMap).toList();
  }

  Future<List<LeaveRequest>> getApprovedLeavesForMonth({
    required Employee actor,
    required String employeeId,
    required int year,
    required int month,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final monthStart =
        '$year-${month.toString().padLeft(2, '0')}-01';
    final monthEnd =
        '$year-${month.toString().padLeft(2, '0')}-${daysInMonth.toString().padLeft(2, '0')}';

    final rows = await _database.db.query(
      'leave_requests',
      where:
          "employee_id = ? AND status = 'approved' AND start_date <= ? AND end_date >= ?",
      whereArgs: [employeeId, monthEnd, monthStart],
      orderBy: 'start_date ASC',
    );
    return rows.map(LeaveRequest.fromMap).toList();
  }

  /// Counts approved paid leave days already consumed in the target [year]/[month].
  Future<int> getUsedPaidLeavesInMonth({
    required Employee actor,
    required String employeeId,
    required int year,
    required int month,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);
    final settings = await _companyRepository.getSettings();
    final approved = await getApprovedLeavesForMonth(
      actor: actor,
      employeeId: employeeId,
      year: year,
      month: month,
    );
    final holidays = await _companyRepository.getHolidays(year: year);
    final holidayKeys = holidays.map((h) => h.holidayDate).toSet();

    final monthStart = DateTime(year, month, 1);
    final monthEnd = DateTime(year, month + 1, 0);
    var totalLeaveDaysInMonth = 0;

    for (final leave in approved) {
      final start = DateTime(
        leave.startDate.year,
        leave.startDate.month,
        leave.startDate.day,
      );
      final end = DateTime(
        leave.endDate.year,
        leave.endDate.month,
        leave.endDate.day,
      );
      final clampedStart = start.isBefore(monthStart) ? monthStart : start;
      final clampedEnd = end.isAfter(monthEnd) ? monthEnd : end;
      totalLeaveDaysInMonth += AttendanceCalculator.countEffectiveLeaveDays(
        start: clampedStart,
        end: clampedEnd,
        weeklyOffDays: settings.weeklyOffDays,
        holidayDateKeys: holidayKeys,
      );
    }

    return totalLeaveDaysInMonth.clamp(0, settings.paidLeavesPerMonth);
  }

  /// Submits a leave request, computing projected paid/unpaid split from remaining allowance.
  Future<LeaveRequest> applyLeave({
    required Employee actor,
    required String employeeId,
    required DateTime startDate,
    required DateTime endDate,
    required String reason,
    bool autoApprove = false,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);
    if (reason.trim().isEmpty) {
      throw const ValidationException('Please provide a reason for leave.');
    }

    final startOnly = DateTime(startDate.year, startDate.month, startDate.day);
    final endOnly = DateTime(endDate.year, endDate.month, endDate.day);
    if (endOnly.isBefore(startOnly)) {
      throw const ValidationException(
        'End date cannot be earlier than start date.',
      );
    }

    final settings = await _companyRepository.getSettings();
    final holidays = await _companyRepository.getHolidays(year: startOnly.year);
    final holidayKeys = holidays.map((h) => h.holidayDate).toSet();
    final totalDays = AttendanceCalculator.countEffectiveLeaveDays(
      start: startOnly,
      end: endOnly,
      weeklyOffDays: settings.weeklyOffDays,
      holidayDateKeys: holidayKeys,
    );

    final alreadyUsedPaid = await getUsedPaidLeavesInMonth(
      actor: actor,
      employeeId: employeeId,
      year: startOnly.year,
      month: startOnly.month,
    );
    final split = AttendanceCalculator.splitPaidAndUnpaid(
      requestedDays: totalDays,
      monthlyPaidAllowance: settings.paidLeavesPerMonth,
      alreadyUsedPaidDays: alreadyUsedPaid,
    );

    final now = DateTime.now();
    final shouldApprove = autoApprove && actor.isAdmin;
    final request = LeaveRequest(
      id: _uuid.v4(),
      employeeId: employeeId,
      startDate: startOnly,
      endDate: endOnly,
      totalDays: totalDays,
      paidDays: split.paidDays,
      unpaidDays: split.unpaidDays,
      reason: reason.trim(),
      status: shouldApprove ? LeaveStatus.approved : LeaveStatus.pending,
      reviewedBy: shouldApprove ? actor.id : null,
      reviewedAt: shouldApprove ? now : null,
      reviewNote: shouldApprove ? 'Approved by admin on entry' : null,
      createdAt: now,
      updatedAt: now,
    );

    await _database.db.transaction((txn) async {
      await txn.insert('leave_requests', request.toMap());
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'leave_requests',
        entityId: request.id,
        operation: 'upsert',
        payload: request.toMap(),
        executor: txn,
      );
    });

    return request;
  }

  /// Approves or rejects a leave request, dynamically recalculating paid/unpaid split on approval.
  Future<LeaveRequest> reviewLeave({
    required Employee actor,
    required LeaveRequest leave,
    required bool approve,
    String? reviewNote,
    int? overridePaidDays,
    int? overrideUnpaidDays,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    final settings = await _companyRepository.getSettings();

    int paidDays = leave.paidDays;
    int unpaidDays = leave.unpaidDays;

    if (approve) {
      if (overridePaidDays != null && overrideUnpaidDays != null) {
        paidDays = overridePaidDays;
        unpaidDays = overrideUnpaidDays;
      } else {
        final usedPaid = await getUsedPaidLeavesInMonth(
          actor: actor,
          employeeId: leave.employeeId,
          year: leave.startDate.year,
          month: leave.startDate.month,
        );
        final split = AttendanceCalculator.splitPaidAndUnpaid(
          requestedDays: leave.totalDays,
          monthlyPaidAllowance: settings.paidLeavesPerMonth,
          alreadyUsedPaidDays: usedPaid,
        );
        paidDays = split.paidDays;
        unpaidDays = split.unpaidDays;
      }
    }

    final now = DateTime.now();
    final updated = leave.copyWith(
      paidDays: paidDays,
      unpaidDays: unpaidDays,
      status: approve ? LeaveStatus.approved : LeaveStatus.rejected,
      reviewedBy: actor.id,
      reviewedAt: now,
      reviewNote: reviewNote?.trim(),
      updatedAt: now,
      syncStatus: 'pending',
    );

    await _database.db.transaction((txn) async {
      await txn.update(
        'leave_requests',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [updated.id],
      );
      await _auditRepository.logAction(
        actor: actor,
        actionType: approve ? 'APPROVE_LEAVE' : 'REJECT_LEAVE',
        targetTable: 'leave_requests',
        targetId: updated.id,
        summary:
            '${approve ? 'Approved' : 'Rejected'} ${updated.totalDays}-day leave (${updated.paidDays} paid, ${updated.unpaidDays} unpaid)',
        oldValue: leave.toMap(),
        newValue: updated.toMap(),
        reason: reviewNote?.trim(),
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'leave_requests',
        entityId: updated.id,
        operation: 'upsert',
        payload: updated.toMap(),
        executor: txn,
      );
    });

    return updated;
  }
}
