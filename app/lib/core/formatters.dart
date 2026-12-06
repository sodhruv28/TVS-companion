import 'package:intl/intl.dart';

class AppFormatters {
  static const double _kmToMiles = 0.621371;

  static double convertDistance(double km, String units) {
    return units == 'miles' ? km * _kmToMiles : km;
  }

  static double convertSpeed(double kmh, String units) {
    return units == 'miles' ? kmh * _kmToMiles : kmh;
  }

  static String distanceUnit(String units) => units == 'miles' ? 'mi' : 'km';
  static String speedUnit(String units) => units == 'miles' ? 'mph' : 'km/h';

  static String formatDistance(double km, String units, {int decimals = 1}) {
    final v = convertDistance(km, units);
    return '${v.toStringAsFixed(decimals)} ${distanceUnit(units)}';
  }

  static String formatSpeed(double kmh, String units) {
    final v = convertSpeed(kmh, units);
    return '${v.toStringAsFixed(1)} ${speedUnit(units)}';
  }

  static String formatCurrency(double inr) => '₹${inr.toStringAsFixed(2)}';

  static String formatDuration(int totalSeconds) {
    final d = Duration(seconds: totalSeconds);
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }

  static String formatDateTime(DateTime dt) {
    return DateFormat('dd MMM, hh:mm a').format(dt.toLocal());
  }

  static String formatDate(DateTime dt) {
    return DateFormat('dd MMM yyyy').format(dt.toLocal());
  }
}
