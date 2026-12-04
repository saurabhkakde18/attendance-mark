import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/employee.dart';
import '../../domain/models/salary_component.dart';
import '../../domain/models/salary_slip.dart';
import '../../domain/models/salary_structure.dart';
import '../../domain/use_cases/salary_calculator.dart';
import '../database/app_database.dart';
import 'access_control.dart';
import 'attendance_repository.dart';
import 'audit_repository.dart';
import 'company_repository.dart';
import 'employee_repository.dart';

/// Manages editable salary structures, custom components, and monthly salary slip generation.
class SalaryRepository {
  SalaryRepository({
    required AppDatabase database,
    required AuditRepository auditRepository,
    required CompanyRepository companyRepository,
    required AttendanceRepository attendanceRepository,
    required EmployeeRepository employeeRepository,
  })  : _database = database,
        _auditRepository = auditRepository,
        _companyRepository = companyRepository,
        _attendanceRepository = attendanceRepository,
        _employeeRepository = employeeRepository;

  final AppDatabase _database;
  final AuditRepository _auditRepository;
  final CompanyRepository _companyRepository;
  final AttendanceRepository _attendanceRepository;
  final EmployeeRepository _employeeRepository;
  final _uuid = const Uuid();

  Future<SalaryStructure> getSalaryStructure({
    required Employee actor,
    required String employeeId,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);
    final rows = await _database.db.query(
      'salary_structures',
      where: 'employee_id = ?',
      whereArgs: [employeeId],
      limit: 1,
    );
    final compRows = await _database.db.query(
      'salary_components',
      where: 'employee_id = ?',
      whereArgs: [employeeId],
      orderBy: 'sort_order ASC, name ASC',
    );
    final components = compRows.map(SalaryComponent.fromMap).toList();

    if (rows.isEmpty) {
      final settings = await _companyRepository.getSettings();
      final created = SalaryStructure(
        id: _uuid.v4(),
        employeeId: employeeId,
        basicSalary: 25000,
        hra: 10000,
        otherAllowances: 5000,
        ptAmount: settings.defaultPtAmount,
        pfEnabled: settings.pfEnabled,
        pfRatePercent: settings.pfRatePercent,
        pfWageCap: settings.pfWageCap,
        pfCapEnabled: settings.pfCapEnabled,
        bonusEnabled: settings.bonusEnabled,
        bonusAmount: settings.defaultBonusAmount,
        updatedAt: DateTime.now(),
        components: components,
      );
      await _database.db.insert('salary_structures', created.toMap());
      return created;
    }

    return SalaryStructure.fromMap(rows.first, components: components);
  }

