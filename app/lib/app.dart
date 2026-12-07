import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/motion.dart';
import 'core/theme.dart';
import 'core/widgets/iqube_widgets.dart';
import 'features/auth/auth_screen.dart';
import 'features/charging/charging_screen.dart';
import 'features/home/home_screen.dart';
import 'features/rides/rides_screen.dart';
import 'features/settings/settings_screen.dart';
import 'providers/app_providers.dart';

class IQubeApp extends ConsumerWidget {
  const IQubeApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeStr =
        ref.watch(settingsStreamProvider).valueOrNull?.themeMode ?? 'dark';
    final themeMode = switch (themeStr) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
    final syncState = ref.watch(syncControllerProvider);

    return MaterialApp(
      title: 'My iQube',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      themeAnimationDuration: const Duration(milliseconds: 300),
      themeAnimationCurve: Curves.easeInOutCubic,
      theme: IQubeTheme.light(),
      darkTheme: IQubeTheme.dark(),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: !syncState.initialized
            ? const Scaffold(
                key: ValueKey('loading'),
                backgroundColor: Color(0xFF1F2326),
              )
            : (!syncState.isLoggedIn && !syncState.skippedAuth)
                ? const AuthScreen(key: ValueKey('auth'), allowSkip: true)
                : const MainShell(key: ValueKey('shell')),
      ),
    );
  }
}

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key, this.onExitApp});

  final VoidCallback? onExitApp;

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  final List<int> _tabHistory = [0];
  int _selectedIndex = 0;

  void _switchTab(int index) {
    if (index == _selectedIndex) return;
    AppHaptics.tap();
    setState(() {
      if (index == 0) {
        _tabHistory
          ..clear()
          ..add(0);
      } else {
        _tabHistory.remove(index);
        if (_tabHistory.isEmpty) _tabHistory.add(0);
        _tabHistory.add(index);
      }
      _selectedIndex = index;
    });
  }

  bool _handleShellBack() {
    if (_tabHistory.length > 1) {
      AppHaptics.tap();
      setState(() {
        _tabHistory.removeLast();
        _selectedIndex = _tabHistory.last;
      });
      return true;
    }
    if (_selectedIndex != 0) {
      _switchTab(0);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final activeRide = ref.watch(activeRideProvider);
    final btState = ref.watch(bluetoothControllerProvider);
    final chargeEta = ref.watch(chargeEtaProvider);

    final Widget activeScreen = switch (_selectedIndex) {
      0 => HomeScreen(onSwitchTab: _switchTab),
      1 => const RidesScreen(),
      2 => const ChargingScreen(),
      _ => const MoreSettingsScreen(),
    };

    return DoubleBackExitScope(
      onInterceptBack: _handleShellBack,
      resetToken: _selectedIndex,
      promptMessage: activeRide.isRecording
          ? 'Ride recording active — press back again to exit'
          : 'Press back again to exit My iQube',
      onExitApp: widget.onExitApp,
      child: Scaffold(
        body: IQubeFadeThrough(
          activeKey: _selectedIndex,
          child: activeScreen,
        ),
        bottomNavigationBar: IQubeBottomNavBar(
          selectedIndex: _selectedIndex,
          onSelected: _switchTab,
          isBleConnected: btState.isBleConnected,
          isRecordingRide: activeRide.isRecording,
          isChargingLive: chargeEta.isChargingLive,
        ),
      ),
    );
  }
}
