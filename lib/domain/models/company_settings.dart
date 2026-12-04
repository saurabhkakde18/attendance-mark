import 'dart:convert';

import '../../data/services/supabase_service.dart';

/// Divisor strategy used when deducting unpaid leave from monthly salary.
enum PayableDaysMode {
  calendarDays('calendar_days', 'Calendar Days in Month'),
  fixed30('fixed_30', 'Fixed 30 Days'),
  workingDays('working_days', 'Working Days (Excl. Weekly Offs)');

  const PayableDaysMode(this.value, this.label);
  final String value;
  final String label;

  static PayableDaysMode fromValue(String value) {
    return PayableDaysMode.values.firstWhere(
      (m) => m.value == value,
      orElse: () => PayableDaysMode.calendarDays,
    );
  }
}

/// How absent / unpunched working days affect monthly salary calculation.
enum AbsentDeductionMode {
  deductDirectly('deduct_directly', 'Deduct All Absent / Unpunched Days'),
  adjustPaidQuotaFirst(
    'adjust_paid_quota',
    'Use Remaining Paid Leaves First, Then Deduct',
  ),
  noDeduction('no_deduction', 'Do Not Deduct Absent Days');

  const AbsentDeductionMode(this.value, this.label);
  final String value;
  final String label;

  static AbsentDeductionMode fromValue(String value) {
    return AbsentDeductionMode.values.firstWhere(
      (m) => m.value == value,
      orElse: () => AbsentDeductionMode.deductDirectly,
    );
  }
}

/// Whether monthly PF is deducted in full on total salary or pro-rata by present days.
enum PfDeductionBasis {
  totalSalary('total_salary', 'On Total Monthly Salary'),
  presentDays('present_days', 'According to Present Days in Month');

  const PfDeductionBasis(this.value, this.label);
  final String value;
  final String label;

  static PfDeductionBasis fromValue(String value) {
    return PfDeductionBasis.values.firstWhere(
      (m) => m.value == value,
      orElse: () => PfDeductionBasis.totalSalary,
    );
  }
}

/// Organization-wide company identity, leave policy, payroll rules, and sync settings.
class CompanySettings {
  const CompanySettings({
    this.id = 1,
    required this.companyName,
    required this.companyAddress,
    this.logoPath,
    required this.weeklyOffDays,
    required this.paidLeavesPerMonth,
    required this.payableDaysMode,
    this.absentDeductionMode = AbsentDeductionMode.deductDirectly,
    this.pfDeductionBasis = PfDeductionBasis.totalSalary,
    required this.defaultPtAmount,
    required this.pfEnabled,
    required this.pfRatePercent,
    required this.pfWageCap,
    required this.pfCapEnabled,
    required this.bonusEnabled,
    required this.defaultBonusAmount,
    required this.fixedOfficeTimingEnabled,
    this.officeStartMinutes,
    required this.outReminderHours,
    required this.syncEndpoint,
    this.supabaseUrl = SupabaseConfig.defaultUrl,
    this.supabaseAnonKey = SupabaseConfig.defaultPublishableKey,
    this.supabaseBucket = SupabaseConfig.defaultBucket,
    this.lastSyncedAt,
    required this.updatedAt,
  });

  final int id;
  final String companyName;
  final String companyAddress;
  final String? logoPath;

  /// ISO weekday numbers (1 = Monday .. 7 = Sunday).
  final List<int> weeklyOffDays;
  final int paidLeavesPerMonth;
  final PayableDaysMode payableDaysMode;
  final AbsentDeductionMode absentDeductionMode;
  final PfDeductionBasis pfDeductionBasis;
  final double defaultPtAmount;
  final bool pfEnabled;
  final double pfRatePercent;
  final double pfWageCap;
  final bool pfCapEnabled;
  final bool bonusEnabled;
  final double defaultBonusAmount;

  /// Disabled by default so there is no fixed office timing.
  final bool fixedOfficeTimingEnabled;

