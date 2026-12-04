import 'dart:math' as math;

import '../models/company_settings.dart';
import '../models/salary_component.dart';
import '../models/salary_slip.dart';
import '../models/salary_structure.dart';
import 'attendance_calculator.dart';

/// Pure configurable payroll engine for monthly estimates and finalized salary slips.
class SalaryCalculator {
  const SalaryCalculator._();

  static double _round2(double value) => (value * 100.0).round() / 100.0;

  /// Resolves the denominator used for unpaid leave & absent deduction per company policy.
  static int resolvePayableDays({
    required CompanySettings settings,
    required int year,
    required int month,
    required int totalWorkingDays,
  }) {
    final daysInMonth = DateTime(year, month + 1, 0).day;
    return switch (settings.payableDaysMode) {
      PayableDaysMode.calendarDays => daysInMonth,
      PayableDaysMode.fixed30 => 30,
      PayableDaysMode.workingDays =>
        totalWorkingDays > 0 ? totalWorkingDays : daysInMonth,
    };
  }

  /// Resolves how many absent/unpunched days result in salary deduction.
  static int resolveDeductibleAbsentDays({
    required CompanySettings settings,
    required int absentDays,
    required int paidLeaveDays,
  }) {
    if (absentDays <= 0) return 0;
    return switch (settings.absentDeductionMode) {
      AbsentDeductionMode.noDeduction => 0,
      AbsentDeductionMode.deductDirectly => absentDays,
      AbsentDeductionMode.adjustPaidQuotaFirst => () {
          final remainingPaid =
              (settings.paidLeavesPerMonth - paidLeaveDays)
                  .clamp(0, settings.paidLeavesPerMonth);
          final covered =
              absentDays <= remainingPaid ? absentDays : remainingPaid;
          return (absentDays - covered).clamp(0, absentDays);
        }(),
    };
  }

  /// Calculates a complete monthly [SalarySlip] from editable structure, policy, and attendance.
  static SalarySlip calculateMonthlySlip({
    required String slipId,
    required String employeeId,
    required int year,
    required int month,
    required SalaryStructure structure,
    required CompanySettings settings,
    required MonthlyAttendanceStats attendanceStats,
    bool isFinalized = false,
    DateTime? generatedAt,
  }) {
    final baseGross = structure.baseGross;
    final customEarnings = <SlipLineItem>[];
    final otherDeductions = <SlipLineItem>[];

    for (final component in structure.components) {
      if (!component.isEnabled) continue;
      final amount = _round2(
        component.computeAmount(
          basicSalary: structure.basicSalary,
          baseGross: baseGross,
        ),
      );
      if (component.type == SalaryComponentType.earning) {
        customEarnings.add(SlipLineItem(name: component.name, amount: amount));
      } else {
        otherDeductions.add(SlipLineItem(name: component.name, amount: amount));
      }
    }

    final customEarningsTotal = _round2(
      customEarnings.fold(0.0, (sum, e) => sum + e.amount),
    );
    final grossSalary = _round2(baseGross + customEarningsTotal);
    final bonusAmount = _round2(structure.effectiveBonus);

    final payableDays = resolvePayableDays(
      settings: settings,
      year: year,
      month: month,
      totalWorkingDays: attendanceStats.totalWorkingDays,
    );

    // Unpaid leave deduction = Monthly gross salary / Applicable payable days * Unpaid leave days.
    // Approved paid leaves incur zero deduction.
    final unpaidLeaveDays = attendanceStats.unpaidLeaveDays;
    final unpaidLeaveDeduction = (unpaidLeaveDays > 0 && payableDays > 0)
        ? _round2((grossSalary / payableDays) * unpaidLeaveDays)
        : 0.0;

    final deductibleAbsentDays = resolveDeductibleAbsentDays(
      settings: settings,
      absentDays: attendanceStats.absentDays,
      paidLeaveDays: attendanceStats.paidLeaveDays,
    );
    final absentDeduction = (deductibleAbsentDays > 0 && payableDays > 0)
        ? _round2((grossSalary / payableDays) * deductibleAbsentDays)
        : 0.0;

    final ptDeduction = _round2(structure.ptAmount);
    final basePf = _round2(structure.pfAmount);
    final pfDeduction = switch (settings.pfDeductionBasis) {
      PfDeductionBasis.totalSalary => basePf,
      PfDeductionBasis.presentDays => payableDays > 0
          ? _round2(
              basePf *
                  (attendanceStats.presentDays / payableDays).clamp(0.0, 1.0),
            )
          : 0.0,
    };
    final otherDeductionsTotal = _round2(
      otherDeductions.fold(0.0, (sum, e) => sum + e.amount),
    );

    final totalDeductions = _round2(
      ptDeduction +
          pfDeduction +
          unpaidLeaveDeduction +
          absentDeduction +
          otherDeductionsTotal,
    );

    final netSalary = _round2(
      math.max(0.0, grossSalary + bonusAmount - totalDeductions),
    );

    return SalarySlip(
      id: slipId,
      employeeId: employeeId,
      year: year,
      month: month,
      basicSalary: _round2(structure.basicSalary),
      hra: _round2(structure.hra),
      otherAllowances: _round2(structure.otherAllowances),
      customEarnings: customEarnings,
      customEarningsTotal: customEarningsTotal,
      bonusAmount: bonusAmount,
      grossSalary: grossSalary,
      totalWorkingDays: attendanceStats.totalWorkingDays,
      payableDays: payableDays,
      presentDays: attendanceStats.presentDays,
      paidLeaveDays: attendanceStats.paidLeaveDays,
      unpaidLeaveDays: unpaidLeaveDays,
      absentDays: attendanceStats.absentDays,
      totalWorkingSeconds: attendanceStats.totalWorkingSeconds,
      ptDeduction: ptDeduction,
      pfDeduction: pfDeduction,
      unpaidLeaveDeduction: unpaidLeaveDeduction,
      absentDeduction: absentDeduction,
      otherDeductions: otherDeductions,
      otherDeductionsTotal: otherDeductionsTotal,
      totalDeductions: totalDeductions,
      netSalary: netSalary,
      generatedAt: generatedAt ?? DateTime.now(),
      isFinalized: isFinalized,
    );
  }
}
