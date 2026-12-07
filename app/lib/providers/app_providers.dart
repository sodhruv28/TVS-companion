import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants.dart';
import '../core/geo_utils.dart';
import '../data/db/app_database.dart';
import '../data/models/tracker_models.dart';
import '../data/repositories/charge_repository.dart';
import '../data/repositories/document_repository.dart';
import '../data/repositories/expense_repository.dart';
import '../data/repositories/parking_repository.dart';
import '../data/repositories/ride_repository.dart';
import '../data/repositories/service_repository.dart';
import '../data/repositories/settings_repository.dart';
import '../data/services/api_client.dart';
import '../data/services/bluetooth_service.dart';
import '../data/services/charge_estimator.dart';
import '../data/services/cluster_relay_service.dart';
import '../data/services/export_service.dart';
import '../data/services/location_service.dart';
import '../data/services/notification_service.dart';
import '../data/services/sync_service.dart';
import '../data/services/tvs_frame_parser.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());
final locationServiceProvider =
    Provider<LocationService>((ref) => LocationService());
final notificationServiceProvider =
    Provider<NotificationService>((ref) => NotificationService());
final bluetoothServiceProvider =
    Provider<ScooterBluetoothService>((ref) => ScooterBluetoothService());

final liveChargeTrackerProvider =
    Provider<LiveChargeRateTracker>((ref) => LiveChargeRateTracker());

final clusterRelayServiceProvider = Provider<ClusterRelayService>((ref) {
  final svc = ClusterRelayService(
    ref.watch(bluetoothServiceProvider),
    ref.watch(locationServiceProvider),
    ref.watch(notificationServiceProvider),
  );
  ref.onDispose(svc.dispose);
  return svc;
});

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(appDatabaseProvider)),
);
final rideRepositoryProvider = Provider<RideRepository>(
  (ref) => RideRepository(ref.watch(appDatabaseProvider)),
);
final parkingRepositoryProvider = Provider<ParkingRepository>(
  (ref) => ParkingRepository(ref.watch(appDatabaseProvider)),
);
final chargeRepositoryProvider = Provider<ChargeRepository>(
  (ref) => ChargeRepository(ref.watch(appDatabaseProvider)),
);
final serviceRepositoryProvider = Provider<ServiceRepository>(
  (ref) => ServiceRepository(ref.watch(appDatabaseProvider)),
);
final expenseRepositoryProvider = Provider<ExpenseRepository>(
  (ref) => ExpenseRepository(ref.watch(appDatabaseProvider)),
);
final documentRepositoryProvider = Provider<DocumentRepository>(
  (ref) => DocumentRepository(ref.watch(appDatabaseProvider)),
);
final exportServiceProvider = Provider<ExportService>(
  (ref) => ExportService(ref.watch(appDatabaseProvider)),
);

final syncServiceProvider = Provider<SyncService>(
  (ref) => SyncService(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
    ref.watch(notificationServiceProvider),
  ),
);

final settingsStreamProvider = StreamProvider<AppSettingsModel>(
  (ref) => ref.watch(settingsRepositoryProvider).watchSettings(),
);

final completedRidesProvider = StreamProvider<List<Ride>>(
  (ref) => ref.watch(rideRepositoryProvider).watchCompletedRides(),
);

final latestParkingProvider = StreamProvider<ParkingSpot?>(
  (ref) => ref.watch(parkingRepositoryProvider).watchLatestParking(),
);

final parkingHistoryProvider = StreamProvider<List<ParkingSpot>>(
  (ref) => ref.watch(parkingRepositoryProvider).watchParkingHistory(),
);

final chargeSessionsProvider = StreamProvider<List<ChargeSession>>(
  (ref) => ref.watch(chargeRepositoryProvider).watchSessions(),
);

final serviceItemsProvider = StreamProvider<List<ServiceItem>>(
  (ref) => ref.watch(serviceRepositoryProvider).watchItems(),
);

final serviceLogsProvider = StreamProvider<List<ServiceLog>>(
  (ref) => ref.watch(serviceRepositoryProvider).watchLogs(),
);

final expensesProvider = StreamProvider<List<Expense>>(
  (ref) => ref.watch(expenseRepositoryProvider).watchExpenses(),
);

final documentsProvider = StreamProvider<List<VehicleDocument>>(
  (ref) => ref.watch(documentRepositoryProvider).watchDocuments(),
);

final odometerKmProvider = Provider<double>((ref) {
  final settings = ref.watch(settingsStreamProvider).valueOrNull;
  final rides = ref.watch(completedRidesProvider).valueOrNull ?? const [];
  if (settings == null) return 0.0;

  final deltaKm = rides
      .where((r) => (r.endedAt ?? r.startedAt).isAfter(settings.odometerBaselineAt))
      .fold<double>(0.0, (sum, r) => sum + r.distanceKm);
  return settings.odometerBaselineKm + deltaKm;
});

class FleetStats {
  const FleetStats({
    required this.totalRides,
    required this.totalDistanceKm,
    required this.totalChargeCostInr,
    required this.totalChargeKwh,
    required this.costPerKmInr,
    required this.petrolEquivalentInr,
    required this.evSavingsInr,
  });

  final int totalRides;
  final double totalDistanceKm;
  final double totalChargeCostInr;
  final double totalChargeKwh;
  final double? costPerKmInr;
  final double petrolEquivalentInr;
  final double evSavingsInr;
}

