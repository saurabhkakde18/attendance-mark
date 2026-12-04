import 'package:flutter/material.dart';

import '../../../app_services.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/status_badge.dart';
import '../../core/widgets/sync_status_pill.dart';
import '../admin/admin_dashboard_screen.dart';
import '../auth/auth_view_model.dart';
import 'home_view_model.dart';

/// Employee Dashboard with live working timer, prominent Mark IN/OUT button, and monthly KPIs.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.services,
    required this.authViewModel,
    required this.onNavigateTab,
  });

  final AppServices services;
  final AuthViewModel authViewModel;
  final ValueChanged<int> onNavigateTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final HomeViewModel _viewModel;

  @override
  void initState() {
    super.initState();
    _viewModel = HomeViewModel(
      services: widget.services,
      employee: widget.authViewModel.currentUser!,
    )..load();
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  Future<void> _handlePunch() async {
    final err = await _viewModel.togglePunch();
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), backgroundColor: AppTheme.absentRed),
      );
    } else {
      final msg = _viewModel.isCheckedIn
          ? 'Checked IN! Live timer started.'
          : 'Checked OUT! Working hours saved.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: AppTheme.presentGreen),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.authViewModel.currentUser!;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Attendence Mark',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            Text(
              'Hi, ${user.fullName} (${user.employeeCode})',
              style: TextStyle(
                fontSize: 12,
                color: Colors.white.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: SyncStatusPill(syncService: widget.services.syncService),
          ),
          if (user.isAdmin)
            IconButton(
              tooltip: 'Open Admin Panel',
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AdminDashboardScreen(
                      services: widget.services,
                      admin: user,
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.admin_panel_settings),
            ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _viewModel,
        builder: (context, _) {
          if (_viewModel.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          final stats = _viewModel.currentMonthStats;
          final estSalary = _viewModel.estimatedCurrentSalary;
          final lastSalary = _viewModel.lastMonthSalary;
          final checkedIn = _viewModel.isCheckedIn;
          final firstIn = _viewModel.openSession?.inTime ??
              (_viewModel.todaySessions.isNotEmpty
                  ? _viewModel.todaySessions.first.inTime
                  : null);

          return RefreshIndicator(
            onRefresh: _viewModel.load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_viewModel.isForgottenOutAlert) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.holidayOrange.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.holidayOrange),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.notifications_active_outlined,
                          color: AppTheme.holidayOrange,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Your current session has been open for over ${_viewModel.settings?.outReminderHours ?? 10} hours. Remember to Mark OUT when done.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                // Hero Attendance Card + Live Timer + Mark IN/OUT Button
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppTheme.navyPrimary, AppTheme.navySecondary],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.navyPrimary.withValues(alpha: 0.25),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              AppFormatters.shortDate(DateTime.now()),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.8),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          StatusBadge.forDayStatus(_viewModel.todayStatus),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Center(
                        child: Column(
                          children: [
                            Text(
                              checkedIn
                                  ? 'LIVE WORKING TIMER'
                                  : "TODAY'S TOTAL WORKING HOURS",
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.72),
                                fontSize: 11,
                                letterSpacing: 1.2,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              AppFormatters.timerHms(
                                checkedIn
                                    ? _viewModel.liveSessionSeconds
                                    : _viewModel.totalTodaySeconds,
                              ),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 40,
                                fontWeight: FontWeight.w800,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 14,
                              runSpacing: 4,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.login,
                                      size: 15,
                                      color: Colors.white.withValues(alpha: 0.8),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      firstIn != null
                                          ? 'IN: ${AppFormatters.time12h(firstIn)}'
                                          : 'Not punched IN yet',
                                      style: TextStyle(
                                        color: Colors.white.withValues(alpha: 0.88),
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.timelapse,
                                      size: 15,
                                      color: Colors.white.withValues(alpha: 0.8),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Today: ${AppFormatters.hoursMinutes(_viewModel.totalTodaySeconds)}',
                                      style: TextStyle(
                                        color: Colors.white.withValues(alpha: 0.88),
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.calendar_view_month,
                                      size: 15,
                                      color: Colors.white.withValues(alpha: 0.8),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Month: ${AppFormatters.hoursMinutes(_viewModel.totalMonthSeconds)}',
                                      style: TextStyle(
                                        color: Colors.white.withValues(alpha: 0.88),
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        height: 56,
                        child: ElevatedButton.icon(
                          key: const Key('home_punch_button'),
                          onPressed: _viewModel.isPunching ? null : _handlePunch,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: checkedIn
                                ? AppTheme.absentRed
                                : AppTheme.greenAccent,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            elevation: 0,
                          ),
                          icon: _viewModel.isPunching
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  checkedIn
                                      ? Icons.logout_rounded
                                      : Icons.login_rounded,
                                  size: 24,
                                ),
                          label: Text(
                            checkedIn ? 'MARK OUT' : 'MARK IN',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                      ),
                      if (_viewModel.todaySessions.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Center(
                          child: Text(
                            '${_viewModel.todaySessions.length} session(s) recorded today • Flexible timing enabled',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.72),
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                if (user.isAdmin)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Card(
                      color: AppTheme.greenAccent.withValues(alpha: 0.1),
                      child: ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: AppTheme.navyPrimary,
                          child: Icon(
                            Icons.admin_panel_settings,
                            color: Colors.white,
                          ),
                        ),
                        title: const Text(
                          'Admin Control Center',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: const Text(
                          'Manage employees, edit salaries, approve leaves, export reports',
                        ),
                        trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AdminDashboardScreen(
                                services: widget.services,
                                admin: user,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),

                Text(
                  'This Month Overview',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.28,
                  children: [
                    MetricCard(
                      title: 'Present Days',
                      value: '${stats?.presentDays ?? 0} days',
                      subtitle: 'This month',
                      icon: Icons.check_circle_outline,
                      accentColor: AppTheme.presentGreen,
                    ),
                    MetricCard(
                      title: 'Month Hours Done',
                      value: AppFormatters.hoursMinutes(
                        _viewModel.totalMonthSeconds,
                      ),
                      subtitle: AppFormatters.monthYear(
                        DateTime.now().year,
                        DateTime.now().month,
                      ),
                      icon: Icons.schedule_outlined,
                      accentColor: AppTheme.navySecondary,
                    ),
                    MetricCard(
                      title: 'Absent Days',
                      value: '${stats?.absentDays ?? 0} days',
                      subtitle: 'This month',
                      icon: Icons.event_busy_outlined,
                      accentColor: AppTheme.absentRed,
                    ),
                    MetricCard(
                      title: 'Unpaid Leaves',
                      value: '${stats?.unpaidLeaveDays ?? 0} days',
                      subtitle: 'Beyond paid quota',
                      icon: Icons.money_off_csred_outlined,
                      accentColor: AppTheme.holidayOrange,
                    ),
                    MetricCard(
                      title: 'Paid Leaves Used',
                      value: '${stats?.paidLeaveDays ?? 0} days',
                      subtitle:
                          'of ${_viewModel.settings?.paidLeavesPerMonth ?? 4} allowed',
                      icon: Icons.beach_access_outlined,
                      accentColor: AppTheme.paidLeaveBlue,
                    ),
                    MetricCard(
                      title: 'Remaining Paid Leaves',
                      value: '${_viewModel.remainingPaidLeaves} days',
                      subtitle: 'Monthly quota',
                      icon: Icons.event_available_outlined,
                      accentColor: AppTheme.greenDark,
                    ),
                    MetricCard(
                      title: 'Est. Monthly Salary',
                      value: AppFormatters.currency(
                        estSalary?.netSalary ?? 0,
                        showDecimals: false,
                      ),
                      subtitle: 'Net estimate',
                      icon: Icons.trending_up_outlined,
                      accentColor: AppTheme.navyPrimary,
                    ),
                    MetricCard(
                      title: 'Last Month Salary',
                      value: lastSalary != null
                          ? AppFormatters.currency(
                              lastSalary.netSalary,
                              showDecimals: false,
                            )
                          : 'No slip',
                      subtitle: lastSalary != null
                          ? AppFormatters.monthYear(
                              lastSalary.year,
                              lastSalary.month,
                            )
                          : 'Pending',
                      icon: Icons.receipt_long_outlined,
                      accentColor: AppTheme.holidayOrange,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => widget.onNavigateTab(2),
                        icon: const Icon(Icons.calendar_month),
                        label: const Text('Calendar'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => widget.onNavigateTab(3),
                        icon: const Icon(Icons.picture_as_pdf_outlined),
                        label: const Text('Salary Slips'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
