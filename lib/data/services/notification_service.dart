import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

/// Handles local push notifications, including forgotten Mark OUT reminders.
class NotificationService {
  NotificationService();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  static const int _markOutReminderId = 1001;
  static const int _instantAlertBaseId = 2000;

  Future<void> initialize() async {
    if (_initialized || kIsWeb) return;
    try {
      tz.initializeTimeZones();
      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidSettings);
      await _plugin.initialize(initSettings);

      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.requestNotificationsPermission();
      _initialized = true;
    } catch (_) {
      // Safe fallback in headless/test environments without Android platform channels.
    }
  }

  /// Schedules a reminder if the employee stays checked IN beyond [afterHours].
  Future<void> scheduleMarkOutReminder({required int afterHours}) async {
    if (!_initialized) return;
    try {
      final scheduledTime =
          tz.TZDateTime.now(tz.local).add(Duration(hours: afterHours));
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'attendance_reminders',
          'Attendance Reminders',
          channelDescription:
              'Reminds you to mark OUT when a work session remains open.',
          importance: Importance.high,
          priority: Priority.high,
        ),
      );
      await _plugin.zonedSchedule(
        _markOutReminderId,
        'Did you forget to Mark OUT?',
        'Your attendance timer has been running for $afterHours hours. Tap to record your OUT punch.',
        scheduledTime,
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    } catch (_) {
      // Ignore scheduling failures on unsupported test targets.
    }
  }

  Future<void> cancelMarkOutReminder() async {
    if (!_initialized) return;
    try {
      await _plugin.cancel(_markOutReminderId);
    } catch (_) {}
  }

  Future<void> showNotification({
    required String title,
    required String body,
    int offset = 1,
  }) async {
    if (!_initialized) return;
    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'attendence_mark_alerts',
          'Attendence Mark Alerts',
          channelDescription:
              'Payroll slips, leave approvals, and attendance confirmations.',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
      );
      await _plugin.show(
        _instantAlertBaseId + offset,
        title,
        body,
        details,
      );
    } catch (_) {}
  }
}
