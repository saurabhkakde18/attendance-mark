import 'package:intl/intl.dart';

/// Shared currency, duration, and date-time formatting helpers.
class AppFormatters {
  const AppFormatters._();

  static final _inrFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );

  static final _inrWhole = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  static String currency(double amount, {bool showDecimals = true}) {
    return showDecimals ? _inrFormat.format(amount) : _inrWhole.format(amount);
  }

  static String timerHms(int totalSeconds) {
    final clamped = totalSeconds < 0 ? 0 : totalSeconds;
    final h = (clamped ~/ 3600).toString().padLeft(2, '0');
    final m = ((clamped % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (clamped % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  static String hoursMinutes(int totalSeconds) {
    final clamped = totalSeconds < 0 ? 0 : totalSeconds;
    final h = clamped ~/ 3600;
    final m = (clamped % 3600) ~/ 60;
    return '${h}h ${m.toString().padLeft(2, '0')}m';
  }

  static String time12h(DateTime dt) => DateFormat('hh:mm a').format(dt);

  static String shortDate(DateTime dt) => DateFormat('dd MMM yyyy').format(dt);

  static String monthYear(int year, int month) =>
      DateFormat('MMMM yyyy').format(DateTime(year, month, 1));
}
