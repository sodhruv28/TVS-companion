import '../db/app_database.dart';

class ChargeEtaSnapshot {
  const ChargeEtaSnapshot({
    required this.isChargingLive,
    required this.ratePctPerHour,
    required this.etaTo80,
    required this.etaTo100,
  });

  final bool isChargingLive;
  final double ratePctPerHour;
  final Duration etaTo80;
  final Duration etaTo100;
}

class LiveChargeRateTracker {
  final List<(DateTime, int)> _samples = [];
  double defaultRatePctPerHour = 18.0;

  void addSample(int percent, DateTime at, {required bool ignitionOn}) {
    if (ignitionOn) return;
    if (_samples.isNotEmpty && _samples.last.$2 == percent) return;
    if (_samples.isNotEmpty && percent < _samples.last.$2) {
      // Discharged / rode: reset active charging curve
      _samples.clear();
    }
    _samples.add((at, percent));
    if (_samples.length > 150) _samples.removeAt(0);
  }

  bool get isCharging {
    if (_samples.length < 2) return false;
    final last = _samples.last;
    final prev = _samples[_samples.length - 2];
    return last.$2 > prev.$2 &&
        DateTime.now().difference(last.$1) < const Duration(minutes: 20);
  }

  double? get measuredRatePctPerHour {
    if (_samples.length < 3) return null;
    final first = _samples.first;
    final last = _samples.last;
    final gained = last.$2 - first.$2;
    final hours = last.$1.difference(first.$1).inSeconds / 3600.0;
    if (gained < 2 || hours <= 0.01) return null;
    return (gained / hours).clamp(4.0, 60.0);
  }

  ChargeEtaSnapshot snapshot(int currentPercent) {
    final rate = measuredRatePctPerHour ?? defaultRatePctPerHour;
    return ChargeEtaSnapshot(
      isChargingLive: isCharging,
      ratePctPerHour: rate,
      etaTo80: _timeTo(currentPercent, 80, rate),
      etaTo100: _timeTo(currentPercent, 100, rate),
    );
  }

  /// Above 80% CC-CV taper slows charging speed by ~50%.
  static Duration _timeTo(int fromPercent, int target, double ratePctPerHour) {
    if (fromPercent >= target) return Duration.zero;
    final below80 = (target.clamp(0, 80) - fromPercent).clamp(0, 100);
    final above80 = (target - fromPercent.clamp(80, 100)).clamp(0, 100);
    final hours = (below80 / ratePctPerHour) + (above80 / (ratePctPerHour / 2));
    return Duration(minutes: (hours * 60).round());
  }
}

class MonthlyBatteryStat {
  MonthlyBatteryStat({
    required this.monthKey,
    required this.distanceKm,
    required this.totalPercentCharged,
    required this.chargeSessionsCount,
  });

  final String monthKey;
  final double distanceKm;
  final int totalPercentCharged;
  final int chargeSessionsCount;

  double get cycles => totalPercentCharged / 100.0;
  double? get kmPerPercent =>
      totalPercentCharged >= 5 && distanceKm > 0
          ? distanceKm / totalPercentCharged
          : null;
  double? get estimatedFullRangeKm =>
      kmPerPercent != null ? kmPerPercent! * 100.0 : null;

  static List<MonthlyBatteryStat> compute(
    List<Ride> rides,
    List<ChargeSession> charges,
  ) {
    final map = <String, _MonthAcc>{};
    for (final r in rides) {
      final key = r.startedAt.toLocal().toIso8601String().substring(0, 7);
      final acc = map.putIfAbsent(key, () => _MonthAcc());
      acc.km += r.distanceKm;
    }
    for (final c in charges) {
      final key = c.startedAt.toLocal().toIso8601String().substring(0, 7);
      final acc = map.putIfAbsent(key, () => _MonthAcc());
      acc.chargedPct += (c.endPercent - c.startPercent).clamp(0, 100);
      acc.chargeCount++;
    }
    final keys = map.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final k in keys)
        MonthlyBatteryStat(
          monthKey: k,
          distanceKm: map[k]!.km,
          totalPercentCharged: map[k]!.chargedPct,
          chargeSessionsCount: map[k]!.chargeCount,
        ),
    ];
  }
}

class _MonthAcc {
  double km = 0;
  int chargedPct = 0;
  int chargeCount = 0;
}
