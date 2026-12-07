import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets/iqube_widgets.dart';
import '../../providers/app_providers.dart';

class ChargingScreen extends ConsumerWidget {
  const ChargingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final iq = context.iq;
    final chargesAsync = ref.watch(chargeSessionsProvider);
    final fleet = ref.watch(fleetStatsProvider);
    final eta = ref.watch(chargeEtaProvider);
    final healthMonths = ref.watch(monthlyBatteryHealthProvider);
    final bt = ref.watch(bluetoothControllerProvider);
    final settings = ref.watch(settingsStreamProvider).valueOrNull;
    final currentPct = bt.liveBatteryPercent ??
        (settings?.estimatedSocPercent.round() ?? 80);

    final fullAt = DateTime.now().add(eta.etaTo100);
    final fullAtStr = currentPct >= 100
        ? 'Charged'
        : 'Full at ${DateFormat('HH:mm').format(fullAt)}';

    final latestSession =
        chargesAsync.valueOrNull?.isNotEmpty == true ? chargesAsync.valueOrNull!.first : null;
    final estRangeAdded = ((100 - currentPct) *
            (settings?.kmPerPercentMixed ?? 0.92))
        .round()
        .clamp(0, 120);
    final estEnergyKwh = latestSession?.kwh ??
        (((100 - currentPct) / 100.0) *
                (settings?.batteryCapacityKwh ?? 3.4) /
                (settings?.chargerEfficiency ?? 0.88));

