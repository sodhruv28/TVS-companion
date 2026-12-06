import 'package:flutter_test/flutter_test.dart';
import 'package:iqube_companion/data/services/charge_estimator.dart';
import 'package:iqube_companion/data/services/maps_navigation_parser.dart';
import 'package:iqube_companion/data/services/tvs_frame_parser.dart';

void main() {
  test('Decodes TVS 0x13 battery % and DTE km', () {
    // 54% (0x36), 57.0 km DTE (0x023a = 570 -> 57.0 km)
    final f = TvsFrameParser.parse([0x5A, 0x13, 0x36, 0x02, 0x3A, 0xFF]);
    expect(TvsFrameParser.batteryPercent(f), 54);
    expect(TvsFrameParser.dteKm(f), 57.0);
  });

  test('Decodes TVS 0x11 ignition and fallback battery %', () {
    final onFrame = TvsFrameParser.parse(
      [0x5A, 0x11, 0x00, 0x00, 0x00, 0x01, 0x36, 0xFF],
    );
    expect(TvsFrameParser.ignitionOn(onFrame), isTrue);
    expect(TvsFrameParser.batteryPercent(onFrame), 54);

    final offFrame = TvsFrameParser.parse(
      [0x5A, 0x11, 0x00, 0x00, 0x00, 0x00, 0x36, 0xFF],
    );
    expect(TvsFrameParser.ignitionOn(offFrame), isFalse);
  });

  test('Decodes 24-bit 0x10 odometer ignoring status flag byte 0', () {
    final valid = TvsFrameParser.parse(
      [0x5A, 0x10, 0x00, 0x01, 0x8A, 0xA4, 0xFF],
    );
    expect(TvsFrameParser.odometerKm(valid), 10102.8);

    final realCapture = TvsFrameParser.parse(
      [0x5A, 0x10, 0x09, 0x03, 0xAD, 0x30, 0xFF],
    );
    expect(TvsFrameParser.odometerKm(realCapture), 24094.4);
  });

  test('Extracts handlebar button codes from 0x10 payload[10]', () {
    final nextBtn = TvsFrameParser.parse([
      0x5A,
      0x10,
      0x00,
      0x03,
      0xAD,
      0x30,
      0,
      0,
      0,
      0,
      0,
      0,
      0x81, // 0x01 with ignition-off 0x80 bit masked out
      0xFF,
    ]);
    expect(TvsFrameParser.buttonCode(nextBtn), 1);
  });

  test('Builds 20-byte XORed cluster frames cleanly', () {
    final sms = TvsFrameParser.textFrame(TvsDataId.sms, 'Hello');
    expect(sms.length, 20);
    expect(sms.first, TvsDataId.startByteAlt);
    expect(sms[1], TvsDataId.sms);
    expect(sms.last, TvsDataId.postfix);
    expect(sms[2], 'H'.codeUnitAt(0) ^ TvsDataId.phonePayloadXor);

    final nav = TvsFrameParser.navigationControlFrame(
      metresToTurn: 200,
      minutesLeft: 12,
      metresLeft: 3400,
      maneuver: 0,
      longText: false,
    );
    expect(nav.length, 20);
    expect(nav[0], TvsDataId.startByte);
    expect(nav[1], TvsDataId.navigationControl);
  });

  test('Parses Google Maps notification into TVS turn-by-turn step', () {
    final step = MapsNavigationParser.parse(
      '200 m',
      'Turn left onto MG Road',
      '14 min · 3.8 km · 8:20 PM ETA',
    );
    expect(step, isNotNull);
    expect(step!.metresToTurn, 200);
    expect(step.clusterText, 'MG Road');
    expect(step.maneuver, 0); // left arrow
    expect(step.minutesLeft, 14);
    expect(step.metresLeft, 3800);
  });

  test('Computes live charging rate and ETA to 80% / 100%', () {
    final tracker = LiveChargeRateTracker();
    final t0 = DateTime(2026, 12, 6, 19, 0);
    tracker.addSample(40, t0, ignitionOn: false);
    tracker.addSample(50, t0.add(const Duration(minutes: 30)), ignitionOn: false);
    tracker.addSample(60, t0.add(const Duration(minutes: 60)), ignitionOn: false);

    final snap = tracker.snapshot(60);
    expect(snap.ratePctPerHour, closeTo(20.0, 0.5));
    expect(snap.etaTo80.inMinutes, 60); // 20% at 20%/hr = 60m
    expect(snap.etaTo100.inMinutes, 180); // 60m to 80% + 120m (10%/hr) to 100%
  });
}
