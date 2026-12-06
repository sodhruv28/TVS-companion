import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../providers/app_providers.dart';

class ExpensesAndChartsScreen extends ConsumerWidget {
  const ExpensesAndChartsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expensesAsync = ref.watch(expensesProvider);
    final charges = ref.watch(chargeSessionsProvider).valueOrNull ?? const [];
    final rides = ref.watch(completedRidesProvider).valueOrNull ?? const [];
    final fleet = ref.watch(fleetStatsProvider);
    final odoKm = ref.watch(odometerKmProvider);
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Expenses & Analytics')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddExpenseSheet(context, ref, odoKm),
        icon: const Icon(Icons.add),
        label: const Text('Log Expense'),
      ),
      body: expensesAsync.when(
        data: (expenses) {
          final extraSpend =
              expenses.fold<double>(0.0, (s, e) => s + e.amountInr);
          final totalOwnership = extraSpend + fleet.totalChargeCostInr;
          final trueCostPerKm = fleet.totalDistanceKm > 0.5
              ? totalOwnership / fleet.totalDistanceKm
              : null;

          // Aggregate monthly spend (Charging + Expenses)
          final monthlyMap = <String, double>{};
          for (final c in charges) {
            final m = c.startedAt.toLocal().toIso8601String().substring(0, 7);
            monthlyMap[m] = (monthlyMap[m] ?? 0) + (c.costInr ?? 0);
          }
          for (final e in expenses) {
            final m = e.date.toLocal().toIso8601String().substring(0, 7);
            monthlyMap[m] = (monthlyMap[m] ?? 0) + e.amountInr;
          }
          final months = monthlyMap.keys.toList()..sort();
          final recentMonths =
              months.length > 6 ? months.sublist(months.length - 6) : months;

          final speedRides = rides
              .where((r) => r.avgSpeed > 0)
              .take(10)
              .toList()
              .reversed
              .toList();

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            children: [
              // Summary Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _Metric(
                        label: 'Total Spend',
                        value: AppFormatters.formatCurrency(totalOwnership),
                      ),
                      _Metric(
                        label: 'Expenses',
                        value: AppFormatters.formatCurrency(extraSpend),
                      ),
                      _Metric(
                        label: 'All-in ₹/km',
                        value: trueCostPerKm != null
                            ? '₹${trueCostPerKm.toStringAsFixed(2)}'
                            : '—',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Monthly Spend Chart
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Monthly Spend (Charging + Expenses)',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 12),
                      if (recentMonths.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            'Log a charge or expense to see monthly spending trends.',
                          ),
                        )
                      else
                        SizedBox(
                          height: 145,
                          child: BarChart(
                            duration: const Duration(milliseconds: 500),
                            BarChartData(
                              minY: 0,
                              maxY: math.max(
                                recentMonths.fold<double>(
                                      0.0,
                                      (m, k) => math.max(m, monthlyMap[k] ?? 0),
                                    ) *
                                    1.25,
                                50.0,
                              ),
                              borderData: FlBorderData(show: false),
                              gridData: const FlGridData(show: false),
                              titlesData: FlTitlesData(
                                leftTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                topTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                rightTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    getTitlesWidget: (val, _) {
                                      final idx = val.toInt();
                                      if (idx < 0 ||
                                          idx >= recentMonths.length) {
                                        return const SizedBox.shrink();
                                      }
                                      return Text(
                                        recentMonths[idx].substring(5),
                                        style: const TextStyle(fontSize: 10),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              barGroups:
                                  List.generate(recentMonths.length, (i) {
                                return BarChartGroupData(
                                  x: i,
                                  barRods: [
                                    BarChartRodData(
                                      toY: monthlyMap[recentMonths[i]] ?? 0,
                                      color: cs.primary,
                                      width: 20,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                  ],
                                );
                              }),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              if (speedRides.length >= 2) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Recent Ride Avg Speed (km/h)',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 120,
                          child: LineChart(
                            LineChartData(
                              minY: 0,
                              borderData: FlBorderData(show: false),
                              gridData: const FlGridData(show: false),
                              titlesData: const FlTitlesData(
                                leftTitles: AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                topTitles: AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                rightTitles: AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                              ),
                              lineBarsData: [
                                LineChartBarData(
                                  isCurved: true,
                                  color: const Color(0xFFFFB74D),
                                  barWidth: 3,
                                  dotData: const FlDotData(show: true),
                                  spots: List.generate(
                                    speedRides.length,
                                    (i) => FlSpot(
                                      i.toDouble(),
                                      speedRides[i].avgSpeed,
                                    ),
                                  ),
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
              Text(
                'Expense History',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              if (expenses.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        'No extra expenses yet — log service bills, accessories, or insurance.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                )
              else
                ...List.generate(expenses.length, (i) {
                  final e = expenses[i];
                  return StaggeredEntrance(
                    delayMs: i * 35,
                    child: Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: cs.primary.withValues(alpha: 0.14),
                          child: Icon(_iconForCategory(e.category),
                              color: cs.primary),
                        ),
                        title: Text(
                          '${e.category.toUpperCase()} · ${AppFormatters.formatCurrency(e.amountInr)}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          [
                            AppFormatters.formatDate(e.date),
                            if (e.odometerKm != null)
                              '${e.odometerKm!.toStringAsFixed(0)} km',
                            if (e.note != null && e.note!.isNotEmpty) e.note!,
                          ].join(' · '),
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            await ref
                                .read(expenseRepositoryProvider)
                                .softDelete(e.id);
                            await ref
                                .read(syncControllerProvider.notifier)
                                .refreshStatus();
                          },
                        ),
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

  IconData _iconForCategory(String cat) => switch (cat) {
        'service' => Icons.build_outlined,
        'insurance' => Icons.verified_user_outlined,
        'accessories' => Icons.shopping_bag_outlined,
        'parking' => Icons.local_parking,
        'charging' => Icons.bolt,
        _ => Icons.receipt_outlined,
      };

  Future<void> _showAddExpenseSheet(
    BuildContext context,
    WidgetRef ref,
    double odoKm,
  ) async {
    final amountCtrl = TextEditingController();
    final odoCtrl = TextEditingController(
      text: odoKm > 0 ? odoKm.toStringAsFixed(0) : '',
    );
    final noteCtrl = TextEditingController();
    var category = 'service';
    var date = DateTime.now();

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Log Scooter Expense',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  items: const [
                    DropdownMenuItem(value: 'service', child: Text('Service')),
                    DropdownMenuItem(
                      value: 'insurance',
                      child: Text('Insurance'),
                    ),
                    DropdownMenuItem(
                      value: 'accessories',
                      child: Text('Accessories'),
                    ),
                    DropdownMenuItem(value: 'parking', child: Text('Parking')),
                    DropdownMenuItem(value: 'charging', child: Text('Charging')),
                    DropdownMenuItem(value: 'other', child: Text('Other')),
                  ],
                  onChanged: (v) => setState(() => category = v ?? 'other'),
                  decoration: const InputDecoration(labelText: 'Category'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Amount (₹)'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: odoCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Odometer km (optional)',
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Date'),
                  subtitle: Text(AppFormatters.formatDate(date)),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () async {
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate: date,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now(),
                    );
                    if (d != null) setState(() => date = d);
                  },
                ),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(labelText: 'Note (optional)'),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () {
                    final amt = double.tryParse(amountCtrl.text.trim());
                    if (amt != null && amt > 0) {
                      Navigator.pop(ctx, true);
                    }
                  },
                  child: const Text('Save Expense'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (saved == true) {
      final amt = double.tryParse(amountCtrl.text.trim());
      if (amt != null && amt > 0) {
        AppHaptics.celebrate();
        await ref.read(expenseRepositoryProvider).addOrUpdate(
              date: date,
              category: category,
              amountInr: amt,
              odometerKm: double.tryParse(odoCtrl.text.trim()),
              note: noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
            );
        await ref.read(syncControllerProvider.notifier).refreshStatus();
      }
    }
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});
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
