import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../data/db/app_database.dart';
import '../../providers/app_providers.dart';

class DocumentVaultScreen extends ConsumerWidget {
  const DocumentVaultScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final docsAsync = ref.watch(documentsProvider);
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Document Vault')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addDocument(context, ref),
        icon: const Icon(Icons.upload_file_rounded),
        label: const Text('Add Document'),
      ),
      body: docsAsync.when(
        data: (docs) {
          if (docs.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 34,
                      backgroundColor: cs.primary.withValues(alpha: 0.14),
                      child: Icon(
                        Icons.folder_special_outlined,
                        size: 36,
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Keep RC, Insurance & DL Offline',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Add PDFs or photos of your scooter papers for 1-tap offline access and encrypted sync.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: () => _addDocument(context, ref),
                      icon: const Icon(Icons.add),
                      label: const Text('Add First Document'),
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            itemCount: docs.length,
            itemBuilder: (ctx, i) {
              final doc = docs[i];
              final hasLocal =
                  doc.localPath != null && File(doc.localPath!).existsSync();
              final isExpired = doc.expiryDate != null &&
                  doc.expiryDate!.isBefore(DateTime.now().toUtc());

              return StaggeredEntrance(
                delayMs: i * 45,
                child: Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: isExpired
                          ? cs.errorContainer
                          : cs.primary.withValues(alpha: 0.14),
                      child: Icon(
                        _iconForType(doc.docType),
                        color: isExpired ? cs.onErrorContainer : cs.primary,
                      ),
                    ),
                    title: Text(
                      doc.title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      [
                        doc.docType.toUpperCase(),
                        doc.fileName,
                        if (doc.expiryDate != null)
                          'Exp ${AppFormatters.formatDate(doc.expiryDate!)}',
                        if (!hasLocal) 'Sync to download',
                      ].join(' · '),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          doc.hasRemoteFile
                              ? Icons.cloud_done_outlined
                              : Icons.cloud_upload_outlined,
                          size: 18,
                          color: cs.onSurfaceVariant,
                        ),
                        IconButton(
                          icon: const Icon(Icons.share_outlined, size: 20),
                          onPressed: hasLocal
                              ? () => SharePlus.instance.share(
                                    ShareParams(
                                      files: [XFile(doc.localPath!)],
                                      subject: doc.title,
                                    ),
                                  )
                              : null,
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 20),
                          onPressed: () async {
                            await ref
                                .read(documentRepositoryProvider)
                                .softDelete(doc.id);
                            await ref
                                .read(syncControllerProvider.notifier)
                                .refreshStatus();
                          },
                        ),
                      ],
                    ),
                    onTap: () => _openDocument(context, doc),
                  ),
                ),
              );
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
    );
  }

  IconData _iconForType(String type) => switch (type) {
        'rc' => Icons.badge_outlined,
        'insurance' => Icons.verified_user_outlined,
        'license' => Icons.credit_card_outlined,
        'invoice' => Icons.receipt_long_outlined,
        _ => Icons.insert_drive_file_outlined,
      };

  Future<void> _openDocument(BuildContext context, VehicleDocument doc) async {
    AppHaptics.tap();
    if (doc.localPath == null || !File(doc.localPath!).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('File not cached locally yet — tap Sync first.'),
        ),
      );
      return;
    }

    if (doc.mimeType.startsWith('image/')) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog.fullscreen(
          child: Scaffold(
            appBar: AppBar(title: Text(doc.title)),
            body: Center(
              child: InteractiveViewer(
                child: Image.file(File(doc.localPath!)),
              ),
            ),
          ),
        ),
      );
    } else {
      await OpenFilex.open(doc.localPath!);
    }
  }

  Future<void> _addDocument(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Select RC, Insurance, DL or Invoice',
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
    );
    if (picked == null || picked.path == null || !context.mounted) return;

    final titleCtrl = TextEditingController(
      text: picked.name.replaceAll(RegExp(r'\.[^.]+$'), ''),
    );
    final noteCtrl = TextEditingController();
    var docType = 'rc';
    DateTime? expiryDate;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Save to Vault'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: docType,
                  items: const [
                    DropdownMenuItem(value: 'rc', child: Text('RC Book / Card')),
                    DropdownMenuItem(
                      value: 'insurance',
                      child: Text('Insurance Policy'),
                    ),
                    DropdownMenuItem(
                      value: 'license',
                      child: Text('Driving License'),
                    ),
                    DropdownMenuItem(
                      value: 'invoice',
                      child: Text('Service Invoice'),
                    ),
                    DropdownMenuItem(value: 'other', child: Text('Other')),
                  ],
                  onChanged: (v) => setState(() => docType = v ?? 'other'),
                  decoration: const InputDecoration(labelText: 'Document Type'),
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Expiry date (optional)'),
                  subtitle: Text(
                    expiryDate != null
                        ? AppFormatters.formatDate(expiryDate!)
                        : 'None',
                  ),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () async {
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate:
                          DateTime.now().add(const Duration(days: 365)),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2045),
                    );
                    if (d != null) setState(() => expiryDate = d);
                  },
                ),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(labelText: 'Note (optional)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && titleCtrl.text.trim().isNotEmpty) {
      AppHaptics.celebrate();
      await ref.read(documentRepositoryProvider).saveFromSourceFile(
            title: titleCtrl.text.trim(),
            docType: docType,
            sourcePath: picked.path!,
            originalFileName: picked.name,
            expiryDate: expiryDate,
            note: noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
          );
      await ref.read(syncControllerProvider.notifier).refreshStatus();
    }
  }
}
