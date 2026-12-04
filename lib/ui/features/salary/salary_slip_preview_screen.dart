import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../../app_services.dart';
import '../../../domain/models/company_settings.dart';
import '../../../domain/models/employee.dart';
import '../../../domain/models/salary_slip.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';

/// Displays an interactive Salary Slip preview with PDF print/download and WhatsApp share.
class SalarySlipPreviewScreen extends StatelessWidget {
  const SalarySlipPreviewScreen({
    super.key,
    required this.services,
    required this.settings,
    required this.employee,
    required this.slip,
  });

  final AppServices services;
  final CompanySettings settings;
  final Employee employee;
  final SalarySlip slip;

  Future<void> _downloadPdf(BuildContext context) async {
    final bytes = await services.pdfService.generateSalarySlipPdf(
      settings: settings,
      employee: employee,
      slip: slip,
    );
    final monthStr =
        '${slip.year}_${slip.month.toString().padLeft(2, '0')}';
    final fileName = 'SalarySlip_${employee.employeeCode}_$monthStr.pdf';
    final file = await services.pdfService.savePdfToDevice(
      bytes: bytes,
      fileName: fileName,
    );
    final uploaded = await services.syncService.tryBestEffortBucketUpload(
      objectPath: 'salary-slips/$fileName',
      bytes: bytes,
      contentType: 'application/pdf',
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            uploaded != null
                ? 'PDF saved & uploaded to Supabase bucket: $uploaded'
                : 'PDF saved: ${file.path}',
          ),
          backgroundColor: AppTheme.presentGreen,
        ),
      );
    }
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }

  Future<void> _shareWhatsApp(BuildContext context) async {
    try {
      await services.pdfService.shareSlipPdf(
        settings: settings,
        employee: employee,
        slip: slip,
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Share error: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final monthLabel = AppFormatters.monthYear(slip.year, slip.month);

    return Scaffold(
      appBar: AppBar(
        title: Text('Salary Slip • $monthLabel'),
        actions: [
          IconButton(
            tooltip: 'Download / Print PDF',
            onPressed: () => _downloadPdf(context),
            icon: const Icon(Icons.download_outlined),
          ),
          IconButton(
            tooltip: 'Share on WhatsApp / Apps',
            onPressed: () => _shareWhatsApp(context),
            icon: const Icon(Icons.share_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppTheme.navyPrimary,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  settings.companyName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (settings.companyAddress.isNotEmpty)
                  Text(
                    settings.companyAddress,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.75),
                      fontSize: 12,
                    ),
                  ),
                const Divider(color: Colors.white24, height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          employee.fullName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        Text(
                          '${employee.employeeCode} • ${employee.designation}',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.8),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    Chip(
                      backgroundColor: AppTheme.greenAccent,
                      label: Text(
                        monthLabel,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _miniStat('Present', '${slip.presentDays}d'),
                  _miniStat('Absent', '${slip.absentDays}d'),
                  _miniStat('Paid L.', '${slip.paidLeaveDays}d'),
                  _miniStat('Unpaid', '${slip.unpaidLeaveDays}d'),
                  _miniStat(
                    'Hours',
                    AppFormatters.hoursMinutes(slip.totalWorkingSeconds),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Earnings',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.navyPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _line('Basic Salary', slip.basicSalary),
                  _line('HRA', slip.hra),
                  _line('Other Allowances', slip.otherAllowances),
                  ...slip.customEarnings.map((e) => _line(e.name, e.amount)),
                  _line('Bonus', slip.bonusAmount),
                  const Divider(),
                  _line('Gross Salary (+ Bonus)', slip.grossSalary + slip.bonusAmount, bold: true),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Deductions',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.absentRed,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _line('Professional Tax (PT)', slip.ptDeduction),
                  _line('Provident Fund (PF)', slip.pfDeduction),
                  _line(
                    'Unpaid Leave (${slip.unpaidLeaveDays}d / ${slip.payableDays}d)',
                    slip.unpaidLeaveDeduction,
                  ),
                  if (slip.absentDeduction > 0 || slip.absentDays > 0)
                    _line(
                      'Absent / Unpunched (${slip.absentDays}d)',
                      slip.absentDeduction,
                    ),
                  ...slip.otherDeductions.map((e) => _line(e.name, e.amount)),
                  const Divider(),
                  _line('Total Deductions', slip.totalDeductions, bold: true),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppTheme.presentGreen.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.presentGreen),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'NET PAYABLE',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: AppTheme.greenDark,
                  ),
                ),
                Text(
                  AppFormatters.currency(slip.netSalary),
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 22,
                    color: AppTheme.navyPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _downloadPdf(context),
                  icon: const Icon(Icons.picture_as_pdf),
                  label: const Text('Download PDF'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF128C7E),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => _shareWhatsApp(context),
                  icon: const Icon(Icons.share),
                  label: const Text('Share WhatsApp'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniStat(String label, String value) {
    return Column(
      children: [
        Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
      ],
    );
  }

  Widget _line(String label, double amount, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            AppFormatters.currency(amount),
            style: TextStyle(
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
