import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iqube_companion/app.dart';
import 'package:iqube_companion/core/theme.dart';
import 'package:iqube_companion/core/widgets/iqube_widgets.dart';
import 'package:iqube_companion/data/db/app_database.dart';
import 'package:iqube_companion/data/services/bluetooth_service.dart';
import 'package:iqube_companion/data/services/location_service.dart';
import 'package:iqube_companion/data/services/notification_service.dart';
import 'package:iqube_companion/features/auth/auth_screen.dart';
import 'package:iqube_companion/features/charging/charging_screen.dart';
import 'package:iqube_companion/features/home/home_screen.dart';
import 'package:iqube_companion/features/rides/rides_screen.dart';
import 'package:iqube_companion/features/settings/settings_screen.dart';
import 'package:iqube_companion/providers/app_providers.dart';

class _StubBluetoothService extends ScooterBluetoothService {
  @override
  Stream<ScooterBtEvent> get events => const Stream.empty();

  @override
  Stream<Map<dynamic, dynamic>> get clusterNotificationEvents =>
      const Stream.empty();

  @override
  Future<bool> hasPermissions() async => false;

  @override
  Future<bool> hasPhonePermissions() async => false;

  @override
  Future<bool> isNotificationAccessEnabled() async => false;

  @override
  Future<bool> isBluetoothEnabled() async => false;

  @override
  Future<void> setTargetScooter({
    required String? address,
    required String? name,
    required bool notifyOnConnect,
  }) async {}

  @override
  Future<void> setBackgroundBleService(bool enabled) async {}

  @override
  Future<void> stopBleScan() async {}
}

class _StubNotificationService extends NotificationService {
  @override
  Future<bool> areNotificationsEnabled() async => false;
}

class _StubLocationService extends LocationService {}

void main() {
  testWidgets(
      'DoubleBackExitScope blocks single back, resets after timeout, and exits on double back',
      (tester) async {
    var clock = DateTime(2026, 12, 7, 12, 0, 0);
    var exited = 0;
    var activeTab = 0;

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => MaterialApp(
          theme: IQubeTheme.dark(),
          home: DoubleBackExitScope(
            resetToken: activeTab,
            nowProvider: () => clock,
            onExitApp: () => exited++,
            child: Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => setState(() => activeTab = 1),
                  child: const Text('SwitchTab'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // 1st back tap shows warning SnackBar and does not exit.
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(exited, 0);
    expect(find.text('Press back again to exit My iQube'), findsOneWidget);

    // Waiting > 2s expires the window so next tap does NOT exit.
    clock = clock.add(const Duration(seconds: 3));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(exited, 0);

    // Switching tabs resets the timer even within 1s.
    clock = clock.add(const Duration(milliseconds: 500));
    await tester.tap(find.text('SwitchTab'));
    await tester.pump();

    // Back within 1s after tab switch should NOT exit because resetToken changed.
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(exited, 0);

    // 2nd back within 2s exits cleanly.
    clock = clock.add(const Duration(milliseconds: 900));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(exited, 1);
  });

  testWidgets('Pushed sub-screen pops back to root instead of exiting',
      (tester) async {
    var exited = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: IQubeTheme.dark(),
          home: DoubleBackExitScope(
            onExitApp: () => exited++,
            child: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(ctx).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const AuthScreen(allowSkip: false),
                      ),
                    ),
                    child: const Text('OpenAuth'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('OpenAuth'));
    await tester.pumpAndSettle();
    expect(find.text('Cloud Account'), findsOneWidget);

    // Back inside pushed AuthScreen returns to root without exiting app.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('OpenAuth'), findsOneWidget);
    expect(exited, 0);
  });

  testWidgets(
      'MainShell walks back through tab history and guards accidental exit on Home',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.seedDefaultsIfNeeded();
    addTearDown(db.close);

    var exited = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          bluetoothServiceProvider.overrideWithValue(_StubBluetoothService()),
          notificationServiceProvider
              .overrideWithValue(_StubNotificationService()),
          locationServiceProvider.overrideWithValue(_StubLocationService()),
        ],
        child: MaterialApp(
          theme: IQubeTheme.dark(),
          home: MainShell(onExitApp: () => exited++),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);

    // Navigate Home -> Rides -> Charge -> More
    await tester.tap(find.text('Rides'));
    await tester.pumpAndSettle();
    expect(find.byType(RidesScreen), findsOneWidget);

    await tester.tap(find.text('Charge'));
    await tester.pumpAndSettle();
    expect(find.byType(ChargingScreen), findsOneWidget);

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.byType(MoreSettingsScreen), findsOneWidget);

    // Back walks More -> Charge -> Rides -> Home without exiting.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ChargingScreen), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(RidesScreen), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(exited, 0);

    // Back once on Home prompts instead of exiting.
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(exited, 0);
    expect(find.text('Press back again to exit My iQube'), findsOneWidget);

    // Second back immediately exits.
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(exited, 1);

    // Unmount widget tree and pump to drain Drift's StreamQueryStore Timer.zero
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  });
}
