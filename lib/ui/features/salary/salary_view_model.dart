import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app_services.dart';
import '../../../domain/models/company_settings.dart';
import '../../../domain/models/employee.dart';
import '../../../domain/models/salary_slip.dart';
import '../../../domain/models/salary_structure.dart';

/// ViewModel powering employee salary breakdown, slip generation, and slip history.
class SalaryViewModel extends ChangeNotifier {
  SalaryViewModel({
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

  CompanySettings? _settings;
  CompanySettings? get settings => _settings;

  SalaryStructure? _structure;
  SalaryStructure? get structure => _structure;

  SalarySlip? _currentEstimate;
  SalarySlip? get currentEstimate => _currentEstimate;

  List<SalarySlip> _slips = const [];
  List<SalarySlip> get slips => _slips;

  void _onDataChanged() {
    unawaited(load());
  }

  Future<void> load() async {
    _isLoading = _currentEstimate == null;
    notifyListeners();
    try {
      final now = DateTime.now();
      _settings = await _services.companyRepository.getSettings();
      _structure = await _services.salaryRepository.getSalaryStructure(
        actor: _employee,
        employeeId: _employee.id,
      );
      _currentEstimate = await _services.salaryRepository.estimateMonthlySalary(
        actor: _employee,
        employeeId: _employee.id,
        year: now.year,
        month: now.month,
      );
      _slips = await _services.salaryRepository.getSlipsForEmployee(
        actor: _employee,
        employeeId: _employee.id,
      );
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<SalarySlip> generateCurrentMonthSlip() async {
    final now = DateTime.now();
    final slip = await _services.salaryRepository.generateAndSaveSlip(
      actor: _employee,
      employeeId: _employee.id,
      year: now.year,
      month: now.month,
      isFinalized: true,
    );
    _services.notifyDataChanged();
    await load();
    return slip;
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
