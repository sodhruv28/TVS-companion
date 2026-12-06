import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../providers/app_providers.dart';

class ChargingScreen extends ConsumerWidget {
  const ChargingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chargesAsync = ref.watch(chargeSessionsProvider);
    final fleet = ref.watch(fleetStatsProvider);
    final eta = ref.watch(chargeEtaProvider);
    final healthMonths = ref.watch(monthlyBatteryHealthProvider);
    final bt = ref.watch(bluetoothControllerProvider);
    final settings = ref.watch(settingsStreamProvider).valueOrNull;
    final currentPct = bt.liveBatteryPercent ??
        (settings?.estimatedSocPercent.round() ?? 80);

    return Scaffold(
      appBar: AppBar(title: const Text('Charging Log')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddChargeSheet(context, ref),
        icon: const Icon(Icons.bolt),
        label: const Text('Log Charge'),
      ),
      body: chargesAsync.when(
        data: (sessions) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _SummaryMetric(
                        label: 'Total Spend',
                        value: AppFormatters.formatCurrency(
                          fleet.totalChargeCostInr,
                        ),
                      ),
                      _SummaryMetric(
                        label: 'Energy',
                        value: '${fleet.totalChargeKwh.toStringAsFixed(1)} kWh',
                      ),
                      _SummaryMetric(
                        label: 'Cost / km',
                        value: fleet.costPerKmInr != null
                            ? '₹${fleet.costPerKmInr!.toStringAsFixed(2)}'
                            : '—',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Live Charge Speed & Time to 80% / 100%
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              if (eta.isChargingLive) ...[
                                PulseDot(
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                                const SizedBox(width: 8),
                              ],
                              Text(
                                eta.isChargingLive
                                    ? 'Charging Live ($currentPct%)'
                                    : 'Charge Time Estimator ($currentPct%)',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                            ],
                          ),
                          Text(
                            '${eta.ratePctPerHour.toStringAsFixed(1)}%/hr',
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween<double>(
                            begin: 0,
                            end: (currentPct / 100.0).clamp(0.0, 1.0),
                          ),
                          duration: const Duration(milliseconds: 650),
                          curve: Curves.easeOutCubic,
                          builder: (_, v, _) => LinearProgressIndicator(
                            value: v,
                            minHeight: 8,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _SummaryMetric(
                            label: 'To 80%',
                            value: currentPct >= 80
                                ? 'Ready'
                                : AppFormatters.formatDuration(
                                    eta.etaTo80.inSeconds,
                                  ),
                          ),
                          _SummaryMetric(
                            label: 'To 100%',
                            value: currentPct >= 100
                                ? 'Full'
                                : AppFormatters.formatDuration(
                                    eta.etaTo100.inSeconds,
                                  ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              if (healthMonths.isNotEmpty) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Monthly Battery Health & Cycles',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        ...healthMonths.take(4).map(
                              (m) => Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(m.monthKey),
                                    Text(
                                      '${m.distanceKm.toStringAsFixed(1)} km · '
                                      '${m.cycles.toStringAsFixed(1)} cyc'
                                      '${m.estimatedFullRangeKm != null ? ' · ~${m.estimatedFullRangeKm!.round()} km/100%' : ''}',
                                      style:
                                          Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (sessions.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Text('No charging sessions logged yet.'),
                    ),
                  ),
                )
              else
                ...List.generate(sessions.length, (index) {
                  final s = sessions[index];
                  final gained = s.endPercent - s.startPercent;
                  double? sessionCostPerKm;
                  if (s.odometerKm != null &&
                      s.costInr != null &&
                      index + 1 < sessions.length) {
                    final prev = sessions[index + 1];
                    if (prev.odometerKm != null &&
                        s.odometerKm! > prev.odometerKm!) {
                      sessionCostPerKm =
                          s.costInr! / (s.odometerKm! - prev.odometerKm!);
                    }
                  }

                  return Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        child: Text('+$gained%'),
                      ),
                      title: Text(
                        '${s.startPercent}% → ${s.endPercent}% · '
                        '${AppFormatters.formatCurrency(s.costInr ?? 0)}',
                      ),
                      subtitle: Text(
                        [
                          AppFormatters.formatDateTime(s.startedAt),
                          if (s.kwh != null) '${s.kwh!.toStringAsFixed(2)} kWh',
                          if (sessionCostPerKm != null)
                            '₹${sessionCostPerKm.toStringAsFixed(2)}/km',
                          if (s.note != null && s.note!.isNotEmpty) s.note!,
                        ].join(' · '),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          await ref
                              .read(chargeRepositoryProvider)
                              .softDelete(s.id);
                          await ref
                              .read(syncControllerProvider.notifier)
                              .refreshStatus();
                        },
                      ),
                    ),
                  );
                }),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
    );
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

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 4),
        Text(
          value,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
      ],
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
  final _startCtrl = TextEditingController(text: '20');
  final _endCtrl = TextEditingController(text: '80');
  final _kwhCtrl = TextEditingController();
  final _costCtrl = TextEditingController();
  final _odoCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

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
    final s = int.tryParse(_startCtrl.text) ?? 0;
    final e = int.tryParse(_endCtrl.text) ?? 0;
    final gained = e - s;

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Log Charge Session',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _startCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Start %'),
                    onChanged: (_) => _recalculate(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _endCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'End %'),
                    onChanged: (_) => _recalculate(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              gained > 0
                  ? 'Gained: +$gained% · Rate ₹${widget.electricityRateInr}/kWh'
                  : 'End % must exceed Start %',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _kwhCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'kWh used'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _costCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Cost (₹)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _odoCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Odometer km (optional)',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: gained <= 0
                  ? null
                  : () async {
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
              child: const Text('Save Charge'),
            ),
          ],
        ),
      ),
    );
  }
}
