import 'package:drift/drift.dart';

import '../../core/constants.dart';
import '../db/app_database.dart';

class AppSettingsModel {
  const AppSettingsModel({
    required this.batteryCapacityKwh,
    required this.chargerEfficiency,
    required this.electricityRateInr,
    required this.units,
    required this.reminderLeadDays,
    required this.odometerBaselineKm,
    required this.odometerBaselineAt,
    required this.themeMode,
    required this.estimatedSocPercent,
    required this.lastCalibratedSocPercent,
    required this.distanceSinceCalibrationKm,
    required this.kmPerPercentEco,
    required this.kmPerPercentMixed,
    required this.kmPerPercentPower,
    required this.btDeviceAddress,
    required this.btDeviceName,
    required this.btNotifyOnConnect,
    required this.btAutoStartRide,
    required this.btAutoStopAndPark,
    required this.btAutoParkOnDisconnect,
    required this.lastClusterDteKm,
    required this.clusterCallsMessages,
    required this.clusterNavigation,
    required this.clusterMusic,
    required this.clusterWeather,
    required this.btBackgroundService,
  });

  final double batteryCapacityKwh;
  final double chargerEfficiency;
  final double electricityRateInr;
  final String units;
  final int reminderLeadDays;
  final double odometerBaselineKm;
  final DateTime odometerBaselineAt;
  final String themeMode;
  final double estimatedSocPercent;
  final double lastCalibratedSocPercent;
  final double distanceSinceCalibrationKm;
  final double kmPerPercentEco;
  final double kmPerPercentMixed;
  final double kmPerPercentPower;
  final String btDeviceAddress;
  final String btDeviceName;
  final bool btNotifyOnConnect;
  final bool btAutoStartRide;
  final bool btAutoStopAndPark;
  final bool btAutoParkOnDisconnect;
  final double? lastClusterDteKm;
  final bool clusterCallsMessages;
  final bool clusterNavigation;
  final bool clusterMusic;
  final bool clusterWeather;
  final bool btBackgroundService;

  bool get hasPairedScooter => btDeviceAddress.trim().isNotEmpty;

  double kmPerPercentForMode(String mode) {
    return switch (mode) {
      'eco' => kmPerPercentEco,
      'power' => kmPerPercentPower,
      _ => kmPerPercentMixed,
    };
  }

  double estimatedRangeKm([String mode = 'mixed']) {
    return (estimatedSocPercent * kmPerPercentForMode(mode)).clamp(0.0, 300.0);
  }

  static AppSettingsModel fromEntries(List<SettingsEntry> entries) {
    final map = <String, String>{
      for (final e in entries)
        if (e.deletedAt == null) e.key: e.value,
    };
    return AppSettingsModel(
      batteryCapacityKwh: double.tryParse(
              map[AppConstants.keyBatteryCapacityKwh] ?? '') ??
          AppConstants.defaultBatteryCapacityKwh,
      chargerEfficiency: double.tryParse(
              map[AppConstants.keyChargerEfficiency] ?? '') ??
          AppConstants.defaultChargerEfficiency,
      electricityRateInr: double.tryParse(
              map[AppConstants.keyElectricityRateInr] ?? '') ??
          AppConstants.defaultElectricityRateInr,
      units: map[AppConstants.keyUnits] ?? AppConstants.defaultUnits,
      reminderLeadDays: int.tryParse(
              map[AppConstants.keyReminderLeadDays] ?? '') ??
          AppConstants.defaultReminderLeadDays,
      odometerBaselineKm: double.tryParse(
              map[AppConstants.keyOdometerBaselineKm] ?? '') ??
          0.0,
      odometerBaselineAt: DateTime.tryParse(
                  map[AppConstants.keyOdometerBaselineAt] ?? '')
              ?.toUtc() ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      themeMode: map[AppConstants.keyThemeMode] ?? 'dark',
      estimatedSocPercent: (double.tryParse(
                  map[AppConstants.keyEstimatedSocPercent] ?? '') ??
              AppConstants.defaultEstimatedSocPercent)
          .clamp(0.0, 100.0),
      lastCalibratedSocPercent: (double.tryParse(
                  map[AppConstants.keyLastCalibratedSocPercent] ?? '') ??
              AppConstants.defaultEstimatedSocPercent)
          .clamp(0.0, 100.0),
      distanceSinceCalibrationKm: double.tryParse(
              map[AppConstants.keyDistanceSinceCalibrationKm] ?? '') ??
          0.0,
      kmPerPercentEco: (double.tryParse(
                  map[AppConstants.keyKmPerPercentEco] ?? '') ??
              AppConstants.defaultKmPerPercentEco)
          .clamp(0.4, 2.5),
      kmPerPercentMixed: (double.tryParse(
                  map[AppConstants.keyKmPerPercentMixed] ?? '') ??
              AppConstants.defaultKmPerPercentMixed)
          .clamp(0.4, 2.5),
      kmPerPercentPower: (double.tryParse(
                  map[AppConstants.keyKmPerPercentPower] ?? '') ??
              AppConstants.defaultKmPerPercentPower)
          .clamp(0.4, 2.5),
      btDeviceAddress: map[AppConstants.keyBtDeviceAddress] ?? '',
      btDeviceName: map[AppConstants.keyBtDeviceName] ?? '',
      btNotifyOnConnect:
          (map[AppConstants.keyBtNotifyOnConnect] ?? 'true') == 'true',
      btAutoStartRide:
          (map[AppConstants.keyBtAutoStartRide] ?? 'false') == 'true',
      btAutoStopAndPark:
          (map[AppConstants.keyBtAutoStopAndPark] ?? 'true') == 'true',
      btAutoParkOnDisconnect:
          (map[AppConstants.keyBtAutoParkOnDisconnect] ?? 'true') == 'true',
      lastClusterDteKm:
          double.tryParse(map[AppConstants.keyLastClusterDteKm] ?? ''),
      clusterCallsMessages:
          (map[AppConstants.keyClusterCallsMessages] ?? 'true') == 'true',
      clusterNavigation:
          (map[AppConstants.keyClusterNavigation] ?? 'true') == 'true',
      clusterMusic: (map[AppConstants.keyClusterMusic] ?? 'true') == 'true',
      clusterWeather:
          (map[AppConstants.keyClusterWeather] ?? 'true') == 'true',
      btBackgroundService:
          (map[AppConstants.keyBtBackgroundService] ?? 'false') == 'true',
    );
  }
}

