import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets/iqube_widgets.dart';
import '../../providers/app_providers.dart';
import '../auth/auth_screen.dart';
import '../bluetooth/bluetooth_screen.dart';
import '../expenses/expenses_charts_screen.dart';
import '../parking/parking_screen.dart';
import '../rides/ride_detail_screen.dart';
import '../service/service_screen.dart';
import '../tracker/tracker_screen.dart';
import '../vault/document_vault_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, required this.onSwitchTab});

  final void Function(int index) onSwitchTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final iq = context.iq;
    final settings = ref.watch(settingsStreamProvider).valueOrNull;
    final units = settings?.units ?? 'km';
    final odoKm = ref.watch(odometerKmProvider);
    final rides = ref.watch(completedRidesProvider).valueOrNull ?? const [];
    final charges = ref.watch(chargeSessionsProvider).valueOrNull ?? const [];
    final latestParking = ref.watch(latestParkingProvider).valueOrNull;
    final serviceItems = ref.watch(serviceItemsProvider).valueOrNull ?? const [];
    final syncState = ref.watch(syncControllerProvider);
    final activeRide = ref.watch(activeRideProvider);
    final btState = ref.watch(bluetoothControllerProvider);
    final trackerState = ref.watch(trackerControllerProvider);

    final soc = btState.liveBatteryPercent?.toDouble() ??
        (activeRide.isRecording
            ? activeRide.estimatedSocLeft(settings)
            : (settings?.estimatedSocPercent ?? 80.0));
    final clusterDte = btState.liveDteKm ?? settings?.lastClusterDteKm;
    final mainRangeKm = btState.liveDteKm ??
        (activeRide.isRecording
            ? activeRide.estimatedRangeLeftKm(settings)
            : (clusterDte ?? settings?.estimatedRangeKm('mixed') ?? 74.0));

    final lastRide = rides.isNotEmpty ? rides.first : null;
    final lastCharge = charges.isNotEmpty ? charges.first : null;

    final pendingServices = serviceItems
        .where((s) => s.doneAt == null)
        .toList()
      ..sort((a, b) {
        if (a.dueDate == null && b.dueDate == null) return 0;
        if (a.dueDate == null) return 1;
        if (b.dueDate == null) return -1;
        return a.dueDate!.compareTo(b.dueDate!);
      });
    final nextService = pendingServices.isNotEmpty ? pendingServices.first : null;

    final isConnected = btState.isBleConnected;
    final isConnecting = btState.bleState == 'connecting';
    final pillLabel = isConnected
        ? 'Connected'
        : isConnecting
            ? 'Connecting'
            : (btState.hasPairedScooter ? 'Standby' : 'Not linked');
    final pillColor = isConnected
        ? iq.good
        : isConnecting
            ? iq.warning
            : iq.textSecondary;

    final unackedAlerts = trackerState.status.unackedAlertsCount;

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: iq.accent,
        backgroundColor: iq.surface,
        onRefresh: () async {
          if (syncState.isLoggedIn) {
            await ref.read(syncControllerProvider.notifier).syncNow();
          }
          await ref.read(bluetoothControllerProvider.notifier).refreshState();
        },
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            IQubeScreenHeader(
              title: 'My iQube',
              leading: const IQubeLogo(size: 34),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (syncState.isSyncing)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: iq.accent,
                        ),
                      ),
                    ),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _showCalibrateSocDialog(context, ref, soc),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            soc <= 20
                                ? Icons.battery_alert_rounded
                                : Icons.battery_std_rounded,
                            size: 22,
                            color: soc <= 20 ? iq.danger : iq.text,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${soc.round()}%',
                            style: tabularStyle(
                              TextStyle(
                                color: iq.textSecondary,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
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

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Vehicle connection row
                  Row(
                    children: [
                      IQubeStatusPill(
                        label: pillLabel,
                        dotColor: pillColor,
                        pulse: isConnected || isConnecting,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const BluetoothScreen(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          btState.pairedName.isNotEmpty
                              ? btState.pairedName
                              : 'TVS iQube S',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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

                  // 224px Range Instrument Ring (Opening sweep animation)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: IQubeInstrumentRing(
                        progress: (soc / 100.0).clamp(0.05, 1.0),
                        primaryValue: '${mainRangeKm.round()}',
                        animateNumericValue:
                            AppFormatters.convertDistance(mainRangeKm, units),
                        subtitle: '${AppFormatters.distanceUnit(units)} range',
                        sweepColor: soc <= 20 ? iq.danger : iq.accent,
                        onTap: () => _showCalibrateSocDialog(context, ref, soc),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Quick Stats 3-column borderless strip
                  Row(
                    children: [
                      Expanded(
                        child: IQubeStatColumn(
                          label: 'Odometer',
                          value: AppFormatters.formatDistance(
                            odoKm,
                            units,
                            decimals: 0,
                          ),
                          onTap: () {
                            AppHaptics.tap();
                            _showOdometerDialog(context, ref, odoKm, units);
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: IQubeStatColumn(
                          label: 'Last ride',
                          value: lastRide == null
                              ? '—'
                              : AppFormatters.formatDistance(
                                  lastRide.distanceKm,
                                  units,
                                  decimals: 1,
                                ),
                          onTap: () {
                            AppHaptics.tap();
                            if (lastRide != null) {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => RideDetailScreen(ride: lastRide),
                                ),
                              );
                            } else {
                              onSwitchTab(1);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: IQubeStatColumn(
                          label: 'Last charge',
                          value: lastCharge?.costInr != null
                              ? AppFormatters.formatCurrency(
                                  lastCharge!.costInr!,
                                )
                              : '—',
                          onTap: () => onSwitchTab(2),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Parking card (surface #16191D / #FFFFFF)
                  StaggeredEntrance(
                    delayMs: 80,
                    child: ScaleOnTap(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ParkingScreen(),
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: iq.surface,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.location_on_outlined,
                                  color: iq.accent,
                                  size: 24,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    latestParking == null
                                        ? 'Save parking spot'
                                        : (latestParking.note != null &&
                                                latestParking.note!.isNotEmpty
                                            ? latestParking.note!
                                            : 'Parked scooter'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: iq.text,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: iq.textSecondary,
                                  size: 22,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              latestParking == null
                                  ? 'Tap to record GPS spot or navigate back'
                                  : 'Saved ${AppFormatters.formatDateTime(latestParking.savedAt)}',
                              style: TextStyle(
                                color: iq.textSecondary,
                                fontSize: 13,
                                height: 20 / 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Service reminder card (raised #1E2227 / #ECEEF1)
                  StaggeredEntrance(
                    delayMs: 140,
                    child: ScaleOnTap(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ServiceScreen(),
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: iq.raised,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.build_outlined,
                                  color: iq.accent,
                                  size: 22,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    nextService == null
                                        ? 'Service, right on time'
                                        : nextService.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: iq.text,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: iq.textSecondary,
                                  size: 22,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              nextService?.dueDate != null
                                  ? 'Next service · ${AppFormatters.formatDate(nextService!.dueDate!)}'
                                  : '${pendingServices.length} active EV checkups',
                              style: TextStyle(
                                color: iq.textSecondary,
                                fontSize: 13,
                                height: 20 / 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Clean Quick Utility Strip (Park here, Tracker, Vault, Expenses, Sync)
                  StaggeredEntrance(
                    delayMs: 190,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _QuickPill(
                          icon: Icons.local_parking_rounded,
                          label: 'Park here',
                          onTap: () => _quickSaveParking(context, ref),
                        ),
                        _QuickPill(
                          icon: Icons.satellite_alt_outlined,
                          label: unackedAlerts > 0
                              ? 'Tracker ($unackedAlerts)'
                              : 'Tracker',
                          highlightColor: unackedAlerts > 0 ? iq.danger : null,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const TrackerScreen(),
                            ),
                          ),
                        ),
                        _QuickPill(
                          icon: Icons.folder_special_outlined,
                          label: 'Doc vault',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const DocumentVaultScreen(),
                            ),
                          ),
                        ),
                        _QuickPill(
                          icon: Icons.analytics_outlined,
                          label: 'Expenses',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const ExpensesAndChartsScreen(),
                            ),
                          ),
                        ),
                        _QuickPill(
                          icon: syncState.isLoggedIn
                              ? Icons.cloud_done_outlined
                              : Icons.cloud_off_outlined,
                          label: syncState.isLoggedIn
                              ? (syncState.pendingCount > 0
                                  ? 'Sync (${syncState.pendingCount})'
                                  : 'Synced')
                              : 'Sign in',
                          onTap: () {
                            if (syncState.isLoggedIn) {
                              ref
                                  .read(syncControllerProvider.notifier)
                                  .syncNow();
                            } else {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const AuthScreen(allowSkip: false),
                                ),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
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
                style: tabularStyle(
                  Theme.of(ctx).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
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

class _QuickPill extends StatelessWidget {
  const _QuickPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlightColor,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? highlightColor;

  @override
  Widget build(BuildContext context) {
    final iq = context.iq;
    return ScaleOnTap(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: iq.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: highlightColor ?? iq.border.withValues(alpha: 0.6),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: highlightColor ?? iq.accent),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: highlightColor ?? iq.text,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
