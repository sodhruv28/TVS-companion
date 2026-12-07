import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

class BluetoothDeviceInfo {
  const BluetoothDeviceInfo({
    required this.name,
    required this.address,
    required this.type,
    required this.isConnected,
  });

  final String name;
  final String address;
  final String type;
  final bool isConnected;

  factory BluetoothDeviceInfo.fromMap(Map<dynamic, dynamic> map) {
    return BluetoothDeviceInfo(
      name: (map['name'] as String?) ?? 'Unknown Device',
      address: (map['address'] as String?) ?? '',
      type: (map['type'] as String?) ?? 'Classic',
      isConnected: (map['isConnected'] as bool?) ?? false,
    );
  }
}

class BleScanItem {
  const BleScanItem({
    required this.name,
    required this.address,
    required this.rssi,
    this.isIqube = false,
  });

  final String name;
  final String address;
  final int rssi;
  final bool isIqube;
}

class GattServiceInfo {
  const GattServiceInfo({
    required this.uuid,
    required this.characteristics,
  });

  final String uuid;
  final List<String> characteristics;
}

class GattInspectionResult {
  const GattInspectionResult({
    required this.batteryLevel,
    required this.services,
  });

  final int? batteryLevel;
  final List<GattServiceInfo> services;
}

class ScooterBtEvent {
  const ScooterBtEvent({
    required this.type,
    this.address,
    this.name,
    this.rssi,
    this.isIqube = false,
    this.enabled,
    this.bleState,
    this.error,
    this.bytes,
  });

  final String type; // connected, disconnected, scan_result, adapter_state, ble_link, ble_frame
  final String? address;
  final String? name;
  final int? rssi;
  final bool isIqube;
  final bool? enabled;
  final String? bleState; // connecting, connected, disconnected
  final String? error;
  final List<int>? bytes;
}

class ScooterBluetoothService {
  static const _method = MethodChannel('com.iqube.iqube_companion/bluetooth');
  static const _events =
      EventChannel('com.iqube.iqube_companion/bluetooth_events');
  static const _clusterNotifEvents =
      EventChannel('com.iqube.iqube_companion/cluster_notifications');

  Stream<ScooterBtEvent>? _eventStream;
  Stream<Map<dynamic, dynamic>>? _clusterNotifStream;

  Stream<ScooterBtEvent> get events {
    if (!Platform.isAndroid) {
      return const Stream.empty();
    }
    _eventStream ??= _events.receiveBroadcastStream().map((raw) {
      final m = raw as Map<dynamic, dynamic>;
      final rawBytes = m['bytes'] as List<dynamic>?;
      return ScooterBtEvent(
        type: m['type'] as String? ?? '',
        address: m['address'] as String?,
        name: m['name'] as String?,
        rssi: (m['rssi'] as num?)?.toInt(),
        isIqube: m['isIqube'] == true,
        enabled: m['enabled'] as bool?,
        bleState: m['state'] as String?,
        error: m['error'] as String?,
        bytes: rawBytes?.map((e) => (e as num).toInt()).toList(),
      );
    }).asBroadcastStream();
    return _eventStream!;
  }

  Stream<Map<dynamic, dynamic>> get clusterNotificationEvents {
    if (!Platform.isAndroid) return const Stream.empty();
    _clusterNotifStream ??= _clusterNotifEvents
        .receiveBroadcastStream()
        .where((e) => e is Map)
        .cast<Map<dynamic, dynamic>>()
        .asBroadcastStream();
    return _clusterNotifStream!;
  }

  Future<bool> hasPhonePermissions() async {
    if (!Platform.isAndroid) return false;
    return await _method.invokeMethod<bool>('hasPhonePermissions') ?? false;
  }

  Future<bool> requestPhonePermissions() async {
    if (!Platform.isAndroid) return false;
    return await _method.invokeMethod<bool>('requestPhonePermissions') ?? false;
  }

  Future<bool> isNotificationAccessEnabled() async {
    if (!Platform.isAndroid) return false;
    return await _method.invokeMethod<bool>('isNotificationAccessEnabled') ??
        false;
  }

  Future<void> openNotificationAccessSettings() async {
    if (!Platform.isAndroid) return;
    await _method.invokeMethod<void>('openNotificationAccessSettings');
  }

