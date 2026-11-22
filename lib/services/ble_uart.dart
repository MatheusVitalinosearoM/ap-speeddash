import 'dart:async';
import 'dart:convert';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

/// Device shown in the "Adicionar dispositivo" list (Classic or BLE).
class DashDevice {
  final String displayName;
  final String address; // MAC (Classic/Android) or BLE remote id (iOS gives a UUID)
  const DashDevice(this.displayName, this.address);
}

/// BLE link to the ESP32 through the Nordic UART Service (NUS), used on iPhone:
/// iOS does not allow Bluetooth Classic serial (SPP) without Apple MFi hardware.
/// The text protocol is the same as on Classic: lines ending in '\n'.
class BleUart {
  static final Guid nusService = Guid('6E400001-B5A3-F393-E0A9-E50E24DCCA9E');
  static final Guid nusRx = Guid('6E400002-B5A3-F393-E0A9-E50E24DCCA9E'); // phone writes
  static final Guid nusTx = Guid('6E400003-B5A3-F393-E0A9-E50E24DCCA9E'); // ESP32 notifies

  BluetoothDevice? _device;
  BluetoothCharacteristic? _rx;
  StreamSubscription<List<int>>? _notifySub;
  StreamSubscription<BluetoothConnectionState>? _stateSub;
  final _lines = StreamController<String>.broadcast();
  final List<int> _pending = [];

  /// Complete lines received from the ESP32.
  Stream<String> get lines => _lines.stream;

  /// Called once when the link drops (not when [disconnect] is called).
  void Function(String reason)? onDropped;

  bool get isConnected => _device?.isConnected ?? false;

  static Future<bool> get isSupported => FlutterBluePlus.isSupported;

  /// Wait (briefly) for the Bluetooth adapter to report "on". iOS shows its own
  /// permission prompt the first time the app uses Bluetooth.
  static Future<bool> adapterOn() async {
    final s = await FlutterBluePlus.adapterState
        .where((s) => s != BluetoothAdapterState.unknown)
        .first
        .timeout(const Duration(seconds: 5), onTimeout: () => BluetoothAdapterState.unknown);
    return s == BluetoothAdapterState.on;
  }

  /// Scan for devices advertising the UART service (the ESP32-FT).
  static Future<List<DashDevice>> scan({Duration timeout = const Duration(seconds: 8)}) async {
    final found = <String, DashDevice>{};
    final sub = FlutterBluePlus.onScanResults.listen((results) {
      for (final r in results) {
        final name = r.device.advName.isNotEmpty
            ? r.device.advName
            : (r.advertisementData.advName.isNotEmpty ? r.advertisementData.advName : 'ESP32-FT');
        found[r.device.remoteId.str] = DashDevice(name, r.device.remoteId.str);
      }
    });
    try {
      await FlutterBluePlus.startScan(withServices: [nusService], timeout: timeout);
      await FlutterBluePlus.isScanning.where((s) => s == false).first;
    } finally {
      await sub.cancel();
    }
    return found.values.toList();
  }

  Future<void> connect(String remoteId) async {
    final device = BluetoothDevice.fromId(remoteId);
    await device.connect(license: License.nonprofit, timeout: const Duration(seconds: 15));
    _device = device;

    final services = await device.discoverServices();
    final nus = services.where((s) => s.uuid == nusService).firstOrNull;
    if (nus == null) {
      await device.disconnect();
      throw StateError('Serviço UART não encontrado no dispositivo');
    }
    _rx = nus.characteristics.where((c) => c.uuid == nusRx).firstOrNull;
    final tx = nus.characteristics.where((c) => c.uuid == nusTx).firstOrNull;
    if (_rx == null || tx == null) {
      await device.disconnect();
      throw StateError('Características UART não encontradas');
    }

    _notifySub = tx.onValueReceived.listen(_onBytes);
    device.cancelWhenDisconnected(_notifySub!);
    await tx.setNotifyValue(true);

    _stateSub = device.connectionState.listen((s) {
      if (s == BluetoothConnectionState.disconnected && _device != null) {
        _cleanup();
        onDropped?.call('Dash desconectada (BLE).');
      }
    });
  }

  void _onBytes(List<int> data) {
    // Notifications can split or join lines: reassemble on '\n'.
    for (final b in data) {
      if (b == 0x0A) {
        var line = utf8.decode(_pending, allowMalformed: true);
        if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
        _pending.clear();
        if (line.isNotEmpty) _lines.add(line);
      } else if (_pending.length < 1024) {
        _pending.add(b);
      }
    }
  }

  /// Send one line; split into chunks that fit the negotiated MTU.
  Future<void> writeLine(String line) async {
    final rx = _rx, dev = _device;
    if (rx == null || dev == null) throw StateError('BLE não conectado');
    final bytes = utf8.encode('$line\n');
    final chunk = (dev.mtuNow - 3).clamp(20, 244);
    for (var i = 0; i < bytes.length; i += chunk) {
      final end = (i + chunk < bytes.length) ? i + chunk : bytes.length;
      await rx.write(bytes.sublist(i, end), withoutResponse: false);
    }
  }

  Future<void> disconnect() async {
    final dev = _device;
    _cleanup();
    if (dev != null) {
      try {
        await dev.disconnect();
      } catch (_) {}
    }
  }

  void _cleanup() {
    _notifySub?.cancel();
    _stateSub?.cancel();
    _notifySub = null;
    _stateSub = null;
    _rx = null;
    _device = null;
    _pending.clear();
  }
}
