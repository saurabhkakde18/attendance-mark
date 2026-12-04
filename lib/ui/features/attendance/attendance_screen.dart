import 'package:flutter/material.dart';

import '../../../app_services.dart';
import '../../../domain/models/daily_attendance_summary.dart';
import '../../../domain/models/employee.dart';
import '../../../domain/models/leave_request.dart';
import '../../../domain/use_cases/attendance_calculator.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/status_badge.dart';
import 'apply_leave_sheet.dart';
import 'attendance_view_model.dart';

/// Displays today's multi-session IN/OUT punches, full history, and leave requests.
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({
    super.key,
    required this.services,
    required this.employee,
  });

  final AppServices services;
  final Employee employee;

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen>
    with SingleTickerProviderStateMixin {
  late final AttendanceViewModel _viewModel;
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _viewModel = AttendanceViewModel(
      services: widget.services,
      employee: widget.employee,
    )..load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Attendance & Leaves'),
        bottom: TabBar(
          controller: _tabController,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: AppTheme.greenAccent,
          tabs: const [
            Tab(text: 'Punches & History'),
            Tab(text: 'Leave Requests'),
          ],
        ),
      ),
      body: ListenableBuilder(
        listenable: _viewModel,
        builder: (context, _) {
          if (_viewModel.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          return TabBarView(
            controller: _tabController,
            children: [
              _buildPunchesTab(context),
              _buildLeavesTab(context),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPunchesTab(BuildContext context) {
    final todayTotal = _viewModel.todaySessions.fold<int>(
      0,
      (sum, s) => sum + s.effectiveDurationSeconds(),
    );
    final checkedIn = _viewModel.openSession != null;

    return RefreshIndicator(
      onRefresh: _viewModel.load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          "Today's Sessions",
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Total: ${AppFormatters.hoursMinutes(todayTotal)}',
                        style: const TextStyle(
                          color: AppTheme.greenDark,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_viewModel.todaySessions.isEmpty)
                    const Text('No IN/OUT punches recorded today yet.')
                  else
                    ..._viewModel.todaySessions.asMap().entries.map((entry) {
                      final idx = entry.key + 1;
                      final s = entry.value;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: (s.isOpen
                                  ? AppTheme.presentGreen
                                  : AppTheme.navyPrimary)
                              .withValues(alpha: 0.14),
                          child: Text(
                            '#$idx',
                            style: TextStyle(
                              color: s.isOpen
                                  ? AppTheme.presentGreen
                                  : AppTheme.navyPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        title: Text(
                          'IN: ${AppFormatters.time12h(s.inTime)}  •  OUT: ${s.outTime != null ? AppFormatters.time12h(s.outTime!) : 'Active'}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          s.isManualCorrection
                              ? 'Edited by Admin: ${s.notes ?? ''}'
                              : 'Duration: ${AppFormatters.hoursMinutes(s.effectiveDurationSeconds())}',
                        ),
                      );
                    }),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        final err = await _viewModel.punchToggle();
                        if (err != null && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(err),
                              backgroundColor: AppTheme.absentRed,
                            ),
                          );
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: checkedIn
                            ? AppTheme.absentRed
                            : AppTheme.greenAccent,
                      ),
                      icon: Icon(checkedIn ? Icons.logout : Icons.login),
                      label: Text(
                        checkedIn ? 'Mark OUT Now' : 'Mark IN (New Session)',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (widget.employee.isAdmin) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Correct Past / Absent Day',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Missed punching yesterday or need to change an Absent day to Present for salary?',
                      style: TextStyle(fontSize: 12.5, color: Colors.grey),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _quickMarkDate(
                              DateTime.now().subtract(const Duration(days: 1)),
                            ),
                            icon: const Icon(Icons.check_circle_outline, size: 18),
                            label: const Text('Mark Yesterday Present'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          onPressed: _openPickAndEditDate,
                          icon: const Icon(Icons.edit_calendar, size: 18),
                          label: const Text('Pick Date'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          TextField(
            decoration: const InputDecoration(
              hintText: 'Search attendance history by date (YYYY-MM-DD)...',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: _viewModel.setSearchQuery,
          ),
          const SizedBox(height: 12),
          const Text(
            'Attendance History',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (_viewModel.filteredHistory.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: Text('No attendance records found.')),
              ),
            )
          else
            ..._viewModel.filteredHistory.map((s) {
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(
                    s.isOpen ? Icons.timelapse : Icons.check_circle,
                    color: s.isOpen
                        ? AppTheme.holidayOrange
                        : AppTheme.presentGreen,
                  ),
                  title: Text(
                    '${AppFormatters.shortDate(s.inTime)} (${s.workDate})',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'IN ${AppFormatters.time12h(s.inTime)} → ${s.outTime != null ? AppFormatters.time12h(s.outTime!) : 'Working'}${s.isManualCorrection ? ' • Admin Edited' : ''}',
                  ),
                  trailing: Text(
                    AppFormatters.hoursMinutes(s.effectiveDurationSeconds()),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Future<void> _quickMarkDate(DateTime date) async {
    final key = AttendanceCalculator.toDateKey(date);
    await widget.services.attendanceRepository.adminSetDayOverride(
      actor: widget.employee,
      employeeId: widget.employee.id,
      dateKey: key,
      overrideStatus: DayAttendanceStatus.present.value,
      reason: 'Marked Present from Attendance screen',
    );
    widget.services.notifyDataChanged();
    await _viewModel.load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${AppFormatters.shortDate(date)} marked Present. Salary recalculated.',
          ),
          backgroundColor: AppTheme.presentGreen,
        ),
      );
    }
  }

  Future<void> _openPickAndEditDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now().subtract(const Duration(days: 1)),
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
    );
    if (picked == null || !mounted) return;
    var selected = DayAttendanceStatus.present;
    final reasonCtrl = TextEditingController(text: 'Manual day correction');

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: Text('Set Status • ${AppFormatters.shortDate(picked)}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<DayAttendanceStatus>(
                initialValue: selected,
                decoration: const InputDecoration(labelText: 'Day Status'),
                items: const [
                  DayAttendanceStatus.present,
                  DayAttendanceStatus.absent,
                  DayAttendanceStatus.paidLeave,
                  DayAttendanceStatus.unpaidLeave,
                ]
                    .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDlgState(() => selected = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(labelText: 'Reason'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                await widget.services.attendanceRepository.adminSetDayOverride(
                  actor: widget.employee,
                  employeeId: widget.employee.id,
                  dateKey: AttendanceCalculator.toDateKey(picked),
                  overrideStatus: selected.value,
                  reason: reasonCtrl.text.trim().isEmpty
                      ? 'Manual correction'
                      : reasonCtrl.text.trim(),
                );
                widget.services.notifyDataChanged();
                if (context.mounted) Navigator.pop(context, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await _viewModel.load();
    }
  }

  Widget _buildLeavesTab(BuildContext context) {
    final allowed = _viewModel.settings?.paidLeavesPerMonth ?? 4;
    return RefreshIndicator(
      onRefresh: _viewModel.load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Monthly Leave Quota',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Used: ${_viewModel.usedPaidLeaves} day(s)  •  Remaining: ${_viewModel.remainingPaidLeaves} / $allowed paid days',
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Leaves beyond monthly paid allowance are treated as unpaid with salary deduction.',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: () {
                      showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => ApplyLeaveSheet(
                          remainingPaidLeaves: _viewModel.remainingPaidLeaves,
                          onSubmit: _viewModel.applyLeave,
                        ),
                      );
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('Apply'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (_viewModel.leaves.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('No leave requests yet.')),
              ),
            )
          else
            ..._viewModel.leaves.map((leave) {
              final color = switch (leave.status) {
                LeaveStatus.approved => AppTheme.presentGreen,
                LeaveStatus.rejected => AppTheme.absentRed,
                LeaveStatus.pending => AppTheme.holidayOrange,
              };
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${AppFormatters.shortDate(leave.startDate)} → ${AppFormatters.shortDate(leave.endDate)}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          StatusBadge(label: leave.status.label, color: color),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(leave.reason),
                      const SizedBox(height: 8),
                      Text(
                        'Total: ${leave.totalDays}d  •  Paid: ${leave.paidDays}d  •  Unpaid: ${leave.unpaidDays}d',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.navySecondary,
                        ),
                      ),
                      if (leave.reviewNote != null &&
                          leave.reviewNote!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Admin note: ${leave.reviewNote}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
