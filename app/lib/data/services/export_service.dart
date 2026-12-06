import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../db/app_database.dart';

class ExportService {
  ExportService(this._db);

  final AppDatabase _db;

  Future<void> exportJson() async {
    final rides = await (_db.select(_db.rides)
          ..where((t) => t.deletedAt.isNull()))
        .get();
    final parking = await (_db.select(_db.parkingSpots)
          ..where((t) => t.deletedAt.isNull()))
        .get();
    final charges = await (_db.select(_db.chargeSessions)
          ..where((t) => t.deletedAt.isNull()))
        .get();
    final serviceItems = await (_db.select(_db.serviceItems)
          ..where((t) => t.deletedAt.isNull()))
        .get();
    final serviceLogs = await (_db.select(_db.serviceLogs)
          ..where((t) => t.deletedAt.isNull()))
        .get();

    final payload = {
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'rides': rides
          .map(
            (r) => {
              'id': r.id,
              'startedAt': r.startedAt.toUtc().toIso8601String(),
              'endedAt': r.endedAt?.toUtc().toIso8601String(),
              'distanceKm': r.distanceKm,
              'durationSec': r.durationSec,
              'avgSpeed': r.avgSpeed,
              'maxSpeed': r.maxSpeed,
              'rideMode': r.rideMode,
            },
          )
          .toList(),
      'parkingSpots': parking
          .map(
            (pt) => {
              'id': pt.id,
              'lat': pt.lat,
              'lng': pt.lng,
              'savedAt': pt.savedAt.toUtc().toIso8601String(),
              'note': pt.note,
            },
          )
          .toList(),
      'chargeSessions': charges
          .map(
            (c) => {
              'id': c.id,
              'startedAt': c.startedAt.toUtc().toIso8601String(),
              'startPercent': c.startPercent,
              'endPercent': c.endPercent,
              'kwh': c.kwh,
              'costInr': c.costInr,
              'odometerKm': c.odometerKm,
              'note': c.note,
            },
          )
          .toList(),
      'serviceItems': serviceItems
          .map(
            (s) => {
              'id': s.id,
              'title': s.title,
              'type': s.type,
              'dueDate': s.dueDate?.toUtc().toIso8601String(),
              'dueKm': s.dueKm,
              'doneAt': s.doneAt?.toUtc().toIso8601String(),
            },
          )
          .toList(),
      'serviceLogs': serviceLogs
          .map(
            (l) => {
              'id': l.id,
              'title': l.title,
              'completedAt': l.completedAt.toUtc().toIso8601String(),
              'odometerKm': l.odometerKm,
              'costInr': l.costInr,
              'note': l.note,
            },
          )
          .toList(),
    };

    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, 'iqube_export.json'));
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(payload),
    );
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: 'iQube Companion Backup (JSON)',
      ),
    );
  }

  Future<void> exportRidesCsv() async {
    final rides = await (_db.select(_db.rides)
          ..where((t) => t.deletedAt.isNull() & t.status.equals('completed')))
        .get();
    final charges = await (_db.select(_db.chargeSessions)
          ..where((t) => t.deletedAt.isNull()))
        .get();

    final buf = StringBuffer()
      ..writeln(
        'recordType,id,timestamp,distanceKm,durationSec,avgSpeed,maxSpeed,startPercent,endPercent,kwh,costInr,note',
      );

    for (final r in rides) {
      buf.writeln(
        'ride,${r.id},${r.startedAt.toUtc().toIso8601String()},${r.distanceKm.toStringAsFixed(2)},${r.durationSec},${r.avgSpeed.toStringAsFixed(1)},${r.maxSpeed.toStringAsFixed(1)},,,,,${r.rideMode}',
      );
    }
    for (final c in charges) {
      final safeNote = (c.note ?? '').replaceAll(',', ';').replaceAll('\n', ' ');
      buf.writeln(
        'charge,${c.id},${c.startedAt.toUtc().toIso8601String()},,,,,${c.startPercent},${c.endPercent},${c.kwh ?? ''},${c.costInr ?? ''},$safeNote',
      );
    }

    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, 'iqube_export.csv'));
    await file.writeAsString(buf.toString());
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: 'iQube Companion Data (CSV)',
      ),
    );
  }
}
