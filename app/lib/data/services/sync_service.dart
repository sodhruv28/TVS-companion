import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../repositories/document_repository.dart';
import 'api_client.dart';
import 'notification_service.dart';

class SyncResult {
  const SyncResult({
    required this.pushedCount,
    required this.pulledCount,
    required this.syncedAt,
  });

  final int pushedCount;
  final int pulledCount;
  final DateTime syncedAt;
}

class SyncService {
  SyncService(this._db, this._api, this._notifications);

  final AppDatabase _db;
  final ApiClient _api;
  final NotificationService _notifications;

  Future<int> countPendingDirty() async {
    final r = await (_db.select(_db.rides)
          ..where((t) => t.isDirty.equals(true) & t.status.equals('completed')))
        .get();
    final p = await (_db.select(_db.parkingSpots)
          ..where((t) => t.isDirty.equals(true)))
        .get();
    final c = await (_db.select(_db.chargeSessions)
          ..where((t) => t.isDirty.equals(true)))
        .get();
    final si = await (_db.select(_db.serviceItems)
          ..where((t) => t.isDirty.equals(true)))
        .get();
    final sl = await (_db.select(_db.serviceLogs)
          ..where((t) => t.isDirty.equals(true)))
        .get();
    final st = await (_db.select(_db.settingsEntries)
          ..where((t) => t.isDirty.equals(true)))
        .get();
    final ex = await (_db.select(_db.expenses)
          ..where((t) => t.isDirty.equals(true)))
        .get();
    final doc = await (_db.select(_db.vehicleDocuments)
          ..where((t) => t.isDirty.equals(true)))
        .get();
    return r.length +
        p.length +
        c.length +
        si.length +
        sl.length +
        st.length +
        ex.length +
        doc.length;
  }

