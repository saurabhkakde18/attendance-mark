import 'attendance_session.dart';

/// Daily classification displayed on calendar, dashboard, and reports.
enum DayAttendanceStatus {
  present('present', 'Present'),
  checkedIn('checked_in', 'Checked In'),
  absent('absent', 'Absent'),
  weeklyOff('weekly_off', 'Weekly Off'),
  paidLeave('paid_leave', 'Paid Leave'),
  unpaidLeave('unpaid_leave', 'Unpaid Leave'),
  holiday('holiday', 'Holiday'),
  upcoming('upcoming', 'Upcoming');

  const DayAttendanceStatus(this.value, this.label);
  final String value;
  final String label;

  static DayAttendanceStatus fromValue(String value) {
    return DayAttendanceStatus.values.firstWhere(
      (s) => s.value == value,
      orElse: () => DayAttendanceStatus.absent,
    );
  }
}

/// Aggregated attendance summary for a single calendar date.
class DailyAttendanceSummary {
  const DailyAttendanceSummary({
    required this.date,
    required this.dateKey,
    required this.status,
    required this.sessions,
    required this.totalWorkingSeconds,
    this.firstInTime,
    this.lastOutTime,
    this.holidayTitle,
    this.leaveReason,
    this.isManualOverride = false,
  });

  final DateTime date;
  final String dateKey;
  final DayAttendanceStatus status;
  final List<AttendanceSession> sessions;
  final int totalWorkingSeconds;
  final DateTime? firstInTime;
  final DateTime? lastOutTime;
  final String? holidayTitle;
  final String? leaveReason;
  final bool isManualOverride;

  int get sessionCount => sessions.length;
  bool get hasOpenSession => sessions.any((s) => s.isOpen);
}
