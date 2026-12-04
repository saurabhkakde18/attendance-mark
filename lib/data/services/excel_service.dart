import 'dart:io';

import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/models/employee.dart';
import '../../domain/models/salary_slip.dart';
import '../../domain/use_cases/attendance_calculator.dart';

/// Builds real `.xlsx` Excel workbooks for attendance and payroll exports.
class ExcelService {
  const ExcelService();

  /// Generates `.xlsx` workbook bytes containing Summary and Salary sheets.
  List<int> buildMonthlyWorkbookBytes({
    required int year,
    required int month,
    required List<
            ({
              Employee employee,
              MonthlyAttendanceStats stats,
              SalarySlip slip,
            })>
        rows,
  }) {
    final excel = Excel.createExcel();
    final sheetName =
        'Attendance_${year}_${month.toString().padLeft(2, '0')}';
    excel.rename('Sheet1', sheetName);
    final sheet = excel[sheetName];

    final headers = [
      'Employee ID',
      'Employee Name',
      'Department',
      'Designation',
      'Working Days',
      'Present Days',
      'Absent Days',
      'Paid Leaves',
      'Unpaid Leaves',
      'Total Hours',
      'Gross Salary',
      'PT Deduction',
      'PF Deduction',
      'Unpaid Deduction',
      'Absent Deduction',
      'Bonus',
      'Net Salary',
    ];
    sheet.appendRow(headers.map(TextCellValue.new).toList());

    for (final row in rows) {
      final hours = (row.stats.totalWorkingSeconds / 3600.0).toStringAsFixed(2);
      sheet.appendRow([
        TextCellValue(row.employee.employeeCode),
        TextCellValue(row.employee.fullName),
        TextCellValue(row.employee.department),
        TextCellValue(row.employee.designation),
        IntCellValue(row.stats.totalWorkingDays),
        IntCellValue(row.stats.presentDays),
        IntCellValue(row.stats.absentDays),
        IntCellValue(row.stats.paidLeaveDays),
        IntCellValue(row.stats.unpaidLeaveDays),
        TextCellValue(hours),
        DoubleCellValue(row.slip.grossSalary),
        DoubleCellValue(row.slip.ptDeduction),
        DoubleCellValue(row.slip.pfDeduction),
        DoubleCellValue(row.slip.unpaidLeaveDeduction),
        DoubleCellValue(row.slip.absentDeduction),
        DoubleCellValue(row.slip.bonusAmount),
        DoubleCellValue(row.slip.netSalary),
      ]);
    }

    return excel.encode() ?? <int>[];
  }

  Future<File> exportAndShareMonthlyExcel({
    required int year,
    required int month,
    required List<
            ({
              Employee employee,
              MonthlyAttendanceStats stats,
              SalarySlip slip,
            })>
        rows,
  }) async {
    final bytes = buildMonthlyWorkbookBytes(
      year: year,
      month: month,
      rows: rows,
    );
    final dir = await getApplicationDocumentsDirectory();
    final exportDir = Directory(p.join(dir.path, 'attendence_mark_exports'));
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }
    final monthStr = '${year}_${month.toString().padLeft(2, '0')}';
    final file = File(p.join(exportDir.path, 'Attendance_Report_$monthStr.xlsx'));
    await file.writeAsBytes(bytes, flush: true);

    final monthLabel = DateFormat('MMMM yyyy').format(DateTime(year, month, 1));
    await Share.shareXFiles(
      [
        XFile(
          file.path,
          mimeType:
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        ),
      ],
      subject: 'Attendence Mark - Monthly Report ($monthLabel)',
      text: 'Attendance & Payroll Excel export for $monthLabel.',
    );
    return file;
  }
}
