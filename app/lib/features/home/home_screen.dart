import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../providers/app_providers.dart';
import '../auth/auth_screen.dart';
import '../bluetooth/bluetooth_screen.dart';
import '../expenses/expenses_charts_screen.dart';
import '../parking/parking_screen.dart';
import '../rides/ride_detail_screen.dart';
import '../tracker/tracker_screen.dart';
import '../vault/document_vault_screen.dart';
import 'widgets/battery_ring_gauge.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, required this.onSwitchTab});

  final void Function(int index) onSwitchTab;

  String _greeting(String? name) {
    final h = DateTime.now().hour;
    final salutation = h < 12
        ? 'Good morning'
        : h < 17
            ? 'Good afternoon'
            : 'Good evening';
    if (name == null || name.trim().isEmpty) return salutation;
    return '$salutation, ${name.trim()}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final settings = ref.watch(settingsStreamProvider).valueOrNull;
    final units = settings?.units ?? 'km';
    final odoKm = ref.watch(odometerKmProvider);
    final rides = ref.watch(completedRidesProvider).valueOrNull ?? const [];
    final latestParking = ref.watch(latestParkingProvider).valueOrNull;
    final serviceItems = ref.watch(serviceItemsProvider).valueOrNull ?? const [];
    final fleet = ref.watch(fleetStatsProvider);
    final syncState = ref.watch(syncControllerProvider);
    final activeRide = ref.watch(activeRideProvider);
    final btState = ref.watch(bluetoothControllerProvider);
    final chargeEta = ref.watch(chargeEtaProvider);

    final soc = btState.liveBatteryPercent?.toDouble() ??
        (activeRide.isRecording
            ? activeRide.estimatedSocLeft(settings)
            : (settings?.estimatedSocPercent ?? 80.0));
    final ecoRangeKm = settings?.estimatedRangeKm('eco') ?? 84.0;
    final pwrRangeKm = settings?.estimatedRangeKm('power') ?? 62.0;
    final clusterDte = btState.liveDteKm ?? settings?.lastClusterDteKm;
    final mainRangeKm = btState.liveDteKm ??
        (activeRide.isRecording
            ? activeRide.estimatedRangeLeftKm(settings)
            : (clusterDte ?? settings?.estimatedRangeKm('mixed') ?? 74.0));
    final gaugeSubtitle = btState.isBleConnected
        ? 'SCOOTER LIVE'
        : activeRide.isRecording
            ? 'LIVE RIDE'
            : (clusterDte != null ? 'LAST DTE' : 'EST. RANGE');

    final lastRide = rides.isNotEmpty ? rides.first : null;
    final pendingServices = serviceItems
        .where((s) => s.doneAt == null)
        .toList()
      ..sort((a, b) {
        if (a.dueDate == null && b.dueDate == null) return 0;
        if (a.dueDate == null) return 1;
        if (b.dueDate == null) return -1;
        return a.dueDate!.compareTo(b.dueDate!);
      });

    final recentRides = rides
        .where((r) => r.distanceKm > 0.05)
        .take(7)
        .toList()
        .reversed
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _greeting(syncState.displayName),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            Text(
              'iQube ODO ${AppFormatters.formatDistance(odoKm, units, decimals: 1)}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.speed_outlined),
            tooltip: 'Set odometer',
            onPressed: () {
              AppHaptics.tap();
              _showOdometerDialog(context, ref, odoKm, units);
            },
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ScaleOnTap(
              onTap: () {
                if (syncState.isLoggedIn) {
                  ref.read(syncControllerProvider.notifier).syncNow();
                } else {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const AuthScreen(allowSkip: false),
                    ),
                  );
                }
              },
              child: Chip(
                avatar: syncState.isSyncing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        syncState.isLoggedIn
                            ? (syncState.pendingCount > 0
                                ? Icons.cloud_upload_outlined
                                : Icons.cloud_done_outlined)
                            : Icons.cloud_off_outlined,
                        size: 16,
                      ),
                label: Text(
                  syncState.isSyncing
                      ? 'Syncing'
                      : !syncState.isLoggedIn
                          ? 'Sign In'
                          : syncState.pendingCount > 0
                              ? '${syncState.pendingCount} pending'
                              : 'Synced',
                ),
              ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          if (syncState.isLoggedIn) {
            await ref.read(syncControllerProvider.notifier).syncNow();
          }
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Scooter Bluetooth Status Pill
            StaggeredEntrance(
              delayMs: 0,
              child: ScaleOnTap(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const BluetoothScreen()),
                ),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    color: btState.isBleConnected
                        ? cs.primary.withValues(alpha: 0.14)
                        : cs.surfaceContainer,
                    border: Border.all(
                      color: btState.isBleConnected
                          ? cs.primary.withValues(alpha: 0.55)
                          : Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Row(
                    children: [
                      PulseDot(
                        color: btState.isBleConnected
                            ? cs.primary
                            : btState.bleState == 'connecting'
                                ? const Color(0xFFFFB74D)
                                : cs.onSurfaceVariant.withValues(alpha: 0.55),
                        animate: btState.isBleConnected ||
                            btState.bleState == 'connecting',
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          !btState.hasPairedScooter
                              ? 'Tap to link your TVS iQube over Bluetooth'
                              : btState.isBleConnected
                                  ? '${btState.pairedName} live telemetry active'
                                  : btState.bleState == 'connecting'
                                      ? 'Looking for ${btState.pairedName}...'
                                      : '${btState.pairedName} standby · tap to connect',
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded, size: 18),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Hero EV Cockpit Card
            StaggeredEntrance(
              delayMs: 60,
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: LinearGradient(
                    colors: [
                      cs.surfaceContainerHigh,
                      cs.surfaceContainer,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  border: Border.all(
                    color: cs.primary.withValues(
                      alpha: btState.isBleConnected ? 0.45 : 0.22,
                    ),
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        BatteryRingGauge(
                          socPercent: soc,
                          rangeKmText: AppFormatters.formatDistance(
                            mainRangeKm,
                            units,
                            decimals: 0,
                          ),
                          subtitle: gaugeSubtitle,
                          isLive: btState.isBleConnected,
                          isCharging: chargeEta.isChargingLive,
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _CockpitBadge(
                                icon: Icons.eco_outlined,
                                label: 'Eco Range',
                                value: AppFormatters.formatDistance(
                                  ecoRangeKm,
                                  units,
                                  decimals: 0,
                                ),
                                color: cs.primary,
                              ),
                              const SizedBox(height: 12),
                              _CockpitBadge(
                                icon: Icons.flash_on_rounded,
                                label: 'Power Range',
                                value: AppFormatters.formatDistance(
                                  pwrRangeKm,
                                  units,
                                  decimals: 0,
                                ),
                                color: const Color(0xFFFFB74D),
                              ),
                              const SizedBox(height: 14),
                              ScaleOnTap(
                                onTap: () =>
                                    _showCalibrateSocDialog(context, ref, soc),
                                child: SizedBox(
                                  width: double.infinity,
                                  child: OutlinedButton.icon(
                                    onPressed: () => _showCalibrateSocDialog(
                                      context,
                                      ref,
                                      soc,
                                    ),
                                    icon: const Icon(Icons.tune, size: 16),
                                    label: const Text('Calibrate %'),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (soc <= 20) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: cs.errorContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.battery_alert_rounded,
                              color: cs.onErrorContainer,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Battery running low — plug in soon.',
                                style: TextStyle(color: cs.onErrorContainer),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Quick Action Buttons
            StaggeredEntrance(
              delayMs: 120,
              child: Row(
                children: [
                  Expanded(
                    child: ScaleOnTap(
                      child: FilledButton.icon(
                        onPressed: () {
                          AppHaptics.commit();
                          onSwitchTab(1);
                        },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                        icon: Icon(
                          activeRide.isRecording
                              ? Icons.radio_button_checked
                              : Icons.play_arrow_rounded,
                        ),
                        label: Text(
                          activeRide.isRecording ? 'Live Ride' : 'Start Ride',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ScaleOnTap(
                      child: FilledButton.tonalIcon(
                        onPressed: () {
                          AppHaptics.commit();
                          _quickSaveParking(context, ref);
                        },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                        icon: const Icon(Icons.local_parking_rounded),
                        label: const Text('Park Here'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // EV Savings & Recent Rides Card
            StaggeredEntrance(
              delayMs: 180,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'EV Savings & Rides',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: cs.primary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              'Saved ${AppFormatters.formatCurrency(fleet.evSavingsInr)}',
                              style: TextStyle(
                                color: cs.primary,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _MiniMetric(
                            label: 'Tracked',
                            value: AppFormatters.formatDistance(
                              fleet.totalDistanceKm,
                              units,
                              decimals: 1,
                            ),
                          ),
                          _MiniMetric(
                            label: 'Charging',
                            value: AppFormatters.formatCurrency(
                              fleet.totalChargeCostInr,
                            ),
                          ),
                          _MiniMetric(
                            label: 'Cost / km',
                            value: fleet.costPerKmInr != null
                                ? '₹${fleet.costPerKmInr!.toStringAsFixed(2)}'
                                : '—',
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (recentRides.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            vertical: 16,
                            horizontal: 12,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest
                                .withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.auto_graph_rounded,
                                color: cs.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Complete your first ride to see distance & savings trends here.',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(color: cs.onSurfaceVariant),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        SizedBox(
                          height: 112,
                          child: BarChart(
                            duration: const Duration(milliseconds: 500),
                            curve: Curves.easeOutCubic,
                            BarChartData(
                              minY: 0,
                              maxY: math.max(
                                recentRides.fold<double>(
                                      0.0,
                                      (m, r) => math.max(
                                        m,
                                        AppFormatters.convertDistance(
                                          r.distanceKm,
                                          units,
                                        ),
                                      ),
                                    ) *
                                    1.25,
                                2.0,
                              ),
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
                              barGroups:
                                  List.generate(recentRides.length, (i) {
                                final r = recentRides[i];
                                final val = AppFormatters.convertDistance(
                                  r.distanceKm,
                                  units,
                                );
                                return BarChartGroupData(
                                  x: i,
                                  barRods: [
                                    BarChartRodData(
                                      toY: val,
                                      color: cs.primary,
                                      width: 16,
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
            ),
            const SizedBox(height: 10),

            // Parked Location
            StaggeredEntrance(
              delayMs: 240,
              child: Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: cs.primary.withValues(alpha: 0.15),
                    child: Icon(Icons.pin_drop_outlined, color: cs.primary),
                  ),
                  title: const Text('Parked Scooter'),
                  subtitle: latestParking == null
                      ? const Text('Tap Park Here whenever you lock up')
                      : Text(
                          '${AppFormatters.formatDateTime(latestParking.savedAt)}'
                          '${latestParking.note != null && latestParking.note!.isNotEmpty ? ' · ${latestParking.note}' : ''}',
                        ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    AppHaptics.tap();
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const ParkingScreen()),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Quick Hub: Document Vault & Expenses/Charts
            StaggeredEntrance(
              delayMs: 260,
              child: Row(
                children: [
                  Expanded(
                    child: ScaleOnTap(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const DocumentVaultScreen(),
                        ),
                      ),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              CircleAvatar(
                                backgroundColor:
                                    cs.primary.withValues(alpha: 0.14),
                                child: Icon(
                                  Icons.folder_special_outlined,
                                  color: cs.primary,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Doc Vault',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      'RC · Ins · DL',
                                      style:
                                          Theme.of(context).textTheme.labelSmall,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ScaleOnTap(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ExpensesAndChartsScreen(),
                        ),
                      ),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              CircleAvatar(
                                backgroundColor:
                                    const Color(0xFFFFB74D).withValues(alpha: 0.16),
                                child: const Icon(
                                  Icons.analytics_outlined,
                                  color: Color(0xFFFFB74D),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Expenses',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      'Charts · ₹/km',
                                      style:
                                          Theme.of(context).textTheme.labelSmall,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Remote Tracker & Anti-Theft Guard
            StaggeredEntrance(
              delayMs: 270,
              child: ScaleOnTap(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const TrackerScreen()),
                ),
                child: Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: cs.primary.withValues(alpha: 0.14),
                      child: Icon(Icons.satellite_alt, color: cs.primary),
                    ),
                    title: const Text('Remote Tracker & Anti-Theft'),
                    subtitle: const Text(
                      'ESP32 Wi-Fi/SIM location, geofence & charging bridge',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Last Ride
            StaggeredEntrance(
              delayMs: 280,
              child: Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: cs.secondaryContainer,
                    child: const Icon(Icons.route_outlined),
                  ),
                  title: const Text('Last Ride'),
                  subtitle: lastRide == null
                      ? const Text('Ready when you are — tap Start Ride')
                      : Text(
                          '${AppFormatters.formatDistance(lastRide.distanceKm, units)} · '
                          '${AppFormatters.formatDuration(lastRide.durationSec)} · '
                          'Avg ${AppFormatters.formatSpeed(lastRide.avgSpeed, units)}',
                        ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    AppHaptics.tap();
                    if (lastRide == null) {
                      onSwitchTab(1);
                    } else {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => RideDetailScreen(ride: lastRide),
                        ),
                      );
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Reminders
            StaggeredEntrance(
              delayMs: 320,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Service & Reminders',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          TextButton(
                            onPressed: () => onSwitchTab(3),
                            child: const Text('View all'),
                          ),
                        ],
                      ),
                      if (pendingServices.isEmpty)
                        const Text('All caught up! Smooth riding.')
                      else
                        ...pendingServices.take(3).map(
                              (item) => Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.notifications_active_outlined,
                                      size: 16,
                                      color: cs.primary,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(child: Text(item.title)),
                                    if (item.dueDate != null)
                                      Text(
                                        AppFormatters.formatDate(item.dueDate!),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCalibrateSocDialog(
    BuildContext context,
    WidgetRef ref,
    double currentSoc,
  ) async {
    var selected = currentSoc.roundToDouble();
    var mode = 'mixed';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Calibrate Battery %'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Match the % shown on your TVS iQube cluster to refine your live range model.',
              ),
              const SizedBox(height: 16),
              Text(
                '${selected.round()}%',
                style: Theme.of(ctx).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              Slider(
                value: selected,
                min: 0,
                max: 100,
                divisions: 100,
                onChanged: (v) => setState(() => selected = v),
              ),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'eco', label: Text('Eco')),
                  ButtonSegment(value: 'mixed', label: Text('Mix')),
                  ButtonSegment(value: 'power', label: Text('Power')),
                ],
                selected: {mode},
                onSelectionChanged: (s) => setState(() => mode = s.first),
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
              child: const Text('Calibrate'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      AppHaptics.celebrate();
      await ref
          .read(settingsRepositoryProvider)
          .calibrateSocFromDashboard(selected, mode: mode);
      await ref.read(syncControllerProvider.notifier).refreshStatus();
    }
  }

  Future<void> _quickSaveParking(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final sample =
          await ref.read(locationServiceProvider).getCurrentSample();
      await ref.read(parkingRepositoryProvider).saveParking(
            lat: sample.lat,
            lng: sample.lng,
            isAutoSaved: false,
          );
      await ref.read(syncControllerProvider.notifier).refreshStatus();
      AppHaptics.celebrate();
      messenger.showSnackBar(
        const SnackBar(content: Text('Parking spot saved!')),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Error: $e')));
    }
  }

  Future<void> _showOdometerDialog(
    BuildContext context,
    WidgetRef ref,
    double currentKm,
    String units,
  ) async {
    final controller = TextEditingController(
      text: AppFormatters.convertDistance(currentKm, units).toStringAsFixed(1),
    );
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Set Scooter Odometer'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Current reading (${AppFormatters.distanceUnit(units)})',
            helperText: 'Future rides are added on top of this reading.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final val = double.tryParse(controller.text.trim());
              if (val != null && val >= 0) {
                final km = units == 'miles' ? val / 0.621371 : val;
                Navigator.pop(ctx, km);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result != null) {
      AppHaptics.celebrate();
      await ref.read(settingsRepositoryProvider).setOdometerReading(result);
      await ref.read(syncControllerProvider.notifier).refreshStatus();
    }
  }
}

class _CockpitBadge extends StatelessWidget {
  const _CockpitBadge({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall,
            ),
            Text(
              value,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
          ],
        ),
      ],
    );
  }
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 2),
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
