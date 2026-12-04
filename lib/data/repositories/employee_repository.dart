import 'package:uuid/uuid.dart';

import '../../domain/models/employee.dart';
import '../../domain/models/salary_structure.dart';
import '../database/app_database.dart';
import 'access_control.dart';
import 'audit_repository.dart';
import 'company_repository.dart';

/// CRUD and search/filter operations for employee directory management.
class EmployeeRepository {
  EmployeeRepository({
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

  Future<List<Employee>> getEmployees({
    required Employee actor,
    String query = '',
    String? department,
    bool includeInactive = true,
  }) async {
    AccessControlGuard.requireAuthenticated(actor);
    if (!actor.isAdmin) {
      final self = await getEmployeeById(actor: actor, employeeId: actor.id);
      return self == null ? [] : [self];
    }

    final whereClauses = <String>[];
    final args = <Object?>[];

    if (!includeInactive) {
      whereClauses.add('is_active = 1');
    }
    if (department != null && department.isNotEmpty && department != 'All') {
      whereClauses.add('department = ?');
      args.add(department);
    }
    final trimmed = query.trim();
    if (trimmed.isNotEmpty) {
      whereClauses.add(
        '(LOWER(full_name) LIKE LOWER(?) OR LOWER(employee_code) LIKE LOWER(?) OR LOWER(department) LIKE LOWER(?) OR LOWER(designation) LIKE LOWER(?))',
      );
      final pattern = '%$trimmed%';
      args.addAll([pattern, pattern, pattern, pattern]);
    }

    final rows = await _database.db.query(
      'employees',
      where: whereClauses.isEmpty ? null : whereClauses.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'is_active DESC, employee_code ASC',
    );
    return rows.map(Employee.fromMap).toList();
  }

  Future<Employee?> getEmployeeById({
    required Employee actor,
    required String employeeId,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);
    final rows = await _database.db.query(
      'employees',
      where: 'id = ?',
      whereArgs: [employeeId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Employee.fromMap(rows.first);
  }

  Future<List<String>> getDepartments() async {
    final rows = await _database.db.rawQuery(
      'SELECT DISTINCT department FROM employees ORDER BY department ASC',
    );
    return rows.map((r) => r['department'] as String).toList();
  }

  /// Suggests the next available sequential code such as EMP001, EMP002, etc.
  Future<String> suggestNextEmployeeCode() async {
    final rows = await _database.db.query(
      'employees',
      columns: ['employee_code'],
    );
    var maxNum = 0;
    final pattern = RegExp(r'^EMP(\d+)$', caseSensitive: false);
    for (final row in rows) {
      final code = (row['employee_code'] as String?) ?? '';
      final match = pattern.firstMatch(code.trim());
      if (match != null) {
        final numVal = int.tryParse(match.group(1) ?? '') ?? 0;
        if (numVal > maxNum) maxNum = numVal;
      }
    }
    return 'EMP${(maxNum + 1).toString().padLeft(3, '0')}';
  }

  Future<Employee> createEmployee({
    required Employee actor,
    required String employeeCode,
    required String fullName,
    String email = '',
    String phone = '',
    String address = '',
    required String department,
    required String designation,
    required UserRole role,
    required String password,
    String recoveryPin = '1234',
    String? photoPath,
    double basicSalary = 25000,
    double hra = 10000,
    double otherAllowances = 5000,
  }) async {
    AccessControlGuard.requireAdmin(actor);

    if (fullName.trim().isEmpty || employeeCode.trim().isEmpty) {
      throw const ValidationException(
        'Employee ID and full name are required.',
      );
    }
    if (password.length < 6) {
      throw const ValidationException(
        'Password must be at least 6 characters.',
      );
    }
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isNotEmpty) {
      final dupEmail = await _database.db.query(
        'employees',
        where: 'LOWER(email) = ?',
        whereArgs: [cleanEmail],
        limit: 1,
      );
      if (dupEmail.isNotEmpty) {
        throw const ValidationException(
          'An employee with that email already exists.',
        );
      }
    }

    final now = DateTime.now();
    final id = _uuid.v4();
    final salt = AppDatabase.generateSalt();
    final passwordHash = AppDatabase.hashSecret(password, salt);
    final pinHash = AppDatabase.hashSecret(recoveryPin, salt);
    final settings = await _companyRepository.getSettings();

    final employee = Employee(
      id: id,
      employeeCode: employeeCode.trim().toUpperCase(),
      fullName: fullName.trim(),
      email: cleanEmail,
      phone: phone.trim(),
      address: address.trim(),
      department: department.trim().isEmpty ? 'General' : department.trim(),
      designation: designation.trim().isEmpty ? 'Staff' : designation.trim(),
      role: role,
      photoPath: photoPath,
      joinedDate: now,
      isActive: true,
      createdAt: now,
      updatedAt: now,
    );

    final structure = SalaryStructure(
      id: _uuid.v4(),
      employeeId: id,
      basicSalary: basicSalary,
      hra: hra,
      otherAllowances: otherAllowances,
      ptAmount: settings.defaultPtAmount,
      pfEnabled: settings.pfEnabled,
      pfRatePercent: settings.pfRatePercent,
      pfWageCap: settings.pfWageCap,
      pfCapEnabled: settings.pfCapEnabled,
      bonusEnabled: settings.bonusEnabled,
      bonusAmount: settings.defaultBonusAmount,
      updatedAt: now,
    );

    final empRow = <String, Object?>{
      ...employee.toMap(),
      'password_hash': passwordHash,
      'password_salt': salt,
      'recovery_pin_hash': pinHash,
    };

    await _database.db.transaction((txn) async {
      await txn.insert('employees', empRow);
      await txn.insert('salary_structures', structure.toMap());
      await _auditRepository.logAction(
        actor: actor,
        actionType: 'CREATE_EMPLOYEE',
        targetTable: 'employees',
        targetId: id,
        summary: 'Created employee ${employee.fullName} (${employee.employeeCode})',
        newValue: employee.toMap(),
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'employees',
        entityId: id,
        operation: 'upsert',
        payload: empRow,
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

    return employee;
  }

  Future<Employee> updateEmployee({
    required Employee actor,
    required Employee updated,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, updated.id);
    final existing = await getEmployeeById(actor: actor, employeeId: updated.id);
    if (existing == null) {
      throw const ValidationException('Employee not found.');
    }

    // Non-admins can manually update their own personal details (name, email, phone, address, photo).
    final effective = actor.isAdmin
        ? updated.copyWith(
            updatedAt: DateTime.now(),
            syncStatus: 'pending',
          )
        : existing.copyWith(
            fullName: updated.fullName.trim().isEmpty
                ? existing.fullName
                : updated.fullName.trim(),
            email: updated.email.trim().toLowerCase(),
            phone: updated.phone.trim(),
            address: updated.address.trim(),
            photoPath: updated.photoPath,
            updatedAt: DateTime.now(),
            syncStatus: 'pending',
          );

    await _database.db.transaction((txn) async {
      await txn.update(
        'employees',
        effective.toMap(),
        where: 'id = ?',
        whereArgs: [effective.id],
      );
      if (actor.isAdmin) {
        await _auditRepository.logAction(
          actor: actor,
          actionType: 'UPDATE_EMPLOYEE',
          targetTable: 'employees',
          targetId: effective.id,
          summary:
              'Updated employee ${effective.fullName} (${effective.employeeCode})',
          oldValue: existing.toMap(),
          newValue: effective.toMap(),
          executor: txn,
        );
      }
      final updatedRows = await txn.query(
        'employees',
        where: 'id = ?',
        whereArgs: [effective.id],
        limit: 1,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'employees',
        entityId: effective.id,
        operation: 'upsert',
        payload: updatedRows.isNotEmpty ? updatedRows.first : effective.toMap(),
        executor: txn,
      );
    });

    return effective;
  }

  Future<void> setEmployeeActiveStatus({
    required Employee actor,
    required String employeeId,
    required bool isActive,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    if (actor.id == employeeId && !isActive) {
      throw const ValidationException(
        'You cannot deactivate your own active admin account.',
      );
    }

    final existing = await getEmployeeById(actor: actor, employeeId: employeeId);
    if (existing == null) {
      throw const ValidationException('Employee not found.');
    }

    final updated = existing.copyWith(
      isActive: isActive,
      updatedAt: DateTime.now(),
      syncStatus: 'pending',
    );

    await _database.db.transaction((txn) async {
      await txn.update(
        'employees',
        {'is_active': isActive ? 1 : 0, 'updated_at': updated.updatedAt.toIso8601String(), 'sync_status': 'pending'},
        where: 'id = ?',
        whereArgs: [employeeId],
      );
      await _auditRepository.logAction(
        actor: actor,
        actionType: isActive ? 'ACTIVATE_EMPLOYEE' : 'DEACTIVATE_EMPLOYEE',
        targetTable: 'employees',
        targetId: employeeId,
        summary:
            '${isActive ? 'Activated' : 'Deactivated'} ${existing.fullName} (${existing.employeeCode})',
        oldValue: {'is_active': existing.isActive},
        newValue: {'is_active': isActive},
        executor: txn,
      );
      final updatedRows = await txn.query(
        'employees',
        where: 'id = ?',
        whereArgs: [employeeId],
        limit: 1,
      );
      if (updatedRows.isNotEmpty) {
        await _database.enqueueSync(
          id: _uuid.v4(),
          entityTable: 'employees',
          entityId: employeeId,
          operation: 'upsert',
          payload: updatedRows.first,
          executor: txn,
        );
      }
    });
  }

  Future<void> deleteEmployee({
    required Employee actor,
    required String employeeId,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    if (actor.id == employeeId) {
      throw const ValidationException(
        'You cannot delete your own currently logged-in account.',
      );
    }
    final existing = await getEmployeeById(actor: actor, employeeId: employeeId);
    if (existing == null) return;

    await _database.db.transaction((txn) async {
      await txn.delete('employees', where: 'id = ?', whereArgs: [employeeId]);
      await _auditRepository.logAction(
        actor: actor,
        actionType: 'DELETE_EMPLOYEE',
        targetTable: 'employees',
        targetId: employeeId,
        summary:
            'Deleted employee ${existing.fullName} (${existing.employeeCode})',
        oldValue: existing.toMap(),
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'employees',
        entityId: employeeId,
        operation: 'delete',
        payload: {'id': employeeId},
        executor: txn,
      );
    });
  }
}
