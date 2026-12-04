import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:attendence_mark/data/services/supabase_service.dart';

import 'package:attendence_mark/data/database/app_database.dart';
import 'package:attendence_mark/data/database/sample_data_seeder.dart';
import 'package:attendence_mark/data/repositories/access_control.dart';
import 'package:attendence_mark/data/repositories/attendance_repository.dart';
import 'package:attendence_mark/data/repositories/audit_repository.dart';
import 'package:attendence_mark/data/repositories/auth_repository.dart';
import 'package:attendence_mark/data/repositories/company_repository.dart';
import 'package:attendence_mark/data/repositories/employee_repository.dart';
import 'package:attendence_mark/data/repositories/leave_repository.dart';
import 'package:attendence_mark/data/repositories/salary_repository.dart';
import 'package:attendence_mark/data/repositories/sync_repository.dart';
import 'package:attendence_mark/data/services/excel_service.dart';
import 'package:attendence_mark/data/services/pdf_service.dart';
import 'package:attendence_mark/domain/models/company_settings.dart';
import 'package:attendence_mark/domain/models/daily_attendance_summary.dart';
import 'package:attendence_mark/domain/models/employee.dart';
import 'package:attendence_mark/domain/models/salary_component.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late AppDatabase db;
  late AuditRepository auditRepo;
  late AuthRepository authRepo;
  late CompanyRepository companyRepo;
  late EmployeeRepository employeeRepo;
  late LeaveRepository leaveRepo;
  late AttendanceRepository attendanceRepo;
  late SalaryRepository salaryRepo;
  late SyncRepository syncRepo;
  late Employee admin;
  late Employee emp;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await AppDatabase.openWithFactory(databaseFactoryFfi);
    await SampleDataSeeder.seedIfEmpty(db);

    auditRepo = AuditRepository(database: db);
    authRepo = AuthRepository(database: db);
    companyRepo = CompanyRepository(database: db, auditRepository: auditRepo);
    employeeRepo = EmployeeRepository(
      database: db,
      auditRepository: auditRepo,
      companyRepository: companyRepo,
    );
    leaveRepo = LeaveRepository(
      database: db,
      auditRepository: auditRepo,
      companyRepository: companyRepo,
    );
    attendanceRepo = AttendanceRepository(
      database: db,
      auditRepository: auditRepo,
      companyRepository: companyRepo,
      leaveRepository: leaveRepo,
    );
    salaryRepo = SalaryRepository(
      database: db,
      auditRepository: auditRepo,
      companyRepository: companyRepo,
      attendanceRepository: attendanceRepo,
      employeeRepository: employeeRepo,
    );
    syncRepo = SyncRepository(
      database: db,
      companyRepository: companyRepo,
      auditRepository: auditRepo,
      httpClient: MockClient((request) async {
        if (request.url.path.contains('/rest/v1/')) {
          if (request.method == 'GET') {
            return http.Response('[]', 200);
          }
          return http.Response('', 201);
        }
        if (request.url.path.contains('/storage/v1/')) {
          return http.Response('[]', 200);
        }
        return http.Response('{}', 200);
      }),
    );

    // Verify clean database starts with zero dummy employees
    expect(await authRepo.hasAnyUsers(), isFalse);

    // Create initial Admin with ID + Name + Password only (no email/phone)
    admin = await authRepo.createInitialAdmin(
      employeeCode: 'ADM001',
      fullName: 'Owner Admin',
      password: 'password123',
    );

    // Create employee without email or phone
    emp = await employeeRepo.createEmployee(
      actor: admin,
      employeeCode: 'EMP900',
      fullName: 'Test Engineer',
      department: 'QA',
      designation: 'QA Engineer',
      role: UserRole.employee,
      password: 'password123',
      basicSalary: 20000,
      hra: 7000,
      otherAllowances: 3000, // Gross = 30,000
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('Scenario 1: Employee marks IN at 9:30 AM and OUT at 6:30 PM & duplicate IN blocked', () async {
    final inTime = DateTime(2026, 5, 11, 9, 30);
    final outTime = DateTime(2026, 5, 11, 18, 30);

    final openSession = await attendanceRepo.markIn(
      actor: emp,
      employeeId: emp.id,
      timestamp: inTime,
    );
    expect(openSession.isOpen, isTrue);

    await expectLater(
      () => attendanceRepo.markIn(
        actor: emp,
        employeeId: emp.id,
        timestamp: inTime.add(const Duration(minutes: 5)),
      ),
      throwsA(isA<DuplicatePunchException>()),
    );

    final closed = await attendanceRepo.markOut(
      actor: emp,
      employeeId: emp.id,
      timestamp: outTime,
    );
    expect(closed.isOpen, isFalse);
    expect(closed.durationSeconds, equals(9 * 3600));

    final stats = await attendanceRepo.getMonthlyStats(
      actor: emp,
      employeeId: emp.id,
      year: 2026,
      month: 5,
      referenceNow: DateTime(2026, 5, 31),
    );
    final summary = stats.dailySummaries['2026-05-11']!;
    expect(summary.status, equals(DayAttendanceStatus.present));
    expect(summary.totalWorkingSeconds, equals(32400));
    expect(summary.sessionCount, equals(1));
  });

  test('Scenario 2: Multiple IN/OUT sessions in a single day sum accurately', () async {
    await attendanceRepo.markIn(
      actor: emp,
      employeeId: emp.id,
      timestamp: DateTime(2026, 5, 12, 9, 30),
    );
    await attendanceRepo.markOut(
      actor: emp,
      employeeId: emp.id,
      timestamp: DateTime(2026, 5, 12, 13, 0),
    );
    await attendanceRepo.markIn(
      actor: emp,
      employeeId: emp.id,
      timestamp: DateTime(2026, 5, 12, 14, 0),
    );
    await attendanceRepo.markOut(
      actor: emp,
      employeeId: emp.id,
      timestamp: DateTime(2026, 5, 12, 18, 30),
    );

    final stats = await attendanceRepo.getMonthlyStats(
      actor: emp,
      employeeId: emp.id,
      year: 2026,
      month: 5,
      referenceNow: DateTime(2026, 5, 31),
    );
    final summary = stats.dailySummaries['2026-05-12']!;
    expect(summary.sessionCount, equals(2));
    expect(summary.totalWorkingSeconds, equals(8 * 3600));
  });

  test('Scenario 3: Employee takes 4 paid leaves with zero salary deduction', () async {
    final currentSettings = await companyRepo.getSettings();
    await companyRepo.updateSettings(
      actor: admin,
      updated: currentSettings.copyWith(
        payableDaysMode: PayableDaysMode.fixed30,
        absentDeductionMode: AbsentDeductionMode.noDeduction,
      ),
    );

    final leave = await leaveRepo.applyLeave(
      actor: emp,
      employeeId: emp.id,
      startDate: DateTime(2026, 6, 1),
      endDate: DateTime(2026, 6, 4),
      reason: 'Vacation',
    );
    await leaveRepo.reviewLeave(actor: admin, leave: leave, approve: true);

    final slip = await salaryRepo.generateAndSaveSlip(
      actor: admin,
      employeeId: emp.id,
      year: 2026,
      month: 6,
      referenceNow: DateTime(2026, 6, 30),
    );
    expect(slip.paidLeaveDays, equals(4));
    expect(slip.unpaidLeaveDays, equals(0));
    expect(slip.unpaidLeaveDeduction, equals(0.0));
  });

  test('Scenario 4: Employee takes 5 leaves and gets 1 day salary deduction', () async {
    final currentSettings = await companyRepo.getSettings();
    await companyRepo.updateSettings(
      actor: admin,
      updated: currentSettings.copyWith(
        payableDaysMode: PayableDaysMode.fixed30,
        absentDeductionMode: AbsentDeductionMode.noDeduction,
      ),
    );

    final leave = await leaveRepo.applyLeave(
      actor: emp,
      employeeId: emp.id,
      startDate: DateTime(2026, 7, 6),
      endDate: DateTime(2026, 7, 10),
      reason: 'Extended leave',
    );
    final approved =
        await leaveRepo.reviewLeave(actor: admin, leave: leave, approve: true);
    expect(approved.paidDays, equals(4));
    expect(approved.unpaidDays, equals(1));

    final slip = await salaryRepo.generateAndSaveSlip(
      actor: admin,
      employeeId: emp.id,
      year: 2026,
      month: 7,
      referenceNow: DateTime(2026, 7, 31),
    );
    expect(slip.paidLeaveDays, equals(4));
    expect(slip.unpaidLeaveDays, equals(1));
    expect(slip.unpaidLeaveDeduction, equals(1000.0));
  });

  test('Absent / unpunched day salary calculation options work across all 3 modes', () async {
    final settings = await companyRepo.getSettings();
    // June 2026 has 30 days, 4 Sundays -> 26 working days. Reference at June 6 (Sat):
    // Days 1..5 (Mon..Fri) = 5 unpunched absent days (June 6 is "upcoming/today" unpunched).
    final ref = DateTime(2026, 6, 6);

    // 1) Deduct directly: 5 absent days => 5 * (30000 / 30) = 5000 deduction
    await companyRepo.updateSettings(
      actor: admin,
      updated: settings.copyWith(
        payableDaysMode: PayableDaysMode.fixed30,
        absentDeductionMode: AbsentDeductionMode.deductDirectly,
      ),
    );
    final directSlip = await salaryRepo.estimateMonthlySalary(
      actor: admin,
      employeeId: emp.id,
      year: 2026,
      month: 6,
      referenceNow: ref,
    );
    expect(directSlip.absentDays, equals(5));
    expect(directSlip.absentDeduction, equals(5000.0));

    // 2) Adjust paid quota first (4 paid leaves cover 4 absent days, 1 deducted => 1000)
    await companyRepo.updateSettings(
      actor: admin,
      updated: settings.copyWith(
        payableDaysMode: PayableDaysMode.fixed30,
        absentDeductionMode: AbsentDeductionMode.adjustPaidQuotaFirst,
      ),
    );
    final quotaSlip = await salaryRepo.estimateMonthlySalary(
      actor: admin,
      employeeId: emp.id,
      year: 2026,
      month: 6,
      referenceNow: ref,
    );
    expect(quotaSlip.absentDays, equals(5));
    expect(quotaSlip.absentDeduction, equals(1000.0));

    // 3) Override one absent day (e.g. yesterday 2026-06-05) to Present -> deduction drops to 0!
    await attendanceRepo.adminSetDayOverride(
      actor: admin,
      employeeId: emp.id,
      dateKey: '2026-06-05',
      overrideStatus: DayAttendanceStatus.present.value,
      reason: 'Was present on site',
    );
    final afterOverrideSlip = await salaryRepo.estimateMonthlySalary(
      actor: admin,
      employeeId: emp.id,
      year: 2026,
      month: 6,
      referenceNow: ref,
    );
    expect(afterOverrideSlip.presentDays, equals(1));
    expect(afterOverrideSlip.absentDays, equals(4));
    expect(afterOverrideSlip.absentDeduction, equals(0.0));
  });

  test('Scenario 5 & 7: Admin edits salary, custom components, PF and PT calculate correctly, and RBAC blocks non-admin', () async {
    final settings = await companyRepo.getSettings();
    await companyRepo.updateSettings(
      actor: admin,
      updated: settings.copyWith(
        absentDeductionMode: AbsentDeductionMode.noDeduction,
      ),
    );

    final structure = await salaryRepo.getSalaryStructure(
      actor: emp,
      employeeId: emp.id,
    );

    await expectLater(
      () => salaryRepo.updateSalaryStructure(
        actor: emp,
        updated: structure.copyWith(basicSalary: 50000),
      ),
      throwsA(isA<AccessDeniedException>()),
    );

    await salaryRepo.upsertComponent(
      actor: admin,
      isNew: true,
      component: SalaryComponent(
        id: 'comp-1',
        employeeId: emp.id,
        name: 'Special Allowance',
        type: SalaryComponentType.earning,
        calcMode: ComponentCalcMode.fixed,
        amountOrPercent: 2000,
        isEnabled: true,
        sortOrder: 1,
        updatedAt: DateTime.now(),
      ),
    );

    final refreshed = await salaryRepo.getSalaryStructure(
      actor: admin,
      employeeId: emp.id,
    );
    await salaryRepo.updateSalaryStructure(
      actor: admin,
      updated: refreshed.copyWith(
        basicSalary: 25000,
        hra: 10000,
        otherAllowances: 3000,
        ptAmount: 200,
        pfEnabled: true,
        pfRatePercent: 12,
        pfWageCap: 15000,
        pfCapEnabled: true,
        bonusEnabled: false,
      ),
    );

    final slip = await salaryRepo.generateAndSaveSlip(
      actor: admin,
      employeeId: emp.id,
      year: 2026,
      month: 8,
      referenceNow: DateTime(2026, 8, 31),
    );
    expect(slip.grossSalary, equals(40000.0));
    expect(slip.pfDeduction, equals(1800.0));
    expect(slip.ptDeduction, equals(200.0));
    expect(slip.bonusAmount, equals(0.0));
    expect(slip.netSalary, equals(38000.0));
  });

  test('Scenario 6: Monthly salary slip PDF & Excel report generate valid bytes', () async {
    final slip = await salaryRepo.generateAndSaveSlip(
      actor: admin,
      employeeId: emp.id,
      year: 2026,
      month: 9,
      referenceNow: DateTime(2026, 9, 30),
    );
    final settings = await companyRepo.getSettings();
    final stats = await attendanceRepo.getMonthlyStats(
      actor: admin,
      employeeId: emp.id,
      year: 2026,
      month: 9,
      referenceNow: DateTime(2026, 9, 30),
    );

    final pdfBytes = await const PdfService().generateSalarySlipPdf(
      settings: settings,
      employee: emp,
      slip: slip,
    );
    expect(pdfBytes.length, greaterThan(500));
    expect(String.fromCharCodes(pdfBytes.take(4)), equals('%PDF'));

    final xlsxBytes = const ExcelService().buildMonthlyWorkbookBytes(
      year: 2026,
      month: 9,
      rows: [(employee: emp, stats: stats, slip: slip)],
    );
    expect(xlsxBytes.length, greaterThan(500));
    expect(String.fromCharCodes(xlsxBytes.take(2)), equals('PK'));
  });

  test('ID-only Auth, Forgot Password without email, Profile manual entry, Audit Log & Sync', () async {
    await authRepo.resetPassword(
      identifier: 'EMP900',
      recoveryPin: '1234',
      newPassword: 'newSecurePass99',
    );
    final loggedIn = await authRepo.login(
      identifier: 'EMP900',
      password: 'newSecurePass99',
    );
    expect(loggedIn.employeeCode, equals('EMP900'));

    // Employee manually enters Address, Email, Phone in Profile
    final updatedProfile = await employeeRepo.updateEmployee(
      actor: loggedIn,
      updated: loggedIn.copyWith(
        email: 'engineer@company.com',
        phone: '+91 98765 43210',
        address: '12 MG Road, Bengaluru',
      ),
    );
    expect(updatedProfile.address, equals('12 MG Road, Bengaluru'));
    expect(updatedProfile.email, equals('engineer@company.com'));

    await attendanceRepo.adminAddSession(
      actor: admin,
      employeeId: emp.id,
      inTime: DateTime(2026, 9, 10, 10, 0),
      outTime: DateTime(2026, 9, 10, 19, 0),
      reason: 'Client site visit',
    );
    final logs = await auditRepo.getLogs(actor: admin);
    expect(
      logs.any((l) => l.actionType == 'ADMIN_ADD_ATTENDANCE'),
      isTrue,
    );

    expect(await syncRepo.getPendingCount(), greaterThan(0));
    final offlineRes = await syncRepo.syncPending(isOnline: false);
    expect(offlineRes.remainingPending, greaterThan(0));

    final onlineRes = await syncRepo.syncPending(isOnline: true);
    expect(onlineRes.remainingPending, equals(0));

    final backupJson = await syncRepo.exportBackupJson(actor: admin);
    final restored = await syncRepo.restoreBackupJson(
      actor: admin,
      jsonContent: backupJson,
    );
    expect(restored, greaterThan(3));
  });

  test('Supabase REST sync, bidirectional pull & Storage bucket uploads work cleanly', () async {
    final recordedRequests = <http.Request>[];
    final uploadedObjects = <String, List<int>>{};

    final settings = await companyRepo.getSettings();
    expect(settings.supabaseUrl, SupabaseConfig.defaultUrl);
    expect(settings.supabaseAnonKey, SupabaseConfig.defaultPublishableKey);
    expect(settings.supabaseBucket, SupabaseConfig.defaultBucket);

    final mockedSync = SyncRepository(
      database: db,
      companyRepository: companyRepo,
      auditRepository: auditRepo,
      httpClient: MockClient((request) async {
        recordedRequests.add(request);
        expect(
          request.headers['apikey'],
          SupabaseConfig.defaultPublishableKey,
        );

        final path = request.url.path;
        if (path.endsWith('/rest/v1/company_settings') && request.method == 'GET') {
          return http.Response(jsonEncode([settings.toMap()]), 200);
        }
        if (path.endsWith('/rest/v1/holidays') && request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {
                'id': 'hol-sync-1',
                'holiday_date': '2026-10-02',
                'title': 'Gandhi Jayanti',
                'description': 'National Holiday',
                'updated_at': DateTime(2026, 10, 1).toIso8601String(),
                'sync_status': 'synced',
              },
            ]),
            200,
          );
        }
        if (path.contains('/rest/v1/') && request.method == 'GET') {
          return http.Response('[]', 200);
        }
        if (path.contains('/rest/v1/') &&
            (request.method == 'POST' || request.method == 'DELETE')) {
          return http.Response('', 201);
        }
        if (path.endsWith(
              '/storage/v1/object/list/${SupabaseConfig.defaultBucket}',
            ) &&
            request.method == 'POST') {
          return http.Response(
            jsonEncode([
              {'id': 'obj-1', 'name': 'attendence_mark_backup_test.json'},
            ]),
            200,
          );
        }
        if (path.contains('/storage/v1/object/${SupabaseConfig.defaultBucket}/') &&
            request.method == 'POST') {
          uploadedObjects[path] = request.bodyBytes;
          return http.Response(jsonEncode({'Key': path}), 200);
        }
        return http.Response('{}', 200);
      }),
    );

    final connStatus = await mockedSync.testSupabaseConnection();
    expect(connStatus.ok, isTrue);
    expect(connStatus.tablesReady, isTrue);
    expect(connStatus.bucketReady, isTrue);

    final pushRes = await mockedSync.syncPending(isOnline: true);
    expect(pushRes.failedCount, equals(0));
    expect(pushRes.remainingPending, equals(0));
    expect(
      recordedRequests.any(
        (r) =>
            r.method == 'POST' &&
            r.url.path.endsWith('/rest/v1/employees') &&
            r.url.queryParameters['on_conflict'] == 'id',
      ),
      isTrue,
    );
    expect(
      recordedRequests.any(
        (r) =>
            r.method == 'POST' &&
            r.url.path.endsWith('/rest/v1/audit_logs') &&
            r.url.queryParameters['on_conflict'] == 'id',
      ),
      isTrue,
    );
    expect(
      uploadedObjects.keys.any(
        (k) => k.endsWith('/storage/v1/object/${SupabaseConfig.defaultBucket}/backups/latest_snapshot.json'),
      ),
      isTrue,
    );

    final bucketPath = await mockedSync.uploadBackupToBucket(actor: admin);
    expect(bucketPath, startsWith('backups/attendence_mark_backup_'));
    expect(
      uploadedObjects.keys.any(
        (k) => k.contains('/storage/v1/object/${SupabaseConfig.defaultBucket}/backups/'),
      ),
      isTrue,
    );

    final pdfBucketPath = await mockedSync.uploadFileToBucket(
      objectPath: 'salary-slips/SalarySlip_EMP900_2026_09.pdf',
      bytes: const [1, 2, 3, 4],
      contentType: 'application/pdf',
    );
    expect(pdfBucketPath, 'salary-slips/SalarySlip_EMP900_2026_09.pdf');

    final listed = await mockedSync.listBucketFiles(prefix: 'backups');
    expect(listed, contains('backups/attendence_mark_backup_test.json'));

    final pullRes = await mockedSync.pullFromSupabase(isOnline: true);
    expect(pullRes.failedCount, equals(0));
    final holidays = await companyRepo.getHolidays();
    expect(holidays.any((h) => h.title == 'Gandhi Jayanti'), isTrue);

    // Creating employee with empty email, phone, and address works cleanly and queues password hashes for Supabase.
    final nextCode = await employeeRepo.suggestNextEmployeeCode();
    expect(nextCode, equals('EMP901'));
    final mangesh = await employeeRepo.createEmployee(
      actor: admin,
      employeeCode: nextCode,
      fullName: 'Mangesh',
      email: '',
      phone: '',
      address: '',
      department: 'General',
      designation: 'Staff',
      role: UserRole.employee,
      password: 'emp123',
      basicSalary: 18000,
      hra: 0,
      otherAllowances: 0,
    );
    expect(mangesh.email, isEmpty);
    expect(mangesh.phone, isEmpty);
    expect(mangesh.address, isEmpty);
    final pendingAfterCreate = await mockedSync.syncPending(isOnline: true);
    expect(pendingAfterCreate.failedCount, equals(0));
    final empPost = recordedRequests.lastWhere(
      (r) => r.method == 'POST' && r.url.path.endsWith('/rest/v1/employees'),
    );
    final decodedEmpBody = jsonDecode(empPost.body) as Map<String, dynamic>;
    expect(decodedEmpBody['password_hash'], isNotEmpty);
    expect(decodedEmpBody['password_salt'], isNotEmpty);
    expect(decodedEmpBody['recovery_pin_hash'], isNotEmpty);
  });

  test('Monthly hours done, custom PF Amount override, PF by present days vs total salary, and PGRST204 retry', () async {
    // 1. Admin sets custom fixed PF amount (₹1500) directly on employee salary structure
    final struct = await salaryRepo.getSalaryStructure(
      actor: admin,
      employeeId: emp.id,
    );
    await salaryRepo.updateSalaryStructure(
      actor: admin,
      updated: struct.copyWith(
        basicSalary: 20000,
        hra: 0,
        otherAllowances: 5000,
        ptAmount: 200,
        pfEnabled: true,
        pfCustomAmount: 1500,
      ),
    );
    final refreshed = await salaryRepo.getSalaryStructure(
      actor: admin,
      employeeId: emp.id,
    );
    expect(refreshed.pfCustomAmount, equals(1500.0));
    expect(refreshed.pfAmount, equals(1500.0));

    // 2. Log 10 present days (8h each -> 80h total in Nov 2026)
    for (var day = 2; day <= 11; day++) {
      await attendanceRepo.adminAddSession(
        actor: admin,
        employeeId: emp.id,
        inTime: DateTime(2026, 11, day, 9, 0),
        outTime: DateTime(2026, 11, day, 17, 0),
        reason: 'Work day',
      );
    }

    // 3. PF on Total Monthly Salary (fixed 30 days) => full ₹1500 deducted + 80h tracked
    var settings = await companyRepo.getSettings();
    await companyRepo.updateSettings(
      actor: admin,
      updated: settings.copyWith(
        payableDaysMode: PayableDaysMode.fixed30,
        absentDeductionMode: AbsentDeductionMode.noDeduction,
        pfDeductionBasis: PfDeductionBasis.totalSalary,
      ),
    );
    final totalBasisSlip = await salaryRepo.estimateMonthlySalary(
      actor: admin,
      employeeId: emp.id,
      year: 2026,
      month: 11,
      referenceNow: DateTime(2026, 11, 30),
    );
    expect(totalBasisSlip.totalWorkingSeconds, equals(80 * 3600));
    expect(totalBasisSlip.presentDays, equals(10));
    expect(totalBasisSlip.pfDeduction, equals(1500.0));

    // 4. PF According to Present Days in Month (10 / 30 * ₹1500 = ₹500)
    settings = await companyRepo.getSettings();
    await companyRepo.updateSettings(
      actor: admin,
      updated: settings.copyWith(
        pfDeductionBasis: PfDeductionBasis.presentDays,
      ),
    );
    final presentBasisSlip = await salaryRepo.estimateMonthlySalary(
      actor: admin,
      employeeId: emp.id,
      year: 2026,
      month: 11,
      referenceNow: DateTime(2026, 11, 30),
    );
    expect(presentBasisSlip.pfDeduction, equals(500.0));

    // 5. Verify SupabaseService strips unknown column on PGRST204 and retries cleanly
    var attempts = 0;
    final supaService = SupabaseService(
      httpClient: MockClient((request) async {
        attempts++;
        final decoded = jsonDecode(request.body) as Map<String, dynamic>;
        if (decoded.containsKey('pf_custom_amount')) {
          return http.Response(
            jsonEncode({
              'code': 'PGRST204',
              'message':
                  "Could not find the 'pf_custom_amount' column of 'salary_structures' in the schema cache",
            }),
            400,
          );
        }
        return http.Response('', 201);
      }),
    );
    await supaService.upsertRow(
      config: const SupabaseConfig(),
      table: 'salary_structures',
      payload: refreshed.toMap(),
    );
    expect(attempts, equals(2));
  });
}
