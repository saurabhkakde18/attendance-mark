import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/company_settings.dart';
import '../../domain/models/employee.dart';
import '../../domain/models/salary_structure.dart';
import '../database/app_database.dart';
import 'access_control.dart';

/// Handles authentication, initial admin setup, session persistence, and password recovery.
class AuthRepository {
  AuthRepository({required AppDatabase database}) : _database = database;

  final AppDatabase _database;
  final _uuid = const Uuid();
  static const _sessionEmployeeIdKey = 'active_session_employee_id';

  Future<bool> hasAnyUsers() async {
    final count = Sqflite.firstIntValue(
          await _database.db.rawQuery('SELECT COUNT(*) FROM employees'),
        ) ??
        0;
    return count > 0;
  }

  /// Creates the very first Admin account on a fresh installation (no email/phone needed).
  Future<Employee> createInitialAdmin({
    required String employeeCode,
    required String fullName,
    required String password,
    String companyName = 'Attendence Mark',
    String recoveryPin = '1234',
  }) async {
    if (await hasAnyUsers()) {
      throw const AccessDeniedException(
        'Initial setup is already complete. Sign in with your credentials.',
      );
    }
    if (employeeCode.trim().isEmpty || fullName.trim().isEmpty) {
      throw const ValidationException(
        'Admin ID and Full Name are required.',
      );
    }
    if (password.length < 6) {
      throw const ValidationException(
        'Password must be at least 6 characters long.',
      );
    }

    final now = DateTime.now();
    final id = _uuid.v4();
    final salt = AppDatabase.generateSalt();
    final pin = recoveryPin.trim().isEmpty ? '1234' : recoveryPin.trim();
    final admin = Employee(
      id: id,
      employeeCode: employeeCode.trim().toUpperCase(),
      fullName: fullName.trim(),
      department: 'Administration',
      designation: 'Administrator',
      role: UserRole.admin,
      joinedDate: now,
      isActive: true,
      createdAt: now,
      updatedAt: now,
      syncStatus: 'pending',
    );

    final settingsRows = await _database.db.query(
      'company_settings',
      where: 'id = 1',
      limit: 1,
    );
    final settings = settingsRows.isEmpty
        ? CompanySettings.defaults()
        : CompanySettings.fromMap(settingsRows.first);
    final updatedSettings = settings.copyWith(
      companyName: companyName.trim().isEmpty
          ? settings.companyName
          : companyName.trim(),
      updatedAt: now,
    );

    final structure = SalaryStructure(
      id: _uuid.v4(),
      employeeId: id,
      basicSalary: 0,
      hra: 0,
      otherAllowances: 0,
      ptAmount: updatedSettings.defaultPtAmount,
      pfEnabled: updatedSettings.pfEnabled,
      pfRatePercent: updatedSettings.pfRatePercent,
      pfWageCap: updatedSettings.pfWageCap,
      pfCapEnabled: updatedSettings.pfCapEnabled,
      bonusEnabled: updatedSettings.bonusEnabled,
      bonusAmount: updatedSettings.defaultBonusAmount,
      updatedAt: now,
    );

    await _database.db.transaction((txn) async {
      final employeePayload = {
        ...admin.toMap(),
        'password_hash': AppDatabase.hashSecret(password, salt),
        'password_salt': salt,
        'recovery_pin_hash': AppDatabase.hashSecret(pin, salt),
      };
      await txn.insert(
        'company_settings',
        updatedSettings.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.insert('employees', employeePayload);
      await txn.insert('salary_structures', structure.toMap());
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'company_settings',
        entityId: '1',
        operation: 'upsert',
        payload: updatedSettings.toMap(),
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'employees',
        entityId: admin.id,
        operation: 'upsert',
        payload: employeePayload,
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'salary_structures',
        entityId: structure.id,
        operation: 'upsert',
        payload: structure.toMap(),
        executor: txn,
      );
    });

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionEmployeeIdKey, admin.id);
    return admin;
  }

  /// Authenticates by Employee ID (or optional email) + password.
  Future<Employee> login({
    required String identifier,
    required String password,
    bool requireAdmin = false,
  }) async {
    final normalized = identifier.trim();
    if (normalized.isEmpty || password.isEmpty) {
      throw const ValidationException(
        'Please enter both Employee ID and Password.',
      );
    }

    final rows = await _database.db.query(
      'employees',
      where:
          'LOWER(employee_code) = LOWER(?) OR (email != \'\' AND LOWER(email) = LOWER(?))',
      whereArgs: [normalized, normalized],
      limit: 1,
    );

    if (rows.isEmpty) {
      throw const ValidationException('Invalid credentials.');
    }

    final row = rows.first;
    final employee = Employee.fromMap(row);
    if (!employee.isActive) {
      throw const AccessDeniedException(
        'This account has been deactivated. Contact your administrator.',
      );
    }

    final salt = row['password_salt'] as String;
    final storedHash = row['password_hash'] as String;
    final candidateHash = AppDatabase.hashSecret(password, salt);
    if (candidateHash != storedHash) {
      throw const ValidationException('Invalid credentials.');
    }

    if (requireAdmin && !employee.isAdmin) {
      throw const AccessDeniedException(
        'Admin role is required to enter Admin Panel.',
      );
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionEmployeeIdKey, employee.id);
    return employee;
  }

  Future<Employee?> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_sessionEmployeeIdKey);
    if (id == null || id.isEmpty) return null;

    final rows = await _database.db.query(
      'employees',
      where: 'id = ? AND is_active = 1',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Employee.fromMap(rows.first);
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionEmployeeIdKey);
  }

  /// Verifies Employee ID + recovery PIN (no email needed) and sets a new salted password hash.
  Future<void> resetPassword({
    required String identifier,
    required String recoveryPin,
    required String newPassword,
    String email = '',
  }) async {
    if (newPassword.trim().length < 6) {
      throw const ValidationException(
        'New password must be at least 6 characters long.',
      );
    }

    final rows = await _database.db.query(
      'employees',
      where: 'LOWER(employee_code) = LOWER(?)',
      whereArgs: [identifier.trim()],
      limit: 1,
    );

    if (rows.isEmpty) {
      throw const ValidationException('No account matches that Employee ID.');
    }

    final row = rows.first;
    final employee = Employee.fromMap(row);
    if (!employee.isActive) {
      throw const AccessDeniedException('Account is inactive.');
    }

    final salt = row['password_salt'] as String;
    final storedPinHash = row['recovery_pin_hash'] as String;
    if (AppDatabase.hashSecret(recoveryPin.trim(), salt) != storedPinHash) {
      throw const ValidationException('Invalid recovery PIN.');
    }

    final newSalt = AppDatabase.generateSalt();
    final newHash = AppDatabase.hashSecret(newPassword.trim(), newSalt);
    final newPinHash = AppDatabase.hashSecret(recoveryPin.trim(), newSalt);
    await _database.db.transaction((txn) async {
      await txn.update(
        'employees',
        {
          'password_salt': newSalt,
          'password_hash': newHash,
          'recovery_pin_hash': newPinHash,
          'updated_at': DateTime.now().toIso8601String(),
          'sync_status': 'pending',
        },
        where: 'id = ?',
        whereArgs: [employee.id],
      );
      final updatedRows = await txn.query(
        'employees',
        where: 'id = ?',
        whereArgs: [employee.id],
        limit: 1,
      );
      if (updatedRows.isNotEmpty) {
        await _database.enqueueSync(
          id: _uuid.v4(),
          entityTable: 'employees',
          entityId: employee.id,
          operation: 'upsert',
          payload: updatedRows.first,
          executor: txn,
        );
      }
    });
  }
}
