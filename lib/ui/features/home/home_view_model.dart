import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app_services.dart';
import '../../../domain/models/attendance_session.dart';
import '../../../domain/models/company_settings.dart';
import '../../../domain/models/daily_attendance_summary.dart';
import '../../../domain/models/employee.dart';
import '../../../domain/models/salary_slip.dart';
import '../../../domain/use_cases/attendance_calculator.dart';

/// ViewModel powering the Employee Dashboard with a live ticking working-hours timer.
class HomeViewModel extends ChangeNotifier {
  HomeViewModel({
    required AppServices services,
    required Employee employee,
  })  : _services = services,
        _employee = employee {
    _services.addListener(_onGlobalDataChanged);
  }

  final AppServices _services;
  Employee _employee;

  Timer? _ticker;
  DateTime _now = DateTime.now();

  bool _isLoading = true;
  bool get isLoading => _isLoading;

  bool _isPunching = false;
  bool get isPunching => _isPunching;

  AttendanceSession? _openSession;
  AttendanceSession? get openSession => _openSession;

  List<AttendanceSession> _todaySessions = const [];
  List<AttendanceSession> get todaySessions => _todaySessions;

  CompanySettings? _settings;
  CompanySettings? get settings => _settings;

  MonthlyAttendanceStats? _currentMonthStats;
  MonthlyAttendanceStats? get currentMonthStats => _currentMonthStats;

  SalarySlip? _estimatedCurrentSalary;
  SalarySlip? get estimatedCurrentSalary => _estimatedCurrentSalary;

  SalarySlip? _lastMonthSalary;
  SalarySlip? get lastMonthSalary => _lastMonthSalary;

  bool get isCheckedIn => _openSession != null;

  int _priorDaysMonthSeconds = 0;

  int get completedTodaySeconds => _todaySessions
      .where((s) => !s.isOpen)
      .fold(0, (sum, s) => sum + s.effectiveDurationSeconds(_now));

  int get liveSessionSeconds {
    final open = _openSession;
    if (open == null) return 0;
    return _now.difference(open.inTime).inSeconds.clamp(0, 86400 * 7);
  }

  int get totalTodaySeconds => completedTodaySeconds + liveSessionSeconds;

  int get totalMonthSeconds => _priorDaysMonthSeconds + totalTodaySeconds;

  bool get isForgottenOutAlert {
    final open = _openSession;
    final limitHours = _settings?.outReminderHours ?? 10;
    if (open == null) return false;
    return _now.difference(open.inTime).inHours >= limitHours;
  }

  DayAttendanceStatus get todayStatus {
    if (_openSession != null) return DayAttendanceStatus.checkedIn;
    final todayKey = AttendanceCalculator.toDateKey(_now);
    final summary = _currentMonthStats?.dailySummaries[todayKey];
    if (summary != null) {
      if (summary.status == DayAttendanceStatus.upcoming &&
          _todaySessions.isNotEmpty) {
        return DayAttendanceStatus.present;
      }
      return summary.status;
    }
    return _todaySessions.isNotEmpty
        ? DayAttendanceStatus.present
        : DayAttendanceStatus.upcoming;
  }

  int get remainingPaidLeaves {
    final allowed = _settings?.paidLeavesPerMonth ?? 4;
    final used = _currentMonthStats?.paidLeaveDays ?? 0;
    return (allowed - used).clamp(0, allowed);
  }

  void _onGlobalDataChanged() {
    unawaited(load());
  }

  Future<void> load() async {
    if (_disposed) return;
    _isLoading = _currentMonthStats == null;
    _safeNotify();
    try {
      _now = DateTime.now();
      final todayKey = AttendanceCalculator.toDateKey(_now);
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
      _currentMonthStats = await _services.attendanceRepository.getMonthlyStats(
        actor: _employee,
        employeeId: _employee.id,
        year: _now.year,
        month: _now.month,
        referenceNow: _now,
      );
      final todayStatsSeconds =
          _currentMonthStats?.dailySummaries[todayKey]?.totalWorkingSeconds ?? 0;
      _priorDaysMonthSeconds =
          ((_currentMonthStats?.totalWorkingSeconds ?? 0) - todayStatsSeconds)
              .clamp(0, 1 << 30);
      _estimatedCurrentSalary =
          await _services.salaryRepository.estimateMonthlySalary(
        actor: _employee,
        employeeId: _employee.id,
        year: _now.year,
        month: _now.month,
        referenceNow: _now,
      );
      final prevMonth = DateTime(_now.year, _now.month - 1, 1);
      _lastMonthSalary = await _services.salaryRepository.getSlipForMonth(
        actor: _employee,
        employeeId: _employee.id,
        year: prevMonth.year,
        month: prevMonth.month,
      );
      _syncTicker();
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  void _syncTicker() {
    if (_disposed) return;
    if (_openSession != null) {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
        _now = DateTime.now();
        _safeNotify();
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  Future<String?> togglePunch() async {
    if (_isPunching || _disposed) return null;
    _isPunching = true;
    _safeNotify();
    try {
      if (_openSession == null) {
        final session = await _services.attendanceRepository.markIn(
          actor: _employee,
          employeeId: _employee.id,
        );
        await _services.notificationService.scheduleMarkOutReminder(
          afterHours: _settings?.outReminderHours ?? 10,
        );
        await _services.notificationService.showNotification(
          title: 'Marked IN',
          body: 'Work timer started at ${session.inTime.hour.toString().padLeft(2, '0')}:${session.inTime.minute.toString().padLeft(2, '0')}.',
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
    } finally {
      _isPunching = false;
      _safeNotify();
    }
  }

  void updateEmployee(Employee employee) {
    _employee = employee;
    unawaited(load());
  }

  bool _disposed = false;

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    _services.removeListener(_onGlobalDataChanged);
    super.dispose();
  }
}
