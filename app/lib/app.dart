import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/motion.dart';
import 'features/auth/auth_screen.dart';
import 'features/charging/charging_screen.dart';
import 'features/home/home_screen.dart';
import 'features/rides/rides_screen.dart';
import 'features/service/service_screen.dart';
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
      title: 'iQube Cockpit',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      themeAnimationDuration: const Duration(milliseconds: 350),
      themeAnimationCurve: Curves.easeInOutCubic,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00A878),
          brightness: Brightness.light,
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: Colors.black.withValues(alpha: 0.06),
            ),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF090F15),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00E5A3),
          brightness: Brightness.dark,
          surface: const Color(0xFF121B24),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF090F15),
          surfaceTintColor: Colors.transparent,
        ),
        cardTheme: CardThemeData(
          color: const Color(0xFF121B24),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: Colors.white.withValues(alpha: 0.07),
            ),
          ),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: const Color(0xFF0F1720),
          indicatorColor: const Color(0xFF00E5A3).withValues(alpha: 0.16),
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            final selected = states.contains(WidgetState.selected);
            return TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            );
          }),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
      ),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 350),
        child: !syncState.initialized
            ? const Scaffold(
                key: ValueKey('loading'),
                body: Center(child: CircularProgressIndicator()),
              )
            : (!syncState.isLoggedIn && !syncState.skippedAuth)
                ? const AuthScreen(key: ValueKey('auth'), allowSkip: true)
                : const MainShell(key: ValueKey('shell')),
      ),
    );
  }
}

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  int _selectedIndex = 0;
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _selectedIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _switchTab(int index) {
    if (index == _selectedIndex) return;
    AppHaptics.tap();
    setState(() => _selectedIndex = index);
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeRide = ref.watch(activeRideProvider);
    final btState = ref.watch(bluetoothControllerProvider);
    final chargeEta = ref.watch(chargeEtaProvider);
    final cs = Theme.of(context).colorScheme;

    final screens = [
      HomeScreen(onSwitchTab: _switchTab),
      const RidesScreen(),
      const ChargingScreen(),
      const ServiceScreen(),
      const MoreSettingsScreen(),
    ];

    return Scaffold(
      body: PageView(
        controller: _pageController,
        physics: const ClampingScrollPhysics(),
        onPageChanged: (idx) {
          if (idx != _selectedIndex) {
            AppHaptics.tap();
            setState(() => _selectedIndex = idx);
          }
        },
        children: [
          for (var i = 0; i < screens.length; i++)
            _KeepAliveTab(
              key: PageStorageKey('tab_$i'),
              child: screens[i],
            ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: _switchTab,
        destinations: [
          NavigationDestination(
            icon: _NavBadgeIcon(
              icon: Icons.speed_outlined,
              dotColor: btState.isBleConnected ? cs.primary : null,
            ),
            selectedIcon: _NavBadgeIcon(
              icon: Icons.speed,
              dotColor: btState.isBleConnected ? cs.primary : null,
            ),
            label: 'Cockpit',
          ),
          NavigationDestination(
            icon: _NavBadgeIcon(
              icon: Icons.route_outlined,
              dotColor: activeRide.isRecording ? const Color(0xFFFF5252) : null,
              pulse: activeRide.isRecording,
            ),
            selectedIcon: _NavBadgeIcon(
              icon: Icons.route,
              dotColor: activeRide.isRecording ? const Color(0xFFFF5252) : null,
              pulse: activeRide.isRecording,
            ),
            label: 'Rides',
          ),
          NavigationDestination(
            icon: _NavBadgeIcon(
              icon: Icons.bolt_outlined,
              dotColor: chargeEta.isChargingLive ? cs.primary : null,
              pulse: chargeEta.isChargingLive,
            ),
            selectedIcon: _NavBadgeIcon(
              icon: Icons.bolt,
              dotColor: chargeEta.isChargingLive ? cs.primary : null,
              pulse: chargeEta.isChargingLive,
            ),
            label: 'Charge',
          ),
          const NavigationDestination(
            icon: Icon(Icons.build_outlined),
            selectedIcon: Icon(Icons.build),
            label: 'Service',
          ),
          const NavigationDestination(
            icon: Icon(Icons.more_horiz),
            selectedIcon: Icon(Icons.menu),
            label: 'More',
          ),
        ],
      ),
    );
  }
}

class _KeepAliveTab extends StatefulWidget {
  const _KeepAliveTab({super.key, required this.child});
  final Widget child;

  @override
  State<_KeepAliveTab> createState() => _KeepAliveTabState();
}

class _KeepAliveTabState extends State<_KeepAliveTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _NavBadgeIcon extends StatelessWidget {
  const _NavBadgeIcon({
    required this.icon,
    this.dotColor,
    this.pulse = false,
  });

  final IconData icon;
  final Color? dotColor;
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    if (dotColor == null) return Icon(icon);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon),
        Positioned(
          right: -5,
          top: -3,
          child: PulseDot(color: dotColor!, size: 7, animate: pulse),
        ),
      ],
    );
  }
}
