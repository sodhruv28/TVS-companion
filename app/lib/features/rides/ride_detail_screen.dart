import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../../core/formatters.dart';
import '../../core/geo_utils.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets/iqube_widgets.dart';
import '../../data/db/app_database.dart';
import '../../providers/app_providers.dart';

class RideDetailScreen extends ConsumerStatefulWidget {
  const RideDetailScreen({super.key, required this.ride});

  final Ride ride;

  @override
  ConsumerState<RideDetailScreen> createState() => _RideDetailScreenState();
}

class _RideDetailScreenState extends ConsumerState<RideDetailScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _revealCtrl;
  late final Future<List<GpsSample>> _pointsFuture;

  @override
  void initState() {
    super.initState();
    _revealCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..forward();
    _pointsFuture = ref.read(rideRepositoryProvider).getPointsForRide(widget.ride);
  }

  @override
  void dispose() {
    _revealCtrl.dispose();
    super.dispose();
  }

  String _headerStamp(Ride ride) {
    final start = ride.startedAt.toLocal();
    final now = DateTime.now();
    final isToday = start.year == now.year &&
        start.month == now.month &&
        start.day == now.day;
    final dayLabel = isToday
        ? 'TODAY'
        : DateFormat('dd MMM yyyy').format(start).toUpperCase();
    final startHm = DateFormat('HH:mm').format(start);
    final endHm = ride.endedAt != null
        ? DateFormat('HH:mm').format(ride.endedAt!.toLocal())
        : startHm;
    return '$dayLabel · $startHm–$endHm';
  }

  @override
  Widget build(BuildContext context) {
    final iq = context.iq;
    final ride = widget.ride;
    final settings = ref.watch(settingsStreamProvider).valueOrNull;
    final fleet = ref.watch(fleetStatsProvider);
    final units = settings?.units ?? 'km';

    final kmPerPct = settings?.kmPerPercentForMode(ride.rideMode) ?? 0.92;
    final estBatteryUsedPct =
        kmPerPct > 0 ? (ride.distanceKm / kmPerPct).round().clamp(0, 100) : 0;
    final estWhPerKm = (ride.distanceKm > 0 && settings != null)
        ? ((estBatteryUsedPct / 100.0) * settings.batteryCapacityKwh * 1000.0) /
            ride.distanceKm
        : null;
    final costPerKm = fleet.costPerKmInr;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: FutureBuilder<List<GpsSample>>(
          future: _pointsFuture,
          builder: (context, snapshot) {
            final samples = snapshot.data ?? const <GpsSample>[];
            final latLngs = samples.map((s) => LatLng(s.lat, s.lng)).toList();
            final center = latLngs.isNotEmpty
                ? latLngs[latLngs.length ~/ 2]
                : LatLng(ride.startLat ?? 12.9716, ride.startLng ?? 77.5946);

            return ListView(
              padding: const EdgeInsets.only(bottom: 28),
              children: [
                IQubeScreenHeader(
                  title: 'Ride summary',
                  showBack: true,
                  trailing: IconButton(
                    icon: Icon(Icons.delete_outline, color: iq.textSecondary),
                    onPressed: () async {
                      await ref
                          .read(rideRepositoryProvider)
                          .softDeleteRide(ride.id);
                      await ref
                          .read(syncControllerProvider.notifier)
                          .refreshStatus();
                      if (context.mounted) Navigator.pop(context);
                    },
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _headerStamp(ride),
                        style: TextStyle(
                          color: iq.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Animated Route Map Reveal (220px rounded-20)
                      Container(
                        height: 220,
                        decoration: BoxDecoration(
                          color: iq.surface,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: AnimatedBuilder(
                          animation: _revealCtrl,
                          builder: (context, _) {
                            final t = Curves.easeOutCubic.transform(
                              _revealCtrl.value,
                            );
                            final visibleCount = latLngs.length <= 1
                                ? latLngs.length
                                : mathMax2(
                                    (latLngs.length * t).ceil(),
                                    latLngs.length,
                                  );
                            final drawn = latLngs.take(visibleCount).toList();

                            return FlutterMap(
                              options: MapOptions(
                                initialCenter: center,
                                initialZoom: 14,
                              ),
                              children: [
                                const IQubeThemedTileLayer(),
                                if (drawn.length >= 2)
                                  PolylineLayer(
                                    polylines: [
                                      Polyline(
                                        points: drawn,
                                        strokeWidth: 4.0,
                                        color: iq.accent,
                                      ),
                                    ],
                                  ),
                                if (drawn.isNotEmpty)
                                  MarkerLayer(
                                    markers: [
                                      Marker(
                                        point: drawn.first,
                                        width: 12,
                                        height: 12,
                                        child: _RouteDot(color: iq.text),
                                      ),
                                      Marker(
                                        point: drawn.last,
                                        width: 14,
                                        height: 14,
                                        child: _RouteDot(color: iq.accent),
                                      ),
                                    ],
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Primary 56px distance readout
                      StaggeredEntrance(
                        delayMs: 120,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              AppFormatters.convertDistance(
                                ride.distanceKm,
                                units,
                              ).toStringAsFixed(1),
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
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // 2x2 Statistics Grid
                      StaggeredEntrance(
                        delayMs: 200,
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: IQubeStatBox(
                                    label: 'Duration',
                                    value: AppFormatters.formatDuration(
                                      ride.durationSec,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: IQubeStatBox(
                                    label: 'Avg. speed',
                                    value: AppFormatters.formatSpeed(
                                      ride.avgSpeed,
                                      units,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: IQubeStatBox(
                                    label: 'Top speed',
                                    value: AppFormatters.formatSpeed(
                                      ride.maxSpeed,
                                      units,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: IQubeStatBox(
                                    label: 'Battery used',
                                    value: '$estBatteryUsedPct%',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Efficiency & Cost per km split card
                      StaggeredEntrance(
                        delayMs: 280,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: iq.surface,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Efficiency',
                                      style: TextStyle(
                                        color: iq.textSecondary,
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      estWhPerKm != null
                                          ? '${estWhPerKm.round()} Wh/km'
                                          : '—',
                                      style: tabularStyle(
                                        TextStyle(
                                          color: iq.good,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Cost per km',
                                      style: TextStyle(
                                        color: iq.textSecondary,
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      costPerKm != null
                                          ? '₹${costPerKm.toStringAsFixed(2)}'
                                          : '—',
                                      style: tabularStyle(
                                        TextStyle(
                                          color: iq.good,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  int mathMax2(int val, int cap) {
    if (val < 2) return cap < 2 ? cap : 2;
    return val > cap ? cap : val;
  }
}

class _RouteDot extends StatelessWidget {
  const _RouteDot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: context.iq.bg, width: 2),
      ),
    );
  }
}
