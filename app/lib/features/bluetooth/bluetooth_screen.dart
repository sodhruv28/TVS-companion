import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/motion.dart';
import '../../data/services/bluetooth_service.dart';
import '../../providers/app_providers.dart';

class BluetoothScreen extends ConsumerWidget {
  const BluetoothScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bt = ref.watch(bluetoothControllerProvider);
    final settings = ref.watch(settingsStreamProvider).valueOrNull;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Scooter Bluetooth'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_bluetooth),
            tooltip: 'Open Android Bluetooth Settings',
            onPressed: () =>
                ref.read(bluetoothServiceProvider).openBluetoothSettings(),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh devices',
            onPressed: () =>
                ref.read(bluetoothControllerProvider.notifier).refreshState(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Connection Status Banner
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: bt.isScooterConnected
                  ? cs.primary.withValues(alpha: 0.14)
                  : cs.surfaceContainerHigh,
              border: Border.all(
                color: bt.isScooterConnected
                    ? cs.primary
                    : Colors.white.withValues(alpha: 0.08),
              ),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: bt.isBleConnected
                      ? cs.primary
                      : cs.surfaceContainerHighest,
                  child: bt.bleState == 'connecting'
                      ? PulseDot(color: cs.primary, size: 12)
                      : Icon(
                          bt.isBleConnected
                              ? Icons.bluetooth_connected
                              : Icons.bluetooth,
                          color: bt.isBleConnected
                              ? cs.onPrimary
                              : cs.onSurfaceVariant,
                        ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        !bt.hasPairedScooter
                            ? 'No Scooter Selected'
                            : bt.isBleConnected
                                ? '${bt.pairedName} Connected'
                                : bt.bleState == 'connecting'
                                    ? 'Connecting to ${bt.pairedName}...'
                                    : '${bt.pairedName} Disconnected',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        !bt.hasPairedScooter
                            ? 'Pair your TVS iQube in Android Bluetooth first, then select it below.'
                            : bt.pairedAddress,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
                if (bt.hasPairedScooter) ...[
                  if (bt.isBleConnected)
                    OutlinedButton(
                      onPressed: () => ref
                          .read(bluetoothControllerProvider.notifier)
                          .disconnectLiveBle(),
                      child: const Text('Disconnect'),
                    )
                  else
                    FilledButton.tonal(
                      onPressed: bt.bleState == 'connecting'
                          ? null
                          : () => ref
                              .read(bluetoothControllerProvider.notifier)
                              .connectLiveBle(),
                      child: Text(
                        bt.bleState == 'connecting'
                            ? 'Connecting...'
                            : 'Connect BLE',
                      ),
                    ),
                  IconButton(
                    icon: const Icon(Icons.link_off),
                    tooltip: 'Unlink scooter',
                    onPressed: () => ref
                        .read(bluetoothControllerProvider.notifier)
                        .clearScooter(),
                  ),
                ],
              ],
            ),
          ),

          if (!bt.notificationsGranted) ...[
            const SizedBox(height: 12),
            Card(
              color: cs.tertiaryContainer,
              child: ListTile(
                leading: Icon(
                  Icons.notifications_off_outlined,
                  color: cs.onTertiaryContainer,
                ),
                title: Text(
                  'Allow App Notifications',
                  style: TextStyle(color: cs.onTertiaryContainer),
                ),
                subtitle: Text(
                  'Required for scooter connect alerts, background BLE status, and service reminders.',
                  style: TextStyle(color: cs.onTertiaryContainer),
                ),
                trailing: FilledButton(
                  onPressed: () => ref
                      .read(bluetoothControllerProvider.notifier)
                      .requestNotificationPermissions(),
                  child: const Text('Allow'),
                ),
              ),
            ),
          ],

          if (!bt.hasPermission) ...[
            const SizedBox(height: 12),
            Card(
              color: cs.errorContainer,
              child: ListTile(
                leading: Icon(Icons.security, color: cs.onErrorContainer),
                title: Text(
                  'Bluetooth Permission Required',
                  style: TextStyle(color: cs.onErrorContainer),
                ),
                subtitle: Text(
                  'Allow Nearby Devices permission to detect your TVS iQube automatically.',
                  style: TextStyle(color: cs.onErrorContainer),
                ),
                trailing: FilledButton(
                  onPressed: () => ref
                      .read(bluetoothControllerProvider.notifier)
                      .requestPermissions(),
                  child: const Text('Grant'),
                ),
              ),
            ),
          ] else if (!bt.bluetoothEnabled) ...[
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(Icons.bluetooth_disabled),
                title: const Text('Bluetooth is Turned Off'),
                subtitle: const Text('Enable Bluetooth to connect to your scooter.'),
                trailing: TextButton(
                  onPressed: () => ref
                      .read(bluetoothServiceProvider)
                      .openBluetoothSettings(),
                  child: const Text('Enable'),
                ),
              ),
            ),
          ],

          if (bt.errorMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              bt.errorMessage!,
              style: TextStyle(color: cs.error),
            ),
          ],

          if (bt.isBleConnected || bt.recentFrames.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Live Scooter Telemetry',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _TelemetryItem(
                          label: 'Battery',
                          value: bt.liveBatteryPercent != null
                              ? '${bt.liveBatteryPercent}%'
                              : '—',
                        ),
                        _TelemetryItem(
                          label: 'Cluster DTE',
                          value: bt.liveDteKm != null
                              ? '${bt.liveDteKm!.toStringAsFixed(1)} km'
                              : '—',
                        ),
                        _TelemetryItem(
                          label: 'Ignition',
                          value: bt.ignitionOn == null
                              ? '—'
                              : (bt.ignitionOn! ? 'ON' : 'OFF'),
                        ),
                        _TelemetryItem(
                          label: 'Odometer',
                          value: bt.liveOdometerKm != null
                              ? '${bt.liveOdometerKm!.toStringAsFixed(1)} km'
                              : '—',
                        ),
                      ],
                    ),
                    if (bt.recentFrames.isNotEmpty) ...[
                      const Divider(height: 20),
                      Text(
                        'Recent Frames (${bt.recentFrames.length})',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      const SizedBox(height: 6),
                      ...bt.recentFrames.take(5).map(
                            (line) => Text(
                              line,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                              ),
                            ),
                          ),
                    ],
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 18),
          Text(
            'Hands-Free Ride & Park Automation',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (settings != null)
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Notify on Scooter Connect'),
                    subtitle: const Text(
                      'Alert when ignition turns on & phone links',
                    ),
                    value: settings.btNotifyOnConnect,
                    onChanged: (v) async {
                      if (v) {
                        await ref
                            .read(bluetoothControllerProvider.notifier)
                            .requestNotificationPermissions();
                      }
                      await ref
                          .read(settingsRepositoryProvider)
                          .setValue(AppConstants.keyBtNotifyOnConnect, '$v');
                    },
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Auto-Start Ride on Connect'),
                    subtitle: const Text(
                      'Begin GPS trip recording automatically',
                    ),
                    value: settings.btAutoStartRide,
                    onChanged: (v) => ref
                        .read(settingsRepositoryProvider)
                        .setValue(AppConstants.keyBtAutoStartRide, '$v'),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Auto-Stop & Park on Disconnect'),
                    subtitle: const Text(
                      'Finish active ride & save parking spot when turning off',
                    ),
                    value: settings.btAutoStopAndPark,
                    onChanged: (v) => ref
                        .read(settingsRepositoryProvider)
                        .setValue(AppConstants.keyBtAutoStopAndPark, '$v'),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Auto-Save Parking Always'),
                    subtitle: const Text(
                      'Save GPS parking even if no ride was recording',
                    ),
                    value: settings.btAutoParkOnDisconnect,
                    onChanged: (v) => ref
                        .read(settingsRepositoryProvider)
                        .setValue(AppConstants.keyBtAutoParkOnDisconnect, '$v'),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Always-On Background BLE'),
                    subtitle: const Text(
                      'Keep scooter link active when app is closed (uses foreground notification)',
                    ),
                    value: settings.btBackgroundService,
                    onChanged: (v) async {
                      if (v) {
                        await ref
                            .read(bluetoothControllerProvider.notifier)
                            .requestNotificationPermissions();
                      }
                      await ref
                          .read(settingsRepositoryProvider)
                          .setValue(AppConstants.keyBtBackgroundService, '$v');
                    },
                  ),
                  if (bt.hasPairedScooter) ...[
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.bolt_rounded),
                      title: const Text('Enable OS Auto-Wake for iQube'),
                      subtitle: const Text(
                        'Register paired iQube via Android CompanionDeviceService for instant wake-up',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        final ok = await ref
                            .read(bluetoothControllerProvider.notifier)
                            .enableCompanionPresence();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                ok
                                    ? 'iQube auto-wake registered with Android.'
                                    : 'Could not register auto-wake (Android may not support it or dialog cancelled).',
                              ),
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ],
              ),
            ),

          const SizedBox(height: 18),
          Text(
            'Scooter Cluster Display (Dash Relay)',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (!bt.notificationAccessGranted)
            Card(
              color: cs.tertiaryContainer,
              child: ListTile(
                leading: Icon(
                  Icons.notifications_active_outlined,
                  color: cs.onTertiaryContainer,
                ),
                title: Text(
                  'Grant Notification Access',
                  style: TextStyle(color: cs.onTertiaryContainer),
                ),
                subtitle: Text(
                  'Needed for WhatsApp/SMS, Music & Google Maps arrows on dash. (On sideloaded APKs, allow Restricted Settings in App Info first.)',
                  style: TextStyle(color: cs.onTertiaryContainer),
                ),
                trailing: FilledButton(
                  onPressed: () => ref
                      .read(bluetoothControllerProvider.notifier)
                      .openNotificationAccess(),
                  child: const Text('Open'),
                ),
              ),
            ),
          if (!bt.phonePermissionsGranted) ...[
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: const Icon(Icons.phone_in_talk_outlined),
                title: const Text('Phone & Contacts Permission'),
                subtitle: const Text(
                  'Show incoming caller name on your iQube dash',
                ),
                trailing: FilledButton.tonal(
                  onPressed: () => ref
                      .read(bluetoothControllerProvider.notifier)
                      .requestPhonePermissions(),
                  child: const Text('Allow'),
                ),
              ),
            ),
          ],
          if (settings != null) ...[
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Calls, WhatsApp & SMS on Dash'),
                    subtitle: const Text(
                      'Display incoming call & message alerts on cluster',
                    ),
                    value: settings.clusterCallsMessages,
                    onChanged: (v) => ref
                        .read(settingsRepositoryProvider)
                        .setValue(AppConstants.keyClusterCallsMessages, '$v'),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Google Maps Turn-by-Turn'),
                    subtitle: const Text(
                      'Relay navigation arrows & distance to cluster',
                    ),
                    value: settings.clusterNavigation,
                    onChanged: (v) => ref
                        .read(settingsRepositoryProvider)
                        .setValue(AppConstants.keyClusterNavigation, '$v'),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Music & Handlebar Controls'),
                    subtitle: const Text(
                      'Show playing track & control media from scooter buttons',
                    ),
                    value: settings.clusterMusic,
                    onChanged: (v) => ref
                        .read(settingsRepositoryProvider)
                        .setValue(AppConstants.keyClusterMusic, '$v'),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Area Weather & Rain Alerts'),
                    subtitle: const Text(
                      'Push area name, Open-Meteo temperature & rain warnings',
                    ),
                    value: settings.clusterWeather,
                    onChanged: (v) => ref
                        .read(settingsRepositoryProvider)
                        .setValue(AppConstants.keyClusterWeather, '$v'),
                  ),
                  if (bt.isBleConnected) ...[
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.send_to_mobile),
                      title: const Text('Test Cluster Banner'),
                      subtitle: const Text(
                        'Send "Cockpit Linked!" message card to dash',
                      ),
                      onTap: () async {
                        final ok = await ref
                            .read(clusterRelayServiceProvider)
                            .sendTestBanner();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                ok
                                    ? 'Test banner sent to scooter!'
                                    : 'Scooter not connected.',
                              ),
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],

          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Paired Android Devices',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              TextButton.icon(
                onPressed: () =>
                    ref.read(bluetoothServiceProvider).openBluetoothSettings(),
                icon: const Icon(Icons.add_link, size: 18),
                label: const Text('Pair New'),
              ),
            ],
          ),
          if (bt.bondedDevices.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'No paired Bluetooth devices found (or permission not granted). Pair your TVS iQube in Android Settings first.',
                ),
              ),
            )
          else
            ...bt.bondedDevices.map((dev) {
              final isSelected =
                  dev.address.toLowerCase() == bt.pairedAddress.toLowerCase();
              return Card(
                child: ListTile(
                  leading: Icon(
                    dev.isConnected
                        ? Icons.bluetooth_connected
                        : Icons.bluetooth,
                    color: dev.isConnected ? cs.primary : null,
                  ),
                  title: Text(dev.name),
                  subtitle: Text(
                    '${dev.type} · ${dev.address}'
                    '${dev.isConnected ? ' · Connected' : ''}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.manage_search),
                        tooltip: 'Inspect GATT Services',
                        onPressed: () =>
                            _inspectDevice(context, ref, dev.name, dev.address),
                      ),
                      if (isSelected)
                        Chip(
                          label: const Text('iQube'),
                          backgroundColor: cs.primary.withValues(alpha: 0.2),
                        )
                      else
                        FilledButton.tonal(
                          onPressed: () => ref
                              .read(bluetoothControllerProvider.notifier)
                              .selectScooter(dev.address, dev.name),
                          child: const Text('Select'),
                        ),
                    ],
                  ),
                ),
              );
            }),

          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Nearby BLE Scanner',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              FilledButton.tonalIcon(
                onPressed: bt.isScanning
                    ? () =>
                        ref.read(bluetoothControllerProvider.notifier).stopScan()
                    : () => ref
                        .read(bluetoothControllerProvider.notifier)
                        .startScan(),
                icon: bt.isScanning
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.radar, size: 18),
                label: Text(bt.isScanning ? 'Stop Scan' : 'Scan BLE'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (bt.bleScanResults.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  bt.isScanning
                      ? 'Scanning for nearby BLE beacons...'
                      : 'Tap Scan BLE while standing near your scooter to check BLE advertisements and signal strength.',
                ),
              ),
            )
          else
            ...bt.bleScanResults.take(12).map((item) {
              return Card(
                child: ListTile(
                  leading: Icon(
                    item.isIqube
                        ? Icons.electric_scooter_rounded
                        : Icons.bluetooth_searching,
                    color: item.isIqube ? cs.primary : null,
                  ),
                  title: Text(item.name),
                  subtitle: Text(
                    '${item.isIqube ? 'TVS iQube · ' : ''}${item.address} · ${item.rssi} dBm',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.manage_search),
                        tooltip: 'Inspect GATT',
                        onPressed: () => _inspectDevice(
                          context,
                          ref,
                          item.name,
                          item.address,
                        ),
                      ),
                      TextButton(
                        onPressed: () => ref
                            .read(bluetoothControllerProvider.notifier)
                            .selectScooter(item.address, item.name),
                        child: const Text('Use'),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Future<void> _inspectDevice(
    BuildContext context,
    WidgetRef ref,
    String name,
    String address,
  ) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Expanded(child: Text('Inspecting BLE GATT services...')),
          ],
        ),
      ),
    );

    GattInspectionResult? res;
    String? err;
    try {
      res = await ref
          .read(bluetoothControllerProvider.notifier)
          .inspectDevice(address);
    } catch (e) {
      err = e.toString();
    }

    if (!context.mounted) return;
    Navigator.of(context).pop();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('GATT: $name'),
        content: SizedBox(
          width: double.maxFinite,
          child: err != null
              ? Text(err)
              : SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (res!.batteryLevel != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Chip(
                            avatar: const Icon(Icons.battery_std),
                            label: Text(
                              'Standard BLE Battery: ${res.batteryLevel}%',
                            ),
                          ),
                        )
                      else
                        const Padding(
                          padding: EdgeInsets.only(bottom: 12),
                          child: Text(
                            'No standard BLE Battery Service (0x180F) exposed.',
                          ),
                        ),
                      Text(
                        'Discovered Services (${res.services.length}):',
                        style: Theme.of(ctx).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      ...res.services.map(
                        (s) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.uuid,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              ...s.characteristics.map(
                                (c) => Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: Text(
                                    '• $c',
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 11,
                                    ),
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
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _TelemetryItem extends StatelessWidget {
  const _TelemetryItem({required this.label, required this.value});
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
