import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../db/app_database.dart';

class ExpenseRepository {
  ExpenseRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Stream<List<Expense>> watchExpenses() {
    return (_db.select(_db.expenses)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.date)]))
        .watch();
  }

  Future<void> addOrUpdate({
    String? id,
    required DateTime date,
    required String category,
    required double amountInr,
    double? odometerKm,
    String? note,
  }) async {
    final now = DateTime.now().toUtc();
    final recordId = id ?? _uuid.v4();
    await _db.into(_db.expenses).insertOnConflictUpdate(
          ExpensesCompanion.insert(
            id: recordId,
            date: date.toUtc(),
            category: Value(category),
            amountInr: amountInr,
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
    await (_db.update(_db.expenses)..where((t) => t.id.equals(id))).write(
      ExpensesCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        isDirty: const Value(true),
      ),
    );
  }
}
