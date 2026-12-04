import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app_services.dart';
import '../../../domain/models/attendance_session.dart';
import '../../../domain/models/company_settings.dart';
import '../../../domain/models/employee.dart';
import '../../../domain/models/leave_request.dart';
import '../../../domain/use_cases/attendance_calculator.dart';

/// ViewModel for daily punch sessions, attendance history, and leave applications.
class AttendanceViewModel extends ChangeNotifier {
  AttendanceViewModel({
    required AppServices services,
    required Employee employee,
  })  : _services = services,
        _employee = employee {
    _services.addListener(_onDataChanged);
  }

  final AppServices _services;
  final Employee _employee;

  bool _isLoading = true;
  bool get isLoading => _isLoading;

  AttendanceSession? _openSession;
  AttendanceSession? get openSession => _openSession;

  List<AttendanceSession> _todaySessions = const [];
  List<AttendanceSession> get todaySessions => _todaySessions;

  List<AttendanceSession> _history = const [];
  List<AttendanceSession> get history => _history;

  List<LeaveRequest> _leaves = const [];
  List<LeaveRequest> get leaves => _leaves;

  CompanySettings? _settings;
  CompanySettings? get settings => _settings;

  int _usedPaidLeaves = 0;
  int get usedPaidLeaves => _usedPaidLeaves;

  int get remainingPaidLeaves =>
      ((_settings?.paidLeavesPerMonth ?? 4) - _usedPaidLeaves)
          .clamp(0, _settings?.paidLeavesPerMonth ?? 4);

  String _searchQuery = '';
  String get searchQuery => _searchQuery;

  List<AttendanceSession> get filteredHistory {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _history;
    return _history
        .where((s) =>
            s.workDate.toLowerCase().contains(q) ||
            (s.notes?.toLowerCase().contains(q) ?? false))
        .toList();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void _onDataChanged() {
    unawaited(load());
  }

  Future<void> load() async {
    _isLoading = _history.isEmpty && _leaves.isEmpty;
    notifyListeners();
    try {
      final now = DateTime.now();
      final todayKey = AttendanceCalculator.toDateKey(now);
      _settings = await _services.companyRepository.getSettings();
      _openSession = await _services.attendanceRepository.getOpenSession(
        actor: _employee,
        employeeId: _employee.id,
      );
      _todaySessions = await _services.attendanceRepository.getSessionsForDate(
        actor: _employee,
        employeeId: _employee.id,
        dateKey: todayKey,
      );
      _history = await _services.attendanceRepository.getRecentHistory(
        actor: _employee,
        employeeId: _employee.id,
        limit: 120,
      );
      _leaves = await _services.leaveRepository.getLeavesForEmployee(
        actor: _employee,
        employeeId: _employee.id,
      );
      _usedPaidLeaves = await _services.leaveRepository.getUsedPaidLeavesInMonth(
        actor: _employee,
        employeeId: _employee.id,
        year: now.year,
        month: now.month,
      );
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<String?> applyLeave({
    required DateTime startDate,
    required DateTime endDate,
    required String reason,
  }) async {
    try {
      await _services.leaveRepository.applyLeave(
        actor: _employee,
        employeeId: _employee.id,
        startDate: startDate,
        endDate: endDate,
        reason: reason,
      );
      _services.notifyDataChanged();
      await load();
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  Future<String?> punchToggle() async {
    try {
      if (_openSession == null) {
        await _services.attendanceRepository.markIn(
          actor: _employee,
          employeeId: _employee.id,
        );
        await _services.notificationService.scheduleMarkOutReminder(
          afterHours: _settings?.outReminderHours ?? 10,
        );
      } else {
        await _services.attendanceRepository.markOut(
          actor: _employee,
          employeeId: _employee.id,
        );
        await _services.notificationService.cancelMarkOutReminder();
      }
      _services.notifyDataChanged();
      await load();
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _services.removeListener(_onDataChanged);
    super.dispose();
  }
}
