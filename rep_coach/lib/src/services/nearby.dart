import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:universal_ble/universal_ble.dart';

import 'crew.dart';
import '../l10n/i18n.dart';

/// Phone-to-phone crew sync over Bluetooth Low Energy. No internet, no
/// accounts: when two people open "Nearby", their phones find each other,
/// swap crew cards, recent workouts and challenge scores, and disconnect.
///
/// Every phone is both a GATT server (advertising the RepUp service) and a
/// client (scanning for it). A client pulls the server's bundle page by page
/// and pushes its own bundle in frames, so one connection syncs both ways.
abstract final class NearbyProtocol {
  static const service = '6f1d0001-8c2b-4f5e-9a3d-726570757000';

  /// Client writes `[0x01][page u16][page size u16]` to choose a page.
  static const control = '6f1d0002-8c2b-4f5e-9a3d-726570757000';

  /// Client reads the chosen page: `[total length u32][bytes]`.
  static const data = '6f1d0003-8c2b-4f5e-9a3d-726570757000';

  /// Client writes its bundle: `[offset u32][total length u32][bytes]`.
  static const inbox = '6f1d0004-8c2b-4f5e-9a3d-726570757000';

  static const version = 1;
  static const maxBundle = 256 * 1024;
  static const pageHeader = 4;
  static const frameHeader = 8;

  static Uint8List encodeBundle(List<Map<String, Object?>> payloads) =>
      Uint8List.fromList(
        gzip.encode(utf8.encode(jsonEncode({'v': version, 'items': payloads}))),
      );

  /// The payloads in a bundle; throws [FormatException] on bad data.
  static List<Map<String, Object?>> decodeBundle(Uint8List bytes) {
    if (bytes.length > maxBundle) throw const FormatException('bundle too big');
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(gzip.decode(bytes)));
    } catch (_) {
      throw const FormatException('not a RepUp bundle');
    }
    if (json is! Map || json['items'] is! List) {
      throw const FormatException('not a RepUp bundle');
    }
    return (json['items'] as List)
        .whereType<Map<String, Object?>>()
        .where((m) => m['t'] is String)
        .toList();
  }

  static Uint8List pageRequest(int index, int pageSize) {
    final b = ByteData(5)
      ..setUint8(0, 1)
      ..setUint16(1, index)
      ..setUint16(3, pageSize);
    return b.buffer.asUint8List();
  }

  static (int, int)? parsePageRequest(Uint8List value) {
    if (value.length != 5 || value[0] != 1) return null;
    final b = ByteData.sublistView(value);
    final size = b.getUint16(3);
    if (size < 8) return null;
    return (b.getUint16(1), size);
  }

  /// Page [index] of [bundle], [pageSize] bytes long including the header.
  static Uint8List page(Uint8List bundle, int index, int pageSize) {
    final body = pageSize - pageHeader;
    final start = min(index * body, bundle.length);
    final end = min(start + body, bundle.length);
    final out = Uint8List(pageHeader + end - start);
    ByteData.sublistView(out).setUint32(0, bundle.length);
    out.setRange(pageHeader, out.length, bundle, start);
    return out;
  }

  /// [bundle] split into inbox frames of at most [frameSize] bytes.
  static List<Uint8List> inboxFrames(Uint8List bundle, int frameSize) {
    final body = frameSize - frameHeader;
    if (body <= 0) throw ArgumentError.value(frameSize, 'frameSize');
    final frames = <Uint8List>[];
    for (
      var offset = 0;
      offset < bundle.length || frames.isEmpty;
      offset += body
    ) {
      final end = min(offset + body, bundle.length);
      final f = Uint8List(frameHeader + end - offset);
      ByteData.sublistView(f)
        ..setUint32(0, offset)
        ..setUint32(4, bundle.length);
      f.setRange(frameHeader, f.length, bundle, offset);
      frames.add(f);
      if (bundle.isEmpty) break;
    }
    return frames;
  }
}

/// Reassembles inbox frames from one client.
class InboxAssembler {
  Uint8List? _buffer;
  final _ranges = <int, int>{};