final fleetStatsProvider = Provider<FleetStats>((ref) {
  final rides = ref.watch(completedRidesProvider).valueOrNull ?? const [];
  final charges = ref.watch(chargeSessionsProvider).valueOrNull ?? const [];

  final totalKm = rides.fold<double>(0.0, (s, r) => s + r.distanceKm);
  final totalCost = charges.fold<double>(0.0, (s, c) => s + (c.costInr ?? 0.0));
  final totalKwh = charges.fold<double>(0.0, (s, c) => s + (c.kwh ?? 0.0));
  final costPerKm = totalKm > 0.5 && totalCost > 0 ? totalCost / totalKm : null;

  final petrolEq = (totalKm / AppConstants.defaultPetrolKmPerLiter) *
      AppConstants.defaultPetrolPriceInr;
  final savings = (petrolEq - totalCost).clamp(0.0, double.infinity);

  return FleetStats(
    totalRides: rides.length,
    totalDistanceKm: totalKm,
    totalChargeCostInr: totalCost,
    totalChargeKwh: totalKwh,
    costPerKmInr: costPerKm,
    petrolEquivalentInr: petrolEq,
    evSavingsInr: savings,
  );
});

class SyncUiState {
  const SyncUiState({
    this.initialized = false,
    this.isSyncing = false,
    this.isLoggedIn = false,
    this.skippedAuth = false,
    this.username,
    this.displayName,
    this.serverUrl = AppConstants.defaultServerUrl,
    this.pendingCount = 0,
    this.lastSyncedAt,
    this.lastError,
  });

  final bool initialized;
  final bool isSyncing;
  final bool isLoggedIn;
  final bool skippedAuth;
  final String? username;
  final String? displayName;
  final String serverUrl;
  final int pendingCount;
  final DateTime? lastSyncedAt;
  final String? lastError;

