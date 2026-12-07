import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets/iqube_widgets.dart';
import '../../providers/app_providers.dart';
import 'ride_detail_screen.dart';

class RidesScreen extends ConsumerWidget {
  const RidesScreen({super.key});

  String _nextMode(String current) => switch (current) {
        'eco' => 'mixed',
        'mixed' => 'power',
        _ => 'eco',
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final iq = context.iq;
    final active = ref.watch(activeRideProvider);
    final ridesAsync = ref.watch(completedRidesProvider);
    final btState = ref.watch(bluetoothControllerProvider);
    final settings = ref.watch(settingsStreamProvider).valueOrNull;
    final units = settings?.units ?? 'km';

    final routePoints =
        active.points.map((p) => LatLng(p.lat, p.lng)).toList();
    final mapCenter = routePoints.isNotEmpty
        ? routePoints.last
        : const LatLng(12.9716, 77.5946);

    final socDisplay = btState.liveBatteryPercent ??
        active.estimatedSocLeft(settings).round();

    final avgSpeedKmh = active.elapsedSec > 0
        ? (active.distanceKm / (active.elapsedSec / 3600.0))
        : 0.0;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          IQubeScreenHeader(
            title: 'Ride',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.battery_std_rounded, size: 22, color: iq.text),
                const SizedBox(width: 4),
                Text(
                  '$socDisplay%',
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

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Ride signal + mode row
                Row(
                  children: [
                    IQubeStatusPill(
                      label: active.isRecording
                          ? (active.isPaused ? 'Paused' : 'Recording')
                          : 'GPS ready',
                      dotColor: active.isRecording
                          ? (active.isPaused ? iq.warning : iq.good)
                          : iq.good,
                      pulse: active.isRecording && !active.isPaused,
                    ),
                    const Spacer(),
                    ScaleOnTap(
                      onTap: () {
                        AppHaptics.tap();
                        ref
                            .read(activeRideProvider.notifier)
                            .setRideMode(_nextMode(active.rideMode));
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Text(
                          '${active.rideMode.toUpperCase()} MODE',
                          style: TextStyle(
                            color: iq.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Live ride map container (rounded-20 surface canvas)
                Container(
                  height: 240,
                  decoration: BoxDecoration(
                    color: iq.surface,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: FlutterMap(
                    options: MapOptions(
                      initialCenter: mapCenter,
                      initialZoom: 15,
                    ),
                    children: [
                      const IQubeThemedTileLayer(),
                      if (routePoints.length >= 2)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: routePoints,
                              strokeWidth: 3.5,
                              color: iq.accent,
                            ),
                          ],
                        ),
                      if (routePoints.isNotEmpty)
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: routePoints.first,
                              width: 14,
                              height: 14,
                              child: _WaypointDot(color: iq.text),
                            ),
                            Marker(
                              point: routePoints.last,
                              width: 16,
                              height: 16,
                              child: _WaypointDot(color: iq.accent),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                if (active.errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      active.errorMessage!,
                      style: TextStyle(color: iq.danger, fontSize: 13),
                    ),
                  ),

                if (active.isStationaryWarning)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: iq.raised,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      'No movement for 10+ min. Did you forget to stop the ride?',
                      style: TextStyle(color: iq.warning, fontSize: 13),
                    ),
                  ),

                // Distance Instrument (56px tabular)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      AppFormatters.convertDistance(active.distanceKm, units)
                          .toStringAsFixed(1),
                      style: tabularStyle(
                        TextStyle(
                          color: iq.text,
                          fontSize: 56,
                          fontWeight: FontWeight.w500,
                          height: 64 / 56,
                          letterSpacing: -1.0,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      AppFormatters.distanceUnit(units),
                      style: TextStyle(
                        color: iq.textSecondary,
                        fontSize: 20,
                        height: 28 / 20,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Telemetry row (Speed, Duration, Avg. speed)
                Row(
                  children: [
                    Expanded(
                      child: IQubeStatColumn(
                        label: 'Speed',
                        value: AppFormatters.formatSpeed(
                          active.currentSpeedKmh,
                          units,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: IQubeStatColumn(
                        label: 'Duration',
                        value: AppFormatters.formatDuration(active.elapsedSec),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: IQubeStatColumn(
                        label: 'Avg. speed',
                        value: active.elapsedSec > 5
                            ? AppFormatters.formatSpeed(avgSpeedKmh, units)
                            : '— ${AppFormatters.speedUnit(units)}',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Start / Stop Ride Primary Button
                if (!active.isRecording)
                  ScaleOnTap(
                    child: FilledButton(
                      onPressed: () {
                        AppHaptics.commit();
                        ref
                            .read(activeRideProvider.notifier)
                            .startRide(rideMode: active.rideMode);
                      },
                      child: const Text('Start ride'),
                    ),
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ScaleOnTap(
                        child: FilledButton(
                          onPressed: () async {
                            AppHaptics.celebrate();
                            final saved = await ref
                                .read(activeRideProvider.notifier)
                                .stopAndSaveRide();
                            if (saved != null && context.mounted) {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => RideDetailScreen(ride: saved),
                                ),
                              );
                            }
                          },
                          child: const Text('Stop ride'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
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
                              child: Text(active.isPaused ? 'Resume' : 'Pause'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                AppHaptics.tap();
                                ref
                                    .read(activeRideProvider.notifier)
                                    .discardRide();
                              },
                              child: const Text('Discard'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                const SizedBox(height: 12),

                Text(
                  active.isRecording
                      ? 'Ride safely. Keep your eyes on the road.'
                      : 'Your ride begins when you are ready.',
                  style: TextStyle(
                    color: iq.textSecondary,
                    fontSize: 13,
                    height: 20 / 13,
                  ),
                ),
                const SizedBox(height: 24),

                // Recent Rides
                Text(
                  'Recent rides',
                  style: TextStyle(
                    color: iq.text,
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    height: 28 / 20,
                  ),
                ),
                const SizedBox(height: 12),
                ridesAsync.when(
                  data: (rides) {
                    if (rides.isEmpty) {
                      return Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: iq.surface,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          'No rides recorded yet — tap Start ride to track your first trip.',
                          style: TextStyle(
                            color: iq.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      );
                    }
                    return Column(
                      children: [
                        for (final ride in rides) ...[
                          ScaleOnTap(
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => RideDetailScreen(ride: ride),
                              ),
                            ),
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: iq.surface,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          AppFormatters.formatDateTime(
                                            ride.startedAt,
                                          ),
                                          style: TextStyle(
                                            color: iq.text,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${AppFormatters.formatDistance(ride.distanceKm, units, decimals: 2)} · '
                                          '${AppFormatters.formatDuration(ride.durationSec)} · '
                                          'Avg ${AppFormatters.formatSpeed(ride.avgSpeed, units)}',
                                          style: TextStyle(
                                            color: iq.textSecondary,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    color: iq.textSecondary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Text('Error loading rides: $e'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WaypointDot extends StatelessWidget {
  const _WaypointDot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: context.iq.surface, width: 2),
      ),
    );
  }
}