  Future<SyncResult> syncNow() async {
    final session = await _api.getAuthSession();
    if (!session.isLoggedIn) {
      throw StateError('Not signed in to backend');
    }

    final lastSyncedIso = await _api.getLastSyncedAt();

    final dirtyRides = await (_db.select(_db.rides)
          ..where((t) => t.isDirty.equals(true) & t.status.equals('completed')))
        .get();
    final dirtyParking = await (_db.select(_db.parkingSpots)
          ..where((t) => t.isDirty.equals(true)))
        .get();
    final dirtyCharges = await (_db.select(_db.chargeSessions)
          ..where((t) => t.isDirty.equals(true)))
        .get();
    final dirtyServiceItems = await (_db.select(_db.serviceItems)
          ..where((t) => t.isDirty.equals(true)))
        .get();
    final dirtyServiceLogs = await (_db.select(_db.serviceLogs)
          ..where((t) => t.isDirty.equals(true)))
        .get();
    final dirtySettings = await (_db.select(_db.settingsEntries)
          ..where((t) => t.isDirty.equals(true)))
        .get();
    final dirtyExpenses = await (_db.select(_db.expenses)
          ..where((t) => t.isDirty.equals(true)))
        .get();
    final dirtyDocuments = await (_db.select(_db.vehicleDocuments)
          ..where((t) => t.isDirty.equals(true)))
        .get();

    final pushedCount = dirtyRides.length +
        dirtyParking.length +
        dirtyCharges.length +
        dirtyServiceItems.length +
        dirtyServiceLogs.length +
        dirtySettings.length +
        dirtyExpenses.length +
        dirtyDocuments.length;

    final payload = <String, dynamic>{
      'lastSyncedAt': lastSyncedIso,
      'changes': {
        'rides': dirtyRides
            .map(
              (r) => {
                'id': r.id,
                'updatedAt': r.updatedAt.toUtc().toIso8601String(),
                'deletedAt': r.deletedAt?.toUtc().toIso8601String(),
                'startedAt': r.startedAt.toUtc().toIso8601String(),
                'endedAt': r.endedAt?.toUtc().toIso8601String(),
                'status': r.status,
                'distanceKm': r.distanceKm,
                'durationSec': r.durationSec,
                'avgSpeed': r.avgSpeed,
                'maxSpeed': r.maxSpeed,
                'startLat': r.startLat,
                'startLng': r.startLng,
                'endLat': r.endLat,
                'endLng': r.endLng,
                'rideMode': r.rideMode,
                'points': jsonDecode(r.pointsJson),
              },
            )
            .toList(),
        'parkingSpots': dirtyParking
            .map(
              (p) => {
                'id': p.id,
                'updatedAt': p.updatedAt.toUtc().toIso8601String(),
                'deletedAt': p.deletedAt?.toUtc().toIso8601String(),
                'rideId': p.rideId,
                'lat': p.lat,
                'lng': p.lng,
                'savedAt': p.savedAt.toUtc().toIso8601String(),
                'isAutoSaved': p.isAutoSaved,
                'note': p.note,
              },
            )
            .toList(),
        'chargeSessions': dirtyCharges
            .map(
              (c) => {
                'id': c.id,
                'updatedAt': c.updatedAt.toUtc().toIso8601String(),
                'deletedAt': c.deletedAt?.toUtc().toIso8601String(),
                'startedAt': c.startedAt.toUtc().toIso8601String(),
                'endedAt': c.endedAt?.toUtc().toIso8601String(),
                'startPercent': c.startPercent,
                'endPercent': c.endPercent,
                'kwh': c.kwh,
                'costInr': c.costInr,
                'odometerKm': c.odometerKm,
                'note': c.note,
              },
            )
            .toList(),
        'serviceItems': dirtyServiceItems
            .map(
              (s) => {
                'id': s.id,
                'updatedAt': s.updatedAt.toUtc().toIso8601String(),
                'deletedAt': s.deletedAt?.toUtc().toIso8601String(),
                'title': s.title,
                'type': s.type,
                'dueDate': s.dueDate?.toUtc().toIso8601String(),
                'dueKm': s.dueKm,
                'recurrenceDays': s.recurrenceDays,
                'recurrenceKm': s.recurrenceKm,
                'doneAt': s.doneAt?.toUtc().toIso8601String(),
                'note': s.note,
              },
            )
            .toList(),
        'serviceLogs': dirtyServiceLogs
            .map(
              (l) => {
                'id': l.id,
                'updatedAt': l.updatedAt.toUtc().toIso8601String(),
                'deletedAt': l.deletedAt?.toUtc().toIso8601String(),
                'serviceItemId': l.serviceItemId,
                'title': l.title,
                'completedAt': l.completedAt.toUtc().toIso8601String(),
                'odometerKm': l.odometerKm,
                'costInr': l.costInr,
                'note': l.note,
              },
            )
            .toList(),
        'settings': dirtySettings
            .map(
              (st) => {
                'id': st.id,
                'updatedAt': st.updatedAt.toUtc().toIso8601String(),
                'deletedAt': st.deletedAt?.toUtc().toIso8601String(),
                'key': st.key,
                'value': st.value,
              },
            )
            .toList(),
        'expenses': dirtyExpenses
            .map(
              (ex) => {
                'id': ex.id,
                'updatedAt': ex.updatedAt.toUtc().toIso8601String(),
                'deletedAt': ex.deletedAt?.toUtc().toIso8601String(),
                'date': ex.date.toUtc().toIso8601String(),
                'category': ex.category,
                'amountInr': ex.amountInr,
                'odometerKm': ex.odometerKm,
                'note': ex.note,
              },
            )
            .toList(),
        'documents': dirtyDocuments
            .map(
              (d) => {
                'id': d.id,
                'updatedAt': d.updatedAt.toUtc().toIso8601String(),
                'deletedAt': d.deletedAt?.toUtc().toIso8601String(),
                'title': d.title,
                'docType': d.docType,
                'fileName': d.fileName,
                'mimeType': d.mimeType,
                'fileSize': d.fileSize,
                'hasRemoteFile': d.hasRemoteFile,
                'expiryDate': d.expiryDate?.toUtc().toIso8601String(),
                'note': d.note,
              },
            )
            .toList(),
      },
    };

    final resp = await _api.postSync(payload);
    final serverTimeStr = resp['serverTime'] as String;
    final changes = resp['changes'] as Map<String, dynamic>;

    var pulledCount = 0;

    await _db.transaction(() async {
      // Mark pushed records clean if unchanged during HTTP flight
      for (final r in dirtyRides) {
        await (_db.update(_db.rides)
              ..where(
                (t) => t.id.equals(r.id) & t.updatedAt.equals(r.updatedAt),
              ))
            .write(const RidesCompanion(isDirty: Value(false)));
      }
      for (final p in dirtyParking) {
        await (_db.update(_db.parkingSpots)
              ..where(
                (t) => t.id.equals(p.id) & t.updatedAt.equals(p.updatedAt),
              ))
            .write(const ParkingSpotsCompanion(isDirty: Value(false)));
      }
      for (final c in dirtyCharges) {
        await (_db.update(_db.chargeSessions)
              ..where(
                (t) => t.id.equals(c.id) & t.updatedAt.equals(c.updatedAt),
              ))
            .write(const ChargeSessionsCompanion(isDirty: Value(false)));
      }
      for (final s in dirtyServiceItems) {
        await (_db.update(_db.serviceItems)
              ..where(
                (t) => t.id.equals(s.id) & t.updatedAt.equals(s.updatedAt),
              ))
            .write(const ServiceItemsCompanion(isDirty: Value(false)));
      }
      for (final l in dirtyServiceLogs) {
        await (_db.update(_db.serviceLogs)
              ..where(
                (t) => t.id.equals(l.id) & t.updatedAt.equals(l.updatedAt),
              ))
            .write(const ServiceLogsCompanion(isDirty: Value(false)));
      }
      for (final st in dirtySettings) {
        await (_db.update(_db.settingsEntries)
              ..where(
                (t) => t.id.equals(st.id) & t.updatedAt.equals(st.updatedAt),
              ))
            .write(const SettingsEntriesCompanion(isDirty: Value(false)));
      }
      for (final ex in dirtyExpenses) {
        await (_db.update(_db.expenses)
              ..where(
                (t) => t.id.equals(ex.id) & t.updatedAt.equals(ex.updatedAt),
              ))
            .write(const ExpensesCompanion(isDirty: Value(false)));
      }
      for (final d in dirtyDocuments) {
        await (_db.update(_db.vehicleDocuments)
              ..where(
                (t) => t.id.equals(d.id) & t.updatedAt.equals(d.updatedAt),
              ))
            .write(const VehicleDocumentsCompanion(isDirty: Value(false)));
      }

      // Apply pulled records using LWW
      for (final raw in (changes['rides'] as List<dynamic>? ?? [])) {
        final m = raw as Map<String, dynamic>;
        final remoteUpdated = DateTime.parse(m['updatedAt'] as String).toUtc();
        final id = m['id'] as String;
        final local = await (_db.select(_db.rides)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (local == null ||
            !local.isDirty ||
            !remoteUpdated.isBefore(local.updatedAt)) {
          await _db.into(_db.rides).insertOnConflictUpdate(
                RidesCompanion.insert(
                  id: id,
                  startedAt: DateTime.parse(m['startedAt'] as String).toUtc(),
                  endedAt: Value(
                    m['endedAt'] != null
                        ? DateTime.parse(m['endedAt'] as String).toUtc()
                        : null,
                  ),
                  status: Value(m['status'] as String? ?? 'completed'),
                  distanceKm:
                      Value((m['distanceKm'] as num?)?.toDouble() ?? 0.0),
                  durationSec: Value((m['durationSec'] as num?)?.toInt() ?? 0),
                  avgSpeed: Value((m['avgSpeed'] as num?)?.toDouble() ?? 0.0),
                  maxSpeed: Value((m['maxSpeed'] as num?)?.toDouble() ?? 0.0),
                  startLat: Value((m['startLat'] as num?)?.toDouble()),
                  startLng: Value((m['startLng'] as num?)?.toDouble()),
                  endLat: Value((m['endLat'] as num?)?.toDouble()),
                  endLng: Value((m['endLng'] as num?)?.toDouble()),
                  rideMode: Value(m['rideMode'] as String? ?? 'mixed'),
                  pointsJson: Value(jsonEncode(m['points'] ?? [])),
                  updatedAt: remoteUpdated,
                  deletedAt: Value(
                    m['deletedAt'] != null
                        ? DateTime.parse(m['deletedAt'] as String).toUtc()
                        : null,
                  ),
                  isDirty: const Value(false),
                ),
              );
          pulledCount++;
        }
      }

      for (final raw in (changes['parkingSpots'] as List<dynamic>? ?? [])) {
        final m = raw as Map<String, dynamic>;
        final remoteUpdated = DateTime.parse(m['updatedAt'] as String).toUtc();
        final id = m['id'] as String;
        final local = await (_db.select(_db.parkingSpots)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (local == null ||
            !local.isDirty ||
            !remoteUpdated.isBefore(local.updatedAt)) {
          await _db.into(_db.parkingSpots).insertOnConflictUpdate(
                ParkingSpotsCompanion.insert(
                  id: id,
                  rideId: Value(m['rideId'] as String?),
                  lat: (m['lat'] as num).toDouble(),
                  lng: (m['lng'] as num).toDouble(),
                  savedAt: DateTime.parse(m['savedAt'] as String).toUtc(),
                  isAutoSaved: Value(m['isAutoSaved'] as bool? ?? false),
                  note: Value(m['note'] as String?),
                  updatedAt: remoteUpdated,
                  deletedAt: Value(
                    m['deletedAt'] != null
                        ? DateTime.parse(m['deletedAt'] as String).toUtc()
                        : null,
                  ),
                  isDirty: const Value(false),
                ),
              );
          pulledCount++;
        }
      }

      for (final raw in (changes['chargeSessions'] as List<dynamic>? ?? [])) {
        final m = raw as Map<String, dynamic>;
        final remoteUpdated = DateTime.parse(m['updatedAt'] as String).toUtc();
        final id = m['id'] as String;
        final local = await (_db.select(_db.chargeSessions)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (local == null ||
            !local.isDirty ||
            !remoteUpdated.isBefore(local.updatedAt)) {
          await _db.into(_db.chargeSessions).insertOnConflictUpdate(
                ChargeSessionsCompanion.insert(
                  id: id,
                  startedAt: DateTime.parse(m['startedAt'] as String).toUtc(),
                  endedAt: Value(
                    m['endedAt'] != null
                        ? DateTime.parse(m['endedAt'] as String).toUtc()
                        : null,
                  ),
                  startPercent: (m['startPercent'] as num).toInt(),
                  endPercent: (m['endPercent'] as num).toInt(),
                  kwh: Value((m['kwh'] as num?)?.toDouble()),
                  costInr: Value((m['costInr'] as num?)?.toDouble()),
                  odometerKm: Value((m['odometerKm'] as num?)?.toDouble()),
                  note: Value(m['note'] as String?),
                  updatedAt: remoteUpdated,
                  deletedAt: Value(
                    m['deletedAt'] != null
                        ? DateTime.parse(m['deletedAt'] as String).toUtc()
                        : null,
                  ),
                  isDirty: const Value(false),
                ),
              );
          pulledCount++;
        }
      }

      for (final raw in (changes['serviceItems'] as List<dynamic>? ?? [])) {
        final m = raw as Map<String, dynamic>;
        final remoteUpdated = DateTime.parse(m['updatedAt'] as String).toUtc();
        final id = m['id'] as String;
        final local = await (_db.select(_db.serviceItems)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (local == null ||
            !local.isDirty ||
            !remoteUpdated.isBefore(local.updatedAt)) {
          await _db.into(_db.serviceItems).insertOnConflictUpdate(
                ServiceItemsCompanion.insert(
                  id: id,
                  title: m['title'] as String,
                  type: Value(m['type'] as String? ?? 'custom'),
                  dueDate: Value(
                    m['dueDate'] != null
                        ? DateTime.parse(m['dueDate'] as String).toUtc()
                        : null,
                  ),
                  dueKm: Value((m['dueKm'] as num?)?.toDouble()),
                  recurrenceDays: Value((m['recurrenceDays'] as num?)?.toInt()),
                  recurrenceKm: Value((m['recurrenceKm'] as num?)?.toDouble()),
                  doneAt: Value(
                    m['doneAt'] != null
                        ? DateTime.parse(m['doneAt'] as String).toUtc()
                        : null,
                  ),
                  note: Value(m['note'] as String?),
                  updatedAt: remoteUpdated,
                  deletedAt: Value(
                    m['deletedAt'] != null
                        ? DateTime.parse(m['deletedAt'] as String).toUtc()
                        : null,
                  ),
                  isDirty: const Value(false),
                ),
              );
          pulledCount++;
        }
      }

      for (final raw in (changes['serviceLogs'] as List<dynamic>? ?? [])) {
        final m = raw as Map<String, dynamic>;
        final remoteUpdated = DateTime.parse(m['updatedAt'] as String).toUtc();
        final id = m['id'] as String;
        final local = await (_db.select(_db.serviceLogs)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (local == null ||
            !local.isDirty ||
            !remoteUpdated.isBefore(local.updatedAt)) {
          await _db.into(_db.serviceLogs).insertOnConflictUpdate(
                ServiceLogsCompanion.insert(
                  id: id,
                  serviceItemId: Value(m['serviceItemId'] as String?),
                  title: m['title'] as String,
                  completedAt:
                      DateTime.parse(m['completedAt'] as String).toUtc(),
                  odometerKm: Value((m['odometerKm'] as num?)?.toDouble()),
                  costInr: Value((m['costInr'] as num?)?.toDouble()),
                  note: Value(m['note'] as String?),
                  updatedAt: remoteUpdated,
                  deletedAt: Value(
                    m['deletedAt'] != null
                        ? DateTime.parse(m['deletedAt'] as String).toUtc()
                        : null,
                  ),
                  isDirty: const Value(false),
                ),
              );
          pulledCount++;
        }
      }

      for (final raw in (changes['settings'] as List<dynamic>? ?? [])) {
        final m = raw as Map<String, dynamic>;
        final remoteUpdated = DateTime.parse(m['updatedAt'] as String).toUtc();
        final key = m['key'] as String;
        final local = await (_db.select(_db.settingsEntries)
              ..where((t) => t.key.equals(key)))
            .getSingleOrNull();
        if (local == null ||
            !local.isDirty ||
            !remoteUpdated.isBefore(local.updatedAt)) {
          await _db.into(_db.settingsEntries).insertOnConflictUpdate(
                SettingsEntriesCompanion.insert(
                  id: local?.id ?? (m['id'] as String),
                  key: key,
                  value: m['value'] as String,
                  updatedAt: remoteUpdated,
                  deletedAt: Value(
                    m['deletedAt'] != null
                        ? DateTime.parse(m['deletedAt'] as String).toUtc()
                        : null,
                  ),
                  isDirty: const Value(false),
                ),
              );
          pulledCount++;
        }
      }

      for (final raw in (changes['expenses'] as List<dynamic>? ?? [])) {
        final m = raw as Map<String, dynamic>;
        final remoteUpdated = DateTime.parse(m['updatedAt'] as String).toUtc();
        final id = m['id'] as String;
        final local = await (_db.select(_db.expenses)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (local == null ||
            !local.isDirty ||
            !remoteUpdated.isBefore(local.updatedAt)) {
          await _db.into(_db.expenses).insertOnConflictUpdate(
                ExpensesCompanion.insert(
                  id: id,
                  date: DateTime.parse(m['date'] as String).toUtc(),
                  category: Value(m['category'] as String? ?? 'other'),
                  amountInr: (m['amountInr'] as num).toDouble(),
                  odometerKm: Value((m['odometerKm'] as num?)?.toDouble()),
                  note: Value(m['note'] as String?),
                  updatedAt: remoteUpdated,
                  deletedAt: Value(
                    m['deletedAt'] != null
                        ? DateTime.parse(m['deletedAt'] as String).toUtc()
                        : null,
                  ),
                  isDirty: const Value(false),
                ),
              );
          pulledCount++;
        }
      }

      for (final raw in (changes['documents'] as List<dynamic>? ?? [])) {
        final m = raw as Map<String, dynamic>;
        final remoteUpdated = DateTime.parse(m['updatedAt'] as String).toUtc();
        final id = m['id'] as String;
        final local = await (_db.select(_db.vehicleDocuments)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (local == null ||
            !local.isDirty ||
            !remoteUpdated.isBefore(local.updatedAt)) {
          await _db.into(_db.vehicleDocuments).insertOnConflictUpdate(
                VehicleDocumentsCompanion.insert(
                  id: id,
                  title: m['title'] as String,
                  docType: Value(m['docType'] as String? ?? 'other'),
                  fileName: m['fileName'] as String,
                  mimeType: Value(
                    m['mimeType'] as String? ?? 'application/octet-stream',
                  ),
                  fileSize: Value((m['fileSize'] as num?)?.toInt() ?? 0),
                  localPath: Value(local?.localPath),
                  hasRemoteFile: Value(m['hasRemoteFile'] as bool? ?? false),
                  expiryDate: Value(
                    m['expiryDate'] != null
                        ? DateTime.parse(m['expiryDate'] as String).toUtc()
                        : null,
                  ),
                  note: Value(m['note'] as String?),
                  updatedAt: remoteUpdated,
                  deletedAt: Value(
                    m['deletedAt'] != null
                        ? DateTime.parse(m['deletedAt'] as String).toUtc()
                        : null,
                  ),
                  isDirty: const Value(false),
                ),
              );
          pulledCount++;
        }
      }
    });

    // Binary file sync for Document Vault (best-effort per file)
    final docRepo = DocumentRepository(_db);
    final allActiveDocs = await (_db.select(_db.vehicleDocuments)
          ..where((t) => t.deletedAt.isNull()))
        .get();
    for (final doc in allActiveDocs) {
      if (!doc.hasRemoteFile &&
          doc.localPath != null &&
          File(doc.localPath!).existsSync()) {
        try {
          await _api.uploadDocumentFile(
            docId: doc.id,
            filePath: doc.localPath!,
            fileName: doc.fileName,
          );
          await docRepo.markRemoteUploaded(doc.id);
        } catch (_) {}
      } else if (doc.hasRemoteFile &&
          (doc.localPath == null || !File(doc.localPath!).existsSync())) {
        try {
          final dest = await docRepo.vaultFilePathFor(doc.id, doc.fileName);
          await _api.downloadDocumentFile(docId: doc.id, destPath: dest);
          await docRepo.setLocalPath(doc.id, dest);
        } catch (_) {}
      }
    }

    await _api.setLastSyncedAt(serverTimeStr);

    // Reschedule local service notifications after sync
    final activeServiceItems = await (_db.select(_db.serviceItems)
          ..where((t) => t.deletedAt.isNull() & t.doneAt.isNull()))
        .get();
    final leadRow = await (_db.select(_db.settingsEntries)
          ..where((t) => t.key.equals('reminderLeadDays')))
        .getSingleOrNull();
    final leadDays = int.tryParse(leadRow?.value ?? '') ?? 7;
    await _notifications.rescheduleAll(activeServiceItems, leadDays: leadDays);

    return SyncResult(
      pushedCount: pushedCount,
      pulledCount: pulledCount,
      syncedAt: DateTime.parse(serverTimeStr).toUtc(),
    );
  }
}
