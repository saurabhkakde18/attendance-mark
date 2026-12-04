import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'data/database/app_database.dart';
import 'data/database/sample_data_seeder.dart';
import 'data/repositories/attendance_repository.dart';
import 'data/repositories/audit_repository.dart';
import 'data/repositories/auth_repository.dart';
import 'data/repositories/company_repository.dart';
import 'data/repositories/employee_repository.dart';
import 'data/repositories/leave_repository.dart';
import 'data/repositories/salary_repository.dart';
import 'data/repositories/sync_repository.dart';
import 'data/services/excel_service.dart';
import 'data/services/notification_service.dart';
import 'data/services/pdf_service.dart';
import 'data/services/sync_service.dart';

/// Application-wide dependency container and theme controller.
class AppServices extends ChangeNotifier {
  AppServices._({
    required this.database,
    required this.auditRepository,
    required this.authRepository,
    required this.companyRepository,
    required this.employeeRepository,
    required this.leaveRepository,
    required this.attendanceRepository,
    required this.salaryRepository,
    required this.syncRepository,
    required this.notificationService,
    required this.pdfService,
    required this.excelService,
    required this.syncService,
    required ThemeMode initialThemeMode,
  }) : _themeMode = initialThemeMode;

  final AppDatabase database;
  final AuditRepository auditRepository;
  final AuthRepository authRepository;
  final CompanyRepository companyRepository;
  final EmployeeRepository employeeRepository;
  final LeaveRepository leaveRepository;
  final AttendanceRepository attendanceRepository;
  final SalaryRepository salaryRepository;
  final SyncRepository syncRepository;
  final NotificationService notificationService;
  final PdfService pdfService;
  final ExcelService excelService;
  final SyncService syncService;

  static const _themeKey = 'theme_mode_pref';
  ThemeMode _themeMode;
  ThemeMode get themeMode => _themeMode;

  /// Incremented whenever attendance, leave, salary, or company records mutate.
  int _dataRevision = 0;
  int get dataRevision => _dataRevision;

  void notifyDataChanged() {
    _dataRevision++;
    syncService.refreshPendingCount();
    syncService.scheduleAutoSync();
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeKey, mode.name);
  }

  @override
  void dispose() {
    syncService.dispose();
    super.dispose();
  }

  static Future<AppServices> initialize({
    AppDatabase? customDatabase,
    bool seedSampleData = true,
    bool? autoSync,
    http.Client? httpClient,
  }) async {
    final db = customDatabase ?? await AppDatabase.open();
    if (seedSampleData) {
      await SampleDataSeeder.seedIfEmpty(db);
    }

    final auditRepo = AuditRepository(database: db);
    final authRepo = AuthRepository(database: db);
    final companyRepo = CompanyRepository(
      database: db,
      auditRepository: auditRepo,
    );
    final employeeRepo = EmployeeRepository(
      database: db,
      auditRepository: auditRepo,
      companyRepository: companyRepo,
    );
    final leaveRepo = LeaveRepository(
      database: db,
      auditRepository: auditRepo,
      companyRepository: companyRepo,
    );
    final attendanceRepo = AttendanceRepository(
      database: db,
      auditRepository: auditRepo,
      companyRepository: companyRepo,
      leaveRepository: leaveRepo,
    );
    final salaryRepo = SalaryRepository(
      database: db,
      auditRepository: auditRepo,
      companyRepository: companyRepo,
      attendanceRepository: attendanceRepo,
      employeeRepository: employeeRepo,
    );
    final syncRepo = SyncRepository(
      database: db,
      companyRepository: companyRepo,
      auditRepository: auditRepo,
      httpClient: httpClient,
    );

    final notificationService = NotificationService();
    await notificationService.initialize();

    final effectiveAutoSync = autoSync ?? (customDatabase == null);
    final syncService = SyncService(
      syncRepository: syncRepo,
      autoSyncEnabled: effectiveAutoSync,
    );
    await syncService.initialize();

    ThemeMode initialTheme = ThemeMode.light;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_themeKey);
      if (saved == ThemeMode.dark.name) {
        initialTheme = ThemeMode.dark;
      } else if (saved == ThemeMode.system.name) {
        initialTheme = ThemeMode.system;
      }
    } catch (_) {}

    return AppServices._(
      database: db,
      auditRepository: auditRepo,
      authRepository: authRepo,
      companyRepository: companyRepo,
      employeeRepository: employeeRepo,
      leaveRepository: leaveRepo,
      attendanceRepository: attendanceRepo,
      salaryRepository: salaryRepo,
      syncRepository: syncRepo,
      notificationService: notificationService,
      pdfService: const PdfService(),
      excelService: const ExcelService(),
      syncService: syncService,
      initialThemeMode: initialTheme,
    );
  }
}
