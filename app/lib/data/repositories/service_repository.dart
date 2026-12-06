import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../db/app_database.dart';

class ServiceRepository {
  ServiceRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Stream<List<ServiceItem>> watchItems() {
    return (_db.select(_db.serviceItems)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.dueDate)]))
        .watch();
  }

  Stream<List<ServiceLog>> watchLogs() {
    return (_db.select(_db.serviceLogs)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.completedAt)]))
        .watch();
  }

  Future<List<ServiceItem>> getActiveItems() {
    return (_db.select(_db.serviceItems)
          ..where((t) => t.deletedAt.isNull() & t.doneAt.isNull()))
        .get();
  }

  Future<ServiceItem> saveItem({
    String? id,
    required String title,
    String type = 'custom',
    DateTime? dueDate,
    double? dueKm,
    int? recurrenceDays,
    double? recurrenceKm,
    String? note,
  }) async {
    final now = DateTime.now().toUtc();
    final recordId = id ?? _uuid.v4();
    await _db.into(_db.serviceItems).insertOnConflictUpdate(
          ServiceItemsCompanion.insert(
            id: recordId,
            title: title,
            type: Value(type),
            dueDate: Value(dueDate?.toUtc()),
            dueKm: Value(dueKm),
            recurrenceDays: Value(recurrenceDays),
            recurrenceKm: Value(recurrenceKm),
            doneAt: const Value(null),
            note: Value(note),
            updatedAt: now,
            deletedAt: const Value(null),
            isDirty: const Value(true),
          ),
        );
    return (_db.select(_db.serviceItems)..where((t) => t.id.equals(recordId)))
        .getSingle();
  }

  /// Marks an item done, logs history, and advances dueDate/dueKm if recurring.
  Future<void> markDone({
    required ServiceItem item,
    double? odometerKm,
    double? costInr,
    String? note,
  }) async {
    final now = DateTime.now().toUtc();

    await _db.transaction(() async {
      await _db.into(_db.serviceLogs).insert(
            ServiceLogsCompanion.insert(
              id: _uuid.v4(),
              serviceItemId: Value(item.id),
              title: item.title,
              completedAt: now,
              odometerKm: Value(odometerKm),
              costInr: Value(costInr),
              note: Value(note ?? item.note),
              updatedAt: now,
              isDirty: const Value(true),
            ),
          );

      final isRecurring =
          (item.recurrenceDays != null && item.recurrenceDays! > 0) ||
              (item.recurrenceKm != null && item.recurrenceKm! > 0);

      if (isRecurring) {
        final nextDueDate = item.recurrenceDays != null
            ? now.add(Duration(days: item.recurrenceDays!))
            : item.dueDate;
        final nextDueKm = item.recurrenceKm != null
            ? (odometerKm ?? item.dueKm ?? 0.0) + item.recurrenceKm!
            : item.dueKm;

        await (_db.update(_db.serviceItems)
              ..where((t) => t.id.equals(item.id)))
            .write(
          ServiceItemsCompanion(
            dueDate: Value(nextDueDate),
            dueKm: Value(nextDueKm),
            doneAt: const Value(null),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );
      } else {
        await (_db.update(_db.serviceItems)
              ..where((t) => t.id.equals(item.id)))
            .write(
          ServiceItemsCompanion(
            doneAt: Value(now),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );
      }
    });
  }

  Future<void> softDeleteItem(String id) async {
    final now = DateTime.now().toUtc();
    await (_db.update(_db.serviceItems)..where((t) => t.id.equals(id))).write(
      ServiceItemsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        isDirty: const Value(true),
      ),
    );
  }
}
