import 'package:flutter/material.dart';

import '../../../app_services.dart';
import '../../../domain/models/attendance_session.dart';
import '../../../domain/models/daily_attendance_summary.dart';
import '../../../domain/models/employee.dart';
import '../../../domain/use_cases/attendance_calculator.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/status_badge.dart';

/// Admin attendance monitor supporting daily/weekly/monthly views and audited corrections.
class AdminAttendanceScreen extends StatefulWidget {
  const AdminAttendanceScreen({
    super.key,
    required this.services,
    required this.admin,
  });

  final AppServices services;
  final Employee admin;

  @override
  State<AdminAttendanceScreen> createState() => _AdminAttendanceScreenState();
}

class _AdminAttendanceScreenState extends State<AdminAttendanceScreen> {
  DateTime _selectedDate = DateTime.now();
  String _rangeMode = 'Daily';
  List<Employee> _employees = const [];
  Map<String, List<AttendanceSession>> _dailySessions = const {};
  Map<String, MonthlyAttendanceStats> _monthlyStats = const {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final emps = await widget.services.employeeRepository.getEmployees(
      actor: widget.admin,
      includeInactive: false,
    );
    final dateKey = AttendanceCalculator.toDateKey(_selectedDate);
    final allToday =
        await widget.services.attendanceRepository.getAllSessionsForDate(
      actor: widget.admin,
      dateKey: dateKey,
    );
    final grouped = <String, List<AttendanceSession>>{};
    for (final s in allToday) {
      grouped.putIfAbsent(s.employeeId, () => []).add(s);
    }

    final statsMap = <String, MonthlyAttendanceStats>{};
    for (final emp in emps) {
      statsMap[emp.id] = await widget.services.attendanceRepository.getMonthlyStats(
        actor: widget.admin,
        employeeId: emp.id,
        year: _selectedDate.year,
        month: _selectedDate.month,
      );
    }

    if (!mounted) return;
    setState(() {
      _employees = emps;
      _dailySessions = grouped;
      _monthlyStats = statsMap;
      _loading = false;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );
    if (picked != null) {
      _selectedDate = picked;
      await _load();
    }
  }

  Future<void> _openAddOrEditSession({
    required Employee employee,
    AttendanceSession? existing,
  }) async {
    var inTime = existing?.inTime ??
        DateTime(
          _selectedDate.year,
          _selectedDate.month,
          _selectedDate.day,
          9,
          30,
        );
    DateTime? outTime = existing?.outTime ??
        DateTime(
          _selectedDate.year,
          _selectedDate.month,
          _selectedDate.day,
          18,
          30,
        );
    var hasOut = outTime != null;
    final reasonCtrl = TextEditingController();

    final changed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(
                existing == null
                    ? 'Manual Punch: ${employee.fullName}'
                    : 'Correct Punch: ${employee.fullName}',
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('IN Time'),
                      subtitle: Text(AppFormatters.time12h(inTime)),
                      trailing: const Icon(Icons.edit),
                      onTap: () async {
                        final t = await showTimePicker(
                          context: context,
                          initialTime: TimeOfDay.fromDateTime(inTime),
                        );
                        if (t != null) {
                          setDialogState(() {
                            inTime = DateTime(
                              inTime.year,
                              inTime.month,
                              inTime.day,
                              t.hour,
                              t.minute,
                            );
                          });
                        }
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Include OUT Time'),
                      value: hasOut,
                      onChanged: (v) {
                        setDialogState(() {
                          hasOut = v;
                          outTime ??= inTime.add(const Duration(hours: 8));
                        });
                      },
                    ),
                    if (hasOut)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('OUT Time'),
                        subtitle: Text(AppFormatters.time12h(outTime!)),
                        trailing: const Icon(Icons.edit),
                        onTap: () async {
                          final t = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay.fromDateTime(outTime!),
                          );
                          if (t != null) {
                            setDialogState(() {
                              outTime = DateTime(
                                inTime.year,
                                inTime.month,
                                inTime.day,
                                t.hour,
                                t.minute,
                              );
                            });
                          }
                        },
                      ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: reasonCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Audit Reason (Required)',
                        hintText: 'e.g. Forgot to punch out / field visit',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                if (existing != null)
                  TextButton(
                    onPressed: () async {
                      try {
                        await widget.services.attendanceRepository
                            .adminDeleteSession(
                          actor: widget.admin,
                          session: existing,
                          reason: reasonCtrl.text.trim(),
                        );
                        widget.services.notifyDataChanged();
                        if (context.mounted) Navigator.pop(context, true);
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(e.toString())),
                          );
                        }
                      }
                    },
                    child: const Text(
                      'Delete',
                      style: TextStyle(color: AppTheme.absentRed),
                    ),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    try {
                      if (existing == null) {
                        await widget.services.attendanceRepository
                            .adminAddSession(
                          actor: widget.admin,
                          employeeId: employee.id,
                          inTime: inTime,
                          outTime: hasOut ? outTime : null,
                          reason: reasonCtrl.text,
                        );
                      } else {
                        await widget.services.attendanceRepository
                            .adminCorrectSession(
                          actor: widget.admin,
                          original: existing,
                          newInTime: inTime,
                          newOutTime: hasOut ? outTime : null,
                          reason: reasonCtrl.text,
                        );
                      }
                      widget.services.notifyDataChanged();
                      if (context.mounted) Navigator.pop(context, true);
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(e.toString()),
                            backgroundColor: AppTheme.absentRed,
                          ),
                        );
                      }
                    }
                  },
                  child: const Text('Save & Log'),
                ),
              ],
            );
          },
        );
      },
    );

    if (changed == true) await _load();
  }

  Future<void> _openStatusOverride({
    required Employee employee,
    DayAttendanceStatus? current,
  }) async {
    var selected = (current == null ||
            current == DayAttendanceStatus.upcoming ||
            current == DayAttendanceStatus.checkedIn)
        ? DayAttendanceStatus.present
        : current;
    var revertAuto = false;
    final reasonCtrl = TextEditingController(
      text: 'Admin day status update',
    );
    final dateKey = AttendanceCalculator.toDateKey(_selectedDate);

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: Text('Status • ${employee.fullName} ($dateKey)'),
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
                  DayAttendanceStatus.weeklyOff,
                  DayAttendanceStatus.holiday,
                ]
                    .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
                    .toList(),
                onChanged: revertAuto
                    ? null
                    : (v) {
                        if (v != null) setDlgState(() => selected = v);
                      },
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto (From Punches)'),
                value: revertAuto,
                onChanged: (v) => setDlgState(() => revertAuto = v ?? false),
              ),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(labelText: 'Audit Reason'),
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
                final reason = reasonCtrl.text.trim().isEmpty
                    ? 'Admin day status update'
                    : reasonCtrl.text.trim();
                if (revertAuto) {
                  await widget.services.attendanceRepository
                      .adminClearDayOverride(
                    actor: widget.admin,
                    employeeId: employee.id,
                    dateKey: dateKey,
                    reason: reason,
                  );
                } else {
                  await widget.services.attendanceRepository
                      .adminSetDayOverride(
                    actor: widget.admin,
                    employeeId: employee.id,
                    dateKey: dateKey,
                    overrideStatus: selected.value,
                    reason: reason,
                  );
                }
                widget.services.notifyDataChanged();
                if (context.mounted) Navigator.pop(context, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final dateKey = AttendanceCalculator.toDateKey(_selectedDate);
    return Scaffold(
      appBar: AppBar(title: const Text('Team Attendance & Corrections')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_today, size: 18),
                    label: Text(AppFormatters.shortDate(_selectedDate)),
                  ),
                ),
                const SizedBox(width: 10),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'Daily', label: Text('Daily')),
                    ButtonSegment(value: 'Weekly', label: Text('Weekly')),
                    ButtonSegment(value: 'Monthly', label: Text('Monthly')),
                  ],
                  selected: {_rangeMode},
                  onSelectionChanged: (v) => setState(() => _rangeMode = v.first),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: _employees.length,
                    itemBuilder: (context, idx) {
                      final emp = _employees[idx];
                      final sessions = _dailySessions[emp.id] ?? const [];
                      final mStats = _monthlyStats[emp.id];
                      final summary = mStats?.dailySummaries[dateKey];

                      var weeklySecs = 0;
                      if (_rangeMode == 'Weekly' && mStats != null) {
                        final weekStart = _selectedDate.subtract(
                          Duration(days: _selectedDate.weekday - 1),
                        );
                        for (var i = 0; i < 7; i++) {
                          final d = weekStart.add(Duration(days: i));
                          final k = AttendanceCalculator.toDateKey(d);
                          weeklySecs +=
                              mStats.dailySummaries[k]?.totalWorkingSeconds ?? 0;
                        }
                      }

                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  EmployeeAvatar(
                                    initials: emp.initials,
                                    photoPath: emp.photoPath,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${emp.fullName} (${emp.employeeCode})',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        Text(
                                          emp.department,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: Colors.grey,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (summary != null)
                                    StatusBadge.forDayStatus(summary.status),
                                ],
                              ),
                              const SizedBox(height: 10),
                              if (_rangeMode == 'Daily') ...[
                                if (sessions.isEmpty)
                                  const Text(
                                    'No punch sessions on this date.',
                                    style: TextStyle(color: Colors.grey),
                                  )
                                else
                                  ...sessions.map(
                                    (s) => ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      title: Text(
                                        'IN: ${AppFormatters.time12h(s.inTime)} → OUT: ${s.outTime != null ? AppFormatters.time12h(s.outTime!) : 'Active'}',
                                      ),
                                      subtitle: Text(
                                        'Worked: ${AppFormatters.hoursMinutes(s.effectiveDurationSeconds())}${s.isManualCorrection ? ' • Audited Edit' : ''}',
                                      ),
                                      trailing: IconButton(
                                        icon: const Icon(Icons.edit_outlined),
                                        onPressed: () => _openAddOrEditSession(
                                          employee: emp,
                                          existing: s,
                                        ),
                                      ),
                                    ),
                                  ),
                                Wrap(
                                  alignment: WrapAlignment.end,
                                  spacing: 6,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () => _openStatusOverride(
                                        employee: emp,
                                        current: summary?.status,
                                      ),
                                      icon: const Icon(
                                        Icons.rule_outlined,
                                        size: 18,
                                      ),
                                      label: const Text('Change Status'),
                                    ),
                                    TextButton.icon(
                                      onPressed: () => _openAddOrEditSession(
                                        employee: emp,
                                      ),
                                      icon: const Icon(Icons.add, size: 18),
                                      label: const Text('Add Manual Punch'),
                                    ),
                                  ],
                                ),
                              ] else if (_rangeMode == 'Weekly') ...[
                                Text(
                                  'Week Hours Logged: ${AppFormatters.hoursMinutes(weeklySecs)}',
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ] else if (mStats != null) ...[
                                Text(
                                  'Present: ${mStats.presentDays}d • Absent: ${mStats.absentDays}d • Paid L: ${mStats.paidLeaveDays}d • Unpaid L: ${mStats.unpaidLeaveDays}d • Total: ${AppFormatters.hoursMinutes(mStats.totalWorkingSeconds)}',
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
