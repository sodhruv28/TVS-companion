import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'bluetooth_service.dart';
import 'location_service.dart';
import 'maps_navigation_parser.dart';
import 'notification_service.dart';
import 'tvs_frame_parser.dart';

class ClusterRelayService {
  ClusterRelayService(this._bt, this._loc, this._notif);

  final ScooterBluetoothService _bt;
  final LocationService _loc;
  final NotificationService _notif;

  static const _dialers = {
    'com.android.dialer',
    'com.google.android.dialer',
    'com.android.incallui',
    'com.android.server.telecom',
  };

  static const _buttonActions = {
    1: 'next',
    2: 'previous',
    3: 'volumeUp',
    4: 'assistant',
    5: 'toggle',
  };

  Timer? _ringTimer;
  Timer? _navTimer;
  Timer? _weatherRefreshTimer;
  Timer? _weatherSendTimer;

  NavStep? _activeNavStep;
  DateTime? _navSeenAt;
  bool _sendingNav = false;

  String? _lastSongLine;
  String? _currentTrackTitle;
  String? _currentTrackArtist;
  bool _isMusicPlaying = false;
  int _lastButtonCode = 0;

  String? _placeName;
  String? _weatherText;
  DateTime? _rainAlertedAt;
  final Map<String, DateTime> _recentNotifs = {};

  bool enableCallsMessages = true;
  bool enableNavigation = true;
  bool enableMusic = true;
  bool enableWeather = true;
  bool _bleConnected = false;

  final Set<String> allowedApps = {
    'com.whatsapp',
    'com.whatsapp.w4b',
    'com.google.android.apps.messaging',
    'com.android.mms',
    'org.telegram.messenger',
  };

  void setBleConnected(bool connected) {
    if (_bleConnected == connected) return;
    _bleConnected = connected;
    if (connected) {
      _lastSongLine = null;
      _sendCurrentSong();
      _startWeatherLoops();
      if (enableNavigation) {
        _replayCurrentNavIfFresh();
      }
    } else {
      _stopWeatherLoops();
      _stopNavLoop(clearStep: false);
    }
  }

  void handleClusterNotificationEvent(Map<dynamic, dynamic> event) {
    final pkg = event['package'] as String? ?? '';
    if (pkg == 'media') {
      _currentTrackTitle = (event['title'] as String? ?? '').trim();
      _currentTrackArtist = (event['text'] as String? ?? '').trim();
      _isMusicPlaying = event['playing'] == true;
      _sendCurrentSong();
      return;
    }

    if (MapsNavigationParser.packages.contains(pkg)) {
      _onMapsNotification(event);
      return;
    }

    if (!enableCallsMessages) return;
    final category = event['category'] as String? ?? '';
    if (category == 'removed') return;
    if (category == 'call_ended') {
      _ringTimer?.cancel();
      return;
    }

    final isCall = category == 'call';
    final wanted = pkg == 'phone_state' ||
        (isCall && !_dialers.contains(pkg)) ||
        (!isCall && allowedApps.contains(pkg));
    if (!wanted) return;

    final title = (event['title'] as String? ?? '').trim();
    final text = (event['text'] as String? ?? '').trim();
    if (title.isEmpty) return;

    final key = '$pkg|$title|$text';
    final now = DateTime.now();
    _recentNotifs.removeWhere(
      (_, t) => now.difference(t) > const Duration(seconds: 30),
    );
    if (_recentNotifs.containsKey(key)) return;
    _recentNotifs[key] = now;

    if (pkg == 'phone_state') {
      _startRingLoop(title);
    } else if (isCall) {
      _bt.sendTvsFrame(TvsFrameParser.textFrame(TvsDataId.callerId, title));
    } else {
      final msg = text.isEmpty ? title : '$title: $text';
      _bt.sendTvsFrame(TvsFrameParser.textFrame(TvsDataId.sms, msg));
    }
  }

  void handleScooterFrame(TvsParsedFrame frame) {
    final code = TvsFrameParser.buttonCode(frame);
    final pressed = code != 0 && _lastButtonCode == 0;
    _lastButtonCode = code;
    if (!pressed || !enableMusic) return;
    final cmd = _buttonActions[code];
    if (cmd != null) {
      _bt.sendMediaCommand(cmd);
    }
  }