  Future<bool> sendTvsFrame(List<int> bytes) async {
    if (!Platform.isAndroid) return false;
    return await _method.invokeMethod<bool>('sendTvsFrame', {'bytes': bytes}) ??
        false;
  }

  Future<void> sendMediaCommand(String command) async {
    if (!Platform.isAndroid) return;
    await _method
        .invokeMethod<void>('sendMediaCommand', {'command': command});
  }

  Future<String?> getPlaceName(double lat, double lon) async {
    if (!Platform.isAndroid) return null;
    return _method.invokeMethod<String>('getPlaceName', {
      'lat': lat,
      'lon': lon,
    });
  }

  Future<void> setBackgroundBleService(bool enabled) async {
    if (!Platform.isAndroid) return;
    await _method.invokeMethod<void>(
      'setBackgroundBleService',
      {'enabled': enabled},
    );
  }

  Future<void> updateBackgroundStatus(String text) async {
    if (!Platform.isAndroid) return;
    await _method.invokeMethod<void>('updateBackgroundStatus', {'text': text});
  }

  Future<void> replayActiveNavigation() async {
    if (!Platform.isAndroid) return;
    await _method.invokeMethod<void>('replayActiveNavigation');
  }

  Future<bool> associateIqubeCompanion(String? address) async {
    if (!Platform.isAndroid) return false;
    return await _method.invokeMethod<bool>(
          'associateIqubeCompanion',
          {'address': address},
        ) ??
        false;
  }

  Future<bool> hasPermissions() async {
    if (!Platform.isAndroid) return false;
    return await _method.invokeMethod<bool>('hasBluetoothPermissions') ?? false;
  }

  Future<bool> requestPermissions() async {
    if (!Platform.isAndroid) return false;
    return await _method.invokeMethod<bool>('requestBluetoothPermissions') ??
        false;
  }

  Future<bool> isBluetoothEnabled() async {
    if (!Platform.isAndroid) return false;
    return await _method.invokeMethod<bool>('isBluetoothEnabled') ?? false;
  }

  Future<void> openBluetoothSettings() async {
    if (!Platform.isAndroid) return;
    await _method.invokeMethod<void>('openBluetoothSettings');
  }

  Future<List<BluetoothDeviceInfo>> getBondedDevices() async {
    if (!Platform.isAndroid) return const [];
    final raw = await _method.invokeMethod<List<dynamic>>('getBondedDevices');
    if (raw == null) return const [];
    return raw
        .map((e) => BluetoothDeviceInfo.fromMap(e as Map<dynamic, dynamic>))
        .toList();
  }

  Future<void> startBleScan() async {
    if (!Platform.isAndroid) return;
    await _method.invokeMethod<void>('startBleScan');
  }

  Future<void> stopBleScan() async {
    if (!Platform.isAndroid) return;
    await _method.invokeMethod<void>('stopBleScan');
  }

  Future<void> connectTvsBle(String address) async {
    if (!Platform.isAndroid) return;
    await _method.invokeMethod<void>('connectTvsBle', {'address': address});
  }

  Future<void> disconnectTvsBle() async {
    if (!Platform.isAndroid) return;
    await _method.invokeMethod<void>('disconnectTvsBle');
  }

  Future<void> setTargetScooter({
    required String? address,
    required String? name,
    required bool notifyOnConnect,
  }) async {
    if (!Platform.isAndroid) return;
    await _method.invokeMethod<void>('setTargetScooter', {
      'address': address,
      'name': name,
      'notifyOnConnect': notifyOnConnect,
    });
  }

  Future<GattInspectionResult> inspectGattServices(String address) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Bluetooth GATT is Android-only');
    }
    final raw = await _method.invokeMethod<Map<dynamic, dynamic>>(
      'inspectGattServices',
      {'address': address},
    );
    final map = raw ?? const {};
    final rawServices = (map['services'] as List<dynamic>? ?? const []);
    return GattInspectionResult(
      batteryLevel: (map['batteryLevel'] as num?)?.toInt(),
      services: rawServices.map((s) {
        final sm = s as Map<dynamic, dynamic>;
        return GattServiceInfo(
          uuid: sm['uuid'] as String? ?? '',
          characteristics: (sm['characteristics'] as List<dynamic>? ?? const [])
              .map((c) => c.toString())
              .toList(),
        );
      }).toList(),
    );
  }
}
