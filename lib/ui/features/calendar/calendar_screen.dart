import 'package:flutter/material.dart';

import '../../../app_services.dart';
import '../../../domain/models/daily_attendance_summary.dart';
import '../../../domain/models/employee.dart';
import '../../../domain/use_cases/attendance_calculator.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/status_badge.dart';
import 'calendar_view_model.dart';

/// Color-coded monthly attendance calendar with date-tap drill-down details.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({
    super.key,
    required this.services,
    required this.employee,
  });

  final AppServices services;
  final Employee employee;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late final CalendarViewModel _viewModel;

  @override
  void initState() {
    super.initState();
    _viewModel = CalendarViewModel(
      services: widget.services,
      employee: widget.employee,
    )..load();
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  Color _colorForStatus(DayAttendanceStatus status, BuildContext context) {
    return switch (status) {
      DayAttendanceStatus.present ||
      DayAttendanceStatus.checkedIn =>
        AppTheme.presentGreen,
      DayAttendanceStatus.absent ||
      DayAttendanceStatus.unpaidLeave =>
        AppTheme.absentRed,
      DayAttendanceStatus.weeklyOff => AppTheme.weeklyOffGrey,
      DayAttendanceStatus.paidLeave => AppTheme.paidLeaveBlue,
      DayAttendanceStatus.holiday => AppTheme.holidayOrange,
      DayAttendanceStatus.upcoming =>
        Theme.of(context).colorScheme.surfaceContainerHighest,
    };
  }

  void _showDayDetails(DailyAttendanceSummary summary) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    AppFormatters.shortDate(summary.date),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  StatusBadge.forDayStatus(summary.status),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _detailTile(
                      'IN Time',
                      summary.firstInTime != null
                          ? AppFormatters.time12h(summary.firstInTime!)
                          : '--:--',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _detailTile(
                      'OUT Time',
                      summary.lastOutTime != null
                          ? AppFormatters.time12h(summary.lastOutTime!)
                          : (summary.hasOpenSession ? 'Active' : '--:--'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _detailTile(
                      'Total Hours',
                      AppFormatters.hoursMinutes(summary.totalWorkingSeconds),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _detailTile(
                      'Sessions',
                      '${summary.sessionCount}',
                    ),
                  ),
                ],
              ),
              if (summary.holidayTitle != null) ...[
                const SizedBox(height: 12),
                Text(
                  'Holiday: ${summary.holidayTitle}',
                  style: const TextStyle(
                    color: AppTheme.holidayOrange,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              if (summary.leaveReason != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Leave Reason: ${summary.leaveReason}',
                  style: const TextStyle(
                    color: AppTheme.paidLeaveBlue,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (summary.sessions.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text(
                  'Punch Sessions',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                ...summary.sessions.asMap().entries.map((entry) {
                  final s = entry.value;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 14,
                      child: Text('${entry.key + 1}'),
                    ),
                    title: Text(
                      '${AppFormatters.time12h(s.inTime)} → ${s.outTime != null ? AppFormatters.time12h(s.outTime!) : 'Working'}',
                    ),
                    trailing: Text(
                      AppFormatters.hoursMinutes(s.effectiveDurationSeconds()),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  );
                }),
              ],
              if (widget.employee.isAdmin) ...[
                const SizedBox(height: 14),
                if (summary.status == DayAttendanceStatus.absent ||
                    summary.status == DayAttendanceStatus.upcoming)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ElevatedButton.icon(
                      key: const Key('calendar_mark_present_btn'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.presentGreen,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        await widget.services.attendanceRepository
                            .adminSetDayOverride(
                          actor: widget.employee,
                          employeeId: widget.employee.id,
                          dateKey: summary.dateKey,
                          overrideStatus: DayAttendanceStatus.present.value,
                          reason: 'Marked Present from Calendar',
                        );
                        widget.services.notifyDataChanged();
                        await _viewModel.load();
                        if (context.mounted) {
                          Navigator.pop(context);
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                '${AppFormatters.shortDate(summary.date)} marked Present. Salary updated.',
                              ),
                              backgroundColor: AppTheme.presentGreen,
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.check_circle_outline),
                      label: const Text('Mark as Present (Update Salary)'),
                    ),
                  ),
                OutlinedButton.icon(
                  key: const Key('calendar_edit_status_btn'),
                  onPressed: () {
                    Navigator.pop(context);
                    _openEditDayStatusDialog(summary);
                  },
                  icon: const Icon(Icons.edit_calendar_outlined),
                  label: const Text('Edit Day Status / Add Punch'),
                ),
              ],
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openEditDayStatusDialog(DailyAttendanceSummary summary) async {
    var selectedStatus = summary.status == DayAttendanceStatus.upcoming ||
            summary.status == DayAttendanceStatus.checkedIn
        ? DayAttendanceStatus.present
        : summary.status;
    var clearToAuto = false;
    final reasonCtrl = TextEditingController(
      text: 'Updated from Calendar (${summary.status.label})',
    );

    final statuses = [
      DayAttendanceStatus.present,
      DayAttendanceStatus.absent,
      DayAttendanceStatus.paidLeave,
      DayAttendanceStatus.unpaidLeave,
      DayAttendanceStatus.weeklyOff,
      DayAttendanceStatus.holiday,
    ];

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: Text('Edit Status • ${AppFormatters.shortDate(summary.date)}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<DayAttendanceStatus>(
                  initialValue: selectedStatus,
                  decoration: const InputDecoration(
                    labelText: 'Attendance Status',
                  ),
                  items: statuses
                      .map(
                        (s) => DropdownMenuItem(value: s, child: Text(s.label)),
                      )
                      .toList(),
                  onChanged: clearToAuto
                      ? null
                      : (v) {
                          if (v != null) setDlgState(() => selectedStatus = v);
                        },
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Revert to Auto (From Punches)'),
                  value: clearToAuto,
                  onChanged: (v) =>
                      setDlgState(() => clearToAuto = v ?? false),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Reason (Audit Log)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final reason = reasonCtrl.text.trim().isEmpty
                    ? 'Manual status update'
                    : reasonCtrl.text.trim();
                if (clearToAuto) {
                  await widget.services.attendanceRepository
                      .adminClearDayOverride(
                    actor: widget.employee,
                    employeeId: widget.employee.id,
                    dateKey: summary.dateKey,
                    reason: reason,
                  );
                } else {
                  await widget.services.attendanceRepository
                      .adminSetDayOverride(
                    actor: widget.employee,
                    employeeId: widget.employee.id,
                    dateKey: summary.dateKey,
                    overrideStatus: selectedStatus.value,
                    reason: reason,
                  );
                }
                widget.services.notifyDataChanged();
                if (context.mounted) Navigator.pop(context, true);
              },
              child: const Text('Save & Recalculate'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      await _viewModel.load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Day status updated & salary recalculated.'),
            backgroundColor: AppTheme.presentGreen,
          ),
        );
      }
    }
  }

  Widget _detailTile(String label, String value) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
          const SizedBox(height: 3),
          Text(
            value,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final todayKey = AttendanceCalculator.toDateKey(DateTime.now());
    return Scaffold(
      appBar: AppBar(title: const Text('Attendance Calendar')),
      body: ListenableBuilder(
        listenable: _viewModel,
        builder: (context, _) {
          if (_viewModel.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }
          final stats = _viewModel.stats;
          if (stats == null) {
            return const Center(child: Text('No calendar data'));
          }

          final firstDayOfMonth = DateTime(stats.year, stats.month, 1);
          // Sunday-first grid offset (Sun=0, Mon=1, ..., Sat=6)
          final leadingEmpty = firstDayOfMonth.weekday % 7;
          final totalCells = leadingEmpty + stats.totalDaysInMonth;

          return ListView(
            padding: const EdgeInsets.all(16),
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
                        onPressed: _viewModel.previousMonth,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text(
                        AppFormatters.monthYear(stats.year, stats.month),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      IconButton(
                        onPressed: _viewModel.nextMonth,
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      const Row(
                        children: [
                          _WeekdayHeader('Sun'),
                          _WeekdayHeader('Mon'),
                          _WeekdayHeader('Tue'),
                          _WeekdayHeader('Wed'),
                          _WeekdayHeader('Thu'),
                          _WeekdayHeader('Fri'),
                          _WeekdayHeader('Sat'),
                        ],
                      ),
                      const SizedBox(height: 8),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: totalCells,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 7,
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                        ),
                        itemBuilder: (context, index) {
                          if (index < leadingEmpty) {
                            return const SizedBox.shrink();
                          }
                          final dayNum = index - leadingEmpty + 1;
                          final date = DateTime(stats.year, stats.month, dayNum);
                          final key = AttendanceCalculator.toDateKey(date);
                          final summary = stats.dailySummaries[key]!;
                          final isToday = key == todayKey;
                          final bgColor = _colorForStatus(summary.status, context);
                          final isUpcoming =
                              summary.status == DayAttendanceStatus.upcoming;

                          return InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _showDayDetails(summary),
                            child: Container(
                              decoration: BoxDecoration(
                                color: isUpcoming
                                    ? bgColor.withValues(alpha: 0.45)
                                    : bgColor,
                                borderRadius: BorderRadius.circular(10),
                                border: isToday
                                    ? Border.all(
                                        color: AppTheme.todayHighlight,
                                        width: 2.8,
                                      )
                                    : null,
                              ),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Text(
                                    '$dayNum',
                                    style: TextStyle(
                                      color: isUpcoming
                                          ? Theme.of(context)
                                              .colorScheme
                                              .onSurface
                                          : Colors.white,
                                      fontWeight: isToday
                                          ? FontWeight.w900
                                          : FontWeight.w700,
                                    ),
                                  ),
                                  if (summary.sessionCount > 1)
                                    Positioned(
                                      bottom: 3,
                                      right: 4,
                                      child: Text(
                                        '${summary.sessionCount}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 9,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Legend',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 14,
                        runSpacing: 8,
                        children: [
                          _legendDot('Present (${stats.presentDays})', AppTheme.presentGreen),
                          _legendDot('Absent (${stats.absentDays})', AppTheme.absentRed),
                          _legendDot('Weekly Off (${stats.weeklyOffDays})', AppTheme.weeklyOffGrey),
                          _legendDot('Paid Leave (${stats.paidLeaveDays})', AppTheme.paidLeaveBlue),
                          _legendDot('Holiday (${stats.holidayDays})', AppTheme.holidayOrange),
                          _legendDot('Today', AppTheme.todayHighlight, outlined: true),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _legendDot(String label, Color color, {bool outlined = false}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: outlined ? Colors.transparent : color,
            borderRadius: BorderRadius.circular(4),
            border: outlined ? Border.all(color: color, width: 2.5) : null,
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12.5)),
      ],
    );
  }
}

class _WeekdayHeader extends StatelessWidget {
  const _WeekdayHeader(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Center(
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: Colors.grey,
          ),
        ),
      ),
    );
  }
}
