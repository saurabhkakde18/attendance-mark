import 'dart:io';

import 'package:flutter/material.dart';

import '../../../domain/models/daily_attendance_summary.dart';
import '../theme/app_theme.dart';

/// Semantic pill badge for daily attendance status or workflow states.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  factory StatusBadge.forDayStatus(DayAttendanceStatus status) {
    return switch (status) {
      DayAttendanceStatus.present => const StatusBadge(
          label: 'Present',
          color: AppTheme.presentGreen,
          icon: Icons.check_circle_outline,
        ),
      DayAttendanceStatus.checkedIn => const StatusBadge(
          label: 'Working (IN)',
          color: AppTheme.presentGreen,
          icon: Icons.timer_outlined,
        ),
      DayAttendanceStatus.absent => const StatusBadge(
          label: 'Absent',
          color: AppTheme.absentRed,
          icon: Icons.cancel_outlined,
        ),
      DayAttendanceStatus.weeklyOff => const StatusBadge(
          label: 'Weekly Off',
          color: AppTheme.weeklyOffGrey,
          icon: Icons.weekend_outlined,
        ),
      DayAttendanceStatus.paidLeave => const StatusBadge(
          label: 'Paid Leave',
          color: AppTheme.paidLeaveBlue,
          icon: Icons.beach_access_outlined,
        ),
      DayAttendanceStatus.unpaidLeave => const StatusBadge(
          label: 'Unpaid Leave',
          color: AppTheme.absentRed,
          icon: Icons.money_off_outlined,
        ),
      DayAttendanceStatus.holiday => const StatusBadge(
          label: 'Holiday',
          color: AppTheme.holidayOrange,
          icon: Icons.celebration_outlined,
        ),
      DayAttendanceStatus.upcoming => const StatusBadge(
          label: 'Not Marked',
          color: AppTheme.weeklyOffGrey,
          icon: Icons.schedule_outlined,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact KPI tile used on dashboards and payroll summaries.
class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.accentColor,
    this.subtitle,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color accentColor;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 17, color: accentColor),
                ),
                const SizedBox(width: 6),
                if (subtitle != null)
                  Expanded(
                    child: Text(
                      subtitle!,
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Displays employee photo if available or crisp initials avatar.
class EmployeeAvatar extends StatelessWidget {
  const EmployeeAvatar({
    super.key,
    required this.initials,
    this.photoPath,
    this.radius = 22,
  });

  final String initials;
  final String? photoPath;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final hasFile =
        photoPath != null && photoPath!.isNotEmpty && File(photoPath!).existsSync();
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppTheme.navySecondary,
      backgroundImage: hasFile ? FileImage(File(photoPath!)) : null,
      child: hasFile
          ? null
          : Text(
              initials,
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: radius * 0.65,
              ),
            ),
    );
  }
}
