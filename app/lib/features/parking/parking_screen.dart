import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/formatters.dart';
import '../../core/geo_utils.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets/iqube_widgets.dart';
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
    final iq = context.iq;
    final latestAsync = ref.watch(latestParkingProvider);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: latestAsync.when(
          data: (spot) {
            return ListView(
              padding: const EdgeInsets.only(bottom: 28),
              children: [
                IQubeScreenHeader(
                  title: 'Parking',
                  showBack: true,
                  trailing: IconButton(
                    icon: _loadingPos
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: iq.accent,
                            ),
                          )
                        : Icon(Icons.my_location, color: iq.text),
                    onPressed: _refreshCurrentLocation,
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: spot == null
                      ? Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: iq.surface,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Column(
                            children: [
                              Icon(
                                Icons.location_on_outlined,
                                size: 48,
                                color: iq.accent,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'No parking spot saved yet.',
                                style: TextStyle(color: iq.text, fontSize: 16),
                              ),
                              const SizedBox(height: 16),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton(
                                  onPressed: () => _saveHere(context),
                                  child: const Text('Save current spot'),
                                ),
                              ),
                            ],
                          ),
                        )
                      : _buildSpotContent(context, iq, spot),
                ),
              ],
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Error: $e')),
        ),
      ),
    );
  }

  Widget _buildSpotContent(
    BuildContext context,
    IQubePalette iq,
    dynamic spot,
  ) {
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

    final walkMins =
        distMeters != null ? math.max(1, (distMeters / 75).round()) : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'SAVED ${AppFormatters.formatDateTime(spot.savedAt).toUpperCase()}',
          style: TextStyle(
            color: iq.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 14),

        // Unified Figma Parking Card (Map + Details)
        Container(
          decoration: BoxDecoration(
            color: iq.surface,
            borderRadius: BorderRadius.circular(20),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 260,
                child: FlutterMap(
                  options: MapOptions(
                    initialCenter: parkedLatLng,
                    initialZoom: 16,
                  ),
                  children: [
                    const IQubeThemedTileLayer(),
                    if (myLatLng != null)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: [myLatLng, parkedLatLng],
                            strokeWidth: 3.0,
                            color: iq.accent,
                          ),
                        ],
                      ),
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: parkedLatLng,
                          width: 44,
                          height: 44,
                          child: Icon(
                            Icons.location_on_rounded,
                            color: iq.accent,
                            size: 38,
                          ),
                        ),
                        if (myLatLng != null)
                          Marker(
                            point: myLatLng,
                            width: 14,
                            height: 14,
                            child: Container(
                              decoration: BoxDecoration(
                                color: iq.good,
                                shape: BoxShape.circle,
                                border: Border.all(color: iq.text, width: 2),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      onTap: () => _editNote(context, spot.id, spot.note),
                      child: Row(
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            color: iq.accent,
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              spot.note != null && spot.note!.isNotEmpty
                                  ? spot.note!
                                  : 'Parked scooter',
                              style: TextStyle(
                                color: iq.text,
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.edit_outlined,
                            size: 18,
                            color: iq.textSecondary,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${spot.lat.toStringAsFixed(5)}, ${spot.lng.toStringAsFixed(5)}'
                      '${bearingDeg != null ? ' · ${GeoUtils.cardinalDirection(bearingDeg)} (${bearingDeg.round()}°)' : ''}',
                      style: TextStyle(
                        color: iq.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    if (distMeters != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        distMeters >= 1000
                            ? '${(distMeters / 1000).toStringAsFixed(2)} km · $walkMins min walk'
                            : '${distMeters.round()} m · $walkMins min walk',
                        style: tabularStyle(
                          TextStyle(
                            color: iq.text,
                            fontSize: 28,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        if (_locError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              _locError!,
              style: TextStyle(color: iq.danger, fontSize: 13),
            ),
          ),

        ScaleOnTap(
          child: FilledButton(
            onPressed: () => _openInMaps(spot.lat, spot.lng),
            child: const Text('Navigate to scooter'),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: () => _saveHere(context),
          child: const Text('Update spot to here'),
        ),
        const SizedBox(height: 12),
        Text(
          spot.isAutoSaved == true
              ? 'Saved automatically when your ride ended.'
              : 'Saved manually from iQube Cockpit.',
          style: TextStyle(color: iq.textSecondary, fontSize: 13),
        ),
      ],
    );
  }

  Future<void> _saveHere(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final pos = await ref.read(locationServiceProvider).getCurrentSample();
      await ref.read(parkingRepositoryProvider).saveParking(
            lat: pos.lat,
            lng: pos.lng,
            isAutoSaved: false,
          );
      await ref.read(syncControllerProvider.notifier).refreshStatus();
      AppHaptics.celebrate();
      setState(() => _currentPos = pos);
      messenger.showSnackBar(
        const SnackBar(content: Text('Parking spot updated!')),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Error: $e')));
    }
  }

  Future<void> _editNote(
    BuildContext context,
    String id,
    String? currentNote,
  ) async {
    final ctrl = TextEditingController(text: currentNote ?? '');
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Parking Note'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            hintText: 'e.g. Basement B2 Pillar 14',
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
    if (saved != null) {
      await ref.read(parkingRepositoryProvider).updateNote(id, saved);
      await ref.read(syncControllerProvider.notifier).refreshStatus();
    }
  }

  Future<void> _openInMaps(double lat, double lng) async {
    final uri = Uri.parse('geo:$lat,$lng?q=$lat,$lng(TVS iQube)');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