  void _startRingLoop(String caller) {
    _ringTimer?.cancel();
    _bt.sendTvsFrame(TvsFrameParser.textFrame(TvsDataId.callerId, caller));
    final started = DateTime.now();
    _ringTimer = Timer.periodic(const Duration(seconds: 2), (t) {
      if (DateTime.now().difference(started) > const Duration(seconds: 60)) {
        t.cancel();
        return;
      }
      _bt.sendTvsFrame(TvsFrameParser.textFrame(TvsDataId.callerId, caller));
    });
  }

  void _sendCurrentSong() {
    if (!enableMusic || !_bleConnected || !_isMusicPlaying) return;
    final t = _currentTrackTitle ?? '';
    final a = _currentTrackArtist ?? '';
    final line = a.isEmpty ? t : '$t - $a';
    if (line.isEmpty || line == _lastSongLine) return;
    _lastSongLine = line;
    _bt.sendTvsFrame(TvsFrameParser.textFrame(TvsDataId.message2, line));
  }

  void _onMapsNotification(Map<dynamic, dynamic> event) {
    if (!enableNavigation) return;
    if (event['category'] == 'removed') {
      _stopNavLoop();
      return;
    }
    final title = event['title'] as String? ?? '';
    final text = event['text'] as String? ?? '';
    final sub = event['subText'] as String? ?? '';
    final rawExtras = event['extras'] as Map<dynamic, dynamic>? ?? const {};
    final extras = <String>[];
    for (final entry in rawExtras.entries) {
      final k = '${entry.key}';
      final v = '${entry.value}'.trim();
      if (v.isEmpty ||
          k == 'android.title' ||
          k == 'android.text' ||
          k == 'android.subText') {
        continue;
      }
      extras.add(v);
    }
    final when = (event['when'] as num?)?.toInt() ?? 0;
    final countDown = event['countDown'] == true;

    final next = MapsNavigationParser.parse(
      title,
      text,
      [sub, ...extras].where((e) => e.isNotEmpty).join('\n'),
      arrival: countDown && when > 0
          ? DateTime.fromMillisecondsSinceEpoch(when)
          : null,
      iconArrowHint: event['arrowHint'] as String?,
    );
    if (next == null) return;

    _navSeenAt = DateTime.now();
    final changed = next != _activeNavStep;
    _activeNavStep = next;
    if (changed) {
      _sendNavStep();
    }
    _ensureNavTimer();
  }

  void _ensureNavTimer() {
    _navTimer ??= Timer.periodic(const Duration(milliseconds: 1500), (_) {
      if (_navSeenAt != null &&
          DateTime.now().difference(_navSeenAt!) > const Duration(minutes: 1)) {
        _stopNavLoop();
      } else {
        _sendNavStep();
      }
    });
  }

  void _replayCurrentNavIfFresh() {
    if (_activeNavStep == null || _navSeenAt == null) return;
    if (DateTime.now().difference(_navSeenAt!) > const Duration(minutes: 1)) {
      _activeNavStep = null;
      return;
    }
    _sendNavStep();
    _ensureNavTimer();
  }

  Future<void> _sendNavStep() async {
    final s = _activeNavStep;
    if (s == null || !_bleConnected || _sendingNav) return;
    _sendingNav = true;
    try {
      await _bt.sendTvsFrame(TvsFrameParser.navigationTextFrame(s.clusterText));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await _bt.sendTvsFrame(
        TvsFrameParser.navigationControlFrame(
          metresToTurn: s.metresToTurn,
          minutesLeft: s.minutesLeft ?? 0,
          metresLeft: s.metresLeft ?? s.metresToTurn,
          maneuver: s.maneuver,
          longText: s.clusterText.length > 17,
        ),
      );
    } finally {
      _sendingNav = false;
    }
  }

  void _stopNavLoop({bool clearStep = true}) {
    _navTimer?.cancel();
    _navTimer = null;
    if (clearStep) {
      _activeNavStep = null;
      _navSeenAt = null;
    }
  }