  /// Optional minutes from midnight (e.g. 570 = 9:30 AM) if late report enabled.
  final int? officeStartMinutes;
  final int outReminderHours;
  final String syncEndpoint;
  final String supabaseUrl;
  final String supabaseAnonKey;
  final String supabaseBucket;
  final DateTime? lastSyncedAt;
  final DateTime updatedAt;

  SupabaseConfig get supabaseConfig => SupabaseConfig(
        url: supabaseUrl,
        publishableKey: supabaseAnonKey,
        bucketName: supabaseBucket,
      );

  factory CompanySettings.defaults() {
    return CompanySettings(
      companyName: 'Attendence Mark',
      companyAddress: '',
      weeklyOffDays: const [DateTime.sunday],
      paidLeavesPerMonth: 4,
      payableDaysMode: PayableDaysMode.calendarDays,
      absentDeductionMode: AbsentDeductionMode.deductDirectly,
      pfDeductionBasis: PfDeductionBasis.totalSalary,
      defaultPtAmount: 200.0,
      pfEnabled: true,
      pfRatePercent: 12.0,
      pfWageCap: 15000.0,
      pfCapEnabled: true,
      bonusEnabled: false,
      defaultBonusAmount: 0.0,
      fixedOfficeTimingEnabled: false,
      officeStartMinutes: null,
      outReminderHours: 10,
      syncEndpoint: '',
      supabaseUrl: SupabaseConfig.defaultUrl,
      supabaseAnonKey: SupabaseConfig.defaultPublishableKey,
      supabaseBucket: SupabaseConfig.defaultBucket,
      updatedAt: DateTime.now(),
    );
  }

