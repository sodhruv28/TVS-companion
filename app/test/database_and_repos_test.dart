import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iqube_companion/core/geo_utils.dart';
import 'package:iqube_companion/data/db/app_database.dart';
import 'package:iqube_companion/data/repositories/expense_repository.dart';
import 'package:iqube_companion/data/repositories/ride_repository.dart';
import 'package:iqube_companion/data/repositories/service_repository.dart';
import 'package:iqube_companion/data/repositories/settings_repository.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedDefaultsIfNeeded();
  });

  tearDown(() async {
    await db.close();
  });

  test('Seeds 3.4 kWh iQube defaults and EV reminders (no PUC)', () async {
    final settingsRepo = SettingsRepository(db);
    final settings = await settingsRepo.getSettings();
    expect(settings.batteryCapacityKwh, 3.4);
    expect(settings.chargerEfficiency, 0.88);

    final serviceRepo = ServiceRepository(db);
    final items = await serviceRepo.getActiveItems();
    expect(items.length, 3);
    expect(
      items.any((i) => i.title.toLowerCase().contains('puc')),
      isFalse,
    );
  });

  test('Ride lifecycle persists points and calculates stats', () async {
    final repo = RideRepository(db);
    final ride = await repo.startRide(rideMode: 'eco');
    expect(ride.status, 'active');

    final t0 = DateTime.utc(2026, 12, 6, 10, 0, 0);
    await repo.appendPoint(
      ride.id,
      GpsSample(
        lat: 12.9700,
        lng: 77.5946,
        speedKmh: 25,
        accuracyMeters: 6,
        timestamp: t0,
      ),
    );
    await repo.appendPoint(
      ride.id,
      GpsSample(
        lat: 12.9800,
        lng: 77.5946,
        speedKmh: 35,
        accuracyMeters: 6,
        timestamp: t0.add(const Duration(minutes: 3)),
      ),
    );

    final finished = await repo.finishRide(
      rideId: ride.id,
      durationSec: 180,
      rideMode: 'eco',
    );
    expect(finished.status, 'completed');
    expect(finished.distanceKm, greaterThan(1.0));
    expect(finished.maxSpeed, 35.0);

    final pts = await repo.getPointsForRide(finished);
    expect(pts.length, 2);
  });

  test('Completing recurring service item logs history and advances due date',
      () async {
    final serviceRepo = ServiceRepository(db);
    final items = await serviceRepo.getActiveItems();
    final periodic = items.firstWhere((i) => i.title == 'Periodic Service');
    final oldDueDate = periodic.dueDate!;

    await serviceRepo.markDone(
      item: periodic,
      odometerKm: 4120.0,
      costInr: 450.0,
      note: 'Brake check & lube',
    );

    final logs = await serviceRepo.watchLogs().first;
    expect(logs.length, 1);
    expect(logs.first.odometerKm, 4120.0);

    final refreshed = (await serviceRepo.getActiveItems())
        .firstWhere((i) => i.id == periodic.id);
    expect(refreshed.doneAt, isNull);
    expect(refreshed.dueKm, 8120.0);
    expect(refreshed.dueDate!.isAfter(oldDueDate) || refreshed.dueDate != oldDueDate, isTrue);
  });

  test('Battery & range estimator updates on ride, charge, and calibration',
      () async {
    final settingsRepo = SettingsRepository(db);
    await settingsRepo.applyChargeSoc(90);
    var s = await settingsRepo.getSettings();
    expect(s.estimatedSocPercent, 90.0);

    await settingsRepo.applyRideBatteryUsage(
      distanceKm: 18.4,
      rideMode: 'mixed',
    );
    s = await settingsRepo.getSettings();
    expect(s.estimatedSocPercent, closeTo(70.0, 0.5));
    expect(s.distanceSinceCalibrationKm, closeTo(18.4, 0.01));

    await settingsRepo.calibrateSocFromDashboard(65.0, mode: 'mixed');
    s = await settingsRepo.getSettings();
    expect(s.estimatedSocPercent, 65.0);
    expect(s.distanceSinceCalibrationKm, 0.0);
  });

  test('ExpenseRepository adds and soft-deletes expenses', () async {
    final expRepo = ExpenseRepository(db);
    await expRepo.addOrUpdate(
      date: DateTime.utc(2026, 12, 6),
      category: 'accessories',
      amountInr: 1250.0,
      odometerKm: 24095.0,
      note: 'Floor mat',
    );

    final list = await expRepo.watchExpenses().first;
    expect(list.length, 1);
    expect(list.first.amountInr, 1250.0);

    await expRepo.softDelete(list.first.id);
    final afterDelete = await expRepo.watchExpenses().first;
    expect(afterDelete, isEmpty);
  });

  test('RideRepository prevents duplicate active rides and cleans orphans',
      () async {
    final rideRepo = RideRepository(db);
    final first = await rideRepo.startRide(rideMode: 'eco');
    final second = await rideRepo.startRide(rideMode: 'eco');
    expect(second.id, first.id);

    await rideRepo.finishRide(
      rideId: first.id,
      durationSec: 12,
      rideMode: 'eco',
    );
    await rideRepo.cleanupOrphanedActiveRides();
    expect(await rideRepo.getActiveRide(), isNull);
  });
}
