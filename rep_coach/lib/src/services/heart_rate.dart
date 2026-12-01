import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:universal_ble/universal_ble.dart';

import '../rust/api/health.dart';
import '../l10n/i18n.dart';

enum HrConnection { disconnected, scanning, connecting, connected, unavailable }

/// A heart-rate sensor found while scanning.
class HrDevice {
  const HrDevice({required this.id, required this.name, required this.rssi});
  final String id;
  final String name;
  final int rssi;
}

/// Live heart rate from a wearable.
abstract class HeartRateMonitor extends ChangeNotifier {
  HrConnection get connection;
  int? get bpm;
  String? get deviceName;

  /// Devices found by the latest [scan].
  List<HrDevice> get devices;

  Future<void> scan();
  Future<void> connect(HrDevice device);
  Future<void> disconnect();

  /// Called by the workout so simulated monitors can follow the effort.
  void setEffort(double effort) {}
}

/// Standard Bluetooth LE Heart Rate Profile (service 0x180D, measurement
/// 0x2A37): Polar, Garmin, Wahoo and Coros straps, and watches that
/// broadcast heart rate.
class BleHeartRateMonitor extends HeartRateMonitor {
  static const _service = '0000180d-0000-1000-8000-00805f9b34fb';
  static const _measurement = '00002a37-0000-1000-8000-00805f9b34fb';

  HrConnection _connection = HrConnection.disconnected;
  int? _bpm;
  String? _deviceName;
  String? _deviceId;
  final List<HrDevice> _devices = [];
  StreamSubscription<BleDevice>? _scanSub;
  StreamSubscription<Uint8List>? _valueSub;
  StreamSubscription<bool>? _stateSub;

  @override
  HrConnection get connection => _connection;
  @override
  int? get bpm => _bpm;
  @override
  String? get deviceName => _deviceName;
  @override
  List<HrDevice> get devices => List.unmodifiable(_devices);

  void _set(HrConnection c) {
    _connection = c;
    notifyListeners();
  }

  @override
  Future<void> scan() async {
    try {
      final state = await UniversalBle.getBluetoothAvailabilityState();
      if (state == AvailabilityState.unsupported) {
        _set(HrConnection.unavailable);
        return;
      }
      await UniversalBle.requestPermissions();
      _devices.clear();
      _set(HrConnection.scanning);
      await _scanSub?.cancel();
      _scanSub = UniversalBle.scanStream.listen((d) {
        final name = (d.name?.isNotEmpty ?? false)
            ? d.name!
            : t('Heart rate sensor');
        _devices.removeWhere((x) => x.id == d.deviceId);
        _devices.add(
          HrDevice(id: d.deviceId, name: name, rssi: d.rssi ?? -100),
        );
        _devices.sort((a, b) => b.rssi.compareTo(a.rssi));
        notifyListeners();
      });
      await UniversalBle.startScan(
        scanFilter: ScanFilter(withServices: [_service]),
      );
      await Future<void>.delayed(const Duration(seconds: 10));
      await UniversalBle.stopScan();
    } catch (_) {
      // Bluetooth off or permission denied.
    } finally {
      await _scanSub?.cancel();
      _scanSub = null;
      if (_connection == HrConnection.scanning) {
        _set(HrConnection.disconnected);
      }
    }
  }

  @override
  Future<void> connect(HrDevice device) async {
    await disconnect();
    _set(HrConnection.connecting);
    try {
      await UniversalBle.stopScan();
      await UniversalBle.connect(
        device.id,
        timeout: const Duration(seconds: 15),
      );
      _deviceId = device.id;
      _deviceName = device.name;
      _stateSub = UniversalBle.connectionStream(device.id).listen((connected) {
        if (!connected) {
          _bpm = null;
          _set(HrConnection.disconnected);
        }
      });
      await UniversalBle.discoverServices(device.id);
      _valueSub =
          UniversalBle.characteristicValueStream(
            device.id,
            _measurement,
            serviceId: _service,
          ).listen((data) {
            final reading = parseHeartRateMeasurement(data: data);
            if (reading == null || reading.bpm == 0) return;
            _bpm = reading.bpm;
            notifyListeners();
          });
      await UniversalBle.subscribeNotifications(
        device.id,
        _service,
        _measurement,
      );
      _set(HrConnection.connected);
    } catch (_) {
      await disconnect();
    }
  }

  @override
  Future<void> disconnect() async {
    await _valueSub?.cancel();
    await _stateSub?.cancel();
    _valueSub = null;
    _stateSub = null;
    final id = _deviceId;
    _deviceId = null;
    if (id != null) {
      try {
        await UniversalBle.disconnect(id);
      } catch (_) {}
    }
    _bpm = null;
    _deviceName = null;
    _set(HrConnection.disconnected);
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    disconnect();
    super.dispose();
  }
}

/// A believable heart rate that rises with effort. Used in demo mode and for
/// trying the heart-rate features without a sensor.
class SimulatedHeartRateMonitor extends HeartRateMonitor {
  SimulatedHeartRateMonitor({
    this.resting = 68,
    this.tick = const Duration(seconds: 1),
  });

  final int resting;
  final Duration tick;
  double _current = 0;
  double _effort = 0;
  Timer? _timer;
  bool _on = false;
  final _random = math.Random(42);

  @override
  HrConnection get connection =>
      _on ? HrConnection.connected : HrConnection.disconnected;
  @override
  int? get bpm => _on ? _current.round() : null;
  @override
  String? get deviceName => _on ? t('Simulated sensor') : null;
  @override
  List<HrDevice> get devices => [
    HrDevice(id: 'sim', name: t('Simulated sensor'), rssi: -40),
  ];

  @override
  Future<void> scan() async => notifyListeners();

  @override
  Future<void> connect(HrDevice device) async {
    _on = true;
    _current = resting.toDouble();
    _timer?.cancel();
    _timer = Timer.periodic(tick, (_) => step());
    notifyListeners();
  }

  /// Advances the simulation by one tick (public for tests).
  @visibleForTesting
  void step() {
    final target = resting + _effort.clamp(0, 1) * 95;
    _current += (target - _current) * 0.12 + (_random.nextDouble() - 0.5) * 2;
    notifyListeners();
  }

  @override
  void setEffort(double effort) => _effort = effort;

  @override
  Future<void> disconnect() async {
    _timer?.cancel();
    _on = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
