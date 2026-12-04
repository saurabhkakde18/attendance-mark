import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../domain/models/company_settings.dart';
import '../../domain/models/employee.dart';
import '../../domain/models/salary_slip.dart';
import '../../domain/use_cases/attendance_calculator.dart';

/// Generates professional A4 PDF salary slips and attendance reports, and handles file saving/sharing.
class PdfService {
  const PdfService();

  static const _navy = PdfColor.fromInt(0xFF0F2647);
  static const _navyLight = PdfColor.fromInt(0xFFEFF4FB);
  static const _green = PdfColor.fromInt(0xFF059669);
  static const _greenLight = PdfColor.fromInt(0xFFECFDF5);
  static const _border = PdfColor.fromInt(0xFFD6DFEA);
  static const _slate = PdfColor.fromInt(0xFF475569);

  static final _currency = NumberFormat('#,##0.00', 'en_IN');

  static String _rs(double amount) => 'Rs. ${_currency.format(amount)}';

  static String _formatHours(int totalSeconds) {
    final hours = totalSeconds ~/ 3600;
    final mins = (totalSeconds % 3600) ~/ 60;
    return '${hours}h ${mins.toString().padLeft(2, '0')}m';
  }

  /// Generates a complete A4 salary slip PDF document as bytes.
  Future<Uint8List> generateSalarySlipPdf({
    required CompanySettings settings,
    required Employee employee,
    required SalarySlip slip,
  }) async {
    final doc = pw.Document();
    final monthLabel = DateFormat('MMMM yyyy').format(
      DateTime(slip.year, slip.month, 1),
    );
    final generatedLabel = DateFormat('dd MMM yyyy').format(slip.generatedAt);

    pw.MemoryImage? logoImage;
    if (settings.logoPath != null && settings.logoPath!.isNotEmpty) {
      final file = File(settings.logoPath!);
      if (await file.exists()) {
        logoImage = pw.MemoryImage(await file.readAsBytes());
      }
    }
    if (logoImage == null) {
      try {
        final assetData = await rootBundle.load('assets/images/app_logo.png');
        logoImage = pw.MemoryImage(assetData.buffer.asUint8List());
      } catch (_) {}
    }

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              // Header banner
              pw.Container(
                padding: const pw.EdgeInsets.all(18),
                decoration: pw.BoxDecoration(
                  color: _navy,
                  borderRadius: pw.BorderRadius.circular(10),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Row(
                      children: [
                        if (logoImage != null)
                          pw.Container(
                            width: 44,
                            height: 44,
                            margin: const pw.EdgeInsets.only(right: 12),
                            decoration: pw.BoxDecoration(
                              color: PdfColors.white,
                              borderRadius: pw.BorderRadius.circular(8),
                            ),
                            padding: const pw.EdgeInsets.all(4),
                            child: pw.Image(logoImage, fit: pw.BoxFit.contain),
                          )
                        else
                          pw.Container(
                            width: 44,
                            height: 44,
                            margin: const pw.EdgeInsets.only(right: 12),
                            alignment: pw.Alignment.center,
                            decoration: pw.BoxDecoration(
                              color: _green,
                              borderRadius: pw.BorderRadius.circular(8),
                            ),
                            child: pw.Text(
                              'AM',
                              style: pw.TextStyle(
                                color: PdfColors.white,
                                fontWeight: pw.FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ),
                        pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              settings.companyName,
                              style: pw.TextStyle(
                                color: PdfColors.white,
                                fontWeight: pw.FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            if (settings.companyAddress.isNotEmpty)
                              pw.SizedBox(height: 2),
                            if (settings.companyAddress.isNotEmpty)
                              pw.Text(
                                settings.companyAddress,
                                style: const pw.TextStyle(
                                  color: PdfColors.grey300,
                                  fontSize: 9,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(
                          'SALARY SLIP',
                          style: pw.TextStyle(
                            color: _green,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          monthLabel,
                          style: pw.TextStyle(
                            color: PdfColors.white,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 16),

              // Employee details card
              pw.Container(
                padding: const pw.EdgeInsets.all(14),
                decoration: pw.BoxDecoration(
                  color: _navyLight,
                  borderRadius: pw.BorderRadius.circular(8),
                  border: pw.Border.all(color: _border),
                ),
                child: pw.Row(
                  children: [
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          _kvRow('Employee Name', employee.fullName),
                          _kvRow('Employee ID', employee.employeeCode),
                          _kvRow('Department', employee.department),
                        ],
                      ),
                    ),
                    pw.SizedBox(width: 16),
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          _kvRow('Designation', employee.designation),
                          _kvRow('Salary Month', monthLabel),
                          _kvRow('Generated On', generatedLabel),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 14),

              // Attendance summary grid
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: pw.BoxDecoration(
                  borderRadius: pw.BorderRadius.circular(8),
                  border: pw.Border.all(color: _border),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    _statPill('Present Days', '${slip.presentDays}'),
                    _statPill('Absent Days', '${slip.absentDays}'),
                    _statPill('Paid Leaves', '${slip.paidLeaveDays}'),
                    _statPill('Unpaid Leaves', '${slip.unpaidLeaveDays}'),
                    _statPill(
                      'Total Hours',
                      _formatHours(slip.totalWorkingSeconds),
                    ),
                    _statPill('Payable Days', '${slip.payableDays}'),
                  ],
                ),
              ),
              pw.SizedBox(height: 16),

              // Earnings & Deductions side-by-side table
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: _sectionTable(
                      title: 'EARNINGS',
                      headerColor: _navy,
                      rows: [
                        ('Basic Salary', _rs(slip.basicSalary)),
                        ('HRA', _rs(slip.hra)),
                        ('Other Allowances', _rs(slip.otherAllowances)),
                        ...slip.customEarnings.map(
                          (item) => (item.name, _rs(item.amount)),
                        ),
                        ('Bonus', _rs(slip.bonusAmount)),
                      ],
                      totalLabel: 'Gross Salary',
                      totalValue: _rs(slip.grossSalary + slip.bonusAmount),
                    ),
                  ),
                  pw.SizedBox(width: 14),
                  pw.Expanded(
                    child: _sectionTable(
                      title: 'DEDUCTIONS',
                      headerColor: const PdfColor.fromInt(0xFF991B1B),
                      rows: [
                        ('Professional Tax (PT)', _rs(slip.ptDeduction)),
                        ('Provident Fund (PF)', _rs(slip.pfDeduction)),
                        (
                          'Unpaid Leave (${slip.unpaidLeaveDays}d)',
                          _rs(slip.unpaidLeaveDeduction),
                        ),
                        if (slip.absentDeduction > 0 || slip.absentDays > 0)
                          (
                            'Absent / Unpunched (${slip.absentDays}d)',
                            _rs(slip.absentDeduction),
                          ),
                        ...slip.otherDeductions.map(
                          (item) => (item.name, _rs(item.amount)),
                        ),
                      ],
                      totalLabel: 'Total Deductions',
                      totalValue: _rs(slip.totalDeductions),
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 18),

              // Net salary banner
              pw.Container(
                padding: const pw.EdgeInsets.all(16),
                decoration: pw.BoxDecoration(
                  color: _greenLight,
                  borderRadius: pw.BorderRadius.circular(10),
                  border: pw.Border.all(color: _green, width: 1.4),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'NET SALARY PAYABLE',
                          style: pw.TextStyle(
                            color: _green,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 11,
                          ),
                        ),
                        pw.SizedBox(height: 3),
                        pw.Text(
                          'Gross + Bonus (${_rs(slip.grossSalary + slip.bonusAmount)}) - Deductions (${_rs(slip.totalDeductions)})',
                          style: const pw.TextStyle(
                            color: _slate,
                            fontSize: 9,
                          ),
                        ),
                      ],
                    ),
                    pw.Text(
                      _rs(slip.netSalary),
                      style: pw.TextStyle(
                        color: _navy,
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 20,
                      ),
                    ),
                  ],
                ),
              ),
              pw.Spacer(),

              // Footer
              pw.Divider(color: _border),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'Generated by Attendence Mark Payroll Engine',
                    style: const pw.TextStyle(color: _slate, fontSize: 8.5),
                  ),
                  pw.Text(
                    'System-generated salary statement',
                    style: const pw.TextStyle(color: _slate, fontSize: 8.5),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  /// Generates a multi-employee monthly attendance & payroll summary PDF for Admin export.
  Future<Uint8List> generateAttendanceReportPdf({
    required CompanySettings settings,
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
    final doc = pw.Document();
    final monthLabel = DateFormat('MMMM yyyy').format(DateTime(year, month, 1));

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              color: _navy,
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      settings.companyName,
                      style: pw.TextStyle(
                        color: PdfColors.white,
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    pw.Text(
                      'Monthly Attendance & Salary Report - $monthLabel',
                      style: const pw.TextStyle(
                        color: PdfColors.grey300,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
                pw.Text(
                  'Generated: ${DateFormat('dd MMM yyyy').format(DateTime.now())}',
                  style: const pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 9,
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 14),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              color: PdfColors.white,
              fontWeight: pw.FontWeight.bold,
              fontSize: 9,
            ),
            headerDecoration: const pw.BoxDecoration(color: _navy),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 6,
              vertical: 6,
            ),
            headers: const [
              'ID',
              'Employee',
              'Department',
              'Present',
              'Absent',
              'Paid L.',
              'Unpaid L.',
              'Hours',
              'Gross',
              'PT',
              'PF',
              'Net Pay',
            ],
            data: rows
                .map(
                  (r) => [
                    r.employee.employeeCode,
                    r.employee.fullName,
                    r.employee.department,
                    '${r.stats.presentDays}',
                    '${r.stats.absentDays}',
                    '${r.stats.paidLeaveDays}',
                    '${r.stats.unpaidLeaveDays}',
                    _formatHours(r.stats.totalWorkingSeconds),
                    _rs(r.slip.grossSalary),
                    _rs(r.slip.ptDeduction),
                    _rs(r.slip.pfDeduction),
                    _rs(r.slip.netSalary),
                  ],
                )
                .toList(),
          ),
        ],
      ),
    );

    return doc.save();
  }

  /// Saves PDF bytes to the application documents directory and returns the file path.
  Future<File> savePdfToDevice({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final dir = await getApplicationDocumentsDirectory();
    final slipsDir = Directory(p.join(dir.path, 'attendence_mark_docs'));
    if (!await slipsDir.exists()) {
      await slipsDir.create(recursive: true);
    }
    final file = File(p.join(slipsDir.path, fileName));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// Shares a salary slip PDF (usable directly with WhatsApp or any share target).
  Future<void> shareSlipPdf({
    required CompanySettings settings,
    required Employee employee,
    required SalarySlip slip,
  }) async {
    final bytes = await generateSalarySlipPdf(
      settings: settings,
      employee: employee,
      slip: slip,
    );
    final monthStr = DateFormat('yyyy_MM').format(DateTime(slip.year, slip.month));
    final file = await savePdfToDevice(
      bytes: bytes,
      fileName: 'SalarySlip_${employee.employeeCode}_$monthStr.pdf',
    );
    final monthLabel = DateFormat('MMMM yyyy').format(
      DateTime(slip.year, slip.month, 1),
    );
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/pdf')],
      subject: '${settings.companyName} - Salary Slip ($monthLabel)',
      text:
          'Salary Slip for ${employee.fullName} (${employee.employeeCode}) - $monthLabel\nNet Payable: ${_rs(slip.netSalary)}',
    );
  }

  pw.Widget _kvRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 4),
      child: pw.Row(
        children: [
          pw.SizedBox(
            width: 92,
            child: pw.Text(
              '$label:',
              style: pw.TextStyle(
                color: _slate,
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
          pw.Expanded(
            child: pw.Text(
              value,
              style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.black),
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _statPill(String label, String value) {
    return pw.Column(
      children: [
        pw.Text(
          value,
          style: pw.TextStyle(
            fontSize: 12,
            fontWeight: pw.FontWeight.bold,
            color: _navy,
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          label,
          style: const pw.TextStyle(fontSize: 8.5, color: _slate),
        ),
      ],
    );
  }

  pw.Widget _sectionTable({
    required String title,
    required PdfColor headerColor,
    required List<(String, String)> rows,
    required String totalLabel,
    required String totalValue,
  }) {
    return pw.Container(
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _border),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        children: [
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: pw.BoxDecoration(
              color: headerColor,
              borderRadius: const pw.BorderRadius.vertical(
                top: pw.Radius.circular(7),
              ),
            ),
            child: pw.Text(
              title,
              style: pw.TextStyle(
                color: PdfColors.white,
                fontWeight: pw.FontWeight.bold,
                fontSize: 9.5,
              ),
            ),
          ),
          ...rows.map(
            (r) => pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 6,
              ),
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  bottom: pw.BorderSide(color: _border, width: 0.5),
                ),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                    child: pw.Text(
                      r.$1,
                      style: const pw.TextStyle(fontSize: 9.5),
                    ),
                  ),
                  pw.Text(
                    r.$2,
                    style: pw.TextStyle(
                      fontSize: 9.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
          pw.Container(
            color: _navyLight,
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  totalLabel,
                  style: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold,
                    fontSize: 10,
                    color: _navy,
                  ),
                ),
                pw.Text(
                  totalValue,
                  style: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold,
                    fontSize: 10,
                    color: _navy,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
