import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../core/constants.dart';
import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../providers/app_providers.dart';
import 'ride_detail_screen.dart';

class RidesScreen extends ConsumerWidget {
  const RidesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeRideProvider);
    final ridesAsync = ref.watch(completedRidesProvider);
    final settings = ref.watch(settingsStreamProvider).valueOrNull;
    final units = settings?.units ?? 'km';
    final cs = Theme.of(context).colorScheme;

    final routePoints =
        active.points.map((p) => LatLng(p.lat, p.lng)).toList();
    final mapCenter = routePoints.isNotEmpty
        ? routePoints.last
        : const LatLng(12.9716, 77.5946);

    return Scaffold(
      appBar: AppBar(title: const Text('Rides')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AnimatedSize(
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOutCubic,
                  child: active.isRecording
                      ? SizedBox(
                          height: 210,
                          child: FlutterMap(
                            options: MapOptions(
                              initialCenter: mapCenter,
                              initialZoom: 15,
                            ),
                            children: [
                              TileLayer(
                                urlTemplate: AppConstants.osmTileUrl,
                                userAgentPackageName: AppConstants.osmUserAgent,
                              ),
                              if (routePoints.length >= 2)
                                PolylineLayer(
                                  polylines: [
                                    Polyline(
                                      points: routePoints,
                                      strokeWidth: 4.5,
                                      color: cs.primary,
                                    ),
                                  ],
                                ),
                              if (routePoints.isNotEmpty)
                                MarkerLayer(
                                  markers: [
                                    Marker(
                                      point: routePoints.last,
                                      width: 32,
                                      height: 32,
                                      child: Icon(
                                        Icons.navigation,
                                        color: cs.primary,
                                        size: 28,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (active.errorMessage != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            active.errorMessage!,
                            style: TextStyle(color: cs.error),
                          ),
                        ),
                      if (active.isStationaryWarning)
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: cs.tertiaryContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.pause_circle_outline),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'No movement for 10+ min. Did you forget to stop the ride?',
                                ),
                              ),
                            ],
                          ),
                        ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              if (active.isRecording) ...[
                                PulseDot(
                                  color: active.isPaused
                                      ? const Color(0xFFFFB74D)
                                      : const Color(0xFFFF5252),
                                  animate: !active.isPaused,
                                ),
                                const SizedBox(width: 8),
                              ],
                              Text(
                                active.isRecording
                                    ? (active.isPaused
                                        ? 'Paused'
                                        : 'Recording')
                                    : 'Ready to Ride',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ],
                          ),
                          SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(value: 'eco', label: Text('Eco')),
                              ButtonSegment(value: 'mixed', label: Text('Mix')),
                              ButtonSegment(value: 'power', label: Text('Pwr')),
                            ],
                            selected: {active.rideMode},
                            onSelectionChanged: (s) {
                              AppHaptics.tap();
                              ref
                                  .read(activeRideProvider.notifier)
                                  .setRideMode(s.first);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _StatChip(
                            label: 'Distance',
                            value: AppFormatters.formatDistance(
                              active.distanceKm,
                              units,
                              decimals: 2,
                            ),
                          ),
                          _StatChip(
                            label: 'Duration',
                            value:
                                AppFormatters.formatDuration(active.elapsedSec),
                          ),
                          _StatChip(
                            label: 'Speed',
                            value: AppFormatters.formatSpeed(
                              active.currentSpeedKmh,
                              units,
                            ),
                          ),
                          _StatChip(
                            label: 'Est. SOC',
                            value:
                                '${active.estimatedSocLeft(settings).round()}%',
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (!active.isRecording)
                        ScaleOnTap(
                          child: SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: () {
                                AppHaptics.commit();
                                ref
                                    .read(activeRideProvider.notifier)
                                    .startRide(rideMode: active.rideMode);
                              },
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(48),
                              ),
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: const Text('Start Ride'),
                            ),
                          ),
                        )
                      else
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  AppHaptics.tap();
                                  if (active.isPaused) {
                                    ref
                                        .read(activeRideProvider.notifier)
                                        .resumeRide();
                                  } else {
                                    ref
                                        .read(activeRideProvider.notifier)
                                        .pauseRide();
                                  }
                                },
                                icon: Icon(
                                  active.isPaused
                                      ? Icons.play_arrow_rounded
                                      : Icons.pause_rounded,
                                ),
                                label:
                                    Text(active.isPaused ? 'Resume' : 'Pause'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () async {
                                  AppHaptics.celebrate();
                                  final saved = await ref
                                      .read(activeRideProvider.notifier)
                                      .stopAndSaveRide();
                                  if (saved != null && context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Ride saved (${AppFormatters.formatDistance(saved.distanceKm, units, decimals: 2)}) & parking updated!',
                                        ),
                                      ),
                                    );
                                  }
                                },
                                icon: const Icon(Icons.stop_rounded),
                                label: const Text('Stop & Save'),
                              ),
                            ),
                            IconButton(
                              onPressed: () {
                                AppHaptics.tap();
                                ref
                                    .read(activeRideProvider.notifier)
                                    .discardRide();
                              },
                              icon: const Icon(Icons.delete_outline),
                              tooltip: 'Discard active ride',
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Ride History',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          ridesAsync.when(
            data: (rides) {
              if (rides.isEmpty) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      children: [
                        Icon(
                          Icons.electric_scooter_outlined,
                          size: 40,
                          color: cs.primary,
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'No rides logged yet — tap Start Ride to record your first trip!',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              }
              return Column(
                children: rides.map((ride) {
                  return Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: cs.primary.withValues(alpha: 0.14),
                        child: Icon(Icons.two_wheeler, color: cs.primary),
                      ),
                      title: Text(
                        '${AppFormatters.formatDistance(ride.distanceKm, units, decimals: 2)} · '
                        '${AppFormatters.formatDuration(ride.durationSec)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${AppFormatters.formatDateTime(ride.startedAt)} · '
                        'Avg ${AppFormatters.formatSpeed(ride.avgSpeed, units)} · '
                        '${ride.rideMode.toUpperCase()}',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        AppHaptics.tap();
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => RideDetailScreen(ride: ride),
                          ),
                        );
                      },
                    ),
                  );
                }).toList(),
              );
            },
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Text('Error loading rides: $e'),
          ),
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 2),
        Text(
          value,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
      ],
    );
  }
}
