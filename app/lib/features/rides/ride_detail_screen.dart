import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../core/constants.dart';
import '../../core/formatters.dart';
import '../../core/geo_utils.dart';
import '../../data/db/app_database.dart';
import '../../providers/app_providers.dart';

class RideDetailScreen extends ConsumerWidget {
  const RideDetailScreen({super.key, required this.ride});

  final Ride ride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsStreamProvider).valueOrNull;
    final units = settings?.units ?? 'km';

    return Scaffold(
      appBar: AppBar(
        title: Text(AppFormatters.formatDateTime(ride.startedAt)),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              await ref.read(rideRepositoryProvider).softDeleteRide(ride.id);
              await ref.read(syncControllerProvider.notifier).refreshStatus();
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ],
      ),
      body: FutureBuilder<List<GpsSample>>(
        future: ref.read(rideRepositoryProvider).getPointsForRide(ride),
        builder: (context, snapshot) {
          final samples = snapshot.data ?? const <GpsSample>[];
          final latLngs = samples.map((s) => LatLng(s.lat, s.lng)).toList();
          final center = latLngs.isNotEmpty
              ? latLngs[latLngs.length ~/ 2]
              : LatLng(ride.startLat ?? 12.9716, ride.startLng ?? 77.5946);

          return Column(
            children: [
              Expanded(
                flex: 3,
                child: FlutterMap(
                  options: MapOptions(initialCenter: center, initialZoom: 14),
                  children: [
                    TileLayer(
                      urlTemplate: AppConstants.osmTileUrl,
                      userAgentPackageName: AppConstants.osmUserAgent,
                    ),
                    if (latLngs.length >= 2)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: latLngs,
                            strokeWidth: 4.5,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ],
                      ),
                    if (latLngs.isNotEmpty)
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: latLngs.first,
                            width: 32,
                            height: 32,
                            child: const Icon(
                              Icons.play_circle_fill,
                              color: Colors.green,
                            ),
                          ),
                          Marker(
                            point: latLngs.last,
                            width: 32,
                            height: 32,
                            child: const Icon(
                              Icons.flag_circle,
                              color: Colors.red,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              Expanded(
                flex: 2,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _DetailTile(
                          label: 'Distance',
                          value: AppFormatters.formatDistance(
                            ride.distanceKm,
                            units,
                            decimals: 2,
                          ),
                        ),
                        _DetailTile(
                          label: 'Duration',
                          value: AppFormatters.formatDuration(ride.durationSec),
                        ),
                        _DetailTile(
                          label: 'Avg Speed',
                          value: AppFormatters.formatSpeed(ride.avgSpeed, units),
                        ),
                        _DetailTile(
                          label: 'Top Speed',
                          value: AppFormatters.formatSpeed(ride.maxSpeed, units),
                        ),
                        _DetailTile(
                          label: 'Mode',
                          value: ride.rideMode.toUpperCase(),
                        ),
                        _DetailTile(
                          label: 'GPS Points',
                          value: '${samples.length}',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DetailTile extends StatelessWidget {
  const _DetailTile({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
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
          ),
        ),
      ),
    );
  }
}
