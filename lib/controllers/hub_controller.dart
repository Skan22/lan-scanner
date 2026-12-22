import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../data/device_repository.dart';
import '../engine/network_scanner.dart';
import '../hub/hub_client.dart';
import '../hub/hub_log.dart';
import '../models/device.dart';
import '../models/topology.dart';

enum HubStatus {
  notPaired('Not connected'),
  connecting('Connecting…'),
  connected('Connected'),
  unreachable('Hub not reachable'),
  refused('Pair again: the hub refused this phone');

  const HubStatus(this.label);
  final String label;
}

/// A "someone joined" message pushed by the hub, found by another phone.
typedef HubAlert = ({String title, String body});

/// Links the app to a LAN Scanner Hub: pairing, upload queue, live events.
/// Optional: without a hub nothing here runs and the app works as before.
class HubController extends ChangeNotifier {
  HubController({
    this.repository,
    this.onAlert,
    this.prepareNetwork,
    this.defaultClientName = 'Android phone',
    http.Client Function()? httpClient,
    WebSocketChannel Function(Uri uri)? connectSocket,
    this.retryDelay = const Duration(seconds: 15),
  })  : _newHttp = httpClient ?? http.Client.new,
        _connectSocket = connectSocket ?? WebSocketChannel.connect;

  final DeviceRepository? repository; // null in the browser: link and queue live in memory
  final Future<void> Function(HubAlert alert)? onAlert;
  final Future<void> Function()? prepareNetwork; // Android: send our traffic through Wi-Fi
  final String defaultClientName;
  final Duration retryDelay;
  final http.Client Function() _newHttp;
  final WebSocketChannel Function(Uri uri) _connectSocket;

  final HubLog log = HubLog();

  HubStatus status = HubStatus.notPaired;
  String url = '';
  String hubName = '';
  String clientName = '';
  String? error;
  DateTime? lastSync;
  int pending = 0; // scans waiting in the queue
  bool syncing = false;
  Topology? topology; // the hub's view of the whole network
  HubAlert? banner; // shown on top of the app until dismissed

  HubClient? _client;
  WebSocketChannel? _socket;
  StreamSubscription<Object?>? _socketSub;
  Timer? _retry;
  Timer? _refreshSoon;
  Future<void>? _running;
  final List<({int id, String payload})> _memoryQueue = [];
  int _memoryId = 0;
  int _link = 0; // grows at every pair/disconnect: answers for an old link are ignored
  bool _disposed = false;

  bool get isPaired => _client != null;
  bool get isConnected => status == HubStatus.connected;

  Future<void> load() async {
    clientName = await repository?.getSetting('hub_client_name') ?? defaultClientName;
    url = await repository?.getSetting('hub_url') ?? '';
    hubName = await repository?.getSetting('hub_name') ?? '';
    final token = await repository?.getSetting('hub_token') ?? '';
    pending = (await _queue()).length;
    if (url.isEmpty || token.isEmpty) return;
    _client = _makeClient(url, token);
    status = HubStatus.connecting;
    _changed();
    unawaited(syncNow());
  }

  HubClient _makeClient(String url, [String? token]) =>
      HubClient(baseUrl: url, token: token, httpClient: _newHttp(), log: log);

  /// Settings → "Test connection": the hub's name, or null with [error] set.
  Future<String?> testConnection(String address) async {
    HubClient? client;
    try {
      client = _makeClient(address);
      await prepareNetwork?.call();
      final name = await client.health();
      error = null;
      return name;
    } on FormatException catch (e) {
      error = e.message;
    } catch (e) {
      error = e is HubException ? e.message : 'This address is not a LAN Scanner Hub.';
    } finally {
      client?.close();
      _changed();
    }
    return null;
  }

