import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Manages the SQLite database lifecycle, relational schema, indexes, and sync queue helpers.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  static const int schemaVersion = 5;

  /// Opens the production SQLite database on device.
  static Future<AppDatabase> open({String? customPath}) async {
    final dbPath = customPath ??
        p.join(await getDatabasesPath(), 'attendence_mark.db');
    final database = await openDatabase(
      dbPath,
      version: schemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await _createSchema(db);
      },
      onUpgrade: _onUpgrade,
    );
    return AppDatabase._(database);
  }

  /// Opens an isolated SQLite database via a supplied [DatabaseFactory] (for tests).
  static Future<AppDatabase> openWithFactory(
    DatabaseFactory factory, {
    String path = inMemoryDatabasePath,
  }) async {
    final database = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await _createSchema(db);
        },
        onUpgrade: _onUpgrade,
      ),
    );
    return AppDatabase._(database);
  }

  static Future<void> _onUpgrade(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await db.execute(
        "ALTER TABLE company_settings ADD COLUMN absent_deduction_mode TEXT NOT NULL DEFAULT 'deduct_directly'",
      );
      await db.execute(
        "ALTER TABLE employees ADD COLUMN address TEXT NOT NULL DEFAULT ''",
      );
      await db.execute(
        'ALTER TABLE salary_slips ADD COLUMN absent_days INTEGER NOT NULL DEFAULT 0',
      );
      await db.execute(
        'ALTER TABLE salary_slips ADD COLUMN absent_deduction REAL NOT NULL DEFAULT 0.0',
      );
    }
    if (oldVersion < 3) {
      // Purge any legacy v1 seeded dummy records if upgrading from an older install.
      await db.delete(
        'employees',
        where:
            "id IN ('emp-admin-001','emp-user-001','emp-user-002','emp-user-003','emp-user-004')",
      );
      await db.delete(
        'holidays',
        where:
            "title IN ('Company Foundation Day','Regional Festival Holiday')",
      );
      await db.update(
        'company_settings',
        {
          'company_name': 'Attendence Mark',
          'company_address': '',
        },
        where:
            "company_address = '402 Tech Park, Bengaluru, Karnataka 560001'",
      );
    }
    if (oldVersion < 4) {
      await db.execute(
        "ALTER TABLE company_settings ADD COLUMN supabase_url TEXT NOT NULL DEFAULT 'https://mnwglrukhxqttxrdftav.supabase.co'",
      );
      await db.execute(
        "ALTER TABLE company_settings ADD COLUMN supabase_anon_key TEXT NOT NULL DEFAULT 'sb_publishable_pmAA3PQ1vEXE3vJAeshIWw_mlVtDtDr'",
      );
      await db.execute(
        "ALTER TABLE company_settings ADD COLUMN supabase_bucket TEXT NOT NULL DEFAULT 'attendence-mark-files'",
      );
    }
    if (oldVersion < 5) {
      await db.execute(
        "ALTER TABLE company_settings ADD COLUMN pf_deduction_basis TEXT NOT NULL DEFAULT 'total_salary'",
      );
      await db.execute(
        'ALTER TABLE salary_structures ADD COLUMN pf_custom_amount REAL',
      );
    }
  }

  /// Wipes all user, attendance, leave, salary, holiday, and audit data for a clean start.
  Future<void> clearAllData() async {
    await db.transaction((txn) async {
      for (final table in const [
        'sync_queue',
        'audit_logs',
        'salary_slips',
        'salary_components',
        'salary_structures',
        'leave_requests',
        'attendance_day_overrides',
        'attendance_sessions',
        'holidays',
        'employees',
      ]) {
        await txn.delete(table);
      }
      await txn.update(
        'company_settings',
        {
          'company_name': 'Attendence Mark',
          'company_address': '',
          'logo_path': null,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = 1',
      );
    });
  }

  static Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE company_settings (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        company_name TEXT NOT NULL,
        company_address TEXT NOT NULL,
        logo_path TEXT,
        weekly_off_days TEXT NOT NULL,
        paid_leaves_per_month INTEGER NOT NULL DEFAULT 4,
        payable_days_mode TEXT NOT NULL DEFAULT 'calendar_days',
        absent_deduction_mode TEXT NOT NULL DEFAULT 'deduct_directly',
        pf_deduction_basis TEXT NOT NULL DEFAULT 'total_salary',
        default_pt_amount REAL NOT NULL DEFAULT 200.0,
        pf_enabled INTEGER NOT NULL DEFAULT 1,
        pf_rate_percent REAL NOT NULL DEFAULT 12.0,
        pf_wage_cap REAL NOT NULL DEFAULT 15000.0,
        pf_cap_enabled INTEGER NOT NULL DEFAULT 1,
        pf_custom_amount REAL,
        bonus_enabled INTEGER NOT NULL DEFAULT 0,
        default_bonus_amount REAL NOT NULL DEFAULT 0.0,
        fixed_office_timing_enabled INTEGER NOT NULL DEFAULT 0,
        office_start_minutes INTEGER,
        out_reminder_hours INTEGER NOT NULL DEFAULT 10,
        sync_endpoint TEXT NOT NULL DEFAULT '',
        supabase_url TEXT NOT NULL DEFAULT 'https://mnwglrukhxqttxrdftav.supabase.co',
        supabase_anon_key TEXT NOT NULL DEFAULT 'sb_publishable_pmAA3PQ1vEXE3vJAeshIWw_mlVtDtDr',
        supabase_bucket TEXT NOT NULL DEFAULT 'attendence-mark-files',
        last_synced_at TEXT,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE employees (
        id TEXT PRIMARY KEY,
        employee_code TEXT NOT NULL UNIQUE,
        full_name TEXT NOT NULL,
        email TEXT NOT NULL DEFAULT '',
        phone TEXT NOT NULL DEFAULT '',
        address TEXT NOT NULL DEFAULT '',
        department TEXT NOT NULL,
        designation TEXT NOT NULL,
        role TEXT NOT NULL CHECK (role IN ('admin', 'employee')),
        password_hash TEXT NOT NULL,
        password_salt TEXT NOT NULL,
        recovery_pin_hash TEXT NOT NULL,
        photo_path TEXT,
        joined_date TEXT NOT NULL,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending'
      )
    ''');

    await db.execute('''
      CREATE TABLE attendance_sessions (
        id TEXT PRIMARY KEY,
        employee_id TEXT NOT NULL,
        work_date TEXT NOT NULL,
        in_time TEXT NOT NULL,
        out_time TEXT,
        duration_seconds INTEGER NOT NULL DEFAULT 0,
        is_manual_correction INTEGER NOT NULL DEFAULT 0,
        notes TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        FOREIGN KEY (employee_id) REFERENCES employees (id) ON DELETE CASCADE
      )
    ''');

    // Database-level protection against duplicate open IN punches per employee.
    await db.execute('''
      CREATE UNIQUE INDEX idx_attendance_one_open
      ON attendance_sessions(employee_id)
      WHERE out_time IS NULL
    ''');

    await db.execute('''
      CREATE INDEX idx_attendance_emp_date
      ON attendance_sessions(employee_id, work_date)
    ''');

    await db.execute('''
      CREATE TABLE attendance_day_overrides (
        id TEXT PRIMARY KEY,
        employee_id TEXT NOT NULL,
        work_date TEXT NOT NULL,
        override_status TEXT NOT NULL,
        reason TEXT NOT NULL,
        updated_by TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        UNIQUE (employee_id, work_date),
        FOREIGN KEY (employee_id) REFERENCES employees (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE leave_requests (
        id TEXT PRIMARY KEY,
        employee_id TEXT NOT NULL,
        start_date TEXT NOT NULL,
        end_date TEXT NOT NULL,
        total_days INTEGER NOT NULL,
        paid_days INTEGER NOT NULL,
        unpaid_days INTEGER NOT NULL,
        reason TEXT NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('pending', 'approved', 'rejected')),
        reviewed_by TEXT,
        reviewed_at TEXT,
        review_note TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        FOREIGN KEY (employee_id) REFERENCES employees (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE salary_structures (
        id TEXT PRIMARY KEY,
        employee_id TEXT NOT NULL UNIQUE,
        basic_salary REAL NOT NULL,
        hra REAL NOT NULL,
        other_allowances REAL NOT NULL,
        pt_amount REAL NOT NULL DEFAULT 200.0,
        pf_enabled INTEGER NOT NULL DEFAULT 1,
        pf_rate_percent REAL NOT NULL DEFAULT 12.0,
        pf_wage_cap REAL NOT NULL DEFAULT 15000.0,
        pf_cap_enabled INTEGER NOT NULL DEFAULT 1,
        pf_custom_amount REAL,
        bonus_enabled INTEGER NOT NULL DEFAULT 0,
        bonus_amount REAL NOT NULL DEFAULT 0.0,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        FOREIGN KEY (employee_id) REFERENCES employees (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE salary_components (
        id TEXT PRIMARY KEY,
        employee_id TEXT NOT NULL,
        name TEXT NOT NULL,
        type TEXT NOT NULL CHECK (type IN ('earning', 'deduction')),
        calc_mode TEXT NOT NULL CHECK (calc_mode IN ('fixed', 'percent_of_basic', 'percent_of_gross')),
        amount_or_percent REAL NOT NULL,
        is_enabled INTEGER NOT NULL DEFAULT 1,
        sort_order INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        FOREIGN KEY (employee_id) REFERENCES employees (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE salary_slips (
        id TEXT PRIMARY KEY,
        employee_id TEXT NOT NULL,
        year INTEGER NOT NULL,
        month INTEGER NOT NULL,
        basic_salary REAL NOT NULL,
        hra REAL NOT NULL,
        other_allowances REAL NOT NULL,
        custom_earnings_json TEXT NOT NULL DEFAULT '[]',
        custom_earnings_total REAL NOT NULL DEFAULT 0.0,
        bonus_amount REAL NOT NULL DEFAULT 0.0,
        gross_salary REAL NOT NULL,
        total_working_days INTEGER NOT NULL,
        payable_days INTEGER NOT NULL,
        present_days INTEGER NOT NULL,
        paid_leave_days INTEGER NOT NULL,
        unpaid_leave_days INTEGER NOT NULL,
        absent_days INTEGER NOT NULL DEFAULT 0,
        total_working_seconds INTEGER NOT NULL,
        pt_deduction REAL NOT NULL,
        pf_deduction REAL NOT NULL,
        unpaid_leave_deduction REAL NOT NULL,
        absent_deduction REAL NOT NULL DEFAULT 0.0,
        other_deductions_json TEXT NOT NULL DEFAULT '[]',
        other_deductions_total REAL NOT NULL DEFAULT 0.0,
        total_deductions REAL NOT NULL,
        net_salary REAL NOT NULL,
        generated_at TEXT NOT NULL,
        is_finalized INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        UNIQUE (employee_id, year, month),
        FOREIGN KEY (employee_id) REFERENCES employees (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE holidays (
        id TEXT PRIMARY KEY,
        holiday_date TEXT NOT NULL UNIQUE,
        title TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending'
      )
    ''');

    await db.execute('''
      CREATE TABLE audit_logs (
        id TEXT PRIMARY KEY,
        actor_id TEXT NOT NULL,
        actor_name TEXT NOT NULL,
        action_type TEXT NOT NULL,
        target_table TEXT NOT NULL,
        target_id TEXT NOT NULL,
        summary TEXT NOT NULL,
        old_value_json TEXT,
        new_value_json TEXT,
        reason TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE sync_queue (
        id TEXT PRIMARY KEY,
        entity_table TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        operation TEXT NOT NULL CHECK (operation IN ('upsert', 'delete')),
        payload_json TEXT NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('pending', 'synced', 'failed')),
        attempts INTEGER NOT NULL DEFAULT 0,
        last_error TEXT,
        created_at TEXT NOT NULL,
        synced_at TEXT
      )
    ''');
  }

  /// Generates a cryptographically random hex salt for password hashing.
  static String generateSalt() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Computes a salted SHA-256 digest for credentials and recovery PINs.
  static String hashSecret(String secret, String salt) {
    final bytes = utf8.encode('$salt::$secret');
    return sha256.convert(bytes).toString();
  }

  /// Enqueues an offline mutation into [sync_queue] for internet synchronization.
  Future<void> enqueueSync({
    required String id,
    required String entityTable,
    required String entityId,
    required String operation,
    required Map<String, Object?> payload,
    DatabaseExecutor? executor,
  }) async {
    final target = executor ?? db;
    await target.insert('sync_queue', {
      'id': id,
      'entity_table': entityTable,
      'entity_id': entityId,
      'operation': operation,
      'payload_json': jsonEncode(payload),
      'status': 'pending',
      'attempts': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> close() async {
    await db.close();
  }
}
