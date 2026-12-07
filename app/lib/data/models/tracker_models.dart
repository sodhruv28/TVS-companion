class TrackerDeviceModel {
  const TrackerDeviceModel({
    required this.id,
    required this.name,
    required this.apiKeyPrefix,
    required this.geofenceRadiusM,
    required this.armed,
    required this.theftAlertEnabled,
    required this.createdAt,
    this.geofenceLat,
    this.geofenceLng,
    this.lastSeenAt,
  });

  final String id;
  final String name;
  final String apiKeyPrefix;
  final double? geofenceLat;
  final double? geofenceLng;
  final double geofenceRadiusM;
  final bool armed;
  final bool theftAlertEnabled;
  final DateTime? lastSeenAt;
  final DateTime createdAt;

  bool get hasGeofenceCenter => geofenceLat != null && geofenceLng != null;

  bool get isOnlineRecent {
    if (lastSeenAt == null) return false;
    return DateTime.now().toUtc().difference(lastSeenAt!).inMinutes <= 5;
  }

  factory TrackerDeviceModel.fromJson(Map<String, dynamic> json) {
    return TrackerDeviceModel(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'iQube Tracker',
      apiKeyPrefix: json['apiKeyPrefix'] as String? ?? 'iqtrk_',
      geofenceLat: (json['geofenceLat'] as num?)?.toDouble(),
      geofenceLng: (json['geofenceLng'] as num?)?.toDouble(),
      geofenceRadiusM: (json['geofenceRadiusM'] as num?)?.toDouble() ?? 150.0,
      armed: json['armed'] as bool? ?? false,
      theftAlertEnabled: json['theftAlertEnabled'] as bool? ?? true,
      lastSeenAt: json['lastSeenAt'] != null
          ? DateTime.parse(json['lastSeenAt'] as String).toUtc()
          : null,
      createdAt: DateTime.parse(json['createdAt'] as String).toUtc(),
    );
  }
}

class TrackerPointModel {
  const TrackerPointModel({
    required this.id,
    required this.deviceId,
    required this.lat,
    required this.lng,
    required this.speedKmh,
    required this.motionDetected,
    required this.source,
    required this.recordedAt,
    this.batteryPercent,
    this.dteKm,
    this.ignitionOn,
    this.isCharging,
    this.voltage,
    this.rssi,
  });

  final String id;
  final String deviceId;
  final double lat;
  final double lng;
  final double speedKmh;
  final bool motionDetected;
  final int? batteryPercent;
  final double? dteKm;
  final bool? ignitionOn;
  final bool? isCharging;
  final double? voltage;
  final int? rssi;
  final String source;
  final DateTime recordedAt;

  factory TrackerPointModel.fromJson(Map<String, dynamic> json) {
    return TrackerPointModel(
      id: json['id'] as String,
      deviceId: json['deviceId'] as String,
      lat: (json['lat'] as num).toDouble(),
      lng: (json['lng'] as num).toDouble(),
      speedKmh: (json['speedKmh'] as num?)?.toDouble() ?? 0.0,
      motionDetected: json['motionDetected'] as bool? ?? false,
      batteryPercent: (json['batteryPercent'] as num?)?.toInt(),
      dteKm: (json['dteKm'] as num?)?.toDouble(),
      ignitionOn: json['ignitionOn'] as bool?,
      isCharging: json['isCharging'] as bool?,
      voltage: (json['voltage'] as num?)?.toDouble(),
      rssi: (json['rssi'] as num?)?.toInt(),
      source: json['source'] as String? ?? 'gps',
      recordedAt: DateTime.parse(json['recordedAt'] as String).toUtc(),
    );
  }
}

class TrackerAlertModel {
  const TrackerAlertModel({
    required this.id,
    required this.deviceId,
    required this.alertType,
    required this.message,
    required this.acknowledged,
    required this.createdAt,
    this.lat,
    this.lng,
  });

  final String id;
  final String deviceId;
  final String alertType;
  final String message;
  final double? lat;
  final double? lng;
  final bool acknowledged;
  final DateTime createdAt;

  factory TrackerAlertModel.fromJson(Map<String, dynamic> json) {
    return TrackerAlertModel(
      id: json['id'] as String,
      deviceId: json['deviceId'] as String,
      alertType: json['alertType'] as String? ?? 'alert',
      message: json['message'] as String? ?? '',
      lat: (json['lat'] as num?)?.toDouble(),
      lng: (json['lng'] as num?)?.toDouble(),
      acknowledged: json['acknowledged'] as bool? ?? false,
      createdAt: DateTime.parse(json['createdAt'] as String).toUtc(),
    );
  }
}

class TrackerStatusModel {
  const TrackerStatusModel({
    this.device,
    this.devices = const [],
    this.latestPoint,
    this.recentPoints = const [],
    this.alerts = const [],
    this.unackedAlertsCount = 0,
  });

  final TrackerDeviceModel? device;
  final List<TrackerDeviceModel> devices;
  final TrackerPointModel? latestPoint;
  final List<TrackerPointModel> recentPoints;
  final List<TrackerAlertModel> alerts;
  final int unackedAlertsCount;

  factory TrackerStatusModel.fromJson(Map<String, dynamic> json) {
    return TrackerStatusModel(
      device: json['device'] != null
          ? TrackerDeviceModel.fromJson(json['device'] as Map<String, dynamic>)
          : null,
      devices: (json['devices'] as List<dynamic>? ?? const [])
          .map((e) => TrackerDeviceModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      latestPoint: json['latestPoint'] != null
          ? TrackerPointModel.fromJson(
              json['latestPoint'] as Map<String, dynamic>,
            )
          : null,
      recentPoints: (json['recentPoints'] as List<dynamic>? ?? const [])
          .map((e) => TrackerPointModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      alerts: (json['alerts'] as List<dynamic>? ?? const [])
          .map((e) => TrackerAlertModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      unackedAlertsCount: (json['unackedAlertsCount'] as num?)?.toInt() ?? 0,
    );
  }
}