  /// Swaps the 6-digit code shown by the hub for a token, then syncs.
  Future<bool> pair({required String address, required String code, required String phoneName}) async {
    final name = phoneName.trim().isEmpty ? defaultClientName : phoneName.trim();
    HubClient? client;
    try {
      client = _makeClient(address);
      await prepareNetwork?.call();
      final answer = await client.pair(code.trim(), name);
      var newUrl = '${client.root.host}:${client.root.port}';
      if (client.root.scheme == 'https') newUrl = 'https://$newUrl';
      await disconnect(keepQueue: newUrl == url); // scans meant for another hub are not sent to this one
      url = newUrl;
      hubName = answer.hubName;
      clientName = name;
      await _save({'hub_url': url, 'hub_name': hubName, 'hub_token': answer.token, 'hub_client_name': name});
      _client = _makeClient(url, answer.token);
      status = HubStatus.connecting;
      error = null;
      _changed();
      await syncNow();
      return true;
    } on FormatException catch (e) {
      error = e.message;
    } catch (e) {
      error = e is HubException ? e.message : 'This address is not a LAN Scanner Hub.';
    } finally {
      client?.close();
    }
    _changed();
    return false;
  }

  /// Forgets the hub: token, waiting scans and live link. The phone's own data is untouched.
  Future<void> disconnect({bool keepQueue = false}) async {
    _link++;
    _retry?.cancel();
    _refreshSoon?.cancel();
    _closeSocket();
    _client?.close();
    _client = null;
    status = HubStatus.notPaired;
    topology = null;
    banner = null;
    lastSync = null;
    error = null;
    if (!keepQueue) {
      pending = 0;
      _memoryQueue.clear();
      await repository?.clearOutbox();
    }
    await _save({'hub_token': '', 'hub_name': ''});
    hubName = '';
    _changed();
  }

  Future<void> _save(Map<String, String> settings) async {
    for (final s in settings.entries) {
      await repository?.setSetting(s.key, s.value);
    }
  }

  // ---- Upload queue ----

  /// Called after every scan. The scan is stored first, then sent: a hub that is off loses nothing.
  Future<void> scanFinished(ScanResult result, DateTime startedAt, DateTime finishedAt) async {
    if (!isPaired) return;
    final payload = jsonEncode(scanPayload(result, startedAt, finishedAt, clientName: clientName));
    final repo = repository;
    if (repo != null) {
      await repo.addToOutbox(payload);
    } else {
      _memoryQueue.add((id: ++_memoryId, payload: payload));
      if (_memoryQueue.length > DeviceRepository.maxOutbox) _memoryQueue.removeAt(0);
    }
    pending = (await _queue()).length;
    _changed();
    await syncNow();
    if (pending > 0 && isConnected) await syncNow(); // it arrived while another sync was finishing
  }

  /// The body of `POST /scans`.
  static Map<String, Object?> scanPayload(ScanResult r, DateTime startedAt, DateTime finishedAt,
          {required String clientName}) =>
      {
        'ssid': r.ssid,
        'cidr': r.cidr,
        'gatewayIp': r.gatewayIp,
        'startedAt': startedAt.toUtc().toIso8601String(),
        'finishedAt': finishedAt.toUtc().toIso8601String(),
        'hosts': [
          for (final h in r.hosts)
            {
              'ip': h.ip,
              'mac': ?h.mac,
              // Every phone calls itself "This phone": the hub needs its real name to tell them apart.
              'hostname': ?(h.ip == r.ownIp ? clientName : h.hostname),
              'vendor': ?h.vendor,
              'openPorts': h.openPorts,
              'latencyMs': ?h.latencyMs,
            },
        ],
      };

  Future<List<({int id, String payload})>> _queue() async => await repository?.loadOutbox() ?? List.of(_memoryQueue);

  Future<void> _dequeue(int id) async {
    _memoryQueue.removeWhere((e) => e.id == id);
    await repository?.removeFromOutbox(id);
  }

  /// Sends waiting scans, refreshes the hub's map and opens the live link. Never throws.
  Future<void> syncNow() => _running ??= _sync().whenComplete(() => _running = null);

  Future<void> _sync() async {
    final client = _client;
    if (client == null) return;
    final link = _link;
    _retry?.cancel();
    syncing = true;
    _changed();
    try {
      await prepareNetwork?.call();
      for (final item in await _queue()) {
        if (link != _link) return;
        try {
          await client.uploadScan(item.payload);
        } on HubException catch (e) {
          if (!e.rejected) rethrow; // keep it, try again later
        }
        if (link != _link) return;
        await _dequeue(item.id);
        pending = (await _queue()).length;
        _changed();
      }
      final map = await client.topology();
      if (link != _link) return;
      topology = map;
      status = HubStatus.connected;
      lastSync = DateTime.now();
      error = null;
      if (_socket == null) _openSocket(client);
    } catch (e) {
      if (link == _link) _failed(e);
    } finally {
      syncing = false;
      _changed();
    }
  }

