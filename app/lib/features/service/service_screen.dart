import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../data/db/app_database.dart';
import '../../providers/app_providers.dart';

class ServiceScreen extends ConsumerWidget {
  const ServiceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(serviceItemsProvider);
    final logsAsync = ref.watch(serviceLogsProvider);
    final odoKm = ref.watch(odometerKmProvider);
    final units = ref.watch(settingsStreamProvider).valueOrNull?.units ?? 'km';

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Service & Reminders'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Reminders'),
              Tab(text: 'History'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _showAddReminderDialog(context, ref),
          icon: const Icon(Icons.add_alert),
          label: const Text('Add Reminder'),
        ),
        body: TabBarView(
          children: [
            itemsAsync.when(
              data: (items) {
                final pending = items.where((i) => i.doneAt == null).toList();
                if (pending.isEmpty) {
                  return const Center(child: Text('No active reminders.'));
                }
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                  itemCount: pending.length,
                  itemBuilder: (ctx, i) {
                    final item = pending[i];
                    final isOverdue = item.dueDate != null &&
                        item.dueDate!.isBefore(DateTime.now().toUtc());
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: isOverdue
                              ? Theme.of(context).colorScheme.errorContainer
                              : null,
                          child: Icon(
                            isOverdue
                                ? Icons.warning_amber_rounded
                                : Icons.build_circle_outlined,
                          ),
                        ),
                        title: Text(item.title),
                        subtitle: Text(
                          [
                            if (item.dueDate != null)
                              'Due ${AppFormatters.formatDate(item.dueDate!)}',
                            if (item.dueKm != null)
                              'At ${AppFormatters.formatDistance(item.dueKm!, units, decimals: 0)}',
                            if (item.recurrenceDays != null)
                              'Every ${item.recurrenceDays}d',
                            if (item.note != null && item.note!.isNotEmpty)
                              item.note!,
                          ].join(' · '),
                        ),
                        trailing: FilledButton.tonal(
                          onPressed: () => _markDone(context, ref, item, odoKm),
                          child: const Text('Done'),
                        ),
                      ),
                    );
                  },
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error: $e')),
            ),
            logsAsync.when(
              data: (logs) {
                if (logs.isEmpty) {
                  return const Center(child: Text('No service history yet.'));
                }
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                  itemCount: logs.length,
                  itemBuilder: (ctx, i) {
                    final log = logs[i];
                    return Card(
                      child: ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.check)),
                        title: Text(log.title),
                        subtitle: Text(
                          [
                            AppFormatters.formatDate(log.completedAt),
                            if (log.odometerKm != null)
                              AppFormatters.formatDistance(
                                log.odometerKm!,
                                units,
                                decimals: 0,
                              ),
                            if (log.costInr != null)
                              AppFormatters.formatCurrency(log.costInr!),
                          ].join(' · '),
                        ),
                      ),
                    );
                  },
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error: $e')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _markDone(
    BuildContext context,
    WidgetRef ref,
    ServiceItem item,
    double odoKm,
  ) async {
    final odoCtrl = TextEditingController(
      text: odoKm > 0 ? odoKm.toStringAsFixed(0) : '',
    );
    final costCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Complete "${item.title}"?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: odoCtrl,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(labelText: 'Odometer km (optional)'),
            ),
            TextField(
              controller: costCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Cost ₹ (optional)'),
            ),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Mark Done'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    AppHaptics.celebrate();
    await ref.read(serviceRepositoryProvider).markDone(
          item: item,
          odometerKm: double.tryParse(odoCtrl.text.trim()),
          costInr: double.tryParse(costCtrl.text.trim()),
          note: noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
        );
    final settings = await ref.read(settingsRepositoryProvider).getSettings();
    final active = await ref.read(serviceRepositoryProvider).getActiveItems();
    await ref
        .read(notificationServiceProvider)
        .rescheduleAll(active, leadDays: settings.reminderLeadDays);
    await ref.read(syncControllerProvider.notifier).refreshStatus();
  }

  Future<void> _showAddReminderDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final titleCtrl = TextEditingController();
    final recurDaysCtrl = TextEditingController();
    var selectedDate = DateTime.now().add(const Duration(days: 30));
    var type = 'custom';

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Add Reminder'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  items: const [
                    DropdownMenuItem(value: 'service', child: Text('Service')),
                    DropdownMenuItem(value: 'insurance', child: Text('Insurance')),
                    DropdownMenuItem(value: 'tyre', child: Text('Tyre Pressure')),
                    DropdownMenuItem(value: 'warranty', child: Text('Warranty')),
                    DropdownMenuItem(value: 'custom', child: Text('Custom')),
                  ],
                  onChanged: (v) => setState(() => type = v ?? 'custom'),
                  decoration: const InputDecoration(labelText: 'Type'),
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Due date'),
                  subtitle: Text(AppFormatters.formatDate(selectedDate)),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: selectedDate,
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 1825)),
                    );
                    if (picked != null) {
                      setState(() => selectedDate = picked);
                    }
                  },
                ),
                TextField(
                  controller: recurDaysCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Repeat every N days (optional)',
                  ),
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

    if (saved == true && titleCtrl.text.trim().isNotEmpty) {
      await ref.read(notificationServiceProvider).requestPermissions();
      await ref.read(serviceRepositoryProvider).saveItem(
            title: titleCtrl.text.trim(),
            type: type,
            dueDate: selectedDate.toUtc(),
            recurrenceDays: int.tryParse(recurDaysCtrl.text.trim()),
          );
      final settings = await ref.read(settingsRepositoryProvider).getSettings();
      final active = await ref.read(serviceRepositoryProvider).getActiveItems();
      await ref
          .read(notificationServiceProvider)
          .rescheduleAll(active, leadDays: settings.reminderLeadDays);
      await ref.read(syncControllerProvider.notifier).refreshStatus();
    }
  }
}