  CompanySettings copyWith({
    String? companyName,
    String? companyAddress,
    String? logoPath,
    bool clearLogoPath = false,
    List<int>? weeklyOffDays,
    int? paidLeavesPerMonth,
    PayableDaysMode? payableDaysMode,
    AbsentDeductionMode? absentDeductionMode,
    PfDeductionBasis? pfDeductionBasis,
    double? defaultPtAmount,
    bool? pfEnabled,
    double? pfRatePercent,
    double? pfWageCap,
    bool? pfCapEnabled,
    bool? bonusEnabled,
    double? defaultBonusAmount,
    bool? fixedOfficeTimingEnabled,
    int? officeStartMinutes,
    bool clearOfficeStartMinutes = false,
    int? outReminderHours,
    String? syncEndpoint,
    String? supabaseUrl,
    String? supabaseAnonKey,
    String? supabaseBucket,
    DateTime? lastSyncedAt,
    DateTime? updatedAt,
  }) {
    return CompanySettings(
      id: id,
      companyName: companyName ?? this.companyName,
      companyAddress: companyAddress ?? this.companyAddress,
      logoPath: clearLogoPath ? null : (logoPath ?? this.logoPath),
      weeklyOffDays: weeklyOffDays ?? this.weeklyOffDays,
      paidLeavesPerMonth: paidLeavesPerMonth ?? this.paidLeavesPerMonth,
      payableDaysMode: payableDaysMode ?? this.payableDaysMode,
      absentDeductionMode: absentDeductionMode ?? this.absentDeductionMode,
      pfDeductionBasis: pfDeductionBasis ?? this.pfDeductionBasis,
      defaultPtAmount: defaultPtAmount ?? this.defaultPtAmount,
      pfEnabled: pfEnabled ?? this.pfEnabled,
      pfRatePercent: pfRatePercent ?? this.pfRatePercent,
      pfWageCap: pfWageCap ?? this.pfWageCap,
      pfCapEnabled: pfCapEnabled ?? this.pfCapEnabled,
      bonusEnabled: bonusEnabled ?? this.bonusEnabled,
      defaultBonusAmount: defaultBonusAmount ?? this.defaultBonusAmount,
      fixedOfficeTimingEnabled:
          fixedOfficeTimingEnabled ?? this.fixedOfficeTimingEnabled,
      officeStartMinutes: clearOfficeStartMinutes
          ? null
          : (officeStartMinutes ?? this.officeStartMinutes),
      outReminderHours: outReminderHours ?? this.outReminderHours,
      syncEndpoint: syncEndpoint ?? this.syncEndpoint,
      supabaseUrl: supabaseUrl ?? this.supabaseUrl,
      supabaseAnonKey: supabaseAnonKey ?? this.supabaseAnonKey,
      supabaseBucket: supabaseBucket ?? this.supabaseBucket,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'company_name': companyName,
      'company_address': companyAddress,
      'logo_path': logoPath,
      'weekly_off_days': jsonEncode(weeklyOffDays),
      'paid_leaves_per_month': paidLeavesPerMonth,
      'payable_days_mode': payableDaysMode.value,
      'absent_deduction_mode': absentDeductionMode.value,
      'pf_deduction_basis': pfDeductionBasis.value,
      'default_pt_amount': defaultPtAmount,
      'pf_enabled': pfEnabled ? 1 : 0,
      'pf_rate_percent': pfRatePercent,
      'pf_wage_cap': pfWageCap,
      'pf_cap_enabled': pfCapEnabled ? 1 : 0,
      'bonus_enabled': bonusEnabled ? 1 : 0,
      'default_bonus_amount': defaultBonusAmount,
      'fixed_office_timing_enabled': fixedOfficeTimingEnabled ? 1 : 0,
      'office_start_minutes': officeStartMinutes,
      'out_reminder_hours': outReminderHours,
      'sync_endpoint': syncEndpoint,
      'supabase_url': supabaseUrl,
      'supabase_anon_key': supabaseAnonKey,
      'supabase_bucket': supabaseBucket,
      'last_synced_at': lastSyncedAt?.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory CompanySettings.fromMap(Map<String, Object?> map) {
    final weeklyRaw =
        jsonDecode((map['weekly_off_days'] as String?) ?? '[7]') as List<dynamic>;
    return CompanySettings(
      id: (map['id'] as int?) ?? 1,
      companyName: (map['company_name'] as String?) ?? 'Attendence Mark',
      companyAddress: (map['company_address'] as String?) ?? '',
      logoPath: map['logo_path'] as String?,
      weeklyOffDays: weeklyRaw.map((e) => e as int).toList(),
      paidLeavesPerMonth: (map['paid_leaves_per_month'] as int?) ?? 4,
      payableDaysMode: PayableDaysMode.fromValue(
        (map['payable_days_mode'] as String?) ?? 'calendar_days',
      ),
      absentDeductionMode: AbsentDeductionMode.fromValue(
        (map['absent_deduction_mode'] as String?) ?? 'deduct_directly',
      ),
      pfDeductionBasis: PfDeductionBasis.fromValue(
        (map['pf_deduction_basis'] as String?) ?? 'total_salary',
      ),
      defaultPtAmount: ((map['default_pt_amount'] as num?) ?? 200).toDouble(),
      pfEnabled: ((map['pf_enabled'] as int?) ?? 1) == 1,
      pfRatePercent: ((map['pf_rate_percent'] as num?) ?? 12).toDouble(),
      pfWageCap: ((map['pf_wage_cap'] as num?) ?? 15000).toDouble(),
      pfCapEnabled: ((map['pf_cap_enabled'] as int?) ?? 1) == 1,
      bonusEnabled: ((map['bonus_enabled'] as int?) ?? 0) == 1,
      defaultBonusAmount:
          ((map['default_bonus_amount'] as num?) ?? 0).toDouble(),
      fixedOfficeTimingEnabled:
          ((map['fixed_office_timing_enabled'] as int?) ?? 0) == 1,
      officeStartMinutes: map['office_start_minutes'] as int?,
      outReminderHours: (map['out_reminder_hours'] as int?) ?? 10,
      syncEndpoint: (map['sync_endpoint'] as String?) ?? '',
      supabaseUrl:
          (map['supabase_url'] as String?) ?? SupabaseConfig.defaultUrl,
      supabaseAnonKey: (map['supabase_anon_key'] as String?) ??
          SupabaseConfig.defaultPublishableKey,
      supabaseBucket:
          (map['supabase_bucket'] as String?) ?? SupabaseConfig.defaultBucket,
      lastSyncedAt: map['last_synced_at'] != null
          ? DateTime.parse(map['last_synced_at'] as String)
          : null,
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}
