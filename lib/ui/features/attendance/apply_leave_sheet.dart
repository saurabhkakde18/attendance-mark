import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';

/// Modal bottom sheet allowing an employee to apply for leave with live paid/unpaid preview.
class ApplyLeaveSheet extends StatefulWidget {
  const ApplyLeaveSheet({
    super.key,
    required this.remainingPaidLeaves,
    required this.onSubmit,
  });

  final int remainingPaidLeaves;
  final Future<String?> Function({
    required DateTime startDate,
    required DateTime endDate,
    required String reason,
  }) onSubmit;

  @override
  State<ApplyLeaveSheet> createState() => _ApplyLeaveSheetState();
}

class _ApplyLeaveSheetState extends State<ApplyLeaveSheet> {
  DateTime _startDate = DateTime.now();
  DateTime _endDate = DateTime.now();
  final _reasonController = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  int get _selectedCalendarDays =>
      _endDate.difference(_startDate).inDays.abs() + 1;

  Future<void> _pickDate({required bool isStart}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart ? _startDate : _endDate,
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _startDate = picked;
        if (_endDate.isBefore(_startDate)) _endDate = _startDate;
      } else {
        _endDate = picked;
        if (_endDate.isBefore(_startDate)) _startDate = _endDate;
      }
    });
  }

  Future<void> _submit() async {
    if (_reasonController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a reason for leave.')),
      );
      return;
    }
    setState(() => _submitting = true);
    final err = await widget.onSubmit(
      startDate: _startDate,
      endDate: _endDate,
      reason: _reasonController.text.trim(),
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), backgroundColor: AppTheme.absentRed),
      );
    } else {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Leave request submitted for admin approval.'),
          backgroundColor: AppTheme.presentGreen,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final days = _selectedCalendarDays;
    final unpaidPreview =
        days > widget.remainingPaidLeaves ? days - widget.remainingPaidLeaves : 0;

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Apply for Leave',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            'Remaining paid leaves this month: ${widget.remainingPaidLeaves} day(s)',
            style: const TextStyle(fontSize: 13, color: AppTheme.paidLeaveBlue),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickDate(isStart: true),
                  icon: const Icon(Icons.date_range, size: 18),
                  label: Text('From: ${AppFormatters.shortDate(_startDate)}'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickDate(isStart: false),
                  icon: const Icon(Icons.date_range, size: 18),
                  label: Text('To: ${AppFormatters.shortDate(_endDate)}'),
                ),
              ),
            ],
          ),
          if (unpaidPreview > 0) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.absentRed.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Note: Only ${widget.remainingPaidLeaves} paid leave(s) remain. Up to $unpaidPreview extra day(s) will be treated as unpaid leave with salary deduction.',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.absentRed,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _reasonController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Reason',
              hintText: 'Enter reason for leave request',
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Submit Leave Request'),
          ),
        ],
      ),
    );
  }
}
