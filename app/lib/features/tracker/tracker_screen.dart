import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants.dart';
import '../../core/formatters.dart';
import '../../data/models/tracker_models.dart';
import '../../providers/app_providers.dart';
import '../auth/auth_screen.dart';

class TrackerScreen extends ConsumerStatefulWidget {
  const TrackerScreen({super.key});

  @override
  ConsumerState<TrackerScreen> createState() => _TrackerScreenState();
}

class _TrackerScreenState extends ConsumerState<TrackerScreen> {
  double? _pendingRadius;

  Future<void> _promptAddTracker() async {
    final ctrl = TextEditingController(text: 'iQube ESP32 Tracker');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Register Hardware Tracker'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Tracker Name',
            hintText: 'iQube ESP32 Tracker',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Generate API Key'),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      await ref.read(trackerControllerProvider.notifier).createDevice(name);
    }
  }

  Future<void> _anchorHere(TrackerDeviceModel device) async {
    try {
      final sample =
          await ref.read(locationServiceProvider).getCurrentSample();
      await ref.read(trackerControllerProvider.notifier).updateGeofence(
            armed: true,
            lat: sample.lat,
            lng: sample.lng,
            radiusM: _pendingRadius ?? device.geofenceRadiusM,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Safe zone anchored to current GPS location & armed.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not read GPS: $e')),
        );
      }
    }
  }

  Future<void> _openInMaps(double lat, double lng) async {
    final uri = Uri.parse('geo:$lat,$lng?q=$lat,$lng(TVS iQube)');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final syncState = ref.watch(syncControllerProvider);
    final trackerState = ref.watch(trackerControllerProvider);
    final cs = Theme.of(context).colorScheme;

    if (!syncState.isLoggedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('Remote Tracker & Anti-Theft')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.satellite_alt, size: 48, color: cs.primary),
                    const SizedBox(height: 12),
                    Text(
                      'Sign In for Remote Tracking',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Live parked charging & anti-theft telemetry from an ESP32 Wi-Fi/SIM tracker relays through your self-hosted backend.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const AuthScreen(allowSkip: false),
                        ),
                      ),
                      icon: const Icon(Icons.login),
                      label: const Text('Sign In to Server'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final status = trackerState.status;
    final device = status.device;
    final latest = status.latestPoint;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Remote Tracker & Anti-Theft'),
        actions: [
          IconButton(
            tooltip: 'Refresh Telemetry',
            onPressed: trackerState.isLoading
                ? null
                : () => ref.read(trackerControllerProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Add Tracker Hardware',
            onPressed: _promptAddTracker,
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () =>
            ref.read(trackerControllerProvider.notifier).refresh(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (trackerState.lastCreatedApiKey != null) ...[
              _ApiKeyBanner(
                apiKey: trackerState.lastCreatedApiKey!,
                serverUrl: syncState.serverUrl,
                onDismiss: () => ref
                    .read(trackerControllerProvider.notifier)
                    .clearShownApiKey(),
              ),
              const SizedBox(height: 12),
            ],
            if (trackerState.errorMessage != null) ...[
              Card(
                color: cs.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    trackerState.errorMessage!,
                    style: TextStyle(color: cs.onErrorContainer),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (device == null)
              _EmptyTrackerOnboarding(
                isLoading: trackerState.isLoading,
                onCreate: _promptAddTracker,
              )
            else ...[
              // Unacknowledged Theft/Geofence Alerts
              for (final alert in status.alerts.where((a) => !a.acknowledged))
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Card(
                    color: cs.errorContainer,
                    child: ListTile(
                      leading: Icon(
                        alert.alertType == 'geofence_breach'
                            ? Icons.gps_off
                            : Icons.sensors,
                        color: cs.onErrorContainer,
                      ),
                      title: Text(
                        alert.alertType == 'geofence_breach'
                            ? 'Geofence Breach'
                            : 'Motion / Vibration Detected',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: cs.onErrorContainer,
                        ),
                      ),
                      subtitle: Text(
                        '${alert.message}\n${AppFormatters.formatDateTime(alert.createdAt)}',
                        style: TextStyle(color: cs.onErrorContainer),
                      ),
                      trailing: FilledButton.tonal(
                        onPressed: () => ref
                            .read(trackerControllerProvider.notifier)
                            .ackAlert(alert.id),
                        child: const Text('Ack'),
                      ),
                    ),
                  ),
                ),

              // Remote Status Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            device.armed
                                ? Icons.shield
                                : Icons.shield_outlined,
                            color: device.armed ? cs.primary : cs.outline,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              device.name,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ),
                          Chip(
                            label: Text(
                              device.isOnlineRecent
                                  ? 'ONLINE'
                                  : (device.lastSeenAt == null
                                      ? 'WAITING'
                                      : 'IDLE'),
                            ),
                            backgroundColor: device.isOnlineRecent
                                ? cs.primaryContainer
                                : cs.surfaceContainerHighest,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        device.lastSeenAt != null
                            ? 'Last ping: ${AppFormatters.formatDateTime(device.lastSeenAt!)} · Key: ${device.apiKeyPrefix}...'
                            : 'No telemetry ping received yet · Key: ${device.apiKeyPrefix}...',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (latest != null) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (latest.batteryPercent != null)
                              Chip(
                                avatar: Icon(
                                  latest.isCharging == true
                                      ? Icons.battery_charging_full
                                      : Icons.battery_std,
                                  size: 18,
                                ),
                                label: Text(
                                  latest.isCharging == true
                                      ? '${latest.batteryPercent}% Charging'
                                      : '${latest.batteryPercent}% SoC',
                                ),
                              ),
                            if (latest.dteKm != null)
                              Chip(
                                avatar: const Icon(Icons.route, size: 18),
                                label: Text(
                                  'DTE ${latest.dteKm!.toStringAsFixed(0)} km',
                                ),
                              ),
                            Chip(
                              avatar: const Icon(Icons.speed, size: 18),
                              label: Text(
                                '${latest.speedKmh.toStringAsFixed(1)} km/h',
                              ),
                            ),
                            if (latest.voltage != null)
                              Chip(
                                avatar: const Icon(Icons.bolt, size: 18),
                                label: Text(
                                  '${latest.voltage!.toStringAsFixed(1)} V',
                                ),
                              ),
                            Chip(
                              avatar: const Icon(Icons.wifi_tethering, size: 18),
                              label: Text(latest.source.toUpperCase()),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Map + Geofence Circle
              if (latest != null || device.hasGeofenceCenter) ...[
                _TrackerMapCard(
                  device: device,
                  latest: latest,
                  recentPoints: status.recentPoints,
                  radiusOverrideM: _pendingRadius,
                  onOpenMaps: latest != null
                      ? () => _openInMaps(latest.lat, latest.lng)
                      : null,
                ),
                const SizedBox(height: 12),
              ],

              // Arm & Geofence Settings
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Arm Anti-Theft & Geofence Guard'),
                        subtitle: const Text(
                          'Alerts you on geofence exit or vibration/tampering',
                        ),
                        value: device.armed,
                        onChanged: trackerState.isUpdating
                            ? null
                            : (val) => ref
                                .read(trackerControllerProvider.notifier)
                                .updateGeofence(
                                  armed: val,
                                  radiusM:
                                      _pendingRadius ?? device.geofenceRadiusM,
                                ),
                      ),
                      const Divider(),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Safe Zone Radius'),
                          Text(
                            '${(_pendingRadius ?? device.geofenceRadiusM).round()} m',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      Slider(
                        min: 50,
                        max: 2000,
                        divisions: 39,
                        value: (_pendingRadius ?? device.geofenceRadiusM)
                            .clamp(50.0, 2000.0),
                        onChanged: (v) => setState(() => _pendingRadius = v),
                        onChangeEnd: (v) async {
                          await ref
                              .read(trackerControllerProvider.notifier)
                              .updateGeofence(
                                armed: device.armed,
                                radiusM: v,
                              );
                          if (mounted) {
                            setState(() => _pendingRadius = null);
                          }
                        },
                      ),
                      Row(
                        children: [
                          if (latest != null)
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: trackerState.isUpdating
                                    ? null
                                    : () => ref
                                        .read(trackerControllerProvider.notifier)
                                        .updateGeofence(
                                          armed: true,
                                          lat: latest.lat,
                                          lng: latest.lng,
                                          radiusM: _pendingRadius ??
                                              device.geofenceRadiusM,
                                        ),
                                icon: const Icon(Icons.my_location),
                                label: const Text('Anchor at Scooter'),
                              ),
                            ),
                          if (latest != null) const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: trackerState.isUpdating
                                  ? null
                                  : () => _anchorHere(device),
                              icon: const Icon(Icons.gps_fixed),
                              label: const Text('Anchor Here'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Alert History + Device Remove
              if (status.alerts.isNotEmpty) ...[
                Text(
                  'Recent Alerts',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Card(
                  child: Column(
                    children: [
                      for (final a in status.alerts.take(10))
                        ListTile(
                          leading: Icon(
                            a.acknowledged
                                ? Icons.check_circle_outline
                                : Icons.warning_amber_rounded,
                            color: a.acknowledged ? cs.outline : cs.error,
                          ),
                          title: Text(a.message),
                          subtitle:
                              Text(AppFormatters.formatDateTime(a.createdAt)),
                          trailing: a.acknowledged
                              ? null
                              : TextButton(
                                  onPressed: () => ref
                                      .read(trackerControllerProvider.notifier)
                                      .ackAlert(a.id),
                                  child: const Text('Ack'),
                                ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              TextButton.icon(
                onPressed: trackerState.isUpdating
                    ? null
                    : () => ref
                        .read(trackerControllerProvider.notifier)
                        .deleteDevice(device.id),
                icon: Icon(Icons.delete_outline, color: cs.error),
                label: Text(
                  'Remove Tracker Device',
                  style: TextStyle(color: cs.error),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ApiKeyBanner extends StatelessWidget {
  const _ApiKeyBanner({
    required this.apiKey,
    required this.serverUrl,
    required this.onDismiss,
  });

  final String apiKey;
  final String serverUrl;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      color: cs.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.key, color: cs.onSecondaryContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Copy Your ESP32 Tracker API Key Now',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: cs.onSecondaryContainer,
                        ),
                  ),
                ),
                IconButton(
                  onPressed: onDismiss,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const Text(
              'For security, this key is shown once. Paste it into firmware/esp32_iqube_tracker/include/config.h:',
            ),
            const SizedBox(height: 8),
            SelectableText(
              'SERVER_URL="$serverUrl/tracker/telemetry"\nTRACKER_API_KEY="$apiKey"',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: apiKey));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Tracker API key copied')),
                );
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy API Key'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyTrackerOnboarding extends StatelessWidget {
  const _EmptyTrackerOnboarding({
    required this.isLoading,
    required this.onCreate,
  });

  final bool isLoading;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(Icons.memory, size: 52, color: cs.primary),
            const SizedBox(height: 12),
            Text(
              'Monitor While Parked or Charging',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text(
              'Pair an ESP32 tracker (Wi-Fi/SIM + GPS + TVS BLE bridge) to check live battery % while plugged in charging at home and receive instant anti-theft geofence/motion alerts anywhere.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: isLoading ? null : onCreate,
              icon: const Icon(Icons.add),
              label: const Text('Setup Hardware Tracker'),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrackerMapCard extends StatelessWidget {
  const _TrackerMapCard({
    required this.device,
    required this.latest,
    required this.recentPoints,
    required this.radiusOverrideM,
    this.onOpenMaps,
  });

  final TrackerDeviceModel device;
  final TrackerPointModel? latest;
  final List<TrackerPointModel> recentPoints;
  final double? radiusOverrideM;
  final VoidCallback? onOpenMaps;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final center = latest != null
        ? LatLng(latest!.lat, latest!.lng)
        : LatLng(device.geofenceLat!, device.geofenceLng!);

    final route = recentPoints.reversed
        .map((p) => LatLng(p.lat, p.lng))
        .toList();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          SizedBox(
            height: 240,
            child: FlutterMap(
              options: MapOptions(
                initialCenter: center,
                initialZoom: 16,
              ),
              children: [
                TileLayer(
                  urlTemplate: AppConstants.osmTileUrl,
                  userAgentPackageName: AppConstants.osmUserAgent,
                ),
                if (device.hasGeofenceCenter)
                  CircleLayer(
                    circles: [
                      CircleMarker(
                        point: LatLng(
                          device.geofenceLat!,
                          device.geofenceLng!,
                        ),
                        radius: radiusOverrideM ?? device.geofenceRadiusM,
                        useRadiusInMeter: true,
                        color: (device.armed ? cs.primary : cs.outline)
                            .withValues(alpha: 0.14),
                        borderColor: device.armed ? cs.primary : cs.outline,
                        borderStrokeWidth: 2,
                      ),
                    ],
                  ),
                if (route.length >= 2)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: route,
                        strokeWidth: 3.5,
                        color: cs.primary,
                      ),
                    ],
                  ),
                if (latest != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: LatLng(latest!.lat, latest!.lng),
                        width: 44,
                        height: 44,
                        child: Container(
                          decoration: BoxDecoration(
                            color: cs.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2.5),
                          ),
                          child: const Icon(
                            Icons.electric_scooter,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          if (onOpenMaps != null)
            ListTile(
              leading: const Icon(Icons.directions),
              title: Text(
                '${latest!.lat.toStringAsFixed(5)}, ${latest!.lng.toStringAsFixed(5)}',
              ),
              trailing: TextButton(
                onPressed: onOpenMaps,
                child: const Text('Navigate'),
              ),
            ),
        ],
      ),
    );
  }
}
