import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

/// Connects to Bluetooth Low Energy (BLE) Laser Distance Meters (e.g., Leica DISTO / Bosch GLM).
/// Safely guards unsupported desktop platforms (Windows 10) while keeping manual/simulated input available.
class BleLaserService {
  BluetoothDevice? _connectedDevice;
  StreamSubscription<List<int>>? _notifySub;
  final _distanceController = StreamController<double>.broadcast();

  Stream<double> get distanceStream => _distanceController.stream;
  bool get isConnected => _connectedDevice != null;
  String? get deviceName => _connectedDevice?.platformName;

  bool get isBleSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  static final Guid distoServiceUuid =
      Guid('3ab10100-f831-4395-b29d-570977d5bf94');
  static final Guid distoDistanceCharUuid =
      Guid('3ab10101-f831-4395-b29d-570977d5bf94');

  Future<List<ScanResult>> scanForLasers({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (!isBleSupported) return [];
    final results = <ScanResult>[];
    final sub = FlutterBluePlus.scanResults.listen((list) {
      for (final r in list) {
        final name = r.device.platformName.toLowerCase();
        if (name.contains('disto') ||
            name.contains('bosch') ||
            name.contains('glm') ||
            name.contains('laser')) {
          if (!results.any((e) => e.device.remoteId == r.device.remoteId)) {
            results.add(r);
          }
        }
      }
    });

    await FlutterBluePlus.startScan(timeout: timeout);
    await Future.delayed(timeout);
    await FlutterBluePlus.stopScan();
    await sub.cancel();
    return results;
  }

  Future<bool> connect(BluetoothDevice device) async {
    if (!isBleSupported) return false;
    try {
      await device.connect(autoConnect: false);
      _connectedDevice = device;
      final services = await device.discoverServices();
      for (final service in services) {
        for (final c in service.characteristics) {
          if (c.uuid == distoDistanceCharUuid || c.properties.notify) {
            await c.setNotifyValue(true);
            _notifySub = c.onValueReceived.listen(_parseLaserBytes);
            return true;
          }
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _parseLaserBytes(List<int> bytes) {
    if (bytes.length >= 4) {
      final data = ByteData.sublistView(Uint8List.fromList(bytes));
      final meters = data.getFloat32(0, Endian.little);
      if (meters > 0.01 && meters < 300.0) {
        _distanceController.add(meters);
      }
    }
  }

  void emitSimulatedLaserReading(double meters) {
    _distanceController.add(meters);
  }

  Future<void> disconnect() async {
    await _notifySub?.cancel();
    if (isBleSupported) {
      await _connectedDevice?.disconnect();
    }
    _connectedDevice = null;
  }

  void dispose() {
    _notifySub?.cancel();
    _distanceController.close();
  }
}
