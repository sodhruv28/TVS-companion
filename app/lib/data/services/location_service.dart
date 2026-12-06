import 'dart:async';
import 'dart:io';

import 'package:geolocator/geolocator.dart';

import '../../core/constants.dart';
import '../../core/geo_utils.dart';

class LocationPermissionException implements Exception {
  LocationPermissionException(this.message, {this.permanentlyDenied = false});
  final String message;
  final bool permanentlyDenied;

  @override
  String toString() => message;
}

class LocationService {
  Future<void> ensureLocationPermission() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw LocationPermissionException(
        'Location services (GPS) are turned off. Please enable GPS to record rides and parking.',
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw LocationPermissionException(
          'Location permission is required to record your scooter route and save parking spots.',
        );
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw LocationPermissionException(
        'Location permission is permanently denied. Open Android Settings to allow location access.',
        permanentlyDenied: true,
      );
    }
  }

  Future<GpsSample> getCurrentSample() async {
    await ensureLocationPermission();
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 15),
      ),
    );
    return GpsSample(
      lat: pos.latitude,
      lng: pos.longitude,
      speedKmh: (pos.speed * 3.6).clamp(0.0, AppConstants.maxPlausibleSpeedKmh),
      accuracyMeters: pos.accuracy,
      timestamp: pos.timestamp.toUtc(),
    );
  }

  Stream<GpsSample> watchRidePositions() {
    final LocationSettings settings;
    if (Platform.isAndroid) {
      settings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
        intervalDuration: const Duration(seconds: 3),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'iQube Ride Recording',
          notificationText: 'Tracking route & stats in background',
          notificationChannelName: 'Ride Tracking',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    } else {
      settings = const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      );
    }

    return Geolocator.getPositionStream(locationSettings: settings).map(
      (pos) => GpsSample(
        lat: pos.latitude,
        lng: pos.longitude,
        speedKmh: pos.speed.isNaN || pos.speed < 0 ? 0.0 : pos.speed * 3.6,
        accuracyMeters: pos.accuracy,
        timestamp: pos.timestamp.toUtc(),
      ),
    );
  }
}