  /// Adds a frame; returns the complete bundle once every byte has arrived.
  Uint8List? add(Uint8List frame) {
    if (frame.length < NearbyProtocol.frameHeader) return null;
    final b = ByteData.sublistView(frame);
    final offset = b.getUint32(0);
    final total = b.getUint32(4);
    if (total > NearbyProtocol.maxBundle) return null;
    final body = frame.length - NearbyProtocol.frameHeader;
    if (offset + body > total) return null;
    if (_buffer == null || _buffer!.length != total) {
      _buffer = Uint8List(total);
      _ranges.clear();
    }
    _buffer!.setRange(offset, offset + body, frame, NearbyProtocol.frameHeader);
    _ranges[offset] = body;
    final received = _ranges.values.fold(0, (s, v) => s + v);
    if (received < total) return null;
    final done = _buffer!;
    _buffer = null;
    _ranges.clear();
    return done;
  }
}

/// Server side of a phone: answers GATT reads and writes from clients.
abstract class NearbyServer {
  Uint8List? onRead(String clientId, String characteristic);
  bool onWrite(String clientId, String characteristic, Uint8List value);
}

/// A client connection to another phone.
abstract class NearbyLink {
  /// Largest value for one write, in bytes.
  int get maxWrite;

  /// Largest value one read returns without long reads, in bytes.
  int get maxRead;

  Future<void> write(String characteristic, Uint8List value);
  Future<Uint8List> read(String characteristic);
  Future<void> close();
}

/// The radio: advertising/serving and scanning/connecting.
abstract class NearbyRadio {
  Future<void> startServing(NearbyServer server);
  Future<void> stopServing();
  Future<void> startScanning(void Function(String peerId) onPeer);
  Future<void> stopScanning();
  Future<NearbyLink> connect(String peerId);
}

enum NearbyState { off, starting, searching, bluetoothOff, unsupported, failed }

/// Someone this phone synced with during the current session.
class NearbyFriend {
  NearbyFriend({required this.memberId, required this.name, required this.at});
  final String memberId;
  String name;
  DateTime at;
}