    return SafeArea(
      bottom: false,
      child: chargesAsync.when(
        data: (sessions) {
          return ListView(
            padding: const EdgeInsets.only(bottom: 28),
            children: [
              IQubeScreenHeader(
                title: 'Charging',
                trailing: IconButton(
                  tooltip: 'Notify at 80% / 100%',
                  onPressed: () => _scheduleChargeAlarmDialog(
                    context,
                    ref,
                    currentPct,
                    eta.etaTo80,
                    eta.etaTo100,
                  ),
                  icon: Icon(
                    eta.isChargingLive
                        ? Icons.battery_charging_full_rounded
                        : Icons.notifications_active_outlined,
                    color: eta.isChargingLive ? iq.good : iq.text,
                  ),
                ),
              ),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Status row: Charging pill + Full at time
                    Row(
                      children: [
                        IQubeStatusPill(
                          label: eta.isChargingLive ? 'Charging' : 'Ready',
                          dotColor: eta.isChargingLive ? iq.good : iq.textSecondary,
                          pulse: eta.isChargingLive,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            fullAtStr,
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              color: iq.textSecondary,
                              fontSize: 13,
                              height: 20 / 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // 224px Charge Ring Instrument in --good (#4A9C7E)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: IQubeInstrumentRing(
                          progress: (currentPct / 100.0).clamp(0.05, 1.0),
                          primaryValue: '$currentPct%',
                          animateNumericValue: currentPct.toDouble(),
                          numericSuffix: '%',
                          subtitle: 'battery',
                          sweepColor: currentPct <= 20 ? iq.danger : iq.good,
                          onTap: () => _scheduleChargeAlarmDialog(
                            context,
                            ref,
                            currentPct,
                            eta.etaTo80,
                            eta.etaTo100,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 3-column Estimates (Time remaining, Range added, Energy)
                    Row(
                      children: [
                        Expanded(
                          child: IQubeStatColumn(
                            label: 'Time remaining',
                            value: currentPct >= 100
                                ? 'Full'
                                : AppFormatters.formatDuration(
                                    eta.etaTo100.inSeconds,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: IQubeStatColumn(
                            label: 'To full',
                            value: '+$estRangeAdded km',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: IQubeStatColumn(
                            label: 'Energy',
                            value: '${estEnergyKwh.toStringAsFixed(1)} kWh',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // History heading + "+ Add" Figma button
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Recent sessions',
                            style: TextStyle(
                              color: iq.text,
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              height: 28 / 20,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => _showAddChargeSheet(context, ref),
                          child: Text(
                            '+ Add',
                            style: TextStyle(
                              color: iq.accent,
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),

                    if (sessions.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: iq.surface,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          'No charging sessions yet — tap + Add after plugging in.',
                          style: TextStyle(color: iq.textSecondary, fontSize: 13),
                        ),
                      )
                    else
                      for (var index = 0; index < sessions.length; index++)
                        _SessionRow(
                          key: ValueKey(sessions[index].id),
                          title:
                              '${DateFormat('dd MMM').format(sessions[index].startedAt.toLocal())} · ${sessions[index].note?.isNotEmpty == true ? sessions[index].note! : 'Home'}',
                          subtitle: [
                            if (sessions[index].kwh != null)
                              '${sessions[index].kwh!.toStringAsFixed(1)} kWh',
                            '${sessions[index].startPercent}% → ${sessions[index].endPercent}%',
                            if (sessions[index].costInr != null)
                              AppFormatters.formatCurrency(
                                sessions[index].costInr!,
                              ),
                          ].join(' · '),
                          onDelete: () async {
                            await ref
                                .read(chargeRepositoryProvider)
                                .softDelete(sessions[index].id);
                            await ref
                                .read(syncControllerProvider.notifier)
                                .refreshStatus();
                          },
                        ),

                    if (healthMonths.isNotEmpty || fleet.totalChargeKwh > 0) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: iq.surface,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Fleet & Battery Health',
                              style: TextStyle(
                                color: iq.text,
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: IQubeStatColumn(
                                    label: 'Total energy',
                                    value:
                                        '${fleet.totalChargeKwh.toStringAsFixed(1)} kWh',
                                  ),
                                ),
                                Expanded(
                                  child: IQubeStatColumn(
                                    label: 'Total spend',
                                    value: AppFormatters.formatCurrency(
                                      fleet.totalChargeCostInr,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: IQubeStatColumn(
                                    label: 'Cost / km',
                                    value: fleet.costPerKmInr != null
                                        ? '₹${fleet.costPerKmInr!.toStringAsFixed(2)}'
                                        : '—',
                                    valueColor: iq.good,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
    );
  }

  Future<void> _scheduleChargeAlarmDialog(
    BuildContext context,
    WidgetRef ref,
    int currentPct,
    Duration eta80,
    Duration eta100,
  ) async {
    final target = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Charge Completion Alarm'),
        content: Text(
          currentPct >= 100
              ? 'Battery is already estimated at 100%.'
              : 'Schedule a local phone alert when charging reaches your target (works even outside Bluetooth range):',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          if (currentPct < 80)
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, 80),
              child: Text(
                '80% (${AppFormatters.formatDuration(eta80.inSeconds)})',
              ),
            ),
          if (currentPct < 100)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 100),
              child: Text(
                '100% (${AppFormatters.formatDuration(eta100.inSeconds)})',
              ),
            ),
        ],
      ),
    );
    if (target == null) return;
    final delay = target == 80 ? eta80 : eta100;
    await ref.read(notificationServiceProvider).scheduleChargingAlarm(
          delay: delay,
          targetPercent: target,
        );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Alarm set for ~$target% (${AppFormatters.formatDuration(delay.inSeconds)}).',
          ),
        ),
      );
    }
  }

  Future<void> _showAddChargeSheet(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final settings = await ref.read(settingsRepositoryProvider).getSettings();
    final odoKm = ref.read(odometerKmProvider);
    if (!context.mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _AddChargeSheet(
        batteryCapacityKwh: settings.batteryCapacityKwh,
        chargerEfficiency: settings.chargerEfficiency,
        electricityRateInr: settings.electricityRateInr,
        suggestedOdometerKm: odoKm,
        onSave: ({
          required startPercent,
          required endPercent,
          required kwh,
          required costInr,
          required startedAt,
          odometerKm,
          note,
        }) async {
          await ref.read(chargeRepositoryProvider).addOrUpdateSession(
                startedAt: startedAt,
                endedAt: DateTime.now().toUtc(),
                startPercent: startPercent,
                endPercent: endPercent,
                kwh: kwh,
                costInr: costInr,
                odometerKm: odometerKm,
                note: note,
              );
          await ref
              .read(settingsRepositoryProvider)
              .applyChargeSoc(endPercent);
          await ref.read(syncControllerProvider.notifier).refreshStatus();
        },
      ),
    );
  }
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onDelete,
  });

  final String title;
  final String subtitle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final iq = context.iq;
    return StaggeredEntrance(
      delayMs: 40,
      child: InkWell(
        onLongPress: onDelete,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: iq.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: iq.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: iq.textSecondary,
                ),
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddChargeSheet extends StatefulWidget {
  const _AddChargeSheet({
    required this.batteryCapacityKwh,
    required this.chargerEfficiency,
    required this.electricityRateInr,
    required this.suggestedOdometerKm,
    required this.onSave,
  });

  final double batteryCapacityKwh;
  final double chargerEfficiency;
  final double electricityRateInr;
  final double suggestedOdometerKm;
  final Future<void> Function({
    required int startPercent,
    required int endPercent,
    required double kwh,
    required double costInr,
    required DateTime startedAt,
    double? odometerKm,
    String? note,
  }) onSave;

  @override
  State<_AddChargeSheet> createState() => _AddChargeSheetState();
}

class _AddChargeSheetState extends State<_AddChargeSheet> {
  final _startCtrl = TextEditingController(text: '32');
  final _endCtrl = TextEditingController(text: '78');
  final _kwhCtrl = TextEditingController();
  final _costCtrl = TextEditingController();
  final _odoCtrl = TextEditingController();
  final _noteCtrl = TextEditingController(text: 'Home');

  @override
  void initState() {
    super.initState();
    if (widget.suggestedOdometerKm > 0) {
      _odoCtrl.text = widget.suggestedOdometerKm.toStringAsFixed(1);
    }
    _recalculate();
  }

  void _recalculate() {
    final s = int.tryParse(_startCtrl.text) ?? 0;
    final e = int.tryParse(_endCtrl.text) ?? 0;
    final gained = (e - s).clamp(0, 100);
    final estKwh = ((gained / 100.0) * widget.batteryCapacityKwh) /
        widget.chargerEfficiency;
    final estCost = estKwh * widget.electricityRateInr;
    _kwhCtrl.text = estKwh.toStringAsFixed(2);
    _costCtrl.text = estCost.toStringAsFixed(2);
    setState(() {});
  }

  @override
  void dispose() {
    _startCtrl.dispose();
    _endCtrl.dispose();
    _kwhCtrl.dispose();
    _costCtrl.dispose();
    _odoCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final iq = context.iq;
    final s = int.tryParse(_startCtrl.text) ?? 0;
    final e = int.tryParse(_endCtrl.text) ?? 0;
    final gained = e - s;

    return Container(
      decoration: BoxDecoration(
        color: iq.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(
        24,
        12,
        24,
        MediaQuery.of(context).viewInsets.bottom + 28,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: iq.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Add charging session',
                    style: TextStyle(
                      color: iq.text,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close_rounded, color: iq.textSecondary),
                ),
              ],
            ),
            Text(
              'Keep your energy and running costs in sync.',
              style: TextStyle(color: iq.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _noteCtrl,
                    decoration: const InputDecoration(labelText: 'Location'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _odoCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Odometer km'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _kwhCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Energy added (kWh)'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _costCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Total cost (₹)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _startCtrl,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Battery before %'),
                    onChanged: (_) => _recalculate(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _endCtrl,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Battery after %'),
                    onChanged: (_) => _recalculate(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: gained <= 0
                  ? null
                  : () async {
                      AppHaptics.celebrate();
                      final kwh = double.tryParse(_kwhCtrl.text) ?? 0.0;
                      final cost = double.tryParse(_costCtrl.text) ?? 0.0;
                      final odo = double.tryParse(_odoCtrl.text);
                      await widget.onSave(
                        startPercent: s.clamp(0, 100),
                        endPercent: e.clamp(0, 100),
                        kwh: kwh,
                        costInr: cost,
                        startedAt: DateTime.now().toUtc(),
                        odometerKm: odo,
                        note: _noteCtrl.text.trim().isEmpty
                            ? null
                            : _noteCtrl.text.trim(),
                      );
                      if (context.mounted) Navigator.pop(context);
                    },
              child: const Text('Save session'),
            ),
          ],
        ),
      ),
    );
  }
}
