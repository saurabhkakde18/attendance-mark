import 'dart:convert';

/// Line item snapshot stored inside a monthly salary slip.
class SlipLineItem {
  const SlipLineItem({
    required this.name,
    required this.amount,
  });

  final String name;
  final double amount;

  Map<String, Object?> toJson() => {'name': name, 'amount': amount};

  factory SlipLineItem.fromJson(Map<String, dynamic> json) {
    return SlipLineItem(
      name: json['name'] as String,
      amount: ((json['amount'] as num?) ?? 0).toDouble(),
    );
  }
}

/// Monthly payroll statement and salary slip record.
class SalarySlip {
  const SalarySlip({
    required this.id,
    required this.employeeId,
    required this.year,
    required this.month,
    required this.basicSalary,
    required this.hra,
    required this.otherAllowances,
    required this.customEarnings,
    required this.customEarningsTotal,
    required this.bonusAmount,
    required this.grossSalary,
    required this.totalWorkingDays,
    required this.payableDays,
    required this.presentDays,
    required this.paidLeaveDays,
    required this.unpaidLeaveDays,
    this.absentDays = 0,
    required this.totalWorkingSeconds,
    required this.ptDeduction,
    required this.pfDeduction,
    required this.unpaidLeaveDeduction,
    this.absentDeduction = 0.0,
    required this.otherDeductions,
    required this.otherDeductionsTotal,
    required this.totalDeductions,
    required this.netSalary,
    required this.generatedAt,
    this.isFinalized = true,
    this.syncStatus = 'pending',
  });

  final String id;
  final String employeeId;
  final int year;
  final int month;
  final double basicSalary;
  final double hra;
  final double otherAllowances;
  final List<SlipLineItem> customEarnings;
  final double customEarningsTotal;
  final double bonusAmount;
  final double grossSalary;
  final int totalWorkingDays;
  final int payableDays;
  final int presentDays;
  final int paidLeaveDays;
  final int unpaidLeaveDays;
  final int absentDays;
  final int totalWorkingSeconds;
  final double ptDeduction;
  final double pfDeduction;
  final double unpaidLeaveDeduction;
  final double absentDeduction;
  final List<SlipLineItem> otherDeductions;
  final double otherDeductionsTotal;
  final double totalDeductions;
  final double netSalary;
  final DateTime generatedAt;
  final bool isFinalized;
  final String syncStatus;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'employee_id': employeeId,
      'year': year,
      'month': month,
      'basic_salary': basicSalary,
      'hra': hra,
      'other_allowances': otherAllowances,
      'custom_earnings_json': jsonEncode(
        customEarnings.map((e) => e.toJson()).toList(),
      ),
      'custom_earnings_total': customEarningsTotal,
      'bonus_amount': bonusAmount,
      'gross_salary': grossSalary,
      'total_working_days': totalWorkingDays,
      'payable_days': payableDays,
      'present_days': presentDays,
      'paid_leave_days': paidLeaveDays,
      'unpaid_leave_days': unpaidLeaveDays,
      'absent_days': absentDays,
      'total_working_seconds': totalWorkingSeconds,
      'pt_deduction': ptDeduction,
      'pf_deduction': pfDeduction,
      'unpaid_leave_deduction': unpaidLeaveDeduction,
      'absent_deduction': absentDeduction,
      'other_deductions_json': jsonEncode(
        otherDeductions.map((e) => e.toJson()).toList(),
      ),
      'other_deductions_total': otherDeductionsTotal,
      'total_deductions': totalDeductions,
      'net_salary': netSalary,
      'generated_at': generatedAt.toIso8601String(),
      'is_finalized': isFinalized ? 1 : 0,
      'sync_status': syncStatus,
    };
  }

  factory SalarySlip.fromMap(Map<String, Object?> map) {
    final earningsRaw =
        jsonDecode((map['custom_earnings_json'] as String?) ?? '[]')
            as List<dynamic>;
    final deductionsRaw =
        jsonDecode((map['other_deductions_json'] as String?) ?? '[]')
            as List<dynamic>;

    return SalarySlip(
      id: map['id'] as String,
      employeeId: map['employee_id'] as String,
      year: map['year'] as int,
      month: map['month'] as int,
      basicSalary: ((map['basic_salary'] as num?) ?? 0).toDouble(),
      hra: ((map['hra'] as num?) ?? 0).toDouble(),
      otherAllowances: ((map['other_allowances'] as num?) ?? 0).toDouble(),
      customEarnings: earningsRaw
          .map((e) => SlipLineItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      customEarningsTotal:
          ((map['custom_earnings_total'] as num?) ?? 0).toDouble(),
      bonusAmount: ((map['bonus_amount'] as num?) ?? 0).toDouble(),
      grossSalary: ((map['gross_salary'] as num?) ?? 0).toDouble(),
      totalWorkingDays: (map['total_working_days'] as int?) ?? 0,
      payableDays: (map['payable_days'] as int?) ?? 30,
      presentDays: (map['present_days'] as int?) ?? 0,
      paidLeaveDays: (map['paid_leave_days'] as int?) ?? 0,
      unpaidLeaveDays: (map['unpaid_leave_days'] as int?) ?? 0,
      absentDays: (map['absent_days'] as int?) ?? 0,
      totalWorkingSeconds: (map['total_working_seconds'] as int?) ?? 0,
      ptDeduction: ((map['pt_deduction'] as num?) ?? 0).toDouble(),
      pfDeduction: ((map['pf_deduction'] as num?) ?? 0).toDouble(),
      unpaidLeaveDeduction:
          ((map['unpaid_leave_deduction'] as num?) ?? 0).toDouble(),
      absentDeduction: ((map['absent_deduction'] as num?) ?? 0).toDouble(),
      otherDeductions: deductionsRaw
          .map((e) => SlipLineItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      otherDeductionsTotal:
          ((map['other_deductions_total'] as num?) ?? 0).toDouble(),
      totalDeductions: ((map['total_deductions'] as num?) ?? 0).toDouble(),
      netSalary: ((map['net_salary'] as num?) ?? 0).toDouble(),
      generatedAt: DateTime.parse(map['generated_at'] as String),
      isFinalized: ((map['is_finalized'] as int?) ?? 1) == 1,
      syncStatus: (map['sync_status'] as String?) ?? 'synced',
    );
  }
}
