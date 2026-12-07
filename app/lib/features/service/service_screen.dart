import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets/iqube_widgets.dart';
import '../../data/db/app_database.dart';
import '../../providers/app_providers.dart';

class ServiceScreen extends ConsumerStatefulWidget {
  const ServiceScreen({super.key});

  @override
  ConsumerState<ServiceScreen> createState() => _ServiceScreenState();
}

class _ServiceScreenState extends ConsumerState<ServiceScreen> {
  bool _showHistory = false;

  @override
  Widget build(BuildContext context) {
    final iq = context.iq;
    final itemsAsync = ref.watch(serviceItemsProvider);
    final logsAsync = ref.watch(serviceLogsProvider);
    final odoKm = ref.watch(odometerKmProvider);
    final units = ref.watch(settingsStreamProvider).valueOrNull?.units ?? 'km';

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            IQubeScreenHeader(
              title: 'Service',
              showBack: true,
              trailing: TextButton(
                onPressed: () => _showAddReminderDialog(context, ref),
                child: Text(
                  '+ Add',
                  style: TextStyle(
                    color: iq.accent,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Care, without the guesswork.',
                    style: TextStyle(
                      color: iq.text,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      height: 28 / 20,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'A few small checks. Many smooth rides.',
                    style: TextStyle(color: iq.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 16),

                  // Odometer card
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: iq.surface,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Odometer',
                            style: TextStyle(
                              color: iq.textSecondary,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        Text(
                          AppFormatters.formatDistance(
                            odoKm,
                            units,
                            decimals: 0,
                          ),
                          style: tabularStyle(
                            TextStyle(
                              color: iq.text,
                              fontSize: 20,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Upcoming')),
                      ButtonSegment(value: true, label: Text('History')),
                    ],
                    selected: {_showHistory},
                    onSelectionChanged: (sel) =>
                        setState(() => _showHistory = sel.first),
                  ),
                  const SizedBox(height: 14),

                  if (!_showHistory)
                    itemsAsync.when(
                      data: (items) {
                        final pending =
                            items.where((i) => i.doneAt == null).toList();
                        if (pending.isEmpty) {
                          return Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: iq.surface,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              'No pending service reminders.',
                              style: TextStyle(color: iq.textSecondary),
                            ),
                          );
                        }
                        return Column(
                          children: [
                            for (final item in pending)
                              _ServiceReminderCard(
                                item: item,
                                units: units,
                                onMarkDone: () =>
                                    _markDone(context, ref, item, odoKm),
                              ),
                          ],
                        );
                      },
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (e, _) => Text('Error: $e'),
                    )
                  else
                    logsAsync.when(
                      data: (logs) {
                        if (logs.isEmpty) {
                          return Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: iq.surface,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              'No completed service records yet.',
                              style: TextStyle(color: iq.textSecondary),
                            ),
                          );
                        }
                        return Column(
                          children: [
                            for (final log in logs)
                              Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: iq.surface,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            log.title,
                                            style: TextStyle(
                                              color: iq.text,
                                              fontSize: 16,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          'Done',
                                          style: TextStyle(
                                            color: iq.good,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      [
                                        AppFormatters.formatDate(log.completedAt),
                                        if (log.odometerKm != null)
                                          AppFormatters.formatDistance(
                                            log.odometerKm!,
                                            units,
                                            decimals: 0,
                                          ),
                                        if (log.costInr != null)
                                          AppFormatters.formatCurrency(
                                            log.costInr!,
                                          ),
                                      ].join(' · '),
                                      style: TextStyle(
                                        color: iq.textSecondary,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        );
                      },
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (e, _) => Text('Error: $e'),
                    ),

                  const SizedBox(height: 4),
                  Text(
                    'Reminders are based on time and distance.',
                    style: TextStyle(color: iq.textSecondary, fontSize: 13),
                  ),
                ],
              ),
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
            const SizedBox(height: 10),
            TextField(
              controller: costCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Cost ₹ (optional)'),
            ),
            const SizedBox(height: 10),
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
            child: const Text('Mark done'),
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
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  items: const [
                    DropdownMenuItem(value: 'service', child: Text('Service')),
                    DropdownMenuItem(
                      value: 'insurance',
                      child: Text('Insurance'),
                    ),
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
              onPressed: () {
                if (titleCtrl.text.trim().isNotEmpty) {
                  Navigator.pop(ctx, true);
                }
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      await ref.read(serviceRepositoryProvider).saveItem(
            title: titleCtrl.text.trim(),
            type: type,
            dueDate: selectedDate,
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

class _ServiceReminderCard extends StatelessWidget {
  const _ServiceReminderCard({
    required this.item,
    required this.units,
    required this.onMarkDone,
  });

  final ServiceItem item;
  final String units;
  final VoidCallback onMarkDone;

  @override
  Widget build(BuildContext context) {
    final iq = context.iq;
    final now = DateTime.now().toUtc();
    final daysLeft = item.dueDate?.difference(now).inDays;
    final dueSoon = daysLeft != null && daysLeft <= 14;
    final overdue = daysLeft != null && daysLeft < 0;

    final statusLabel = overdue
        ? 'Overdue'
        : dueSoon
            ? 'Due soon'
            : (item.recurrenceDays != null
                ? 'Every ${item.recurrenceDays}d'
                : 'Scheduled');
    final statusColor = overdue
        ? iq.danger
        : dueSoon
            ? iq.warning
            : iq.textSecondary;

    final detailParts = <String>[
      if (item.dueDate != null) AppFormatters.formatDate(item.dueDate!),
      if (daysLeft != null)
        overdue ? '${daysLeft.abs()} days ago' : 'in $daysLeft days',
      if (item.dueKm != null)
        'at ${AppFormatters.formatDistance(item.dueKm!, units, decimals: 0)}',
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: iq.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.title,
                  style: TextStyle(
                    color: iq.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(
                statusLabel,
                style: TextStyle(
                  color: statusColor,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (detailParts.isNotEmpty)
            Text(
              detailParts.join(' · '),
              style: TextStyle(color: iq.textSecondary, fontSize: 13),
            ),
          const SizedBox(height: 10),
          InkWell(
            onTap: onMarkDone,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                'Mark done',
                style: TextStyle(
                  color: iq.accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
