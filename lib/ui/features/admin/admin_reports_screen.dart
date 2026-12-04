import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../../app_services.dart';
import '../../../domain/models/company_settings.dart';
import '../../../domain/models/employee.dart';
import '../../../domain/models/leave_request.dart';
import '../../../domain/models/salary_slip.dart';
import '../../../domain/use_cases/attendance_calculator.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';

/// Reports & Analytics dashboard with Excel (.xlsx) and PDF export.
class AdminReportsScreen extends StatefulWidget {
  const AdminReportsScreen({
    super.key,
    required this.services,
    required this.admin,
  });

  final AppServices services;
  final Employee admin;

  @override
  State<AdminReportsScreen> createState() => _AdminReportsScreenState();
}

class _AdminReportsScreenState extends State<AdminReportsScreen> {
  int _year = DateTime.now().year;
  int _month = DateTime.now().month;
  bool _loading = true;
  CompanySettings? _settings;
  List<({Employee employee, MonthlyAttendanceStats stats, SalarySlip slip})>
      _rows = const [];
  List<LeaveRequest> _leaves = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final settings = await widget.services.companyRepository.getSettings();
    final emps = await widget.services.employeeRepository.getEmployees(
      actor: widget.admin,
      includeInactive: false,
    );
    final rows = <({
      Employee employee,
      MonthlyAttendanceStats stats,
      SalarySlip slip,
    })>[];
    for (final emp in emps) {
      final stats = await widget.services.attendanceRepository.getMonthlyStats(
        actor: widget.admin,
        employeeId: emp.id,
        year: _year,
        month: _month,
      );
      final slip = await widget.services.salaryRepository.estimateMonthlySalary(
        actor: widget.admin,
        employeeId: emp.id,
        year: _year,
        month: _month,
      );
      rows.add((employee: emp, stats: stats, slip: slip));
    }
    final leaves = await widget.services.leaveRepository.getAllLeaves(
      actor: widget.admin,
    );
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _rows = rows;
      _leaves = leaves;
      _loading = false;
    });
  }

  Future<void> _exportExcel() async {
    try {
      final file = await widget.services.excelService.exportAndShareMonthlyExcel(
        year: _year,
        month: _month,
        rows: _rows,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Excel exported: ${file.path}'),
            backgroundColor: AppTheme.presentGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Excel export failed: $e')),
        );
      }
    }
  }

  Future<void> _exportPdf() async {
    if (_settings == null) return;
    final bytes = await widget.services.pdfService.generateAttendanceReportPdf(
      settings: _settings!,
      year: _year,
      month: _month,
      rows: _rows,
    );
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }

  @override
  Widget build(BuildContext context) {
    final totalPayable = _rows.fold(0.0, (s, r) => s + r.slip.netSalary);
    final totalPf = _rows.fold(0.0, (s, r) => s + r.slip.pfDeduction);
    final totalPt = _rows.fold(0.0, (s, r) => s + r.slip.ptDeduction);
    final maxSeconds = _rows.fold<int>(
      1,
      (m, r) => r.stats.totalWorkingSeconds > m ? r.stats.totalWorkingSeconds : m,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reports & Analytics'),
        actions: [
          IconButton(
            tooltip: 'Export Excel (.xlsx)',
            onPressed: _rows.isEmpty ? null : _exportExcel,
            icon: const Icon(Icons.table_chart_outlined),
          ),
          IconButton(
            tooltip: 'Export PDF',
            onPressed: _rows.isEmpty ? null : _exportPdf,
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          onPressed: () {
                            final prev = DateTime(_year, _month - 1, 1);
                            _year = prev.year;
                            _month = prev.month;
                            _load();
                          },
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Text(
                          AppFormatters.monthYear(_year, _month),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        IconButton(
                          onPressed: () {
                            final next = DateTime(_year, _month + 1, 1);
                            _year = next.year;
                            _month = next.month;
                            _load();
                          },
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.greenDark,
                        ),
                        onPressed: _rows.isEmpty ? null : _exportExcel,
                        icon: const Icon(Icons.download),
                        label: const Text('Export Excel'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _rows.isEmpty ? null : _exportPdf,
                        icon: const Icon(Icons.picture_as_pdf),
                        label: const Text('Export PDF'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Monthly Salary & Statutory Summary',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _kv('Total Salary Payable', AppFormatters.currency(totalPayable)),
                        _kv('Total PF Deductions', AppFormatters.currency(totalPf)),
                        _kv('Total PT Deductions', AppFormatters.currency(totalPt)),
                        _kv(
                          'Late Arrival Policy',
                          _settings?.fixedOfficeTimingEnabled == true
                              ? 'Enabled (${_settings!.officeStartMinutes! ~/ 60}:${(_settings!.officeStartMinutes! % 60).toString().padLeft(2, '0')})'
                              : 'Flexible (No fixed timing)',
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
                          'Employee-wise Working Hours & Attendance',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ..._rows.map((r) {
                          final ratio =
                              r.stats.totalWorkingSeconds / maxSeconds;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      '${r.employee.fullName} (${r.employee.employeeCode})',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      AppFormatters.hoursMinutes(
                                        r.stats.totalWorkingSeconds,
                                      ),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: AppTheme.navyPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                LinearProgressIndicator(
                                  value: ratio.clamp(0.0, 1.0),
                                  minHeight: 8,
                                  borderRadius: BorderRadius.circular(6),
                                  color: AppTheme.greenAccent,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Present: ${r.stats.presentDays}d • Absent: ${r.stats.absentDays}d • Paid L: ${r.stats.paidLeaveDays}d • Unpaid L: ${r.stats.unpaidLeaveDays}d${_settings?.fixedOfficeTimingEnabled == true ? ' • Late: ${r.stats.lateDays}d' : ''} • Net: ${AppFormatters.currency(r.slip.netSalary, showDecimals: false)}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Colors.grey,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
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
                          'Leave Report Summary',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        _kv(
                          'Approved Requests',
                          '${_leaves.where((l) => l.status == LeaveStatus.approved).length}',
                        ),
                        _kv(
                          'Pending Requests',
                          '${_leaves.where((l) => l.status == LeaveStatus.pending).length}',
                        ),
                        _kv(
                          'Rejected Requests',
                          '${_leaves.where((l) => l.status == LeaveStatus.rejected).length}',
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _kv(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}
