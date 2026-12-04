import 'package:flutter/material.dart';

import '../../../app_services.dart';
import '../../../domain/models/company_settings.dart';
import '../../../domain/models/employee.dart';
import '../../../domain/models/leave_request.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/status_badge.dart';

/// Admin leave approval queue and configurable monthly leave policy manager.
class AdminLeavesScreen extends StatefulWidget {
  const AdminLeavesScreen({
    super.key,
    required this.services,
    required this.admin,
  });

  final AppServices services;
  final Employee admin;

  @override
  State<AdminLeavesScreen> createState() => _AdminLeavesScreenState();
}

class _AdminLeavesScreenState extends State<AdminLeavesScreen> {
  List<LeaveRequest> _leaves = const [];
  CompanySettings? _settings;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final leaves = await widget.services.leaveRepository.getAllLeaves(
      actor: widget.admin,
    );
    final settings = await widget.services.companyRepository.getSettings();
    if (!mounted) return;
    setState(() {
      _leaves = leaves;
      _settings = settings;
      _loading = false;
    });
  }

  Future<void> _editPolicy() async {
    final current = _settings;
    if (current == null) return;
    final paidCtrl =
        TextEditingController(text: '${current.paidLeavesPerMonth}');
    var mode = current.payableDaysMode;
    var absentMode = current.absentDeductionMode;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Leave & Salary Deduction Policy'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: paidCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Paid Leaves Per Month',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<PayableDaysMode>(
                  isExpanded: true,
                  initialValue: mode,
                  decoration: const InputDecoration(
                    labelText: 'Unpaid / Absent Deduction Divisor',
                  ),
                  items: PayableDaysMode.values
                      .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDialogState(() => mode = v);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<AbsentDeductionMode>(
                  isExpanded: true,
                  initialValue: absentMode,
                  decoration: const InputDecoration(
                    labelText: 'Absent / Unpunched Day Salary Rule',
                  ),
                  items: AbsentDeductionMode.values
                      .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDialogState(() => absentMode = v);
                  },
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
                final paid = int.tryParse(paidCtrl.text) ?? 4;
                await widget.services.companyRepository.updateSettings(
                  actor: widget.admin,
                  updated: current.copyWith(
                    paidLeavesPerMonth: paid,
                    payableDaysMode: mode,
                    absentDeductionMode: absentMode,
                  ),
                );
                widget.services.notifyDataChanged();
                if (context.mounted) Navigator.pop(context, true);
              },
              child: const Text('Save Policy'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _review(LeaveRequest leave, bool approve) async {
    final noteCtrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${approve ? 'Approve' : 'Reject'} Leave Request'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${leave.employeeName ?? leave.employeeId} • ${leave.totalDays} day(s)',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Review Note (Optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  approve ? AppTheme.presentGreen : AppTheme.absentRed,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(approve ? 'Approve' : 'Reject'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    await widget.services.leaveRepository.reviewLeave(
      actor: widget.admin,
      leave: leave,
      approve: approve,
      reviewNote: noteCtrl.text,
    );
    widget.services.notifyDataChanged();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Leave Approvals & Policy'),
        actions: [
          IconButton(
            tooltip: 'Edit Leave Policy',
            onPressed: _editPolicy,
            icon: const Icon(Icons.tune),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                if (_settings != null)
                  Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.policy_outlined,
                        color: AppTheme.paidLeaveBlue,
                      ),
                      title: Text(
                        'Policy: ${_settings!.paidLeavesPerMonth} Paid Leaves / Month',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        'Deduction Formula: Salary / ${_settings!.payableDaysMode.label} × Unpaid Days',
                      ),
                      trailing: TextButton(
                        onPressed: _editPolicy,
                        child: const Text('Modify'),
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                if (_leaves.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('No leave requests found.')),
                    ),
                  )
                else
                  ..._leaves.map((leave) {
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
                                Expanded(
                                  child: Text(
                                    '${leave.employeeName ?? ''} (${leave.employeeCode ?? ''})',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                StatusBadge(
                                  label: leave.status.label,
                                  color: color,
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${AppFormatters.shortDate(leave.startDate)} → ${AppFormatters.shortDate(leave.endDate)} (${leave.totalDays}d)',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                color: AppTheme.navySecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(leave.reason),
                            const SizedBox(height: 6),
                            Text(
                              'Paid: ${leave.paidDays}d • Unpaid: ${leave.unpaidDays}d',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.grey,
                              ),
                            ),
                            if (leave.status == LeaveStatus.pending) ...[
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: AppTheme.absentRed,
                                        side: const BorderSide(
                                          color: AppTheme.absentRed,
                                        ),
                                      ),
                                      onPressed: () => _review(leave, false),
                                      icon: const Icon(Icons.close, size: 18),
                                      label: const Text('Reject'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppTheme.presentGreen,
                                      ),
                                      onPressed: () => _review(leave, true),
                                      icon: const Icon(Icons.check, size: 18),
                                      label: const Text('Approve'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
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