  SyncUiState copyWith({
    bool? initialized,
    bool? isSyncing,
    bool? isLoggedIn,
    bool? skippedAuth,
    String? username,
    String? displayName,
    String? serverUrl,
    int? pendingCount,
    DateTime? lastSyncedAt,
    String? lastError,
    bool clearError = false,
  }) {
    return SyncUiState(
      initialized: initialized ?? this.initialized,
      isSyncing: isSyncing ?? this.isSyncing,
      isLoggedIn: isLoggedIn ?? this.isLoggedIn,
      skippedAuth: skippedAuth ?? this.skippedAuth,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      serverUrl: serverUrl ?? this.serverUrl,
      pendingCount: pendingCount ?? this.pendingCount,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

class SyncController extends Notifier<SyncUiState> {
  StreamSubscription<List<ConnectivityResult>>? _connSub;

  @override
  SyncUiState build() {
    Future.microtask(refreshStatus);
    _connSub?.cancel();
    _connSub = Connectivity().onConnectivityChanged.listen((results) {
      final online = results.any((r) => r != ConnectivityResult.none);
      if (online &&
          state.isLoggedIn &&
          state.pendingCount > 0 &&
          !state.isSyncing) {
        syncNow();
      }
    });
    ref.onDispose(() => _connSub?.cancel());
    return const SyncUiState();
  }

  Future<void> refreshStatus() async {
    final api = ref.read(apiClientProvider);
    final syncSvc = ref.read(syncServiceProvider);
    final session = await api.getAuthSession();
    final lastSynced = await api.getLastSyncedAt();
    final pending = await syncSvc.countPendingDirty();
    state = state.copyWith(
      initialized: true,
      isLoggedIn: session.isLoggedIn,
      skippedAuth: session.skippedAuth,
      username: session.username,
      displayName: session.displayName,
      serverUrl: session.serverUrl,
      pendingCount: pending,
      lastSyncedAt: lastSynced != null ? DateTime.tryParse(lastSynced) : null,
    );
  }

  Future<void> continueOffline() async {
    await ref.read(apiClientProvider).setSkippedAuth(true);
    await refreshStatus();
  }

  Future<void> register({
    required String email,
    required String password,
    String? displayName,
    String? inviteCode,
    String? serverUrl,
  }) async {
    if (state.isSyncing) return;
    state = state.copyWith(
      isSyncing: true,
      serverUrl: serverUrl?.trim().isNotEmpty == true
          ? serverUrl!.trim()
          : state.serverUrl,
      clearError: true,
    );
    try {
      await ref.read(apiClientProvider).register(
            email: email,
            password: password,
            displayName: displayName,
            inviteCode: inviteCode,
            serverUrl: serverUrl,
          );
      await refreshStatus();
      await _executeSync();
    } catch (e) {
      state = state.copyWith(
        isSyncing: false,
        lastError: _formatSyncError(e),
      );
      rethrow;
    }
  }

  Future<void> login({
    required String emailOrUsername,
    required String password,
    String? serverUrl,
  }) async {
    if (state.isSyncing) return;
    state = state.copyWith(
      isSyncing: true,
      serverUrl: serverUrl?.trim().isNotEmpty == true
          ? serverUrl!.trim()
          : state.serverUrl,
      clearError: true,
    );
    try {
      await ref.read(apiClientProvider).login(
            emailOrUsername: emailOrUsername,
            password: password,
            serverUrl: serverUrl,
          );
      await refreshStatus();
      await _executeSync();
    } catch (e) {
      state = state.copyWith(
        isSyncing: false,
        lastError: _formatSyncError(e),
      );
      rethrow;
    }
  }

  Future<void> logout() async {
    await ref.read(apiClientProvider).logout();
    state = const SyncUiState(initialized: true);
    await refreshStatus();
  }

  Future<void> syncNow() async {
    if (state.isSyncing) return;
    state = state.copyWith(isSyncing: true, clearError: true);
    await _executeSync();
  }

  Future<void> _executeSync() async {
    try {
      final res = await ref.read(syncServiceProvider).syncNow();
      final pending = await ref.read(syncServiceProvider).countPendingDirty();
      state = state.copyWith(
        isSyncing: false,
        pendingCount: pending,
        lastSyncedAt: res.syncedAt,
        lastError: res.warnings.isEmpty ? null : res.warnings.join('\n'),
        clearError: res.warnings.isEmpty,
      );
    } catch (e) {
      final pending = await ref.read(syncServiceProvider).countPendingDirty();
      state = state.copyWith(
        isSyncing: false,
        pendingCount: pending,
        lastError: _formatSyncError(e),
      );
    }
  }

  String _formatSyncError(Object e) {
    if (e is DioException) {
      final status = e.response?.statusCode;
      final detail = (e.response?.data is Map)
          ? (e.response?.data as Map)['detail']?.toString()
          : null;
      if (detail != null && detail.isNotEmpty) return detail;
      if (status == 401) return 'Invalid email or password.';
      if (status == 409) return 'An account with this email already exists.';
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.connectionError) {
        return 'Cannot reach cloud sync server (${state.serverUrl}).';
      }
      return e.message ?? 'Network error';
    }
    return e.toString();
  }
}

final syncControllerProvider =
    NotifierProvider<SyncController, SyncUiState>(SyncController.new);

class ActiveRideState {
  const ActiveRideState({
    this.activeRideId,
    this.isRecording = false,
    this.isPaused = false,
    this.rideMode = 'mixed',
    this.points = const [],
    this.elapsedSec = 0,
    this.distanceKm = 0.0,
    this.currentSpeedKmh = 0.0,
    this.maxSpeedKmh = 0.0,
    this.startSocPercent = 80.0,
    this.isStationaryWarning = false,
    this.errorMessage,
  });

  final String? activeRideId;
  final bool isRecording;
  final bool isPaused;
  final String rideMode;
  final List<GpsSample> points;
  final int elapsedSec;
  final double distanceKm;
  final double currentSpeedKmh;
  final double maxSpeedKmh;
  final double startSocPercent;
  final bool isStationaryWarning;
  final String? errorMessage;

  double estimatedSocLeft(AppSettingsModel? settings) {
    final kmPerPct = settings?.kmPerPercentForMode(rideMode) ??
        AppConstants.defaultKmPerPercentMixed;
    return (startSocPercent - (distanceKm / kmPerPct)).clamp(0.0, 100.0);
  }

  double estimatedRangeLeftKm(AppSettingsModel? settings) {
    final kmPerPct = settings?.kmPerPercentForMode(rideMode) ??
        AppConstants.defaultKmPerPercentMixed;
    return (estimatedSocLeft(settings) * kmPerPct).clamp(0.0, 300.0);
  }

  ActiveRideState copyWith({
    String? activeRideId,
    bool? isRecording,
    bool? isPaused,
    String? rideMode,
    List<GpsSample>? points,
    int? elapsedSec,
    double? distanceKm,
    double? currentSpeedKmh,
    double? maxSpeedKmh,
    double? startSocPercent,
    bool? isStationaryWarning,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ActiveRideState(
      activeRideId: activeRideId ?? this.activeRideId,
      isRecording: isRecording ?? this.isRecording,
      isPaused: isPaused ?? this.isPaused,
      rideMode: rideMode ?? this.rideMode,
      points: points ?? this.points,
      elapsedSec: elapsedSec ?? this.elapsedSec,
      distanceKm: distanceKm ?? this.distanceKm,
      currentSpeedKmh: currentSpeedKmh ?? this.currentSpeedKmh,
      maxSpeedKmh: maxSpeedKmh ?? this.maxSpeedKmh,
      startSocPercent: startSocPercent ?? this.startSocPercent,
      isStationaryWarning: isStationaryWarning ?? this.isStationaryWarning,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class ActiveRideController extends Notifier<ActiveRideState> {
  StreamSubscription<GpsSample>? _posSub;
  Timer? _clockTimer;
  DateTime? _lastMovementAt;
  bool _isStarting = false;
  bool _isStopping = false;

  @override
  ActiveRideState build() {
    Future.microtask(_recoverUnfinishedRide);
    ref.onDispose(() {
      _posSub?.cancel();
      _clockTimer?.cancel();
    });
    return const ActiveRideState();
  }

  Future<void> _recoverUnfinishedRide() async {
    final repo = ref.read(rideRepositoryProvider);
    await repo.cleanupOrphanedActiveRides();
    final active = await repo.getActiveRide();
    if (active == null) return;
    final pts = await repo.getPointsForRide(active);
    final settings = await ref.read(settingsRepositoryProvider).getSettings();
    final elapsed = DateTime.now()
        .toUtc()
        .difference(active.startedAt)
        .inSeconds
        .clamp(0, 86400);
    final dist = GeoUtils.computeRouteDistanceKm(pts);
    final maxSpd = pts.fold<double>(
      0.0,
      (prev, p) => p.speedKmh > prev ? p.speedKmh : prev,
    );
    state = ActiveRideState(
      activeRideId: active.id,
      isRecording: true,
      isPaused: true,
      rideMode: active.rideMode,
      points: pts,
      elapsedSec: elapsed,
      distanceKm: dist,
      maxSpeedKmh: maxSpd,
      startSocPercent: settings.estimatedSocPercent,
    );
  }

  Future<void> startRide({String rideMode = 'mixed'}) async {
    if (_isStarting || _isStopping || state.isRecording || state.activeRideId != null) {
      return;
    }
    _isStarting = true;
    try {
      final loc = ref.read(locationServiceProvider);
      await loc.ensureLocationPermission();
      final settings = await ref.read(settingsRepositoryProvider).getSettings();
      final ride =
          await ref.read(rideRepositoryProvider).startRide(rideMode: rideMode);
      _lastMovementAt = DateTime.now().toUtc();
      state = ActiveRideState(
        activeRideId: ride.id,
        isRecording: true,
        isPaused: false,
        rideMode: rideMode,
        startSocPercent: settings.estimatedSocPercent,
      );
      _startTimersAndStream();
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    } finally {
      _isStarting = false;
    }
  }

  void setRideMode(String mode) {
    state = state.copyWith(rideMode: mode);
  }

  void pauseRide() {
    _posSub?.cancel();
    _clockTimer?.cancel();
    state = state.copyWith(isPaused: true, currentSpeedKmh: 0.0);
  }

  Future<void> resumeRide() async {
    if (!state.isRecording || state.activeRideId == null) return;
    try {
      await ref.read(locationServiceProvider).ensureLocationPermission();
      _lastMovementAt = DateTime.now().toUtc();
      state = state.copyWith(
        isPaused: false,
        isStationaryWarning: false,
        clearError: true,
      );
      _startTimersAndStream();
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  void _startTimersAndStream() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!state.isPaused && state.isRecording) {
        final now = DateTime.now().toUtc();
        final idle = _lastMovementAt != null &&
            now.difference(_lastMovementAt!).inMinutes >=
                AppConstants.stationaryIdleAlertMinutes;
        state = state.copyWith(
          elapsedSec: state.elapsedSec + 1,
          isStationaryWarning: idle,
        );
      }
    });

    _posSub?.cancel();
    _posSub = ref.read(locationServiceProvider).watchRidePositions().listen(
      (sample) async {
        if (!state.isRecording || state.isPaused || state.activeRideId == null) {
          return;
        }
        if ((sample.accuracyMeters ?? 0.0) >
            AppConstants.maxAcceptableAccuracyMeters) {
          return;
        }
        if (sample.speedKmh > AppConstants.maxPlausibleSpeedKmh) {
          return;
        }

        final pts = state.points;
        if (pts.isNotEmpty) {
          final last = pts.last;
          final movedMeters = GeoUtils.distanceMeters(
            last.lat,
            last.lng,
            sample.lat,
            sample.lng,
          );
          if (movedMeters < AppConstants.minSegmentMovementMeters) {
            state = state.copyWith(currentSpeedKmh: 0.0);
            return;
          }
        }

        _lastMovementAt = DateTime.now().toUtc();
        await ref
            .read(rideRepositoryProvider)
            .appendPoint(state.activeRideId!, sample);

        final updated = [...pts, sample];
        final distKm = GeoUtils.computeRouteDistanceKm(updated);
        final maxSpd = sample.speedKmh > state.maxSpeedKmh
            ? sample.speedKmh
            : state.maxSpeedKmh;

        state = state.copyWith(
          points: updated,
          distanceKm: distKm,
          currentSpeedKmh: sample.speedKmh,
          maxSpeedKmh: maxSpd,
          isStationaryWarning: false,
          clearError: true,
        );
      },
      onError: (Object err) {
        state = state.copyWith(errorMessage: err.toString());
      },
    );
  }

  Future<Ride?> stopAndSaveRide() async {
    final rideId = state.activeRideId;
    if (_isStopping || rideId == null) return null;
    _isStopping = true;

    try {
      await _posSub?.cancel();
      _clockTimer?.cancel();

      final saved = await ref.read(rideRepositoryProvider).finishRide(
            rideId: rideId,
            durationSec: state.elapsedSec,
            rideMode: state.rideMode,
          );

      await ref.read(settingsRepositoryProvider).applyRideBatteryUsage(
            distanceKm: saved.distanceKm,
            rideMode: saved.rideMode,
          );

      if (saved.endLat != null && saved.endLng != null) {
        await ref.read(parkingRepositoryProvider).saveParking(
              lat: saved.endLat!,
              lng: saved.endLng!,
              rideId: saved.id,
              isAutoSaved: true,
              note: 'Auto-saved at ride end',
            );
      }

      state = const ActiveRideState();
      await ref.read(syncControllerProvider.notifier).refreshStatus();
      return saved;
    } finally {
      _isStopping = false;
    }
  }

  Future<void> discardRide() async {
    final rideId = state.activeRideId;
    await _posSub?.cancel();
    _clockTimer?.cancel();
    if (rideId != null) {
      await ref.read(rideRepositoryProvider).discardActiveRide(rideId);
    }
    state = const ActiveRideState();
  }
}

final activeRideProvider =
    NotifierProvider<ActiveRideController, ActiveRideState>(
  ActiveRideController.new,
);

class ScooterBluetoothState {
  const ScooterBluetoothState({
    this.hasPermission = false,
    this.notificationsGranted = true,
    this.notificationAccessGranted = false,
    this.phonePermissionsGranted = false,
    this.bluetoothEnabled = false,
    this.isScanning = false,
    this.isScooterConnected = false,
    this.bleState = 'disconnected',
    this.pairedAddress = '',
    this.pairedName = '',
    this.bondedDevices = const [],
    this.bleScanResults = const [],
    this.liveBatteryPercent,
    this.liveDteKm,
    this.liveOdometerKm,
    this.ignitionOn,
    this.recentFrames = const [],
    this.lastEventSummary,
    this.errorMessage,
  });

  final bool hasPermission;
  final bool notificationsGranted;
  final bool notificationAccessGranted;
  final bool phonePermissionsGranted;
  final bool bluetoothEnabled;
  final bool isScanning;
  final bool isScooterConnected;
  final String bleState; // disconnected, connecting, connected
  final String pairedAddress;
  final String pairedName;
  final List<BluetoothDeviceInfo> bondedDevices;
  final List<BleScanItem> bleScanResults;
  final int? liveBatteryPercent;
  final double? liveDteKm;
  final double? liveOdometerKm;
  final bool? ignitionOn;
  final List<String> recentFrames;
  final String? lastEventSummary;
  final String? errorMessage;

  bool get hasPairedScooter => pairedAddress.trim().isNotEmpty;
  bool get isBleConnected => bleState == 'connected';

  ScooterBluetoothState copyWith({
    bool? hasPermission,
    bool? notificationsGranted,
    bool? notificationAccessGranted,
    bool? phonePermissionsGranted,
    bool? bluetoothEnabled,
    bool? isScanning,
    bool? isScooterConnected,
    String? bleState,
    String? pairedAddress,
    String? pairedName,
    List<BluetoothDeviceInfo>? bondedDevices,
    List<BleScanItem>? bleScanResults,
    int? liveBatteryPercent,
    double? liveDteKm,
    double? liveOdometerKm,
    bool? ignitionOn,
    List<String>? recentFrames,
    String? lastEventSummary,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ScooterBluetoothState(
      hasPermission: hasPermission ?? this.hasPermission,
      notificationsGranted: notificationsGranted ?? this.notificationsGranted,
      notificationAccessGranted:
          notificationAccessGranted ?? this.notificationAccessGranted,
      phonePermissionsGranted:
          phonePermissionsGranted ?? this.phonePermissionsGranted,
      bluetoothEnabled: bluetoothEnabled ?? this.bluetoothEnabled,
      isScanning: isScanning ?? this.isScanning,
      isScooterConnected: isScooterConnected ?? this.isScooterConnected,
      bleState: bleState ?? this.bleState,
      pairedAddress: pairedAddress ?? this.pairedAddress,
      pairedName: pairedName ?? this.pairedName,
      bondedDevices: bondedDevices ?? this.bondedDevices,
      bleScanResults: bleScanResults ?? this.bleScanResults,
      liveBatteryPercent: liveBatteryPercent ?? this.liveBatteryPercent,
      liveDteKm: liveDteKm ?? this.liveDteKm,
      liveOdometerKm: liveOdometerKm ?? this.liveOdometerKm,
      ignitionOn: ignitionOn ?? this.ignitionOn,
      recentFrames: recentFrames ?? this.recentFrames,
      lastEventSummary: lastEventSummary ?? this.lastEventSummary,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class ScooterBluetoothController extends Notifier<ScooterBluetoothState> {
  StreamSubscription<ScooterBtEvent>? _eventSub;
  StreamSubscription<Map<dynamic, dynamic>>? _clusterSub;
  Timer? _reconnectTimer;
  bool _userDisconnectedBle = false;
  int _reconnectAttempts = 0;
  int? _lastSavedBattery;
  double? _lastSavedDte;
  double? _lastSavedOdo;
  final Map<int, String> _lastHexById = {};

  @override
  ScooterBluetoothState build() {
    ref.listen<AsyncValue<AppSettingsModel>>(settingsStreamProvider, (_, next) {
      final s = next.valueOrNull;
      if (s != null) {
        final bt = ref.read(bluetoothServiceProvider);
        bt.setTargetScooter(
          address: s.btDeviceAddress.isEmpty ? null : s.btDeviceAddress,
          name: s.btDeviceName.isEmpty ? null : s.btDeviceName,
          notifyOnConnect: s.btNotifyOnConnect,
        );
        bt.setBackgroundBleService(s.btBackgroundService && s.hasPairedScooter);
        final relay = ref.read(clusterRelayServiceProvider);
        relay.enableCallsMessages = s.clusterCallsMessages;
        relay.enableNavigation = s.clusterNavigation;
        relay.enableMusic = s.clusterMusic;
        relay.enableWeather = s.clusterWeather;
        state = state.copyWith(
          pairedAddress: s.btDeviceAddress,
          pairedName: s.btDeviceName,
        );
      }
    });

    final bt = ref.read(bluetoothServiceProvider);
    _eventSub?.cancel();
    _eventSub = bt.events.listen(_handleBtEvent);
    _clusterSub?.cancel();
    _clusterSub = bt.clusterNotificationEvents.listen(
      (ev) => ref
          .read(clusterRelayServiceProvider)
          .handleClusterNotificationEvent(ev),
    );
    ref.onDispose(() {
      _reconnectTimer?.cancel();
      _eventSub?.cancel();
      _clusterSub?.cancel();
      bt.stopBleScan();
    });

    Future.microtask(refreshState);
    return const ScooterBluetoothState();
  }

  Future<void> refreshState() async {
    final bt = ref.read(bluetoothServiceProvider);
    final settings = await ref.read(settingsRepositoryProvider).getSettings();
    final hasPerm = await bt.hasPermissions();
    final notifEnabled =
        await ref.read(notificationServiceProvider).areNotificationsEnabled();
    final notifPerm = await bt.isNotificationAccessEnabled();
    final phonePerm = await bt.hasPhonePermissions();
    final enabled = await bt.isBluetoothEnabled();

    final relay = ref.read(clusterRelayServiceProvider);
    relay.enableCallsMessages = settings.clusterCallsMessages;
    relay.enableNavigation = settings.clusterNavigation;
    relay.enableMusic = settings.clusterMusic;
    relay.enableWeather = settings.clusterWeather;

    List<BluetoothDeviceInfo> bonded = const [];
    if (hasPerm) {
      try {
        bonded = await bt.getBondedDevices();
      } catch (_) {}
    }

    await bt.setTargetScooter(
      address: settings.btDeviceAddress.isEmpty ? null : settings.btDeviceAddress,
      name: settings.btDeviceName.isEmpty ? null : settings.btDeviceName,
      notifyOnConnect: settings.btNotifyOnConnect,
    );
    await bt.setBackgroundBleService(
      settings.btBackgroundService && settings.hasPairedScooter,
    );

    final aclConnected = settings.btDeviceAddress.isNotEmpty &&
        bonded.any(
          (d) =>
              d.address.toLowerCase() ==
                  settings.btDeviceAddress.toLowerCase() &&
              d.isConnected,
        );

    state = state.copyWith(
      hasPermission: hasPerm,
      notificationsGranted: notifEnabled,
      notificationAccessGranted: notifPerm,
      phonePermissionsGranted: phonePerm,
      bluetoothEnabled: enabled,
      pairedAddress: settings.btDeviceAddress,
      pairedName: settings.btDeviceName,
      bondedDevices: bonded,
      isScooterConnected: aclConnected || state.bleState == 'connected',
      clearError: true,
    );

    if (hasPerm &&
        enabled &&
        settings.btDeviceAddress.isNotEmpty &&
        state.bleState == 'disconnected' &&
        !_userDisconnectedBle) {
      unawaited(connectLiveBle());
    }
  }

  Future<void> requestNotificationPermissions() async {
    await ref.read(notificationServiceProvider).requestPermissions();
    await refreshState();
  }

  Future<void> requestPhonePermissions() async {
    await ref.read(bluetoothServiceProvider).requestPhonePermissions();
    await refreshState();
  }

  Future<void> openNotificationAccess() async {
    await ref.read(bluetoothServiceProvider).openNotificationAccessSettings();
  }

  Future<void> connectLiveBle() async {
    final addr = state.pairedAddress;
    if (addr.isEmpty) return;
    if (!state.hasPermission) {
      final ok = await requestPermissions();
      if (!ok) return;
    }
    _userDisconnectedBle = false;
    _reconnectAttempts = 0;
    _reconnectTimer?.cancel();
    await ref.read(bluetoothServiceProvider).connectTvsBle(addr);
  }

  Future<void> disconnectLiveBle() async {
    _userDisconnectedBle = true;
    _reconnectTimer?.cancel();
    await ref.read(bluetoothServiceProvider).disconnectTvsBle();
    state = state.copyWith(
      bleState: 'disconnected',
      isScooterConnected: false,
    );
  }

  Future<bool> requestPermissions() async {
    final granted = await ref.read(bluetoothServiceProvider).requestPermissions();
    await refreshState();
    return granted;
  }

  Future<void> selectScooter(String address, String name) async {
    _userDisconnectedBle = false;
    final repo = ref.read(settingsRepositoryProvider);
    await repo.setValue(AppConstants.keyBtDeviceAddress, address);
    await repo.setValue(AppConstants.keyBtDeviceName, name);
    await ref.read(syncControllerProvider.notifier).refreshStatus();
    await refreshState();
    await connectLiveBle();
  }

  Future<void> clearScooter() async {
    await disconnectLiveBle();
    final repo = ref.read(settingsRepositoryProvider);
    await repo.setValue(AppConstants.keyBtDeviceAddress, '');
    await repo.setValue(AppConstants.keyBtDeviceName, '');
    await ref.read(syncControllerProvider.notifier).refreshStatus();
    await refreshState();
  }

  Future<void> startScan() async {
    final bt = ref.read(bluetoothServiceProvider);
    if (!state.hasPermission) {
      final ok = await requestPermissions();
      if (!ok) {
        state = state.copyWith(
          errorMessage: 'Bluetooth permission is needed to scan nearby devices.',
        );
        return;
      }
    }
    state = state.copyWith(
      isScanning: true,
      bleScanResults: const [],
      clearError: true,
    );
    await bt.startBleScan();
    Future.delayed(const Duration(seconds: 12), stopScan);
  }

  Future<void> stopScan() async {
    if (!state.isScanning) return;
    await ref.read(bluetoothServiceProvider).stopBleScan();
    state = state.copyWith(isScanning: false);
  }

  Future<bool> enableCompanionPresence() async {
    if (state.pairedAddress.isEmpty) return false;
    return ref
        .read(bluetoothServiceProvider)
        .associateIqubeCompanion(state.pairedAddress);
  }

  Future<GattInspectionResult> inspectDevice(String address) {
    return ref.read(bluetoothServiceProvider).inspectGattServices(address);
  }

  Future<void> _handleBtEvent(ScooterBtEvent event) async {
    if (event.type == 'adapter_state') {
      state = state.copyWith(bluetoothEnabled: event.enabled ?? false);
      await refreshState();
      return;
    }

    if (event.type == 'scan_result' && event.address != null) {
      final list = [...state.bleScanResults];
      final idx = list.indexWhere((e) => e.address == event.address);
      final item = BleScanItem(
        name: (event.name == null || event.name!.isEmpty)
            ? 'BLE Device'
            : event.name!,
        address: event.address!,
        rssi: event.rssi ?? -99,
        isIqube: event.isIqube,
      );
      if (idx >= 0) {
        list[idx] = item;
      } else {
        list.add(item);
      }
      list.sort((a, b) {
        if (a.isIqube != b.isIqube) return a.isIqube ? -1 : 1;
        return b.rssi.compareTo(a.rssi);
      });
      state = state.copyWith(bleScanResults: list);
      return;
    }

    if (event.type == 'ble_link') {
      final ble = event.bleState ?? 'disconnected';
      if (ble == 'connected') {
        _reconnectAttempts = 0;
        unawaited(ref.read(bluetoothServiceProvider).replayActiveNavigation());
      }
      ref
          .read(clusterRelayServiceProvider)
          .setBleConnected(ble == 'connected');
      state = state.copyWith(
        bleState: ble,
        isScooterConnected: ble == 'connected',
        errorMessage: event.error,
        clearError: event.error == null,
      );
      if (ble == 'disconnected' &&
          !_userDisconnectedBle &&
          state.hasPairedScooter &&
          state.bluetoothEnabled) {
        _reconnectAttempts++;
        final delaySec = _reconnectAttempts <= 2
            ? 15
            : (_reconnectAttempts <= 4 ? 30 : 60);
        _reconnectTimer?.cancel();
        _reconnectTimer = Timer(Duration(seconds: delaySec), () {
          if (!_userDisconnectedBle && state.bleState == 'disconnected') {
            connectLiveBle();
          }
        });
      }
      return;
    }

    if (event.type == 'ble_frame' && event.bytes != null) {
      await _handleBleFrame(event.bytes!);
      return;
    }

    final targetAddr = state.pairedAddress.toLowerCase();
    if (targetAddr.isEmpty ||
        event.address == null ||
        event.address!.toLowerCase() != targetAddr) {
      return;
    }

    if (event.type == 'connected') {
      state = state.copyWith(
        isScooterConnected: true,
        lastEventSummary: '${state.pairedName} linked',
      );
      if (!_userDisconnectedBle && state.bleState == 'disconnected') {
        unawaited(connectLiveBle());
      }
    } else if (event.type == 'disconnected') {
      if (state.bleState != 'connected') {
        state = state.copyWith(
          isScooterConnected: false,
          lastEventSummary: '${state.pairedName} disconnected',
        );
      }
    }
  }

  Future<void> _handleBleFrame(List<int> bytes) async {
    final parsed = TvsFrameParser.parse(bytes);
    final idKey = parsed.dataId ?? -1;
    var logs = state.recentFrames;
    if (_lastHexById[idKey] != parsed.hexDump) {
      _lastHexById[idKey] = parsed.hexDump;
      final ts = DateTime.now().toIso8601String().substring(11, 19);
      logs = ['$ts  ${parsed.label}  ${parsed.hexDump}', ...logs]
          .take(30)
          .toList();
    }

    final battery = TvsFrameParser.batteryPercent(parsed);
    final dte = TvsFrameParser.dteKm(parsed);
    final odo = TvsFrameParser.odometerKm(parsed);
    final ignition = TvsFrameParser.ignitionOn(parsed);
    final prevIgnition = state.ignitionOn;

    final relay = ref.read(clusterRelayServiceProvider);
    relay.setBleConnected(true);
    relay.handleScooterFrame(parsed);

    if (battery != null) {
      ref.read(liveChargeTrackerProvider).addSample(
            battery,
            DateTime.now(),
            ignitionOn: (ignition ?? state.ignitionOn) == true,
          );
      final dteTxt = (dte ?? state.liveDteKm)?.toStringAsFixed(0);
      ref.read(bluetoothServiceProvider).updateBackgroundStatus(
            dteTxt != null
                ? 'Connected · $battery% · DTE $dteTxt km'
                : 'Connected · $battery%',
          );
    }

    state = state.copyWith(
      liveBatteryPercent: battery ?? state.liveBatteryPercent,
      liveDteKm: dte ?? state.liveDteKm,
      liveOdometerKm: odo ?? state.liveOdometerKm,
      ignitionOn: ignition ?? state.ignitionOn,
      recentFrames: logs,
      isScooterConnected: true,
      bleState: 'connected',
    );

    final settingsRepo = ref.read(settingsRepositoryProvider);
    if (battery != null && battery != _lastSavedBattery) {
      _lastSavedBattery = battery;
      await settingsRepo.setValue(
        AppConstants.keyEstimatedSocPercent,
        battery.toStringAsFixed(1),
      );
      await settingsRepo.setValue(
        AppConstants.keyLastCalibratedSocPercent,
        battery.toStringAsFixed(1),
      );
    }
    if (dte != null && dte != _lastSavedDte) {
      _lastSavedDte = dte;
      await settingsRepo.setValue(
        AppConstants.keyLastClusterDteKm,
        dte.toStringAsFixed(1),
      );
    }
    if (odo != null &&
        (_lastSavedOdo == null || (odo - _lastSavedOdo!).abs() >= 0.2)) {
      _lastSavedOdo = odo;
      await settingsRepo.setOdometerReading(odo);
    }

    if (ignition != null && prevIgnition != null && ignition != prevIgnition) {
      final settings = await settingsRepo.getSettings();
      final activeRide = ref.read(activeRideProvider);
      final notif = ref.read(notificationServiceProvider);
      final label =
          state.pairedName.isNotEmpty ? state.pairedName : 'TVS iQube';

      if (ignition && settings.btAutoStartRide && !activeRide.isRecording) {
        await ref.read(activeRideProvider.notifier).startRide();
        final started = ref.read(activeRideProvider).isRecording;
        await notif.showInstantNotification(
          id: 4002,
          title: started ? '$label Ignition ON' : '$label Ignition ON (Tap to Track)',
          body: started
              ? 'GPS ride tracking started automatically.'
              : 'Android paused background GPS start. Tap to open Cockpit & record ride.',
        );
      } else if (!ignition) {
        if (activeRide.isRecording && settings.btAutoStopAndPark) {
          await ref.read(activeRideProvider.notifier).stopAndSaveRide();
          await notif.showInstantNotification(
            id: 4003,
            title: '$label Parked',
            body: 'Ride saved & parking spot recorded automatically.',
          );
        } else if (!activeRide.isRecording && settings.btAutoParkOnDisconnect) {
          try {
            final sample =
                await ref.read(locationServiceProvider).getCurrentSample();
            await ref.read(parkingRepositoryProvider).saveParking(
                  lat: sample.lat,
                  lng: sample.lng,
                  isAutoSaved: true,
                  note: 'Auto-saved on ignition OFF',
                );
            await ref.read(syncControllerProvider.notifier).refreshStatus();
          } catch (_) {}
        }
      }
    }
  }
}

final bluetoothControllerProvider =
    NotifierProvider<ScooterBluetoothController, ScooterBluetoothState>(
  ScooterBluetoothController.new,
);

final chargeEtaProvider = Provider<ChargeEtaSnapshot>((ref) {
  final settings = ref.watch(settingsStreamProvider).valueOrNull;
  final bt = ref.watch(bluetoothControllerProvider);
  final tracker = ref.watch(liveChargeTrackerProvider);
  final pct = bt.liveBatteryPercent ??
      (settings?.estimatedSocPercent.round() ?? 80);
  return tracker.snapshot(pct);
});

final monthlyBatteryHealthProvider = Provider<List<MonthlyBatteryStat>>((ref) {
  final rides = ref.watch(completedRidesProvider).valueOrNull ?? const [];
  final charges = ref.watch(chargeSessionsProvider).valueOrNull ?? const [];
  return MonthlyBatteryStat.compute(rides, charges);
});

class TrackerUiState {
  const TrackerUiState({
    this.isLoading = false,
    this.isUpdating = false,
    this.status = const TrackerStatusModel(),
    this.selectedDeviceId,
    this.lastCreatedApiKey,
    this.errorMessage,
  });

  final bool isLoading;
  final bool isUpdating;
  final TrackerStatusModel status;
  final String? selectedDeviceId;
  final String? lastCreatedApiKey;
  final String? errorMessage;

  TrackerUiState copyWith({
    bool? isLoading,
    bool? isUpdating,
    TrackerStatusModel? status,
    String? selectedDeviceId,
    String? lastCreatedApiKey,
    bool clearApiKey = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return TrackerUiState(
      isLoading: isLoading ?? this.isLoading,
      isUpdating: isUpdating ?? this.isUpdating,
      status: status ?? this.status,
      selectedDeviceId: selectedDeviceId ?? this.selectedDeviceId,
      lastCreatedApiKey:
          clearApiKey ? null : (lastCreatedApiKey ?? this.lastCreatedApiKey),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class TrackerController extends Notifier<TrackerUiState> {
  Timer? _pollTimer;
  final Set<String> _notifiedAlertIds = {};

  @override
  TrackerUiState build() {
    ref.listen<SyncUiState>(syncControllerProvider, (prev, next) {
      if (next.isLoggedIn && prev?.isLoggedIn != true) {
        Future.microtask(refresh);
      } else if (!next.isLoggedIn && prev?.isLoggedIn == true) {
        _pollTimer?.cancel();
        state = const TrackerUiState();
      }
    });

    ref.onDispose(() => _pollTimer?.cancel());
    Future.microtask(refresh);
    return const TrackerUiState();
  }

  void _syncPollingTimer(bool hasDevice, bool loggedIn) {
    if (!loggedIn || !hasDevice) {
      _pollTimer?.cancel();
      _pollTimer = null;
      return;
    }
    _pollTimer ??= Timer.periodic(
      const Duration(seconds: 20),
      (_) => refresh(silent: true),
    );
  }

  Future<void> refresh({bool silent = false}) async {
    final sync = ref.read(syncControllerProvider);
    if (!sync.isLoggedIn) {
      _syncPollingTimer(false, false);
      return;
    }
    if (!silent) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    try {
      final raw = await ref
          .read(apiClientProvider)
          .getTrackerLatest(deviceId: state.selectedDeviceId);
      final model = TrackerStatusModel.fromJson(raw);
      _syncPollingTimer(model.device != null, true);

      for (final alert in model.alerts) {
        if (!alert.acknowledged && _notifiedAlertIds.add(alert.id)) {
          await ref.read(notificationServiceProvider).showInstantNotification(
                id: 4500 + (alert.id.hashCode & 0x3FF),
                title: alert.alertType == 'geofence_breach'
                    ? 'iQube Geofence Alert!'
                    : 'iQube Motion Alert!',
                body: alert.message,
              );
        }
      }

      state = state.copyWith(
        isLoading: false,
        status: model,
        selectedDeviceId: model.device?.id ?? state.selectedDeviceId,
        clearError: true,
      );
    } catch (e) {
      if (!silent) {
        state = state.copyWith(
          isLoading: false,
          errorMessage: _errText(e),
        );
      }
    }
  }

  Future<void> createDevice(String name) async {
    state = state.copyWith(isUpdating: true, clearError: true);
    try {
      final raw = await ref.read(apiClientProvider).createTrackerDevice(name);
      final key = raw['apiKey'] as String?;
      final id = raw['id'] as String?;
      state = state.copyWith(
        isUpdating: false,
        selectedDeviceId: id,
        lastCreatedApiKey: key,
      );
      await refresh(silent: true);
    } catch (e) {
      state = state.copyWith(isUpdating: false, errorMessage: _errText(e));
    }
  }

  Future<void> deleteDevice(String deviceId) async {
    state = state.copyWith(isUpdating: true, clearError: true);
    try {
      await ref.read(apiClientProvider).deleteTrackerDevice(deviceId);
      state = state.copyWith(
        isUpdating: false,
        selectedDeviceId: null,
        clearApiKey: true,
      );
      await refresh(silent: false);
    } catch (e) {
      state = state.copyWith(isUpdating: false, errorMessage: _errText(e));
    }
  }

  Future<void> updateGeofence({
    required bool armed,
    double? lat,
    double? lng,
    double? radiusM,
  }) async {
    final currentDevice = state.status.device;
    if (currentDevice == null) return;
    state = state.copyWith(isUpdating: true, clearError: true);
    try {
      await ref.read(apiClientProvider).updateTrackerGeofence(
            deviceId: currentDevice.id,
            armed: armed,
            lat: lat,
            lng: lng,
            radiusM: radiusM ?? currentDevice.geofenceRadiusM,
            theftAlertEnabled: true,
          );
      state = state.copyWith(isUpdating: false);
      await refresh(silent: true);
    } catch (e) {
      state = state.copyWith(isUpdating: false, errorMessage: _errText(e));
    }
  }

  Future<void> ackAlert(String alertId) async {
    try {
      await ref.read(apiClientProvider).acknowledgeTrackerAlert(alertId);
      await refresh(silent: true);
    } catch (e) {
      state = state.copyWith(errorMessage: _errText(e));
    }
  }

  void clearShownApiKey() {
    state = state.copyWith(clearApiKey: true);
  }

  String _errText(Object e) {
    if (e is DioException) {
      final detail = (e.response?.data is Map)
          ? (e.response?.data as Map)['detail']?.toString()
          : null;
      if (detail != null && detail.isNotEmpty) return detail;
      return e.message ?? 'Cannot reach tracker server';
    }
    return e.toString();
  }
}

final trackerControllerProvider =
    NotifierProvider<TrackerController, TrackerUiState>(TrackerController.new);
