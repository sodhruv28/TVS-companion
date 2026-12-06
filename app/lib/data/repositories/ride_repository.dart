import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/geo_utils.dart';
import '../db/app_database.dart';

class RideRepository {
  RideRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Stream<List<Ride>> watchCompletedRides() {
    return (_db.select(_db.rides)
          ..where((t) => t.deletedAt.isNull() & t.status.equals('completed'))
          ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
        .watch();
  }

  Future<Ride?> getActiveRide() async {
    return (_db.select(_db.rides)
          ..where((t) => t.deletedAt.isNull() & t.status.equals('active'))
          ..orderBy([(t) => OrderingTerm.desc(t.startedAt)])
          ..limit(1))
        .getSingleOrNull();
  }

  /// Discards orphaned 0-point active rides superseded by a newer ride.
  Future<void> cleanupOrphanedActiveRides() async {
    final activeList = await (_db.select(_db.rides)
          ..where((t) => t.deletedAt.isNull() & t.status.equals('active'))
          ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
        .get();
    if (activeList.isEmpty) return;

    final latestCompleted = await (_db.select(_db.rides)
          ..where((t) => t.deletedAt.isNull() & t.status.equals('completed'))
          ..orderBy([(t) => OrderingTerm.desc(t.startedAt)])
          ..limit(1))
        .getSingleOrNull();

    for (var i = 0; i < activeList.length; i++) {
      final r = activeList[i];
      final pts = await getPointsForRide(r);
      final isOlderDuplicate = i > 0;
      final isSupersededGhost = pts.isEmpty &&
          latestCompleted != null &&
          latestCompleted.startedAt.isAfter(r.startedAt);
      if (isOlderDuplicate || isSupersededGhost) {
        await discardActiveRide(r.id);
      }
    }
  }

  Future<List<GpsSample>> getPointsForRide(Ride ride) async {
    final liveRows = await (_db.select(_db.ridePoints)
          ..where((t) => t.rideId.equals(ride.id))
          ..orderBy([(t) => OrderingTerm.asc(t.timestamp)]))
        .get();
    if (liveRows.isNotEmpty) {
      return liveRows
          .map(
            (r) => GpsSample(
              lat: r.lat,
              lng: r.lng,
              speedKmh: r.speed,
              accuracyMeters: r.accuracy,
              timestamp: r.timestamp.toUtc(),
            ),
          )
          .toList();
    }
    final decoded = jsonDecode(ride.pointsJson) as List<dynamic>;
    return decoded
        .map((e) => GpsSample.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Ride> startRide({String rideMode = 'mixed'}) async {
    final existing = await getActiveRide();
    if (existing != null) return existing;

    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    final companion = RidesCompanion.insert(
      id: id,
      startedAt: now,
      status: const Value('active'),
      rideMode: Value(rideMode),
      updatedAt: now,
      isDirty: const Value(true),
    );
    await _db.into(_db.rides).insert(companion);
    return (_db.select(_db.rides)..where((t) => t.id.equals(id))).getSingle();
  }

  Future<void> appendPoint(String rideId, GpsSample point) async {
    await _db.into(_db.ridePoints).insert(
          RidePointsCompanion.insert(
            rideId: rideId,
            lat: point.lat,
            lng: point.lng,
            speed: Value(point.speedKmh),
            accuracy: Value(point.accuracyMeters),
            timestamp: point.timestamp.toUtc(),
          ),
        );
  }

  Future<Ride> finishRide({
    required String rideId,
    required int durationSec,
    required String rideMode,
  }) async {
    final existing =
        await (_db.select(_db.rides)..where((t) => t.id.equals(rideId)))
            .getSingle();
    final points = await getPointsForRide(existing);
    final now = DateTime.now().toUtc();
    final distanceKm = GeoUtils.computeRouteDistanceKm(points);
    final safeDuration = durationSec > 0
        ? durationSec
        : now.difference(existing.startedAt).inSeconds.clamp(1, 86400);
    final avgSpeed =
        safeDuration > 0 ? distanceKm / (safeDuration / 3600.0) : 0.0;
    final maxSpeed = points.fold<double>(
      0.0,
      (prev, p) => p.speedKmh > prev ? p.speedKmh : prev,
    );

    final encodedPoints = jsonEncode(points.map((p) => p.toJson()).toList());

    await (_db.update(_db.rides)..where((t) => t.id.equals(rideId))).write(
      RidesCompanion(
        endedAt: Value(now),
        status: const Value('completed'),
        distanceKm: Value(distanceKm),
        durationSec: Value(safeDuration),
        avgSpeed: Value(avgSpeed),
        maxSpeed: Value(maxSpeed),
        startLat: Value(points.isNotEmpty ? points.first.lat : null),
        startLng: Value(points.isNotEmpty ? points.first.lng : null),
        endLat: Value(points.isNotEmpty ? points.last.lat : null),
        endLng: Value(points.isNotEmpty ? points.last.lng : null),
        rideMode: Value(rideMode),
        pointsJson: Value(encodedPoints),
        updatedAt: Value(now),
        isDirty: const Value(true),
      ),
    );

    return (_db.select(_db.rides)..where((t) => t.id.equals(rideId)))
        .getSingle();
  }

  Future<void> discardActiveRide(String rideId) async {
    await (_db.delete(_db.ridePoints)..where((t) => t.rideId.equals(rideId)))
        .go();
    await (_db.delete(_db.rides)..where((t) => t.id.equals(rideId))).go();
  }

  Future<void> softDeleteRide(String rideId) async {
    final now = DateTime.now().toUtc();
    await (_db.update(_db.rides)..where((t) => t.id.equals(rideId))).write(
      RidesCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        isDirty: const Value(true),
      ),
    );
  }
}
