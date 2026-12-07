import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iqube_companion/core/geo_utils.dart';
import 'package:iqube_companion/data/services/bluetooth_service.dart';
import 'package:iqube_companion/data/services/cluster_relay_service.dart';
import 'package:iqube_companion/data/services/location_service.dart';
import 'package:iqube_companion/data/services/maps_navigation_parser.dart';
import 'package:iqube_companion/data/services/notification_service.dart';
import 'package:iqube_companion/data/services/tvs_frame_parser.dart';

class _SpyBluetoothService extends ScooterBluetoothService {
  final List<List<int>> sentFrames = [];
  final List<String> mediaCommands = [];

  @override
  Future<bool> sendTvsFrame(List<int> bytes) async {
    sentFrames.add(bytes);
    return true;
  }

  @override
  Future<void> sendMediaCommand(String command) async {
    mediaCommands.add(command);
  }
}

class _FakeLocationService extends LocationService {
  @override
  Future<GpsSample> getCurrentSample() async => GpsSample(
        lat: 12.9716,
        lng: 77.5946,
        speedKmh: 0,
        accuracyMeters: 5.0,
        timestamp: DateTime.utc(2026, 12, 6, 12, 0),
      );
}

class _SpyNotificationService extends NotificationService {
  @override
  Future<void> showInstantNotification({
    required int id,
    required String title,
    required String body,
  }) async {}
}

TvsParsedFrame _status10WithButton(int buttonCode) {
  final bytes = Uint8List(20);
  bytes[0] = TvsDataId.startByteAlt;
  bytes[1] = TvsDataId.status10;
  bytes[12] = buttonCode; // payload[10]
  return TvsFrameParser.parse(bytes);
}

void main() {
  late _SpyBluetoothService bt;
  late ClusterRelayService relay;

  setUp(() {
    bt = _SpyBluetoothService();
    relay = ClusterRelayService(
      bt,
      _FakeLocationService(),
      _SpyNotificationService(),
    );
    relay.enableWeather = false; // prevent timer background HTTP in unit test
  });

  tearDown(() {
    relay.dispose();
  });

  test('Relays WhatsApp messages once and deduplicates identical notification', () {
    final event = {
      'package': 'com.whatsapp',
      'category': 'msg',
      'title': 'Alice',
      'text': 'Reach safely!',
    };
    relay.handleClusterNotificationEvent(event);
    relay.handleClusterNotificationEvent(event);
    expect(bt.sentFrames.length, 1);
    expect(bt.sentFrames.first[1], TvsDataId.sms);
  });

  test('Debounces handlebar joystick edge presses into single media commands', () {
    relay.handleScooterFrame(_status10WithButton(0));
    relay.handleScooterFrame(_status10WithButton(1)); // press -> next
    relay.handleScooterFrame(_status10WithButton(1)); // held -> ignored
    relay.handleScooterFrame(_status10WithButton(0)); // release
    relay.handleScooterFrame(_status10WithButton(5)); // press -> toggle

    expect(bt.mediaCommands, ['next', 'toggle']);
  });

  test('Sends track metadata only when BLE connected, playing, and changed', () {
    relay.handleClusterNotificationEvent({
      'package': 'media',
      'title': 'Bohemian Rhapsody',
      'text': 'Queen',
      'playing': true,
    });
    expect(bt.sentFrames, isEmpty); // not connected yet

    relay.setBleConnected(true);
    expect(bt.sentFrames.length, 1);
    expect(bt.sentFrames.first[1], TvsDataId.message2);

    // Duplicate same track update should not spam GATT queue
    relay.handleClusterNotificationEvent({
      'package': 'media',
      'title': 'Bohemian Rhapsody',
      'text': 'Queen',
      'playing': true,
    });
    expect(bt.sentFrames.length, 1);
  });

  test('rainSoonMinutes detects imminent precipitation only when not already raining', () {
    expect(
      ClusterRelayService.rainSoonMinutes(
        rainingNow: true,
        next15min: const [0.5, 0.8],
      ),
      isNull,
    );
    expect(
      ClusterRelayService.rainSoonMinutes(
        rainingNow: false,
        next15min: const [0.0, 0.3, 0.0],
      ),
      15,
    );
  });

  test('Replays active Google Maps step with arrowHint when BLE connects', () async {
    relay.handleClusterNotificationEvent({
      'package': 'com.google.android.apps.maps',
      'title': '300 m',
      'text': 'Outer Ring Rd',
      'subText': '6 min (2.0 km)',
      'arrowHint': 'left',
    });
    expect(bt.sentFrames, isEmpty);

    relay.setBleConnected(true);
    await Future<void>.delayed(const Duration(milliseconds: 700));

    final navText = bt.sentFrames.where((f) => f[1] == TvsDataId.navigationData1);
    final navCtrl = bt.sentFrames.where((f) => f[1] == TvsDataId.navigationControl);
    expect(navText.length, 1);
    expect(navCtrl.length, 1);
    // maneuver byte sits at index 2 + 7 = 9, XORed with 0xEB
    expect(
      navCtrl.first[9] ^ TvsDataId.phonePayloadXor,
      MapsNavigationParser.clusterArrow(0),
    );
  });
}
