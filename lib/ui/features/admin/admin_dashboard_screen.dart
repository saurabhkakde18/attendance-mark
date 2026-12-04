import 'package:flutter/material.dart';

import '../../../app_services.dart';
import '../../../domain/models/employee.dart';
import '../../../domain/models/leave_request.dart';
import '../../../domain/use_cases/attendance_calculator.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/status_badge.dart';
import 'admin_attendance_screen.dart';
import 'admin_employees_screen.dart';
import 'admin_leaves_screen.dart';
import 'admin_reports_screen.dart';
import 'admin_salary_screen.dart';
import 'admin_settings_screen.dart';

/// Central Admin Control Center with live workforce stats and management modules.
class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({
    super.key,
    required this.services,
    required this.admin,
  });

  final AppServices services;
  final Employee admin;

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  bool _loading = true;
  int _activeEmployees = 0;
  int _checkedInToday = 0;
  int _pendingLeaves = 0;
  double _monthlyPayrollExpense = 0;

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  Future<void> _loadSummary() async {
    setState(() => _loading = true);
    try {
      final now = DateTime.now();
      final todayKey = AttendanceCalculator.toDateKey(now);
      final employees = await widget.services.employeeRepository.getEmployees(
        actor: widget.admin,
        includeInactive: false,
      );
      final todaySessions =
          await widget.services.attendanceRepository.getAllSessionsForDate(
        actor: widget.admin,
        dateKey: todayKey,
      );
      final pending = await widget.services.leaveRepository.getAllLeaves(
        actor: widget.admin,
        statusFilter: LeaveStatus.pending,
      );

      var totalPayroll = 0.0;
      for (final emp in employees) {
        final est = await widget.services.salaryRepository.estimateMonthlySalary(
          actor: widget.admin,
          employeeId: emp.id,
          year: now.year,
          month: now.month,
        );
        totalPayroll += est.netSalary;
      }

      if (!mounted) return;
      setState(() {
        _activeEmployees = employees.length;
        _checkedInToday =
            todaySessions.where((s) => s.isOpen).map((s) => s.employeeId).toSet().length;
        _pendingLeaves = pending.length;
        _monthlyPayrollExpense = totalPayroll;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _push(Widget page) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => page),
    );
    await _loadSummary();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Panel'),
        actions: [
          IconButton(
            onPressed: _loadSummary,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadSummary,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.28,
                    children: [
                      MetricCard(
                        title: 'Active Employees',
                        value: '$_activeEmployees',
                        icon: Icons.groups_outlined,
                        accentColor: AppTheme.navyPrimary,
                      ),
                      MetricCard(
                        title: 'Currently IN',
                        value: '$_checkedInToday',
                        icon: Icons.login,
                        accentColor: AppTheme.presentGreen,
                      ),
                      MetricCard(
                        title: 'Pending Leaves',
                        value: '$_pendingLeaves',
                        icon: Icons.pending_actions_outlined,
                        accentColor: AppTheme.holidayOrange,
                      ),
                      MetricCard(
                        title: 'Est. Monthly Payroll',
                        value: AppFormatters.currency(
                          _monthlyPayrollExpense,
                          showDecimals: false,
                        ),
                        icon: Icons.account_balance_outlined,
                        accentColor: AppTheme.paidLeaveBlue,
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Administration Modules',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  _moduleTile(
                    icon: Icons.people_alt_outlined,
                    color: AppTheme.navyPrimary,
                    title: 'Employee Directory',
                    subtitle: 'Add, edit, search, filter, deactivate or delete staff',
                    onTap: () => _push(
                      AdminEmployeesScreen(
                        services: widget.services,
                        admin: widget.admin,
                      ),
                    ),
                  ),
                  _moduleTile(
                    icon: Icons.edit_calendar_outlined,
                    color: AppTheme.presentGreen,
                    title: 'Attendance & Manual Corrections',
                    subtitle: 'Daily/weekly/monthly view & audited punch edits',
                    onTap: () => _push(
                      AdminAttendanceScreen(
                        services: widget.services,
                        admin: widget.admin,
                      ),
                    ),
                  ),
                  _moduleTile(
                    icon: Icons.event_note_outlined,
                    color: AppTheme.paidLeaveBlue,
                    title: 'Leave Approvals & Policy',
                    subtitle: 'Approve/reject requests & configure paid leave quota',
                    onTap: () => _push(
                      AdminLeavesScreen(
                        services: widget.services,
                        admin: widget.admin,
                      ),
                    ),
                  ),
                  _moduleTile(
                    icon: Icons.payments_outlined,
                    color: AppTheme.greenDark,
                    title: 'Salary Structures & Slips',
                    subtitle: 'Edit components, PT, PF, bonus & batch generate slips',
                    onTap: () => _push(
                      AdminSalaryScreen(
                        services: widget.services,
                        admin: widget.admin,
                      ),
                    ),
                  ),
                  _moduleTile(
                    icon: Icons.bar_chart_outlined,
                    color: AppTheme.holidayOrange,
                    title: 'Reports, Analytics & Export',
                    subtitle: 'Hours, leaves, payroll expense, Excel (.xlsx) & PDF',
                    onTap: () => _push(
                      AdminReportsScreen(
                        services: widget.services,
                        admin: widget.admin,
                      ),
                    ),
                  ),
                  _moduleTile(
                    icon: Icons.settings_suggest_outlined,
                    color: AppTheme.navySecondary,
                    title: 'Company, Holidays & Audit Logs',
                    subtitle: 'Logo, weekly offs, holidays, sync URL & audit trail',
                    onTap: () => _push(
                      AdminSettingsScreen(
                        services: widget.services,
                        admin: widget.admin,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _moduleTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: color),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
