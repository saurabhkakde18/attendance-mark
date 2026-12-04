import 'package:flutter/material.dart';

import '../../../app_services.dart';
import '../../../domain/models/employee.dart';

/// Manages authenticated user session, first-run setup detection, and role transitions.
class AuthViewModel extends ChangeNotifier {
  AuthViewModel({required AppServices services}) : _services = services;

  final AppServices _services;

  Employee? _currentUser;
  Employee? get currentUser => _currentUser;

  bool _hasAnyUsers = true;
  bool get hasAnyUsers => _hasAnyUsers;

  bool _isLoading = true;
  bool get isLoading => _isLoading;

  String? _error;
  String? get error => _error;

  bool get isAuthenticated => _currentUser != null;
  bool get isAdmin => _currentUser?.isAdmin ?? false;

  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();
    try {
      _hasAnyUsers = await _services.authRepository.hasAnyUsers();
      if (!_hasAnyUsers &&
          _services.syncService.autoSyncEnabled &&
          _services.syncService.isOnline) {
        try {
          await _services.syncService.pullAndSyncSupabase();
          _hasAnyUsers = await _services.authRepository.hasAnyUsers();
        } catch (_) {}
      }
      _currentUser = await _services.authRepository.restoreSession();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Pulls employees and organization data from Supabase before login/setup.
  Future<String> pullFromSupabaseAndRefresh() async {
    _isLoading = true;
    notifyListeners();
    try {
      final res = await _services.syncService.pullAndSyncSupabase();
      _hasAnyUsers = await _services.authRepository.hasAnyUsers();
      _services.notifyDataChanged();
      return res.message;
    } catch (e) {
      return 'Supabase sync failed: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> setupInitialAdmin({
    required String employeeCode,
    required String fullName,
    required String password,
    String companyName = 'Attendence Mark',
    String recoveryPin = '1234',
  }) async {
    _error = null;
    _isLoading = true;
    notifyListeners();
    try {
      _currentUser = await _services.authRepository.createInitialAdmin(
        employeeCode: employeeCode,
        fullName: fullName,
        password: password,
        companyName: companyName,
        recoveryPin: recoveryPin,
      );
      _hasAnyUsers = true;
      _services.notifyDataChanged();
      return true;
    } catch (e) {
      _error = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> login({
    required String identifier,
    required String password,
    bool requireAdmin = false,
  }) async {
    _error = null;
    _isLoading = true;
    notifyListeners();
    try {
      _currentUser = await _services.authRepository.login(
        identifier: identifier,
        password: password,
        requireAdmin: requireAdmin,
      );
      await _services.salaryRepository.ensurePreviousMonthSlip(
        actor: _currentUser!,
        employeeId: _currentUser!.id,
      );
      return true;
    } catch (e) {
      _error = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> refreshCurrentUser() async {
    final user = _currentUser;
    if (user == null) return;
    final fresh = await _services.employeeRepository.getEmployeeById(
      actor: user,
      employeeId: user.id,
    );
    if (fresh != null) {
      _currentUser = fresh;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    await _services.authRepository.logout();
    _currentUser = null;
    _error = null;
    _hasAnyUsers = await _services.authRepository.hasAnyUsers();
    notifyListeners();
  }
}
