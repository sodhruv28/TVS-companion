import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../db/app_database.dart';

class DocumentRepository {
  DocumentRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Stream<List<VehicleDocument>> watchDocuments() {
    return (_db.select(_db.vehicleDocuments)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
        .watch();
  }

  Future<String> vaultFilePathFor(String docId, String fileName) async {
    final docsDir = await getApplicationDocumentsDirectory();
    final vaultDir = Directory(p.join(docsDir.path, 'vault'));
    if (!vaultDir.existsSync()) {
      vaultDir.createSync(recursive: true);
    }
    final ext = p.extension(fileName);
    return p.join(vaultDir.path, '$docId$ext');
  }

  String inferMimeType(String fileName) {
    final ext = p.extension(fileName).toLowerCase();
    return switch (ext) {
      '.pdf' => 'application/pdf',
      '.png' => 'image/png',
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.webp' => 'image/webp',
      _ => 'application/octet-stream',
    };
  }

  Future<VehicleDocument> saveFromSourceFile({
    required String title,
    required String docType,
    required String sourcePath,
    required String originalFileName,
    DateTime? expiryDate,
    String? note,
  }) async {
    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    final destPath = await vaultFilePathFor(id, originalFileName);
    final src = File(sourcePath);
    await src.copy(destPath);
    final size = await File(destPath).length();
    final mime = inferMimeType(originalFileName);

    await _db.into(_db.vehicleDocuments).insert(
          VehicleDocumentsCompanion.insert(
            id: id,
            title: title,
            docType: Value(docType),
            fileName: originalFileName,
            mimeType: Value(mime),
            fileSize: Value(size),
            localPath: Value(destPath),
            hasRemoteFile: const Value(false),
            expiryDate: Value(expiryDate?.toUtc()),
            note: Value(note),
            updatedAt: now,
            isDirty: const Value(true),
          ),
        );

    return (_db.select(_db.vehicleDocuments)..where((t) => t.id.equals(id)))
        .getSingle();
  }

  Future<void> markRemoteUploaded(String docId) async {
    await (_db.update(_db.vehicleDocuments)..where((t) => t.id.equals(docId)))
        .write(
      const VehicleDocumentsCompanion(hasRemoteFile: Value(true)),
    );
  }

  Future<void> setLocalPath(String docId, String path) async {
    await (_db.update(_db.vehicleDocuments)..where((t) => t.id.equals(docId)))
        .write(
      VehicleDocumentsCompanion(localPath: Value(path)),
    );
  }

  Future<void> softDelete(String id) async {
    final existing = await (_db.select(_db.vehicleDocuments)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (existing?.localPath != null) {
      final f = File(existing!.localPath!);
      if (f.existsSync()) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
    }
    final now = DateTime.now().toUtc();
    await (_db.update(_db.vehicleDocuments)..where((t) => t.id.equals(id)))
        .write(
      VehicleDocumentsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        isDirty: const Value(true),
      ),
    );
  }
}
