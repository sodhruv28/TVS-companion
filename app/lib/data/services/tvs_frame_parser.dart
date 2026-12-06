import 'dart:typed_data';

class TvsDataId {
  static const int status10 = 0x10;
  static const int status11 = 0x11;
  static const int battery = 0x13;
  static const int callerId = 0x43;
  static const int navigationControl = 0x4E;
  static const int navigationData1 = 0x4F;
  static const int sms = 0x53;
  static const int helloAck = 0x54;
  static const int currentLocation = 0x5C;
  static const int climateOrWeather = 0x5D;
  static const int message2 = 0x63;
  static const int status7d = 0x7D;

  static const int startByte = 0x5A;
  static const int startByteAlt = 0x5B;
  static const int postfix = 0xFF;
  static const int phonePayloadXor = 0xEB;
}

class TvsParsedFrame {
  const TvsParsedFrame({
    required this.isTagged,
    required this.startByte,
    required this.dataId,
    required this.payload,
    required this.hexDump,
  });

  final bool isTagged;
  final int? startByte;
  final int? dataId;
  final List<int> payload;
  final String hexDump;

  String get label {
    switch (dataId) {
      case TvsDataId.status10:
        return 'STATUS_10';
      case TvsDataId.status11:
        return 'STATUS_11';
      case TvsDataId.battery:
        return 'BATTERY';
      case TvsDataId.helloAck:
        return 'HELLO_ACK';
      case TvsDataId.status7d:
        return 'STATUS_7D';
      default:
        return dataId != null
            ? 'ID_0x${dataId!.toRadixString(16).padLeft(2, '0')}'
            : 'RAW';
    }
  }
}

class TvsFrameParser {
  static TvsParsedFrame parse(List<int> bytes) {
    final hex =
        bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');
    final tagged = bytes.length >= 2 &&
        (bytes.first == TvsDataId.startByte ||
            bytes.first == TvsDataId.startByteAlt);
    if (!tagged) {
      return TvsParsedFrame(
        isTagged: false,
        startByte: null,
        dataId: null,
        payload: bytes,
        hexDump: hex,
      );
    }
    return TvsParsedFrame(
      isTagged: true,
      startByte: bytes[0],
      dataId: bytes[1],
      payload: bytes.length > 2 ? bytes.sublist(2) : const [],
      hexDump: hex,
    );
  }

  static int? batteryPercent(TvsParsedFrame f) {
    if (!f.isTagged) return null;
    int? raw;
    if (f.dataId == TvsDataId.battery && f.payload.isNotEmpty) {
      raw = f.payload[0];
    } else if (f.dataId == TvsDataId.status11 && f.payload.length > 4) {
      raw = f.payload[4];
    }
    if (raw == null || raw < 0 || raw > 100) return null;
    return raw;
  }

  /// Cluster Distance-To-Empty in km from 0x13 payload[1..2] (0.1 km units).
  static double? dteKm(TvsParsedFrame f) {
    if (!f.isTagged || f.dataId != TvsDataId.battery || f.payload.length < 3) {
      return null;
    }
    final dte = ((f.payload[1] << 8) | f.payload[2]) / 10.0;
    if (dte < 0 || dte > 300) return null;
    return dte;
  }

  /// Ignition state from 0x11 payload[3] (1 = ON, 0 = OFF).
  static bool? ignitionOn(TvsParsedFrame f) {
    if (!f.isTagged || f.dataId != TvsDataId.status11 || f.payload.length < 4) {
      return null;
    }
    if (f.payload[3] == 1) return true;
    if (f.payload[3] == 0) return false;
    return null;
  }

  /// Odometer from 0x10 payload[1..3] (24-bit big-endian in 0.1 km units).
  static double? odometerKm(TvsParsedFrame f) {
    if (!f.isTagged || f.dataId != TvsDataId.status10 || f.payload.length < 4) {
      return null;
    }
    final p = f.payload;
    final raw = ((p[1] << 16) | (p[2] << 8) | p[3]) / 10.0;
    if (raw <= 0 || raw > 250000.0) return null;
    return raw;
  }

  /// Handlebar joystick/button code from 0x10 payload[10] (lower 7 bits).
  /// 1=next, 2=previous, 3=volumeUp, 4=assistant, 5=toggle play/pause.
  static int buttonCode(TvsParsedFrame f) {
    if (!f.isTagged || f.dataId != TvsDataId.status10 || f.payload.length < 11) {
      return 0;
    }
    return f.payload[10] & 0x7f;
  }

  /// Builds a 20-byte phone -> scooter frame:
  /// [start, dataId, 17 payload bytes XORed with 0xEB, 0xFF].
  static Uint8List buildPhoneFrame(
    int dataId,
    List<int> payload, {
    int start = TvsDataId.startByteAlt,
  }) {
    final body = List<int>.filled(17, 0);
    for (var i = 0; i < payload.length && i < 17; i++) {
      body[i] = payload[i];
    }
    return Uint8List.fromList([
      start,
      dataId,
      ...body.map((b) => b ^ TvsDataId.phonePayloadXor),
      TvsDataId.postfix,
    ]);
  }

  static Uint8List bytesFrame(int dataId, List<int> bytes) =>
      buildPhoneFrame(dataId, bytes.length > 17 ? bytes.sublist(0, 17) : bytes);

  static Uint8List textFrame(int dataId, String text) =>
      buildPhoneFrame(dataId, _ascii(text, 17));

  static Uint8List navigationTextFrame(String text) =>
      textFrame(TvsDataId.navigationData1, text);

  static Uint8List navigationControlFrame({
    required int metresToTurn,
    required int minutesLeft,
    required int metresLeft,
    required int maneuver,
    required bool longText,
  }) {
    final d = metresToTurn.clamp(0, 0xFFFF);
    final t = minutesLeft.clamp(0, 0xFFFF);
    final r = metresLeft.clamp(0, 0xFFFFFF);
    return buildPhoneFrame(
      TvsDataId.navigationControl,
      [
        d >> 8,
        d & 0xff,
        t >> 8,
        t & 0xff,
        r >> 16,
        (r >> 8) & 0xff,
        r & 0xff,
        maneuver,
        longText ? 2 : 1,
      ],
      start: TvsDataId.startByte,
    );
  }

  static List<int> _ascii(String text, int max) {
    final out = <int>[];
    for (final r in text.runes) {
      if (out.length == max) break;
      out.add(r >= 32 && r < 127 ? r : 0x3f);
    }
    return out;
  }
}
