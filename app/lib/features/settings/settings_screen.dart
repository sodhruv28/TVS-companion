import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/formatters.dart';
import '../../providers/app_providers.dart';
import '../auth/auth_screen.dart';
import '../bluetooth/bluetooth_screen.dart';
import '../expenses/expenses_charts_screen.dart';
import '../parking/parking_screen.dart';
import '../tracker/tracker_screen.dart';
import '../vault/document_vault_screen.dart';

class MoreSettingsScreen extends ConsumerWidget {
  const MoreSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsStreamProvider);
    final syncState = ref.watch(syncControllerProvider);
    final btState = ref.watch(bluetoothControllerProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('More & Settings')),
      body: settingsAsync.when(
        data: (s) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(
                        btState.isScooterConnected
                            ? Icons.bluetooth_connected
                            : Icons.bluetooth,
                      ),
                      title: const Text('Scooter Bluetooth & Automation'),
                      subtitle: Text(
                        btState.hasPairedScooter
                            ? '${btState.pairedName} (${btState.isScooterConnected ? "Connected" : "Disconnected"})'
                            : 'Pair scooter for auto-ride & auto-parking',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const BluetoothScreen(),
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.local_parking),
                      title: const Text('Parking Map & Finder'),
                      subtitle: const Text('View saved scooter spot & bearing'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ParkingScreen(),
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.folder_special_outlined),
                      title: const Text('Document Vault'),
                      subtitle: const Text('Offline RC, Insurance, DL & invoices'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const DocumentVaultScreen(),
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.analytics_outlined),
                      title: const Text('Expenses & Spend Analytics'),
                      subtitle: const Text('Monthly spend charts & all-in ₹/km'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ExpensesAndChartsScreen(),
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.satellite_alt),
                      title: const Text('Remote Tracker & Anti-Theft'),
                      subtitle: const Text(
                        'ESP32 Wi-Fi/SIM GPS, geofence & charging SoC',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const TrackerScreen(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              Text(
                'Account & Cloud Backup',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(
                        syncState.isLoggedIn
                            ? Icons.verified_user_outlined
                            : Icons.account_circle_outlined,
                      ),
                      title: Text(
                        syncState.isLoggedIn
                            ? (syncState.displayName ??
                                syncState.username ??
                                'Signed in')
                            : 'Offline Mode',
                      ),
                      subtitle: Text(
                        [
                          if (syncState.isLoggedIn && syncState.username != null)
                            syncState.username!,
                          if (syncState.lastSyncedAt != null)
                            'Last sync: ${AppFormatters.formatDateTime(syncState.lastSyncedAt!)}',
                          'Pending changes: ${syncState.pendingCount}',
                          if (syncState.lastError != null)
                            syncState.lastError!,
                        ].join('\n'),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Row(
                        children: [
                          if (syncState.isLoggedIn) ...[
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: syncState.isSyncing
                                    ? null
                                    : () => ref
                                        .read(syncControllerProvider.notifier)
                                        .syncNow(),
                                icon: syncState.isSyncing
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.sync),
                                label: Text(
                                  syncState.isSyncing
                                      ? 'Syncing...'
                                      : 'Sync Now',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () => ref
                                  .read(syncControllerProvider.notifier)
                                  .logout(),
                              child: const Text('Sign Out'),
                            ),
                          ] else
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const AuthScreen(allowSkip: false),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.login),
                                label: const Text('Sign In / Create Account'),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              Text(
                'Range Estimator Model',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      title: const Text('Eco Efficiency'),
                      subtitle: Text(
                        '${s.kmPerPercentEco.toStringAsFixed(2)} km/% (~${(s.kmPerPercentEco * 100).round()} km full)',
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      title: const Text('Mixed Efficiency'),
                      subtitle: Text(
                        '${s.kmPerPercentMixed.toStringAsFixed(2)} km/% (~${(s.kmPerPercentMixed * 100).round()} km full)',
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      title: const Text('Power Efficiency'),
                      subtitle: Text(
                        '${s.kmPerPercentPower.toStringAsFixed(2)} km/% (~${(s.kmPerPercentPower * 100).round()} km full)',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              Text(
                'Scooter & Cost Settings',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      title: const Text('Battery Capacity'),
                      subtitle: Text('${s.batteryCapacityKwh} kWh'),
                      trailing: const Icon(Icons.edit),
                      onTap: () => _editNumberSetting(
                        context,
                        ref,
                        title: 'Battery Capacity (kWh)',
                        key: AppConstants.keyBatteryCapacityKwh,
                        current: s.batteryCapacityKwh.toString(),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      title: const Text('Electricity Rate'),
                      subtitle: Text('₹${s.electricityRateInr}/kWh'),
                      trailing: const Icon(Icons.edit),
                      onTap: () => _editNumberSetting(
                        context,
                        ref,
                        title: 'Electricity Rate (₹/kWh)',
                        key: AppConstants.keyElectricityRateInr,
                        current: s.electricityRateInr.toString(),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      title: const Text('Charger Efficiency'),
                      subtitle: Text('${(s.chargerEfficiency * 100).round()}%'),
                      trailing: const Icon(Icons.edit),
                      onTap: () => _editNumberSetting(
                        context,
                        ref,
                        title: 'Charger Efficiency (0.70 - 1.00)',
                        key: AppConstants.keyChargerEfficiency,
                        current: s.chargerEfficiency.toString(),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      title: const Text('Units'),
                      subtitle: Text(s.units),
                      trailing: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'km', label: Text('km')),
                          ButtonSegment(value: 'miles', label: Text('mi')),
                        ],
                        selected: {s.units},
                        onSelectionChanged: (sel) async {
                          await ref
                              .read(settingsRepositoryProvider)
                              .setValue(AppConstants.keyUnits, sel.first);
                        },
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      title: const Text('Reminder Lead Time'),
                      subtitle: Text('${s.reminderLeadDays} days before due date'),
                      trailing: const Icon(Icons.edit),
                      onTap: () => _editNumberSetting(
                        context,
                        ref,
                        title: 'Reminder Lead Days',
                        key: AppConstants.keyReminderLeadDays,
                        current: s.reminderLeadDays.toString(),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      title: const Text('Theme'),
                      trailing: DropdownButton<String>(
                        value: s.themeMode,
                        underline: const SizedBox.shrink(),
                        items: const [
                          DropdownMenuItem(value: 'dark', child: Text('Dark Cockpit')),
                          DropdownMenuItem(value: 'system', child: Text('System')),
                          DropdownMenuItem(value: 'light', child: Text('Light')),
                        ],
                        onChanged: (v) async {
                          if (v != null) {
                            await ref
                                .read(settingsRepositoryProvider)
                                .setValue(AppConstants.keyThemeMode, v);
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              Text(
                'Permissions & Data Export',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.notifications_outlined),
                      title: const Text('Notification Permission'),
                      subtitle: const Text(
                        'Ensure service reminders fire on time after reboot',
                      ),
                      onTap: () async {
                        await ref
                            .read(notificationServiceProvider)
                            .requestPermissions();
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.download_outlined),
                      title: const Text('Export JSON Backup'),
                      onTap: () => ref.read(exportServiceProvider).exportJson(),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.table_chart_outlined),
                      title: const Text('Export Rides & Charges (CSV)'),
                      onTap: () =>
                          ref.read(exportServiceProvider).exportRidesCsv(),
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

  Future<void> _editNumberSetting(
    BuildContext context,
    WidgetRef ref, {
    required String title,
    required String key,
    required String current,
  }) async {
    final ctrl = TextEditingController(text: current);
    final val = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
    if (val != null && double.tryParse(val) != null) {
      await ref.read(settingsRepositoryProvider).setValue(key, val);
      await ref.read(syncControllerProvider.notifier).refreshStatus();
    }
  }
}