/// Finds RepUp phones nearby and syncs crews with them.
class NearbySync extends ChangeNotifier implements NearbyServer {
  NearbySync({
    required this.radio,
    required this.crew,
    required this.outgoing,
    this.cooldown = const Duration(seconds: 45),
    this.retryAfterFailure = const Duration(seconds: 8),
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  final NearbyRadio radio;
  final Crew crew;

  /// Builds this phone's bundle (see [Crew.nearbyBundle]).
  final Future<List<Map<String, Object?>>> Function() outgoing;
  final Duration cooldown;
  final Duration retryAfterFailure;
  final DateTime Function() _now;

  NearbyState _state = NearbyState.off;
  String? _error;
  Uint8List _bundle = Uint8List(0);
  final _requests = <String, (int, int)>{};
  final _inboxes = <String, InboxAssembler>{};
  final _nextAttempt = <String, DateTime>{};
  final _syncing = <String>{};
  final _friends = <String, NearbyFriend>{};

  NearbyState get state => _state;
  String? get error => _error;
  bool get active => _state == NearbyState.searching;
  bool get busy => _syncing.isNotEmpty;

  /// People synced this session, most recent first.
  List<NearbyFriend> get friends =>
      _friends.values.toList()..sort((a, b) => b.at.compareTo(a.at));

  Future<void> start() async {
    if (_state == NearbyState.searching || _state == NearbyState.starting) {
      return;
    }
    _state = NearbyState.starting;
    _error = null;
    notifyListeners();
    try {
      await refreshBundle();
      await radio.startServing(this);
      await radio.startScanning(_onPeer);
      _state = NearbyState.searching;
    } on NearbyUnavailable catch (e) {
      _state = e.bluetoothOff
          ? NearbyState.bluetoothOff
          : NearbyState.unsupported;
      _error = e.message;
      await _stopRadio();
    } catch (e) {
      _state = NearbyState.failed;
      _error = '$e';
      await _stopRadio();
    }
    notifyListeners();
  }

  Future<void> stop() async {
    await _stopRadio();
    _state = NearbyState.off;
    _requests.clear();
    _inboxes.clear();
    notifyListeners();
  }

  Future<void> _stopRadio() async {
    try {
      await radio.stopScanning();
    } catch (_) {}
    try {
      await radio.stopServing();
    } catch (_) {}
  }

  /// Rebuilds what this phone shares (after a workout or an import).
  Future<void> refreshBundle() async {
    _bundle = NearbyProtocol.encodeBundle(await outgoing());
  }

  void _onPeer(String peerId) {
    if (_state != NearbyState.searching || _syncing.contains(peerId)) return;
    final next = _nextAttempt[peerId];
    if (next != null && _now().isBefore(next)) return;
    unawaited(syncWith(peerId));
  }

  /// Pulls [peerId]'s bundle and pushes ours over one connection.
  @visibleForTesting
  Future<bool> syncWith(String peerId) async {
    _syncing.add(peerId);
    notifyListeners();
    NearbyLink? link;
    var ok = false;
    try {
      link = await radio.connect(peerId);
      final theirs = await _pull(link);
      for (final frame in NearbyProtocol.inboxFrames(_bundle, link.maxWrite)) {
        await link.write(NearbyProtocol.inbox, frame);
      }
      await _import(theirs);
      ok = true;
    } catch (e) {
      debugPrint('Nearby sync with $peerId failed: $e');
    } finally {
      try {
        await link?.close();
      } catch (_) {}
      _syncing.remove(peerId);
      _nextAttempt[peerId] = _now().add(ok ? cooldown : retryAfterFailure);
      notifyListeners();
    }
    return ok;
  }

  Future<Uint8List> _pull(NearbyLink link) async {
    final pageSize = min(link.maxRead, 0xffff);
    final body = pageSize - NearbyProtocol.pageHeader;
    if (body <= 0) throw StateError('link too small');
    final out = BytesBuilder(copy: false);
    var total = -1;
    for (var index = 0; total < 0 || out.length < total; index++) {
      if (index > 0xffff) throw StateError('too many pages');
      await link.write(
        NearbyProtocol.control,
        NearbyProtocol.pageRequest(index, pageSize),
      );
      final page = await link.read(NearbyProtocol.data);
      if (page.length < NearbyProtocol.pageHeader) {
        throw StateError('short page');
      }
      total = ByteData.sublistView(page).getUint32(0);
      if (total > NearbyProtocol.maxBundle) throw StateError('bundle too big');
      final chunk = page.sublist(NearbyProtocol.pageHeader);
      if (chunk.isEmpty && out.length < total) throw StateError('stalled');
      out.add(chunk);
    }
    return out.takeBytes();
  }

  Future<void> _import(Uint8List bytes) async {
    final payloads = NearbyProtocol.decodeBundle(bytes);
    await crew.importPayloads(payloads, nearby: true, now: _now());
    for (final p in payloads) {
      if (p['t'] != 'card') continue;
      final id = p['id'], name = p['n'];
      if (id is! String || name is! String || id == crew.myId) continue;
      final friend = _friends[id] ??= NearbyFriend(
        memberId: id,
        name: name,
        at: _now(),
      );
      friend
        ..name = name
        ..at = _now();
    }
    await refreshBundle();
    notifyListeners();
  }

  // ── Server side ─────────────────────────────────────────────────────────

  @override
  Uint8List? onRead(String clientId, String characteristic) {
    if (characteristic != NearbyProtocol.data) return null;
    final (index, size) = _requests[clientId] ?? (0, 20);
    return NearbyProtocol.page(_bundle, index, size);
  }

  @override
  bool onWrite(String clientId, String characteristic, Uint8List value) {
    switch (characteristic) {
      case NearbyProtocol.control:
        final request = NearbyProtocol.parsePageRequest(value);
        if (request == null) return false;
        _requests[clientId] = request;
        return true;
      case NearbyProtocol.inbox:
        final done = (_inboxes[clientId] ??= InboxAssembler()).add(value);
        if (done != null) {
          _inboxes.remove(clientId);
          _requests.remove(clientId);
          unawaited(
            _import(done).catchError((Object e) {
              debugPrint('Nearby import from $clientId failed: $e');
            }),
          );
        }
        return true;
      default:
        return false;
    }
  }

  @override
  void dispose() {
    unawaited(_stopRadio());
    super.dispose();
  }
}

class NearbyUnavailable implements Exception {
  const NearbyUnavailable(this.message, {this.bluetoothOff = false});
  final String message;
  final bool bluetoothOff;
  @override
  String toString() => message;
}

/// [NearbyRadio] on Bluetooth Low Energy (universal_ble), Android and iOS.
class BleNearbyRadio implements NearbyRadio {
  StreamSubscription<BleDevice>? _scan;
  bool _serving = false;

  static String _id(String uuid) => uuid.toLowerCase();

  Future<void> _ensureOn() async {
    final state = await UniversalBle.getBluetoothAvailabilityState();
    switch (state) {
      case AvailabilityState.poweredOn:
        return;
      case AvailabilityState.poweredOff:
      case AvailabilityState.resetting:
        throw NearbyUnavailable(
          t('Turn on Bluetooth to find friends nearby.'),
          bluetoothOff: true,
        );
      case AvailabilityState.unauthorized:
        throw NearbyUnavailable(
          t('RepUp needs Bluetooth permission to find friends nearby.'),
        );
      case AvailabilityState.unsupported:
        throw NearbyUnavailable(
          t("This phone doesn't support Bluetooth Low Energy."),
        );
      case AvailabilityState.unknown:
        return;
    }
  }

  @override
  Future<void> startServing(NearbyServer server) async {
    await _ensureOn();
    UniversalBlePeripheral.setReadRequestHandlers((
      deviceId,
      characteristicId,
      offset,
      value,
    ) {
      final v = server.onRead(deviceId, _id(characteristicId));
      return v == null ? null : PeripheralReadRequestResult(value: v);
    });
    UniversalBlePeripheral.setWriteRequestHandlers((
      deviceId,
      characteristicId,
      offset,
      value,
    ) {
      final ok = server.onWrite(
        deviceId,
        _id(characteristicId),
        value ?? Uint8List(0),
      );
      // 0x0E: ATT "unlikely error", for malformed frames.
      return ok
          ? PeripheralWriteRequestResult()
          : PeripheralWriteRequestResult(status: 0x0E);
    });
    try {
      await UniversalBlePeripheral.removeService(NearbyProtocol.service);
    } catch (_) {}
    await UniversalBlePeripheral.addService(
      BlePeripheralService(
        uuid: NearbyProtocol.service,
        characteristics: [
          BlePeripheralCharacteristic(
            uuid: NearbyProtocol.control,
            properties: [CharacteristicProperty.write],
            permissions: [PeripheralAttributePermission.writeable],
          ),
          BlePeripheralCharacteristic(
            uuid: NearbyProtocol.data,
            properties: [CharacteristicProperty.read],
            permissions: [PeripheralAttributePermission.readable],
          ),
          BlePeripheralCharacteristic(
            uuid: NearbyProtocol.inbox,
            properties: [CharacteristicProperty.write],
            permissions: [PeripheralAttributePermission.writeable],
          ),
        ],
      ),
    );
    await UniversalBlePeripheral.startAdvertising(
      services: [NearbyProtocol.service],
      localName: 'RepUp',
    );
    _serving = true;
  }

  @override
  Future<void> stopServing() async {
    if (!_serving) return;
    _serving = false;
    try {
      await UniversalBlePeripheral.stopAdvertising();
    } finally {
      UniversalBlePeripheral.setReadRequestHandlers(null);
      UniversalBlePeripheral.setWriteRequestHandlers(null);
      try {
        await UniversalBlePeripheral.removeService(NearbyProtocol.service);
      } catch (_) {}
    }
  }

  @override
  Future<void> startScanning(void Function(String peerId) onPeer) async {
    await _ensureOn();
    await _scan?.cancel();
    _scan = UniversalBle.scanStream.listen((device) {
      if (device.services.any((s) => _id(s) == NearbyProtocol.service)) {
        onPeer(device.deviceId);
      }
    });
    await UniversalBle.startScan(
      scanFilter: ScanFilter(withServices: [NearbyProtocol.service]),
    );
  }

  @override
  Future<void> stopScanning() async {
    await _scan?.cancel();
    _scan = null;
    await UniversalBle.stopScan();
  }

  @override
  Future<NearbyLink> connect(String peerId) async {
    await UniversalBle.connect(peerId, timeout: const Duration(seconds: 12));
    try {
      await UniversalBle.discoverServices(peerId);
      var mtu = 23;
      try {
        mtu = await UniversalBle.requestMtu(peerId, 247);
      } catch (_) {}
      return _BleLink(peerId, max(23, min(mtu, 517)));
    } catch (_) {
      await UniversalBle.disconnect(peerId);
      rethrow;
    }
  }
}

class _BleLink implements NearbyLink {
  _BleLink(this.id, this.mtu);
  final String id;
  final int mtu;

  // ATT headers: 3 bytes on writes; reads stay under MTU-1 to avoid long reads.
  @override
  int get maxWrite => mtu - 3;
  @override
  int get maxRead => mtu - 5;

  @override
  Future<void> write(String characteristic, Uint8List value) =>
      UniversalBle.write(
        id,
        NearbyProtocol.service,
        characteristic,
        value,
        timeout: const Duration(seconds: 6),
      );

  @override
  Future<Uint8List> read(String characteristic) => UniversalBle.read(
    id,
    NearbyProtocol.service,
    characteristic,
    timeout: const Duration(seconds: 6),
  );

  @override
  Future<void> close() => UniversalBle.disconnect(id);
}
