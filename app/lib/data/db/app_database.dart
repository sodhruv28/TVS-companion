import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants.dart';

part 'app_database.g.dart';

class Rides extends Table {
  TextColumn get id => text()();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  TextColumn get status => text().withDefault(const Constant('completed'))();
  RealColumn get distanceKm => real().withDefault(const Constant(0.0))();
  IntColumn get durationSec => integer().withDefault(const Constant(0))();
  RealColumn get avgSpeed => real().withDefault(const Constant(0.0))();
  RealColumn get maxSpeed => real().withDefault(const Constant(0.0))();
  RealColumn get startLat => real().nullable()();
  RealColumn get startLng => real().nullable()();
  RealColumn get endLat => real().nullable()();
  RealColumn get endLng => real().nullable()();
  TextColumn get rideMode => text().withDefault(const Constant('mixed'))();
  TextColumn get pointsJson => text().withDefault(const Constant('[]'))();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

class RidePoints extends Table {
  IntColumn get localId => integer().autoIncrement()();
  TextColumn get rideId => text()();
  RealColumn get lat => real()();
  RealColumn get lng => real()();
  RealColumn get speed => real().withDefault(const Constant(0.0))();
  RealColumn get accuracy => real().nullable()();
  DateTimeColumn get timestamp => dateTime()();
}

class ParkingSpots extends Table {
  TextColumn get id => text()();
  TextColumn get rideId => text().nullable()();
  RealColumn get lat => real()();
  RealColumn get lng => real()();
  DateTimeColumn get savedAt => dateTime()();
  BoolColumn get isAutoSaved => boolean().withDefault(const Constant(false))();
  TextColumn get note => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

class ChargeSessions extends Table {
  TextColumn get id => text()();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  IntColumn get startPercent => integer()();
  IntColumn get endPercent => integer()();
  RealColumn get kwh => real().nullable()();
  RealColumn get costInr => real().nullable()();
  RealColumn get odometerKm => real().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

class ServiceItems extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get type => text().withDefault(const Constant('custom'))();
  DateTimeColumn get dueDate => dateTime().nullable()();
  RealColumn get dueKm => real().nullable()();
  IntColumn get recurrenceDays => integer().nullable()();
  RealColumn get recurrenceKm => real().nullable()();
  DateTimeColumn get doneAt => dateTime().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

class ServiceLogs extends Table {
  TextColumn get id => text()();
  TextColumn get serviceItemId => text().nullable()();
  TextColumn get title => text()();
  DateTimeColumn get completedAt => dateTime()();
  RealColumn get odometerKm => real().nullable()();
  RealColumn get costInr => real().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

class SettingsEntries extends Table {
  TextColumn get id => text()();
  TextColumn get key => text().unique()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

class Expenses extends Table {
  TextColumn get id => text()();
  DateTimeColumn get date => dateTime()();
  TextColumn get category => text().withDefault(const Constant('other'))();
  RealColumn get amountInr => real()();
  RealColumn get odometerKm => real().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

class VehicleDocuments extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get docType => text().withDefault(const Constant('other'))();
  TextColumn get fileName => text()();
  TextColumn get mimeType =>
      text().withDefault(const Constant('application/octet-stream'))();
  IntColumn get fileSize => integer().withDefault(const Constant(0))();
  TextColumn get localPath => text().nullable()();
  BoolColumn get hasRemoteFile =>
      boolean().withDefault(const Constant(false))();
  DateTimeColumn get expiryDate => dateTime().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, 'iqube_companion.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}

@DriftDatabase(
  tables: [
    Rides,
    RidePoints,
    ParkingSpots,
    ChargeSessions,
    ServiceItems,
    ServiceLogs,
    SettingsEntries,
    Expenses,
    VehicleDocuments,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(expenses);
            await m.createTable(vehicleDocuments);
          }
        },
      );

  static const _uuid = Uuid();

  /// Deterministic UUIDv5 per setting key so multiple installs converge cleanly.
  static String settingIdForKey(String key) {
    return _uuid.v5(Namespace.url.value, 'iqube-setting:$key');
  }

