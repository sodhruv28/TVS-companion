class AppConstants {
  static const String appName = 'iQube Cockpit';
  static const String packageName = 'com.iqube.iqube_companion';

  // OpenStreetMap tile policy requires a clear custom User-Agent / package name.
  static const String osmTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String osmUserAgent = 'com.iqube.iqube_companion/0.3';

  // Default TVS iQube settings
  static const double defaultBatteryCapacityKwh = 3.4;
  static const double defaultChargerEfficiency = 0.88;
  static const double defaultElectricityRateInr = 8.0;
  static const String defaultUnits = 'km';
  static const int defaultReminderLeadDays = 7;

  // Configured via --dart-define=API_URL=... for release; defaults to local/Wi-Fi dev host.
  static const String defaultServerUrl = String.fromEnvironment(
    'API_URL',
    // defaultValue: 'http://127.0.0.1:8000',
    defaultValue: 'http://192.168.29.235:8000',
  );

  // Live Battery & Range Estimator defaults (3.4 kWh TVS iQube)
  static const double defaultEstimatedSocPercent = 80.0;
  static const double defaultKmPerPercentEco = 1.05;
  static const double defaultKmPerPercentMixed = 0.92;
  static const double defaultKmPerPercentPower = 0.78;
  static const double defaultPetrolPriceInr = 105.0;
  static const double defaultPetrolKmPerLiter = 45.0;

  // GPS filtering thresholds
  static const double maxAcceptableAccuracyMeters = 35.0;
  static const double minSegmentMovementMeters = 4.0;
  static const double maxPlausibleSpeedKmh = 110.0;
  static const int stationaryIdleAlertMinutes = 10;

  // Deterministic setting keys
  static const String keyBatteryCapacityKwh = 'batteryCapacityKwh';
  static const String keyChargerEfficiency = 'chargerEfficiency';
  static const String keyElectricityRateInr = 'electricityRateInr';
  static const String keyUnits = 'units';
  static const String keyReminderLeadDays = 'reminderLeadDays';
  static const String keyOdometerBaselineKm = 'odometerBaselineKm';
  static const String keyOdometerBaselineAt = 'odometerBaselineAt';
  static const String keyThemeMode = 'themeMode';

  static const String keyEstimatedSocPercent = 'estimatedSocPercent';
  static const String keyLastCalibratedSocPercent = 'lastCalibratedSocPercent';
  static const String keyDistanceSinceCalibrationKm = 'distanceSinceCalibrationKm';
  static const String keyKmPerPercentEco = 'kmPerPercentEco';
  static const String keyKmPerPercentMixed = 'kmPerPercentMixed';
  static const String keyKmPerPercentPower = 'kmPerPercentPower';

  // Bluetooth connectivity & automation keys
  static const String keyBtDeviceAddress = 'btDeviceAddress';
  static const String keyBtDeviceName = 'btDeviceName';
  static const String keyBtNotifyOnConnect = 'btNotifyOnConnect';
  static const String keyBtAutoStartRide = 'btAutoStartRide';
  static const String keyBtAutoStopAndPark = 'btAutoStopAndPark';
  static const String keyBtAutoParkOnDisconnect = 'btAutoParkOnDisconnect';
  static const String keyLastClusterDteKm = 'lastClusterDteKm';

  // Cluster display & background BLE feature keys
  static const String keyClusterCallsMessages = 'clusterCallsMessages';
  static const String keyClusterNavigation = 'clusterNavigation';
  static const String keyClusterMusic = 'clusterMusic';
  static const String keyClusterWeather = 'clusterWeather';
  static const String keyBtBackgroundService = 'btBackgroundService';
}