class SettingsRepository {
  SettingsRepository(this._db);

  final AppDatabase _db;

  Stream<AppSettingsModel> watchSettings() {
    return (_db.select(_db.settingsEntries)
          ..where((t) => t.deletedAt.isNull()))
        .watch()
        .map(AppSettingsModel.fromEntries);
  }

  Future<AppSettingsModel> getSettings() async {
    final rows = await (_db.select(_db.settingsEntries)
          ..where((t) => t.deletedAt.isNull()))
        .get();
    return AppSettingsModel.fromEntries(rows);
  }

  Future<void> setValue(String key, String value) async {
    final now = DateTime.now().toUtc();
    final id = AppDatabase.settingIdForKey(key);
    await _db.into(_db.settingsEntries).insertOnConflictUpdate(
          SettingsEntriesCompanion.insert(
            id: id,
            key: key,
            value: value,
            updatedAt: now,
            deletedAt: const Value(null),
            isDirty: const Value(true),
          ),
        );
  }

  Future<void> setOdometerReading(double odometerKm) async {
    final now = DateTime.now().toUtc();
    await setValue(
      AppConstants.keyOdometerBaselineKm,
      odometerKm.toStringAsFixed(1),
    );
    await setValue(
      AppConstants.keyOdometerBaselineAt,
      now.toIso8601String(),
    );
  }

  /// Updates estimated SOC after a ride completes.
  Future<void> applyRideBatteryUsage({
    required double distanceKm,
    required String rideMode,
  }) async {
    final current = await getSettings();
    final kmPerPct = current.kmPerPercentForMode(rideMode);
    final usedPct = distanceKm / kmPerPct;
    final nextSoc = (current.estimatedSocPercent - usedPct).clamp(0.0, 100.0);
    await setValue(
      AppConstants.keyEstimatedSocPercent,
      nextSoc.toStringAsFixed(1),
    );
    await setValue(
      AppConstants.keyDistanceSinceCalibrationKm,
      (current.distanceSinceCalibrationKm + distanceKm).toStringAsFixed(2),
    );
  }

  /// Updates estimated SOC from a logged charge session's end %.
  Future<void> applyChargeSoc(int endPercent) async {
    final pct = endPercent.clamp(0, 100).toDouble();
    await setValue(AppConstants.keyEstimatedSocPercent, pct.toStringAsFixed(1));
    await setValue(
      AppConstants.keyLastCalibratedSocPercent,
      pct.toStringAsFixed(1),
    );
    await setValue(AppConstants.keyDistanceSinceCalibrationKm, '0.0');
  }

  /// Calibrates SOC against the scooter dashboard % and learns real-world km/%.
  Future<void> calibrateSocFromDashboard(
    double actualPercent, {
    String mode = 'mixed',
  }) async {
    final current = await getSettings();
    final clamped = actualPercent.clamp(0.0, 100.0);
    final dropPct = current.lastCalibratedSocPercent - clamped;
    if (current.distanceSinceCalibrationKm >= 5.0 && dropPct >= 5.0) {
      final observedKmPerPct =
          (current.distanceSinceCalibrationKm / dropPct).clamp(0.45, 2.2);
      final old = current.kmPerPercentForMode(mode);
      final learned = (old * 0.65) + (observedKmPerPct * 0.35);
      final targetKey = switch (mode) {
        'eco' => AppConstants.keyKmPerPercentEco,
        'power' => AppConstants.keyKmPerPercentPower,
        _ => AppConstants.keyKmPerPercentMixed,
      };
      await setValue(targetKey, learned.toStringAsFixed(3));
    }
    await setValue(
      AppConstants.keyEstimatedSocPercent,
      clamped.toStringAsFixed(1),
    );
    await setValue(
      AppConstants.keyLastCalibratedSocPercent,
      clamped.toStringAsFixed(1),
    );
    await setValue(AppConstants.keyDistanceSinceCalibrationKm, '0.0');
  }
}
