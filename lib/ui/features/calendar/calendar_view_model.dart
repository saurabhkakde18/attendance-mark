import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app_services.dart';
import '../../../domain/models/employee.dart';
import '../../../domain/use_cases/attendance_calculator.dart';

/// ViewModel managing monthly calendar navigation and reactive daily summaries.
class CalendarViewModel extends ChangeNotifier {
  CalendarViewModel({
    required AppServices services,
    required Employee employee,
  })  : _services = services,
        _employee = employee {
    final now = DateTime.now();
    _focusedYear = now.year;
    _focusedMonth = now.month;
    _services.addListener(_onDataChanged);
  }

  final AppServices _services;
  final Employee _employee;

  late int _focusedYear;
  int get focusedYear => _focusedYear;

  late int _focusedMonth;
  int get focusedMonth => _focusedMonth;

  bool _isLoading = true;
  bool get isLoading => _isLoading;

  MonthlyAttendanceStats? _stats;
  MonthlyAttendanceStats? get stats => _stats;

  void _onDataChanged() {
    unawaited(load());
  }

  Future<void> previousMonth() async {
    final prev = DateTime(_focusedYear, _focusedMonth - 1, 1);
    _focusedYear = prev.year;
    _focusedMonth = prev.month;
    await load();
  }

  Future<void> nextMonth() async {
    final next = DateTime(_focusedYear, _focusedMonth + 1, 1);
    _focusedYear = next.year;
    _focusedMonth = next.month;
    await load();
  }

  Future<void> load() async {
    _isLoading = _stats == null;
    notifyListeners();
    try {
      _stats = await _services.attendanceRepository.getMonthlyStats(
        actor: _employee,
        employeeId: _employee.id,
        year: _focusedYear,
        month: _focusedMonth,
      );
    } finally {
      _isLoading = false;
      notifyListeners();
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
