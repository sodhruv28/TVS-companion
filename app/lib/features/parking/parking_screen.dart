import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants.dart';
import '../../core/formatters.dart';
import '../../core/geo_utils.dart';
import '../../providers/app_providers.dart';

class ParkingScreen extends ConsumerStatefulWidget {
  const ParkingScreen({super.key});

  @override
  ConsumerState<ParkingScreen> createState() => _ParkingScreenState();
}

class _ParkingScreenState extends ConsumerState<ParkingScreen> {
  GpsSample? _currentPos;
  String? _locError;
  bool _loadingPos = false;

  @override
  void initState() {
    super.initState();
    _refreshCurrentLocation();
  }

  Future<void> _refreshCurrentLocation() async {
    setState(() {
      _loadingPos = true;
      _locError = null;
    });
    try {
      final pos = await ref.read(locationServiceProvider).getCurrentSample();
      if (mounted) setState(() => _currentPos = pos);
    } catch (e) {
      if (mounted) setState(() => _locError = e.toString());
    } finally {
      if (mounted) setState(() => _loadingPos = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final latestAsync = ref.watch(latestParkingProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Parking Saver'),
        actions: [
          IconButton(
            icon: _loadingPos
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location),
            onPressed: _refreshCurrentLocation,
            tooltip: 'Refresh my location',
          ),
        ],
      ),
      body: latestAsync.when(
        data: (spot) {
          if (spot == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.local_parking, size: 64),
                    const SizedBox(height: 12),
                    const Text('No parking spot saved yet.'),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => _saveHere(context),
                      icon: const Icon(Icons.add_location_alt),
                      label: const Text('Save Current Parking Spot'),
                    ),
                  ],
                ),
              ),
            );
          }

          final parkedLatLng = LatLng(spot.lat, spot.lng);
          final myLatLng = _currentPos != null
              ? LatLng(_currentPos!.lat, _currentPos!.lng)
              : null;

          double? distMeters;
          double? bearingDeg;
          if (_currentPos != null) {
            distMeters = GeoUtils.distanceMeters(
              _currentPos!.lat,
              _currentPos!.lng,
              spot.lat,
              spot.lng,
            );
            bearingDeg = GeoUtils.bearingDegrees(
              _currentPos!.lat,
              _currentPos!.lng,
              spot.lat,
              spot.lng,
            );
          }

          return Column(
            children: [
              Expanded(
                child: FlutterMap(
                  options: MapOptions(
                    initialCenter: parkedLatLng,
                    initialZoom: 16,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: AppConstants.osmTileUrl,
                      userAgentPackageName: AppConstants.osmUserAgent,
                    ),
                    if (myLatLng != null)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: [myLatLng, parkedLatLng],
                            strokeWidth: 3,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ],
                      ),
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: parkedLatLng,
                          width: 44,
                          height: 44,
                          child: const Icon(
                            Icons.electric_scooter,
                            color: Colors.red,
                            size: 36,
                          ),
                        ),
                        if (myLatLng != null)
                          Marker(
                            point: myLatLng,
                            width: 32,
                            height: 32,
                            child: const Icon(
                              Icons.person_pin_circle,
                              color: Colors.blue,
                              size: 32,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_locError != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          _locError!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    if (distMeters != null && bearingDeg != null)
                      Card(
                        child: ListTile(
                          leading: Transform.rotate(
                            angle: bearingDeg * math.pi / 180.0,
                            child: const Icon(Icons.navigation, size: 32),
                          ),
                          title: Text(
                            distMeters >= 1000
                                ? '${(distMeters / 1000).toStringAsFixed(2)} km away'
                                : '${distMeters.round()} m away',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          subtitle: Text(
                            'Head ${GeoUtils.cardinalDirection(bearingDeg)} '
                            '(${bearingDeg.round()}° straight line)',
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Saved ${AppFormatters.formatDateTime(spot.savedAt)}'
                            '${spot.note != null && spot.note!.isNotEmpty ? ' · ${spot.note}' : ''}',
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.edit_note),
                          onPressed: () => _editNote(context, spot.id, spot.note),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => _saveHere(context),
                            icon: const Icon(Icons.add_location_alt),
                            label: const Text('Save Here'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _openInMaps(spot.lat, spot.lng),
                            icon: const Icon(Icons.directions_walk),
                            label: const Text('Open in Maps'),
                          ),
                        ),
                      ],
                    ),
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

  Future<void> _saveHere(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final pos = await ref.read(locationServiceProvider).getCurrentSample();
      await ref.read(parkingRepositoryProvider).saveParking(
            lat: pos.lat,
            lng: pos.lng,
          );
      await ref.read(syncControllerProvider.notifier).refreshStatus();
      if (mounted) setState(() => _currentPos = pos);
      messenger.showSnackBar(
        const SnackBar(content: Text('Updated parking spot!')),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Error: $e')));
    }
  }

  Future<void> _editNote(
    BuildContext context,
    String spotId,
    String? currentNote,
  ) async {
    final ctrl = TextEditingController(text: currentNote ?? '');
    final note = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Parking Note'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            hintText: 'e.g., Pillar B4, Gate 2',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (note != null) {
      await ref.read(parkingRepositoryProvider).updateNote(spotId, note);
      await ref.read(syncControllerProvider.notifier).refreshStatus();
    }
  }

  Future<void> _openInMaps(double lat, double lng) async {
    final uri = Uri.parse('geo:$lat,$lng?q=$lat,$lng(TVS+iQube)');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      final webUri = Uri.parse(
        'https://www.openstreetmap.org/?mlat=$lat&mlon=$lng#map=17/$lat/$lng',
      );
      await launchUrl(webUri, mode: LaunchMode.externalApplication);
    }
  }
}