  void _startWeatherLoops() {
    if (!enableWeather) return;
    _stopWeatherLoops();
    Future.delayed(const Duration(seconds: 3), () {
      if (_bleConnected && enableWeather) {
        _refreshPlaceAndWeather();
      }
    });
    _weatherSendTimer =
        Timer.periodic(const Duration(seconds: 10), (_) => _pushWeather());
    _weatherRefreshTimer = Timer.periodic(
      const Duration(minutes: 2),
      (_) => _refreshPlaceAndWeather(),
    );
  }

  void _stopWeatherLoops() {
    _weatherSendTimer?.cancel();
    _weatherSendTimer = null;
    _weatherRefreshTimer?.cancel();
    _weatherRefreshTimer = null;
  }

  Future<void> _refreshPlaceAndWeather() async {
    if (!_bleConnected || !enableWeather) return;
    try {
      final pos = await _loc.getCurrentSample();
      final place = await _bt.getPlaceName(pos.lat, pos.lng);
      if (place != null && place.isNotEmpty) {
        _placeName = place;
      }

      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      try {
        final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
          'latitude': pos.lat.toStringAsFixed(2),
          'longitude': pos.lng.toStringAsFixed(2),
          'current': 'temperature_2m,weather_code,precipitation',
          'minutely_15': 'precipitation',
          'forecast_minutely_15': '4',
        });
        final resp = await (await client.getUrl(uri)).close();
        if (resp.statusCode == 200) {
          final body = await resp.transform(utf8.decoder).join();
          final json = jsonDecode(body) as Map<String, dynamic>;
          final current = json['current'] as Map<String, dynamic>;
          final temp = (current['temperature_2m'] as num).round();
          final code = (current['weather_code'] as num).toInt();
          final precipNow = (current['precipitation'] as num? ?? 0) > 0 || code >= 51;
          final next15 = (json['minutely_15']?['precipitation'] as List<dynamic>? ??
                  const [])
              .map((p) => (p as num?)?.toDouble() ?? 0.0)
              .toList();
          final rainMins = rainSoonMinutes(
            rainingNow: precipNow,
            next15min: next15,
          );
          final cond = rainMins != null ? 'Rain soon' : _weatherWord(code);
          _weatherText = '$cond $temp⁰ C';

          if (rainMins != null) {
            final last = _rainAlertedAt;
            if (last == null ||
                DateTime.now().difference(last) >= const Duration(hours: 1)) {
              _rainAlertedAt = DateTime.now();
              final text =
                  rainMins <= 0 ? 'Rain starting now' : 'Rain in $rainMins min';
              await _bt.sendTvsFrame(
                TvsFrameParser.textFrame(TvsDataId.sms, text),
              );
              await _notif.showInstantNotification(
                id: 4100,
                title: text,
                body: '$text at ${_placeName ?? 'your location'}. Ride safe.',
              );
            }
          }
        }
      } finally {
        client.close();
      }
      await _pushWeather();
    } catch (_) {}
  }

  Future<void> _pushWeather() async {
    if (!_bleConnected || !enableWeather) return;
    if (_placeName != null) {
      await _bt.sendTvsFrame(
        TvsFrameParser.textFrame(TvsDataId.currentLocation, _placeName!),
      );
    }
    await _bt.sendTvsFrame(
      TvsFrameParser.bytesFrame(
        TvsDataId.climateOrWeather,
        utf8.encode(_weatherText ?? '-'),
      ),
    );
  }

  static int? rainSoonMinutes({
    required bool rainingNow,
    required List<double> next15min,
  }) {
    if (rainingNow) return null;
    for (var i = 0; i < next15min.length; i++) {
      if (next15min[i] >= 0.2) return i * 15;
    }
    return null;
  }

  static String _weatherWord(int code) => switch (code) {
        0 => 'Clear',
        1 || 2 || 3 => 'Clouds',
        45 || 48 => 'Fog',
        >= 51 && <= 57 => 'Drizzle',
        >= 61 && <= 67 || >= 80 && <= 82 => 'Rain',
        >= 71 && <= 77 || 85 || 86 => 'Snow',
        >= 95 => 'Storm',
        _ => 'Clouds',
      };

  Future<bool> sendTestBanner() {
    return _bt.sendTvsFrame(
      TvsFrameParser.textFrame(TvsDataId.sms, 'Cockpit Linked!'),
    );
  }

  void dispose() {
    _ringTimer?.cancel();
    _navTimer?.cancel();
    _stopWeatherLoops();
  }
}
