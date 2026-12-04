import '../models/attendance_session.dart';
import '../models/company_settings.dart';
import '../models/daily_attendance_summary.dart';
import '../models/holiday.dart';
import '../models/leave_request.dart';

/// Monthly attendance metrics computed from punch sessions, leaves, and calendar rules.
class MonthlyAttendanceStats {
  const MonthlyAttendanceStats({
    required this.year,
    required this.month,
    required this.totalDaysInMonth,
    required this.totalWorkingDays,
    required this.presentDays,
    required this.absentDays,
    required this.weeklyOffDays,
    required this.holidayDays,
    required this.paidLeaveDays,
    required this.unpaidLeaveDays,
    required this.totalWorkingSeconds,
    required this.lateDays,
    required this.dailySummaries,
  });

  final int year;
  final int month;
  final int totalDaysInMonth;
  final int totalWorkingDays;
  final int presentDays;
  final int absentDays;
  final int weeklyOffDays;
  final int holidayDays;
  final int paidLeaveDays;
  final int unpaidLeaveDays;
  final int totalWorkingSeconds;
  final int lateDays;
  final Map<String, DailyAttendanceSummary> dailySummaries;
}

/// Pure domain calculator for attendance durations, calendar states, and leave allocation.
class AttendanceCalculator {
  const AttendanceCalculator._();

  /// Formats a [DateTime] into local `YYYY-MM-DD`.
  static String toDateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Counts leave days between [start] and [end] inclusive, excluding weekly offs and holidays
  /// when at least one working day falls in the range.
  static int countEffectiveLeaveDays({
    required DateTime start,
    required DateTime end,
    required List<int> weeklyOffDays,
    required Set<String> holidayDateKeys,
  }) {
    final startOnly = DateTime(start.year, start.month, start.day);
    final endOnly = DateTime(end.year, end.month, end.day);
    if (endOnly.isBefore(startOnly)) return 0;

    var workingDays = 0;
    var calendarDays = 0;
    for (var day = startOnly;
        !day.isAfter(endOnly);
        day = day.add(const Duration(days: 1))) {
      calendarDays++;
      final key = toDateKey(day);
      if (!weeklyOffDays.contains(day.weekday) && !holidayDateKeys.contains(key)) {
        workingDays++;
      }
    }
    return workingDays > 0 ? workingDays : calendarDays;
  }

  /// Splits [requestedDays] against [monthlyPaidAllowance] and [alreadyUsedPaidDays].
  static ({int paidDays, int unpaidDays}) splitPaidAndUnpaid({
    required int requestedDays,
    required int monthlyPaidAllowance,
    required int alreadyUsedPaidDays,
  }) {
    final remainingPaid =
        (monthlyPaidAllowance - alreadyUsedPaidDays).clamp(0, monthlyPaidAllowance);
    final paid = requestedDays <= remainingPaid ? requestedDays : remainingPaid;
    final unpaid = (requestedDays - paid).clamp(0, requestedDays);
    return (paidDays: paid, unpaidDays: unpaid);
  }

