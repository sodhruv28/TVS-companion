import 'package:flutter_test/flutter_test.dart';
import 'package:iqube_companion/data/models/tracker_models.dart';

void main() {
  test('TrackerStatusModel parses device, charging telemetry point, and alerts', () {
    final json = <String, dynamic>{
      'device': {
        'id': 'dev-1',
        'name': 'iQube Home Guard',
        'apiKeyPrefix': 'iqtrk_abc12345',
        'geofenceLat': 12.9716,
        'geofenceLng': 77.5946,
        'geofenceRadiusM': 150.0,
        'armed': true,
        'theftAlertEnabled': true,
        'lastSeenAt': DateTime.now().toUtc().toIso8601String(),
        'createdAt': '2026-12-06T12:00:00Z',
      },
      'devices': [
        {
          'id': 'dev-1',
          'name': 'iQube Home Guard',
          'apiKeyPrefix': 'iqtrk_abc12345',
          'geofenceRadiusM': 150.0,
          'armed': true,
          'theftAlertEnabled': true,
          'createdAt': '2026-12-06T12:00:00Z',
        },
      ],
      'latestPoint': {
        'id': 'pt-1',
        'deviceId': 'dev-1',
        'lat': 12.9716,
        'lng': 77.5946,
        'speedKmh': 0.0,
        'motionDetected': false,
        'batteryPercent': 76,
        'dteKm': 74.2,
        'ignitionOn': false,
        'isCharging': true,
        'voltage': 12.6,
        'rssi': -54,
        'source': 'wifi_ble',
        'recordedAt': '2026-12-06T18:30:00Z',
      },
      'recentPoints': [],
      'alerts': [
        {
          'id': 'al-1',
          'deviceId': 'dev-1',
          'alertType': 'geofence_breach',
          'message': 'Exited 150 m safe zone',
          'lat': 12.975,
          'lng': 77.595,
          'acknowledged': false,
          'createdAt': '2026-12-06T18:31:00Z',
        },
      ],
      'unackedAlertsCount': 1,
    };

    final model = TrackerStatusModel.fromJson(json);
    expect(model.device, isNotNull);
    expect(model.device!.armed, isTrue);
    expect(model.device!.isOnlineRecent, isTrue);
    expect(model.device!.hasGeofenceCenter, isTrue);
    expect(model.latestPoint!.batteryPercent, 76);
    expect(model.latestPoint!.isCharging, isTrue);
    expect(model.latestPoint!.source, 'wifi_ble');
    expect(model.unackedAlertsCount, 1);
    expect(model.alerts.first.acknowledged, isFalse);
  });
}
