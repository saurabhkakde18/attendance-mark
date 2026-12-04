import 'salary_component.dart';

/// Editable employee salary configuration including statutory deduction rules.
class SalaryStructure {
  const SalaryStructure({
    required this.id,
    required this.employeeId,
    required this.basicSalary,
    required this.hra,
    required this.otherAllowances,
    required this.ptAmount,
    required this.pfEnabled,
    required this.pfRatePercent,
    required this.pfWageCap,
    required this.pfCapEnabled,
    this.pfCustomAmount,
    required this.bonusEnabled,
    required this.bonusAmount,
    required this.updatedAt,
    this.components = const [],
    this.syncStatus = 'pending',
  });

  final String id;
  final String employeeId;
  final double basicSalary;
  final double hra;
  final double otherAllowances;
  final double ptAmount;
  final bool pfEnabled;
  final double pfRatePercent;
  final double pfWageCap;
  final bool pfCapEnabled;
  final double? pfCustomAmount;
  final bool bonusEnabled;
  final double bonusAmount;
  final DateTime updatedAt;
  final List<SalaryComponent> components;
  final String syncStatus;

  double get baseGross => basicSalary + hra + otherAllowances;

  double get customEarningsTotal => components
      .where((c) => c.type == SalaryComponentType.earning && c.isEnabled)
      .fold(
        0.0,
        (sum, c) =>
            sum + c.computeAmount(basicSalary: basicSalary, baseGross: baseGross),
      );

  double get grossSalary => baseGross + customEarningsTotal;

  double get effectiveBonus => bonusEnabled ? bonusAmount : 0.0;

  double get pfBaseWage {
    if (!pfEnabled) return 0.0;
    if (pfCapEnabled && pfWageCap > 0) {
      return basicSalary < pfWageCap ? basicSalary : pfWageCap;
    }
    return basicSalary;
  }

  double get pfAmount {
    if (!pfEnabled) return 0.0;
    if (pfCustomAmount != null) return pfCustomAmount!;
    return ((pfBaseWage * pfRatePercent) / 100.0).roundToDouble();
  }

  double get customDeductionsTotal => components
      .where((c) => c.type == SalaryComponentType.deduction && c.isEnabled)
      .fold(
        0.0,
        (sum, c) =>
            sum + c.computeAmount(basicSalary: basicSalary, baseGross: baseGross),
      );

  SalaryStructure copyWith({
    String? id,
    String? employeeId,
    double? basicSalary,
    double? hra,
    double? otherAllowances,
    double? ptAmount,
    bool? pfEnabled,
    double? pfRatePercent,
    double? pfWageCap,
    bool? pfCapEnabled,
    double? pfCustomAmount,
    bool clearPfCustomAmount = false,
    bool? bonusEnabled,
    double? bonusAmount,
    DateTime? updatedAt,
    List<SalaryComponent>? components,
    String? syncStatus,
  }) {
    return SalaryStructure(
      id: id ?? this.id,
      employeeId: employeeId ?? this.employeeId,
      basicSalary: basicSalary ?? this.basicSalary,
      hra: hra ?? this.hra,
      otherAllowances: otherAllowances ?? this.otherAllowances,
      ptAmount: ptAmount ?? this.ptAmount,
      pfEnabled: pfEnabled ?? this.pfEnabled,
      pfRatePercent: pfRatePercent ?? this.pfRatePercent,
      pfWageCap: pfWageCap ?? this.pfWageCap,
      pfCapEnabled: pfCapEnabled ?? this.pfCapEnabled,
      pfCustomAmount: clearPfCustomAmount
          ? null
          : (pfCustomAmount ?? this.pfCustomAmount),
      bonusEnabled: bonusEnabled ?? this.bonusEnabled,
      bonusAmount: bonusAmount ?? this.bonusAmount,
      updatedAt: updatedAt ?? this.updatedAt,
      components: components ?? this.components,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'employee_id': employeeId,
      'basic_salary': basicSalary,
      'hra': hra,
      'other_allowances': otherAllowances,
      'pt_amount': ptAmount,
      'pf_enabled': pfEnabled ? 1 : 0,
      'pf_rate_percent': pfRatePercent,
      'pf_wage_cap': pfWageCap,
      'pf_cap_enabled': pfCapEnabled ? 1 : 0,
      'pf_custom_amount': pfCustomAmount,
      'bonus_enabled': bonusEnabled ? 1 : 0,
      'bonus_amount': bonusAmount,
      'updated_at': updatedAt.toIso8601String(),
      'sync_status': syncStatus,
    };
  }

  factory SalaryStructure.fromMap(
    Map<String, Object?> map, {
    List<SalaryComponent> components = const [],
  }) {
    return SalaryStructure(
      id: map['id'] as String,
      employeeId: map['employee_id'] as String,
      basicSalary: ((map['basic_salary'] as num?) ?? 0).toDouble(),
      hra: ((map['hra'] as num?) ?? 0).toDouble(),
      otherAllowances: ((map['other_allowances'] as num?) ?? 0).toDouble(),
      ptAmount: ((map['pt_amount'] as num?) ?? 200).toDouble(),
      pfEnabled: ((map['pf_enabled'] as int?) ?? 1) == 1,
      pfRatePercent: ((map['pf_rate_percent'] as num?) ?? 12.0).toDouble(),
      pfWageCap: ((map['pf_wage_cap'] as num?) ?? 15000.0).toDouble(),
      pfCapEnabled: ((map['pf_cap_enabled'] as int?) ?? 1) == 1,
      pfCustomAmount: (map['pf_custom_amount'] as num?)?.toDouble(),
      bonusEnabled: ((map['bonus_enabled'] as int?) ?? 0) == 1,
      bonusAmount: ((map['bonus_amount'] as num?) ?? 0.0).toDouble(),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      components: components,
      syncStatus: (map['sync_status'] as String?) ?? 'synced',
    );
  }
}