  /// Builds day-by-day summaries and monthly aggregates for [year]/[month].
  static MonthlyAttendanceStats buildMonthStats({
    required int year,
    required int month,
    required List<AttendanceSession> sessions,
    required List<LeaveRequest> approvedLeaves,
    required List<Holiday> holidays,
    required Map<String, String> dayOverrides,
    required CompanySettings settings,
    DateTime? referenceNow,
  }) {
    final now = referenceNow ?? DateTime.now();
    final todayKey = toDateKey(now);
    final todayDate = DateTime(now.year, now.month, now.day);
    final daysInMonth = DateTime(year, month + 1, 0).day;

    final holidayMap = {for (final h in holidays) h.holidayDate: h};

    final sessionsByDate = <String, List<AttendanceSession>>{};
    for (final session in sessions) {
      sessionsByDate.putIfAbsent(session.workDate, () => []).add(session);
    }
    for (final list in sessionsByDate.values) {
      list.sort((a, b) => a.inTime.compareTo(b.inTime));
    }

    // Expand approved leaves into per-date entries within the month, chronologically,
    // assigning first `paidLeavesPerMonth` days as paid and overflow as unpaid.
    final sortedLeaves = [...approvedLeaves]
      ..sort((a, b) => a.startDate.compareTo(b.startDate));
    final leaveDatesInMonth = <DateTime>[];
    final leaveReasonByDate = <String, String>{};
    final monthStart = DateTime(year, month, 1);
    final monthEnd = DateTime(year, month, daysInMonth);

    for (final leave in sortedLeaves) {
      final start = DateTime(
        leave.startDate.year,
        leave.startDate.month,
        leave.startDate.day,
      );
      final end = DateTime(
        leave.endDate.year,
        leave.endDate.month,
        leave.endDate.day,
      );
      final clampedStart = start.isBefore(monthStart) ? monthStart : start;
      final clampedEnd = end.isAfter(monthEnd) ? monthEnd : end;

      for (var d = clampedStart;
          !d.isAfter(clampedEnd);
          d = d.add(const Duration(days: 1))) {
        final key = toDateKey(d);
        final isOff = settings.weeklyOffDays.contains(d.weekday) ||
            holidayMap.containsKey(key);
        if (!isOff && !leaveReasonByDate.containsKey(key)) {
          leaveDatesInMonth.add(d);
          leaveReasonByDate[key] = leave.reason;
        }
      }
    }

    leaveDatesInMonth.sort();
    final leaveStatusByDate = <String, DayAttendanceStatus>{};
    for (var i = 0; i < leaveDatesInMonth.length; i++) {
      final key = toDateKey(leaveDatesInMonth[i]);
      leaveStatusByDate[key] = i < settings.paidLeavesPerMonth
          ? DayAttendanceStatus.paidLeave
          : DayAttendanceStatus.unpaidLeave;
    }

    var totalWorkingDays = 0;
    var presentDays = 0;
    var absentDays = 0;
    var weeklyOffDays = 0;
    var holidayDays = 0;
    var paidLeaveDays = 0;
    var unpaidLeaveDays = 0;
    var totalWorkingSeconds = 0;
    var lateDays = 0;
    final summaries = <String, DailyAttendanceSummary>{};

    for (var dayNum = 1; dayNum <= daysInMonth; dayNum++) {
      final date = DateTime(year, month, dayNum);
      final key = toDateKey(date);
      final daySessions = sessionsByDate[key] ?? const [];
      final holiday = holidayMap[key];
      final isWeeklyOff = settings.weeklyOffDays.contains(date.weekday);
      final overrideRaw = dayOverrides[key];

      final daySeconds = daySessions.fold<int>(
        0,
        (sum, s) => sum + s.effectiveDurationSeconds(now),
      );
      totalWorkingSeconds += daySeconds;

      final firstIn = daySessions.isNotEmpty ? daySessions.first.inTime : null;
      DateTime? lastOut;
      for (final s in daySessions.reversed) {
        if (s.outTime != null) {
          lastOut = s.outTime;
          break;
        }
      }

      if (!isWeeklyOff && holiday == null) {
        totalWorkingDays++;
      }

      DayAttendanceStatus status;
      if (overrideRaw != null) {
        status = DayAttendanceStatus.fromValue(overrideRaw);
      } else if (daySessions.any((s) => s.isOpen) && key == todayKey) {
        status = DayAttendanceStatus.checkedIn;
      } else if (daySessions.isNotEmpty) {
        status = DayAttendanceStatus.present;
      } else if (holiday != null) {
        status = DayAttendanceStatus.holiday;
      } else if (isWeeklyOff) {
        status = DayAttendanceStatus.weeklyOff;
      } else if (leaveStatusByDate.containsKey(key)) {
        status = leaveStatusByDate[key]!;
      } else if (date.isAfter(todayDate)) {
        status = DayAttendanceStatus.upcoming;
      } else if (key == todayKey) {
        status = DayAttendanceStatus.upcoming;
      } else {
        status = DayAttendanceStatus.absent;
      }

      switch (status) {
        case DayAttendanceStatus.present:
        case DayAttendanceStatus.checkedIn:
          presentDays++;
          if (settings.fixedOfficeTimingEnabled &&
              settings.officeStartMinutes != null &&
              firstIn != null) {
            final inMinutes = firstIn.hour * 60 + firstIn.minute;
            if (inMinutes > settings.officeStartMinutes!) {
              lateDays++;
            }
          }
        case DayAttendanceStatus.absent:
          absentDays++;
        case DayAttendanceStatus.weeklyOff:
          weeklyOffDays++;
        case DayAttendanceStatus.holiday:
          holidayDays++;
        case DayAttendanceStatus.paidLeave:
          paidLeaveDays++;
        case DayAttendanceStatus.unpaidLeave:
          unpaidLeaveDays++;
        case DayAttendanceStatus.upcoming:
          break;
      }

      summaries[key] = DailyAttendanceSummary(
        date: date,
        dateKey: key,
        status: status,
        sessions: daySessions,
        totalWorkingSeconds: daySeconds,
        firstInTime: firstIn,
        lastOutTime: lastOut,
        holidayTitle: holiday?.title,
        leaveReason: leaveReasonByDate[key],
        isManualOverride: overrideRaw != null,
      );
    }

    return MonthlyAttendanceStats(
      year: year,
      month: month,
      totalDaysInMonth: daysInMonth,
      totalWorkingDays: totalWorkingDays,
      presentDays: presentDays,
      absentDays: absentDays,
      weeklyOffDays: weeklyOffDays,
      holidayDays: holidayDays,
      paidLeaveDays: paidLeaveDays,
      unpaidLeaveDays: unpaidLeaveDays,
      totalWorkingSeconds: totalWorkingSeconds,
      lateDays: lateDays,
      dailySummaries: summaries,
    );
  }
}
