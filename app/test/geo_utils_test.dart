import 'package:flutter_test/flutter_test.dart';
import 'package:iqube_companion/core/geo_utils.dart';

void main() {
  test('Haversine distance and cardinal bearing are accurate', () {
    // ~1.11 km north along longitude 77.5946
    final dist = GeoUtils.distanceMeters(12.9700, 77.5946, 12.9800, 77.5946);
    expect(dist, inInclusiveRange(1100, 1125));

    final bearing = GeoUtils.bearingDegrees(12.9700, 77.5946, 12.9800, 77.5946);
    expect(GeoUtils.cardinalDirection(bearing), 'N');

    final eastBearing =
        GeoUtils.bearingDegrees(12.9700, 77.5946, 12.9700, 77.6046);
    expect(GeoUtils.cardinalDirection(eastBearing), 'E');
  });

  test('Route distance skips GPS teleportation spikes', () {
    final t0 = DateTime.utc(2026, 12, 6, 10, 0, 0);
    final points = [
      GpsSample(
        lat: 12.9700,
        lng: 77.5946,
        speedKmh: 20,
        accuracyMeters: 5,
        timestamp: t0,
      ),
      // 111m in 10s = ~40 km/h (valid)
      GpsSample(
        lat: 12.9710,
        lng: 77.5946,
        speedKmh: 40,
        accuracyMeters: 5,
        timestamp: t0.add(const Duration(seconds: 10)),
      ),
      // 11.1 km in 1s = impossible spike (ignored)
      GpsSample(
        lat: 13.0710,
        lng: 77.5946,
        speedKmh: 40,
        accuracyMeters: 5,
        timestamp: t0.add(const Duration(seconds: 11)),
      ),
    ];

    final km = GeoUtils.computeRouteDistanceKm(points);
    expect(km, inInclusiveRange(0.10, 0.12));
  });
}