  Future<SalaryStructure> updateSalaryStructure({
    required Employee actor,
    required SalaryStructure updated,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    if (updated.basicSalary < 0 ||
        updated.hra < 0 ||
        updated.otherAllowances < 0 ||
        updated.ptAmount < 0 ||
        updated.pfRatePercent < 0 ||
        updated.bonusAmount < 0) {
      throw const ValidationException('Salary values cannot be negative.');
    }

    final existing = await getSalaryStructure(
      actor: actor,
      employeeId: updated.employeeId,
    );
    final saved = updated.copyWith(
      updatedAt: DateTime.now(),
      syncStatus: 'pending',
    );

    await _database.db.transaction((txn) async {
      await txn.insert(
        'salary_structures',
        saved.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _auditRepository.logAction(
        actor: actor,
        actionType: 'UPDATE_SALARY_STRUCTURE',
        targetTable: 'salary_structures',
        targetId: saved.id,
        summary:
            'Updated salary structure for ${saved.employeeId} (Basic: ${saved.basicSalary}, Gross: ${saved.grossSalary}, PT: ${saved.ptAmount}, PF: ${saved.pfAmount})',
        oldValue: existing.toMap(),
        newValue: saved.toMap(),
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'salary_structures',
        entityId: saved.id,
        operation: 'upsert',
        payload: saved.toMap(),
        executor: txn,
      );
    });

    return saved;
  }

  Future<SalaryComponent> upsertComponent({
    required Employee actor,
    required SalaryComponent component,
    bool isNew = false,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    if (component.name.trim().isEmpty) {
      throw const ValidationException('Component name cannot be empty.');
    }
    if (component.amountOrPercent < 0) {
      throw const ValidationException(
        'Component amount or percentage cannot be negative.',
      );
    }

    final saved = component.copyWith(
      name: component.name.trim(),
      updatedAt: DateTime.now(),
      syncStatus: 'pending',
    );

    await _database.db.transaction((txn) async {
      await txn.insert(
        'salary_components',
        saved.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _auditRepository.logAction(
        actor: actor,
        actionType:
            isNew ? 'ADD_SALARY_COMPONENT' : 'UPDATE_SALARY_COMPONENT',
        targetTable: 'salary_components',
        targetId: saved.id,
        summary:
            '${isNew ? 'Added' : 'Updated'} ${saved.type.label} component "${saved.name}" for ${saved.employeeId}',
        newValue: saved.toMap(),
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'salary_components',
        entityId: saved.id,
        operation: 'upsert',
        payload: saved.toMap(),
        executor: txn,
      );
    });

    return saved;
  }

  Future<void> deleteComponent({
    required Employee actor,
    required SalaryComponent component,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    await _database.db.transaction((txn) async {
      await txn.delete(
        'salary_components',
        where: 'id = ?',
        whereArgs: [component.id],
      );
      await _auditRepository.logAction(
        actor: actor,
        actionType: 'DELETE_SALARY_COMPONENT',
        targetTable: 'salary_components',
        targetId: component.id,
        summary:
            'Deleted salary component "${component.name}" for ${component.employeeId}',
        oldValue: component.toMap(),
        executor: txn,
      );
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'salary_components',
        entityId: component.id,
        operation: 'delete',
        payload: {'id': component.id},
        executor: txn,
      );
    });
  }

  /// Calculates live salary estimate for any [year]/[month] without overwriting finalized slips.
  Future<SalarySlip> estimateMonthlySalary({
    required Employee actor,
    required String employeeId,
    required int year,
    required int month,
    DateTime? referenceNow,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);
    final structure = await getSalaryStructure(
      actor: actor,
      employeeId: employeeId,
    );
    final settings = await _companyRepository.getSettings();
    final stats = await _attendanceRepository.getMonthlyStats(
      actor: actor,
      employeeId: employeeId,
      year: year,
      month: month,
      referenceNow: referenceNow,
    );

    return SalaryCalculator.calculateMonthlySlip(
      slipId: 'preview-$employeeId-$year-$month',
      employeeId: employeeId,
      year: year,
      month: month,
      structure: structure,
      settings: settings,
      attendanceStats: stats,
      isFinalized: false,
      generatedAt: referenceNow ?? DateTime.now(),
    );
  }

  /// Computes and persists an official monthly salary slip in SQLite.
  Future<SalarySlip> generateAndSaveSlip({
    required Employee actor,
    required String employeeId,
    required int year,
    required int month,
    bool isFinalized = true,
    DateTime? referenceNow,
    bool writeAudit = true,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);

    final existing = await getSlipForMonth(
      actor: actor,
      employeeId: employeeId,
      year: year,
      month: month,
    );

    final structure = await getSalaryStructure(
      actor: actor,
      employeeId: employeeId,
    );
    final settings = await _companyRepository.getSettings();
    final stats = await _attendanceRepository.getMonthlyStats(
      actor: actor,
      employeeId: employeeId,
      year: year,
      month: month,
      referenceNow: referenceNow,
    );

    final slip = SalaryCalculator.calculateMonthlySlip(
      slipId: existing?.id ?? _uuid.v4(),
      employeeId: employeeId,
      year: year,
      month: month,
      structure: structure,
      settings: settings,
      attendanceStats: stats,
      isFinalized: isFinalized,
      generatedAt: DateTime.now(),
    );

    await _database.db.transaction((txn) async {
      await txn.insert(
        'salary_slips',
        slip.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      if (writeAudit && actor.isAdmin) {
        await _auditRepository.logAction(
          actor: actor,
          actionType: 'GENERATE_SALARY_SLIP',
          targetTable: 'salary_slips',
          targetId: slip.id,
          summary:
              'Generated salary slip for $employeeId ($year-${month.toString().padLeft(2, '0')}): Net ${slip.netSalary}',
          newValue: slip.toMap(),
          executor: txn,
        );
      }
      await _database.enqueueSync(
        id: _uuid.v4(),
        entityTable: 'salary_slips',
        entityId: slip.id,
        operation: 'upsert',
        payload: slip.toMap(),
        executor: txn,
      );
    });

    return slip;
  }

  /// Automatically creates the previous month's salary statement if missing.
  Future<SalarySlip?> ensurePreviousMonthSlip({
    required Employee actor,
    required String employeeId,
    DateTime? referenceNow,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);
    final now = referenceNow ?? DateTime.now();
    final prevMonthDate = DateTime(now.year, now.month - 1, 1);
    final existing = await getSlipForMonth(
      actor: actor,
      employeeId: employeeId,
      year: prevMonthDate.year,
      month: prevMonthDate.month,
    );
    if (existing != null) return existing;

    return generateAndSaveSlip(
      actor: actor,
      employeeId: employeeId,
      year: prevMonthDate.year,
      month: prevMonthDate.month,
      isFinalized: true,
      referenceNow: now,
      writeAudit: false,
    );
  }

  Future<List<SalarySlip>> generateAllSlipsForMonth({
    required Employee actor,
    required int year,
    required int month,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    final employees = await _employeeRepository.getEmployees(
      actor: actor,
      includeInactive: false,
    );
    final slips = <SalarySlip>[];
    for (final emp in employees) {
      final slip = await generateAndSaveSlip(
        actor: actor,
        employeeId: emp.id,
        year: year,
        month: month,
        isFinalized: true,
      );
      slips.add(slip);
    }
    return slips;
  }

  Future<SalarySlip?> getSlipForMonth({
    required Employee actor,
    required String employeeId,
    required int year,
    required int month,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);
    final rows = await _database.db.query(
      'salary_slips',
      where: 'employee_id = ? AND year = ? AND month = ?',
      whereArgs: [employeeId, year, month],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return SalarySlip.fromMap(rows.first);
  }

  Future<List<SalarySlip>> getSlipsForEmployee({
    required Employee actor,
    required String employeeId,
  }) async {
    AccessControlGuard.requireSelfOrAdmin(actor, employeeId);
    final rows = await _database.db.query(
      'salary_slips',
      where: 'employee_id = ?',
      whereArgs: [employeeId],
      orderBy: 'year DESC, month DESC',
    );
    return rows.map(SalarySlip.fromMap).toList();
  }

  Future<List<SalarySlip>> getAllSlipsForMonth({
    required Employee actor,
    required int year,
    required int month,
  }) async {
    AccessControlGuard.requireAdmin(actor);
    final rows = await _database.db.query(
      'salary_slips',
      where: 'year = ? AND month = ?',
      whereArgs: [year, month],
      orderBy: 'net_salary DESC',
    );
    return rows.map(SalarySlip.fromMap).toList();
  }
}