  /// Seeds default EV settings & sample EV service items on first launch.
  Future<void> seedDefaultsIfNeeded() async {
    final now = DateTime.now().toUtc();
    final defaults = <String, String>{
      AppConstants.keyBatteryCapacityKwh:
          AppConstants.defaultBatteryCapacityKwh.toString(),
      AppConstants.keyChargerEfficiency:
          AppConstants.defaultChargerEfficiency.toString(),
      AppConstants.keyElectricityRateInr:
          AppConstants.defaultElectricityRateInr.toString(),
      AppConstants.keyUnits: AppConstants.defaultUnits,
      AppConstants.keyReminderLeadDays:
          AppConstants.defaultReminderLeadDays.toString(),
      AppConstants.keyOdometerBaselineKm: '0.0',
      AppConstants.keyOdometerBaselineAt: now.toIso8601String(),
      AppConstants.keyThemeMode: 'dark',
      AppConstants.keyEstimatedSocPercent:
          AppConstants.defaultEstimatedSocPercent.toString(),
      AppConstants.keyLastCalibratedSocPercent:
          AppConstants.defaultEstimatedSocPercent.toString(),
      AppConstants.keyDistanceSinceCalibrationKm: '0.0',
      AppConstants.keyKmPerPercentEco:
          AppConstants.defaultKmPerPercentEco.toString(),
      AppConstants.keyKmPerPercentMixed:
          AppConstants.defaultKmPerPercentMixed.toString(),
      AppConstants.keyKmPerPercentPower:
          AppConstants.defaultKmPerPercentPower.toString(),
      AppConstants.keyBtDeviceAddress: '',
      AppConstants.keyBtDeviceName: '',
      AppConstants.keyBtNotifyOnConnect: 'true',
      AppConstants.keyBtAutoStartRide: 'false',
      AppConstants.keyBtAutoStopAndPark: 'true',
      AppConstants.keyBtAutoParkOnDisconnect: 'true',
      AppConstants.keyClusterCallsMessages: 'true',
      AppConstants.keyClusterNavigation: 'true',
      AppConstants.keyClusterMusic: 'true',
      AppConstants.keyClusterWeather: 'true',
      AppConstants.keyBtBackgroundService: 'false',
    };

    for (final entry in defaults.entries) {
      final existing = await (select(settingsEntries)
            ..where((t) => t.key.equals(entry.key)))
          .getSingleOrNull();
      if (existing == null) {
        await into(settingsEntries).insert(
          SettingsEntriesCompanion.insert(
            id: settingIdForKey(entry.key),
            key: entry.key,
            value: entry.value,
            updatedAt: now,
            isDirty: const Value(false),
          ),
        );
      }
    }

    final existingService = await select(serviceItems).get();
    if (existingService.isEmpty) {
      final defaultItems = [
        ServiceItemsCompanion.insert(
          id: _uuid.v5(Namespace.url.value, 'iqube-default-service:periodic'),
          title: 'Periodic Service',
          type: const Value('service'),
          dueDate: Value(now.add(const Duration(days: 180))),
          dueKm: const Value(4000.0),
          recurrenceDays: const Value(180),
          recurrenceKm: const Value(4000.0),
          note: const Value('TVS iQube 6-month / 4,000 km inspection'),
          updatedAt: now,
          isDirty: const Value(false),
        ),
        ServiceItemsCompanion.insert(
          id: _uuid.v5(Namespace.url.value, 'iqube-default-service:tyre'),
          title: 'Tyre Pressure Check',
          type: const Value('tyre'),
          dueDate: Value(now.add(const Duration(days: 14))),
          recurrenceDays: const Value(14),
          note: const Value('Recommended: 24 PSI front / 32 PSI rear'),
          updatedAt: now,
          isDirty: const Value(false),
        ),
        ServiceItemsCompanion.insert(
          id: _uuid.v5(Namespace.url.value, 'iqube-default-service:insurance'),
          title: 'Insurance Renewal',
          type: const Value('insurance'),
          dueDate: Value(now.add(const Duration(days: 365))),
          recurrenceDays: const Value(365),
          note: const Value('Two-wheeler EV policy (no PUC required for EV)'),
          updatedAt: now,
          isDirty: const Value(false),
        ),
      ];
      for (final item in defaultItems) {
        await into(serviceItems).insert(item, mode: InsertMode.insertOrIgnore);
      }
    }
  }
}
