import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iqube_companion/data/db/app_database.dart';
import 'package:iqube_companion/data/services/api_client.dart';
import 'package:iqube_companion/data/services/notification_service.dart';
import 'package:iqube_companion/data/services/sync_service.dart';

class _FakeNotificationService extends NotificationService {
  int rescheduleCalls = 0;

  @override
  Future<void> rescheduleAll(
    List<ServiceItem> activeItems, {
    required int leadDays,
  }) async {
    rescheduleCalls++;
  }
}

class _FakeApiClient extends ApiClient {
  String? cursor;
  final List<Map<String, dynamic>> pushedPayloads = [];
  late List<Map<String, dynamic>> pages;
  bool failUpload = false;
  int _pageIndex = 0;

  @override
  Future<AuthSession> getAuthSession() async => const AuthSession(
        serverUrl: 'https://iqube.example.com',
        username: 'owner',
        displayName: 'Owner',
        isLoggedIn: true,
        skippedAuth: false,
      );

  @override
  Future<String?> getLastSyncedAt() async => cursor;

  @override
  Future<void> setLastSyncedAt(String iso) async {
    cursor = iso;
  }

  @override
  Future<Map<String, dynamic>> postSync(Map<String, dynamic> payload) async {
    pushedPayloads.add(payload);
    final resp = pages[_pageIndex];
    if (_pageIndex + 1 < pages.length) {
      _pageIndex++;
    }
    return resp;
  }

  @override
  Future<void> uploadDocumentFile({
    required String docId,
    required String filePath,
    required String fileName,
  }) async {
    if (failUpload) {
      throw const HttpException('Simulated 413 Payload Too Large');
    }
  }

  @override
  Future<void> downloadDocumentFile({
    required String docId,
    required String destPath,
  }) async {}
}

void main() {
  late AppDatabase db;
  late _FakeApiClient api;
  late _FakeNotificationService notif;
  late SyncService sync;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    api = _FakeApiClient();
    notif = _FakeNotificationService();
    sync = SyncService(db, api, notif);
  });

  tearDown(() async {
    await db.close();
  });

  test('SyncService handles pagination, LWW rejection, and keeps valid records on malformed pull', () async {
    final now = DateTime.utc(2026, 12, 6, 12, 0, 0);

    // Seed two dirty local records: one accepted, one rejected by server LWW
    await db.into(db.parkingSpots).insert(
          ParkingSpotsCompanion.insert(
            id: 'p-accepted',
            lat: 12.97,
            lng: 77.59,
            savedAt: now,
            updatedAt: now,
            isDirty: const Value(true),
          ),
        );
    await db.into(db.parkingSpots).insert(
          ParkingSpotsCompanion.insert(
            id: 'p-stale',
            lat: 12.90,
            lng: 77.50,
            savedAt: now,
            updatedAt: now.subtract(const Duration(minutes: 5)),
            note: const Value('Stale local note'),
            isDirty: const Value(true),
          ),
        );

    api.pages = [
      {
        'serverTime': '2026-12-06T12:01:00Z',
        'hasMore': true,
        'nextCursor': '2026-12-06T12:01:00Z',
        'rejectedIds': {
          'parkingSpots': ['p-stale'],
        },
        'changes': {
          'parkingSpots': [
            {
              'id': 'p-stale',
              'updatedAt': '2026-12-06T12:00:30Z',
              'lat': 12.99,
              'lng': 77.61,
              'savedAt': '2026-12-06T12:00:30Z',
              'note': 'Authoritative server note',
            },
            // Malformed record missing required lat -> skipped without aborting batch
            {
              'id': 'p-corrupt',
              'updatedAt': 'not-a-date',
            },
          ],
        },
      },
      {
        'serverTime': '2026-12-06T12:02:00Z',
        'hasMore': false,
        'nextCursor': null,
        'rejectedIds': <String, dynamic>{},
        'changes': <String, dynamic>{
          'expenses': [
            {
              'id': 'exp-1',
              'updatedAt': '2026-12-06T12:01:30Z',
              'date': '2026-12-06T11:00:00Z',
              'category': 'service',
              'amountInr': 450.0,
            },
          ],
        },
      },
    ];

    final res = await sync.syncNow();
    expect(res.pushedCount, 2);
    expect(res.pulledCount, 2); // p-stale server winner + exp-1
    expect(res.warnings.length, 1); // malformed p-corrupt reported cleanly
    expect(res.syncedAt, DateTime.utc(2026, 12, 6, 12, 2, 0));
    expect(api.pushedPayloads.length, 2);
    // Page 2 must not re-push changes
    expect((api.pushedPayloads[1]['changes'] as Map).isEmpty, isTrue);

    final accepted = await (db.select(db.parkingSpots)
          ..where((t) => t.id.equals('p-accepted')))
        .getSingle();
    expect(accepted.isDirty, isFalse);

    final serverWinner = await (db.select(db.parkingSpots)
          ..where((t) => t.id.equals('p-stale')))
        .getSingle();
    expect(serverWinner.note, 'Authoritative server note');
    expect(serverWinner.isDirty, isFalse);

    final exp = await (db.select(db.expenses)
          ..where((t) => t.id.equals('exp-1')))
        .getSingle();
    expect(exp.amountInr, 450.0);
    expect(notif.rescheduleCalls, 1);
  });

  test('SyncService surfaces document binary upload failures visibly in warnings', () async {
    final tmp = Directory.systemTemp.createTempSync('iqube_sync_test_');
    try {
      final docFile = File('${tmp.path}/rc.pdf')..writeAsBytesSync([1, 2, 3, 4]);
      final now = DateTime.utc(2026, 12, 6, 12, 0, 0);

      await db.into(db.vehicleDocuments).insert(
            VehicleDocumentsCompanion.insert(
              id: 'doc-1',
              title: 'RC Document',
              fileName: 'rc.pdf',
              localPath: Value(docFile.path),
              hasRemoteFile: const Value(false),
              updatedAt: now,
              isDirty: const Value(true),
            ),
          );

      api.failUpload = true;
      api.pages = [
        {
          'serverTime': '2026-12-06T12:05:00Z',
          'hasMore': false,
          'rejectedIds': <String, dynamic>{},
          'changes': <String, dynamic>{},
        },
      ];

      final res = await sync.syncNow();
      expect(res.warnings.length, 1);
      expect(res.warnings.first, contains('Upload failed for "RC Document"'));
    } finally {
      tmp.deleteSync(recursive: true);
    }
  });
}
