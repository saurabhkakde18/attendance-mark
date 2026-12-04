/// Whether a custom salary component adds to earnings or deducts from pay.
enum SalaryComponentType {
  earning('earning', 'Earning'),
  deduction('deduction', 'Deduction');

  const SalaryComponentType(this.value, this.label);
  final String value;
  final String label;

  static SalaryComponentType fromValue(String value) {
    return SalaryComponentType.values.firstWhere(
      (t) => t.value == value,
      orElse: () => SalaryComponentType.earning,
    );
  }
}

/// How a custom salary component amount is computed.
enum ComponentCalcMode {
  fixed('fixed', 'Fixed Amount'),
  percentOfBasic('percent_of_basic', '% of Basic'),
  percentOfGross('percent_of_gross', '% of Base Gross');

  const ComponentCalcMode(this.value, this.label);
  final String value;
  final String label;

  static ComponentCalcMode fromValue(String value) {
    return ComponentCalcMode.values.firstWhere(
      (m) => m.value == value,
      orElse: () => ComponentCalcMode.fixed,
    );
  }
}

/// Admin-configurable dynamic salary earning or deduction component.
class SalaryComponent {
  const SalaryComponent({
    required this.id,
    required this.employeeId,
    required this.name,
    required this.type,
    required this.calcMode,
    required this.amountOrPercent,
    required this.isEnabled,
    required this.sortOrder,
    required this.updatedAt,
    this.syncStatus = 'pending',
  });

  final String id;
  final String employeeId;
  final String name;
  final SalaryComponentType type;
  final ComponentCalcMode calcMode;
  final double amountOrPercent;
  final bool isEnabled;
  final int sortOrder;
  final DateTime updatedAt;
  final String syncStatus;

  double computeAmount({required double basicSalary, required double baseGross}) {
    if (!isEnabled) return 0.0;
    return switch (calcMode) {
      ComponentCalcMode.fixed => amountOrPercent,
      ComponentCalcMode.percentOfBasic => (basicSalary * amountOrPercent) / 100.0,
      ComponentCalcMode.percentOfGross => (baseGross * amountOrPercent) / 100.0,
    };
  }

  SalaryComponent copyWith({
    String? id,
    String? employeeId,
    String? name,
    SalaryComponentType? type,
    ComponentCalcMode? calcMode,
    double? amountOrPercent,
    bool? isEnabled,
    int? sortOrder,
    DateTime? updatedAt,
    String? syncStatus,
  }) {
    return SalaryComponent(
      id: id ?? this.id,
      employeeId: employeeId ?? this.employeeId,
      name: name ?? this.name,
      type: type ?? this.type,
      calcMode: calcMode ?? this.calcMode,
      amountOrPercent: amountOrPercent ?? this.amountOrPercent,
      isEnabled: isEnabled ?? this.isEnabled,
      sortOrder: sortOrder ?? this.sortOrder,
      updatedAt: updatedAt ?? this.updatedAt,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'employee_id': employeeId,
      'name': name,
      'type': type.value,
      'calc_mode': calcMode.value,
      'amount_or_percent': amountOrPercent,
      'is_enabled': isEnabled ? 1 : 0,
      'sort_order': sortOrder,
      'updated_at': updatedAt.toIso8601String(),
      'sync_status': syncStatus,
    };
  }

  factory SalaryComponent.fromMap(Map<String, Object?> map) {
    return SalaryComponent(
      id: map['id'] as String,
      employeeId: map['employee_id'] as String,
      name: map['name'] as String,
      type: SalaryComponentType.fromValue((map['type'] as String?) ?? 'earning'),
      calcMode: ComponentCalcMode.fromValue(
        (map['calc_mode'] as String?) ?? 'fixed',
      ),
      amountOrPercent: ((map['amount_or_percent'] as num?) ?? 0).toDouble(),
      isEnabled: ((map['is_enabled'] as int?) ?? 1) == 1,
      sortOrder: (map['sort_order'] as int?) ?? 0,
      updatedAt: DateTime.parse(map['updated_at'] as String),
      syncStatus: (map['sync_status'] as String?) ?? 'synced',
    );
  }
}
