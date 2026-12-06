import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../db/app_database.dart';

class ParkingRepository {
  ParkingRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Stream<ParkingSpot?> watchLatestParking() {
    return (_db.select(_db.parkingSpots)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.savedAt)])
          ..limit(1))
        .watchSingleOrNull();
  }

  Stream<List<ParkingSpot>> watchParkingHistory() {
    return (_db.select(_db.parkingSpots)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.savedAt)]))
        .watch();
  }

  Future<ParkingSpot> saveParking({
    required double lat,
    required double lng,
    String? rideId,
    bool isAutoSaved = false,
    String? note,
  }) async {
    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    await _db.into(_db.parkingSpots).insert(
          ParkingSpotsCompanion.insert(
            id: id,
            rideId: Value(rideId),
            lat: lat,
            lng: lng,
            savedAt: now,
            isAutoSaved: Value(isAutoSaved),
            note: Value(note),
            updatedAt: now,
            isDirty: const Value(true),
          ),
        );
    return (_db.select(_db.parkingSpots)..where((t) => t.id.equals(id)))
        .getSingle();
  }

  Future<void> updateNote(String id, String? note) async {
    final now = DateTime.now().toUtc();
    await (_db.update(_db.parkingSpots)..where((t) => t.id.equals(id))).write(
      ParkingSpotsCompanion(
        note: Value(note),
        updatedAt: Value(now),
        isDirty: const Value(true),
      ),
    );
  }
}
