import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../db/app_database.dart';

class ChargeRepository {
  ChargeRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Stream<List<ChargeSession>> watchSessions() {
    return (_db.select(_db.chargeSessions)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
        .watch();
  }

  Future<void> addOrUpdateSession({
    String? id,
    required DateTime startedAt,
    DateTime? endedAt,
    required int startPercent,
    required int endPercent,
    double? kwh,
    double? costInr,
    double? odometerKm,
    String? note,
  }) async {
    final now = DateTime.now().toUtc();
    final recordId = id ?? _uuid.v4();
    await _db.into(_db.chargeSessions).insertOnConflictUpdate(
          ChargeSessionsCompanion.insert(
            id: recordId,
            startedAt: startedAt.toUtc(),
            endedAt: Value(endedAt?.toUtc()),
            startPercent: startPercent,
            endPercent: endPercent,
            kwh: Value(kwh),
            costInr: Value(costInr),
            odometerKm: Value(odometerKm),
            note: Value(note),
            updatedAt: now,
            deletedAt: const Value(null),
            isDirty: const Value(true),
          ),
        );
  }

  Future<void> softDelete(String id) async {
    final now = DateTime.now().toUtc();
    await (_db.update(_db.chargeSessions)..where((t) => t.id.equals(id))).write(
      ChargeSessionsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        isDirty: const Value(true),
      ),
    );
  }
}
