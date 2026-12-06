import 'dart:math' as math;

class GpsSample {
  const GpsSample({
    required this.lat,
    required this.lng,
    required this.speedKmh,
    required this.accuracyMeters,
    required this.timestamp,
  });

  final double lat;
  final double lng;
  final double speedKmh;
  final double? accuracyMeters;
  final DateTime timestamp;

  Map<String, dynamic> toJson() => {
        'lat': lat,
        'lng': lng,
        'speed': speedKmh,
        'accuracy': accuracyMeters,
        'timestamp': timestamp.toUtc().toIso8601String(),
      };

  factory GpsSample.fromJson(Map<String, dynamic> json) {
    return GpsSample(
      lat: (json['lat'] as num).toDouble(),
      lng: (json['lng'] as num).toDouble(),
      speedKmh: (json['speed'] as num?)?.toDouble() ?? 0.0,
      accuracyMeters: (json['accuracy'] as num?)?.toDouble(),
      timestamp: DateTime.parse(json['timestamp'] as String).toUtc(),
    );
  }
}

class GeoUtils {
  static const double _earthRadiusMeters = 6371000.0;

  static double _degToRad(double deg) => deg * math.pi / 180.0;
  static double _radToDeg(double rad) => rad * 180.0 / math.pi;

  /// Returns distance in meters between two WGS-84 coordinates.
  static double distanceMeters(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    final dLat = _degToRad(lat2 - lat1);
    final dLng = _degToRad(lng2 - lng1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degToRad(lat1)) *
            math.cos(_degToRad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return _earthRadiusMeters * c;
  }

  /// Returns initial compass bearing in degrees [0, 360) from point 1 to point 2.
  static double bearingDegrees(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    final phi1 = _degToRad(lat1);
    final phi2 = _degToRad(lat2);
    final dLambda = _degToRad(lng2 - lng1);
    final y = math.sin(dLambda) * math.cos(phi2);
    final x = math.cos(phi1) * math.sin(phi2) -
        math.sin(phi1) * math.cos(phi2) * math.cos(dLambda);
    final theta = math.atan2(y, x);
    return (_radToDeg(theta) + 360.0) % 360.0;
  }

  static String cardinalDirection(double bearingDeg) {
    const labels = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    final index = ((bearingDeg + 22.5) ~/ 45) % 8;
    return labels[index];
  }

  /// Filters noisy GPS samples and calculates distance in km.
  static double computeRouteDistanceKm(List<GpsSample> points) {
    if (points.length < 2) return 0.0;
    double totalMeters = 0.0;
    for (var i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final curr = points[i];
      final dist = distanceMeters(prev.lat, prev.lng, curr.lat, curr.lng);
      final dtSec = curr.timestamp.difference(prev.timestamp).inMilliseconds / 1000.0;
      if (dtSec > 0) {
        final impliedKmh = (dist / dtSec) * 3.6;
        if (impliedKmh > 120.0) continue;
      }
      totalMeters += dist;
    }
    return totalMeters / 1000.0;
  }
}