  void _failed(Object e) {
    error = e is HubException ? e.message : 'The hub sent an answer the app does not understand.';
    if (e is HubException && e.unauthorized) {
      status = HubStatus.refused; // only a new pairing can fix it: no retry
      _closeSocket();
      return;
    }
    status = HubStatus.unreachable;
    _scheduleRetry();
  }

  void _scheduleRetry() {
    _retry?.cancel();
    if (!_disposed && isPaired) _retry = Timer(retryDelay, syncNow);
  }

  // ---- Whole-network map ----

  Future<bool> patchDevice(int id, {String? label, bool? trusted}) async {
    final client = _client;
    if (client == null) return false;
    try {
      await client.patchDevice(id, label: label, trusted: trusted);
      await syncNow();
      return true;
    } catch (e) {
      _failed(e);
      _changed();
      return false;
    }
  }

  /// A rename or "It's mine" made on this phone, repeated on the hub.
  // shortcut: sent once, not queued while the hub is off; queue it like scans if users miss it.
  Future<void> pushDevice(Device device, {String? label, bool? trusted}) async {
    final client = _client;
    if (client == null || !isConnected) return;
    try {
      final all = await client.devices();
      final match = all.where((d) => d.key == device.id).firstOrNull ?? all.where((d) => d.ip == device.ip).firstOrNull;
      if (match != null) await patchDevice(match.id, label: label, trusted: trusted);
    } catch (e) {
      _failed(e);
      _changed();
    }
  }

  // ---- Live events (WebSocket) ----

  void _openSocket(HubClient client) {
    try {
      final socket = _socket = _connectSocket(client.webSocketUri);
      _logSocket('open', 'Live link to $hubName');
      socket.ready.catchError((_) {}); // the same failure also ends the stream below
      _socketSub = socket.stream.listen(_onMessage, onError: (_) {}, onDone: () {
        if (!identical(socket, _socket)) return;
        _logSocket('closed', 'Live link lost');
        _closeSocket();
        _scheduleRetry(); // the next sync says whether the hub is gone or only the link
      });
    } catch (_) {
      _closeSocket();
      _scheduleRetry();
    }
  }

  void _closeSocket() {
    final socket = _socket;
    _socket = null;
    unawaited(_socketSub?.cancel());
    _socketSub = null;
    unawaited(socket?.sink.close().catchError((_) {}));
  }

  void _logSocket(String what, String text) => log.add(HubLogEntry(
      kind: HubLogKind.socketState, method: 'WS', path: what, at: DateTime.now(), received: text));

  void _onMessage(Object? message) {
    final Map<String, dynamic> event;
    try {
      event = jsonDecode('$message') as Map<String, dynamic>;
    } catch (_) {
      return; // not one of ours
    }
    final type = '${event['type']}';
    log.add(HubLogEntry(kind: HubLogKind.socketIn, method: 'WS', path: type, at: DateTime.now(), received: '$message'));
    if (type == 'hello') return;

    // One scan can send many events: refresh the map once, after the last of them.
    _refreshSoon?.cancel();
    _refreshSoon = Timer(const Duration(milliseconds: 500), syncNow);

    final device = event['device'];
    final arrived = type == 'newDevice' || type == 'joined';
    final untrusted = device is Map && device['trusted'] != true;
    // Our own scans already alerted on this phone.
    if (!arrived || !untrusted || event['clientName'] == clientName) return;
    final alert = (
      title: type == 'newDevice' ? 'New device on your network' : 'Unknown device is back',
      body: '${event['deviceName']} (${device['ip']}), seen by ${event['clientName'] ?? 'the hub'}',
    );
    banner = alert;
    _changed();
    unawaited(onAlert?.call(alert));
  }

  void dismissBanner() {
    banner = null;
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _link++;
    _retry?.cancel();
    _refreshSoon?.cancel();
    _closeSocket();
    _client?.close();
    log.dispose();
    super.dispose();
  }
}
