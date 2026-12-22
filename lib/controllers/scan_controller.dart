import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/device_repository.dart';
import '../engine/diff.dart';
import '../engine/network_scanner.dart';
import '../models/device.dart';
import '../models/device_event.dart';

/// The "C" of MVC: runs scans, keeps the device list and history, and tells the screens to redraw.
class ScanController extends ChangeNotifier {
  ScanController({required this.scanner, this.repository, this.onNewDevices});

  /// Set by the hub link: called with every finished scan, so it can be uploaded.
  Future<void> Function(ScanResult result, DateTime startedAt, DateTime finishedAt)? onScanFinished;

  /// Set by the hub link: called when the user renames or trusts a device.
  Future<void> Function(Device device, {String? label, bool? trusted})? onDeviceEdited;

  final NetworkScanner scanner;
  final DeviceRepository? repository; // null in the browser: data lives in memory only
  final Future<void> Function(List<Device> devices)? onNewDevices;

  static const missThreshold = 2; // missed scans in a row before a device is "left"
  static const maxLabelLength = 30;
  static const monitorInterval = Duration(minutes: 5);

  final Map<String, Device> _devices = {};
  final List<DeviceEvent> _events = [];

  String cidr = '';
  String ssid = '';
  DateTime? lastScan;
  bool scanning = false;
  int progressDone = 0;
  int progressTotal = 0;
  final Set<String> foundIps = {}; // addresses that answered in the running scan (for the map)
  String? gatewayIp;
  bool noWifi = false;
  String? error;

  bool onboarded = false;
  bool notificationsEnabled = true;
  bool scanOnStart = true;
  bool monitoring = false;
  bool? darkMode; // null = follow the phone
  Timer? _monitorTimer;

  Future<void> load() async {
    final repo = repository;
    if (repo == null) return;
    for (final d in await repo.loadDevices()) {
      d.isOnline = false; // unknown until the next scan
      _devices[d.id] = d;
    }
    _events.addAll(await repo.loadEvents());
    onboarded = await repo.getSetting('onboarded') == 'true';
    notificationsEnabled = await repo.getSetting('notifications') != 'false';
    scanOnStart = await repo.getSetting('scan_on_start') != 'false';
    monitoring = await repo.getSetting('monitoring') == 'true';
    gatewayIp = await repo.getSetting('gateway_ip');
    darkMode = switch (await repo.getSetting('dark_mode')) { 'true' => true, 'false' => false, _ => null };
    _restartMonitor();
    notifyListeners();
  }

  /// New first, then online, then offline; each group by IP.
  List<Device> get devices {
    int rank(Device d) => d.isNew ? 0 : (d.isOnline ? 1 : 2);
    int ipValue(Device d) => d.ip.split('.').fold(0, (v, part) => v * 256 + (int.tryParse(part) ?? 0));
    return _devices.values.toList()
      ..sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        return byRank != 0 ? byRank : ipValue(a).compareTo(ipValue(b));
      });
  }

  List<DeviceEvent> get events => List.unmodifiable(_events);
  int get onlineCount => _devices.values.where((d) => d.isOnline).length;
  int get offlineCount => _devices.values.where((d) => !d.isOnline).length;
  int get newCount => _devices.values.where((d) => d.isNew).length;
  Device? deviceById(String? id) => _devices[id];

  Future<void> runScan() async {
    if (scanning) return;
    scanning = true;
    noWifi = false;
    error = null;
    progressDone = 0;
    progressTotal = 0;
    foundIps.clear();
    notifyListeners();
    final startedAt = DateTime.now();
    try {
      final result = await scanner.scan((done, total) {
        progressDone = done;
        progressTotal = total;
        notifyListeners();
      }, onFound: foundIps.add);
      final finishedAt = DateTime.now();
      await applyResult(result, finishedAt);
      unawaited(onScanFinished?.call(result, startedAt, finishedAt));
    } on NoWifiException {
      noWifi = true;
    } catch (e) {
      error = 'Scan failed: $e';
    } finally {
      scanning = false;
      notifyListeners();
    }
  }

  /// Merges a scan into the known devices, records what changed, and alerts on new devices.
  Future<void> applyResult(ScanResult result, DateTime now) async {
    cidr = result.cidr;
    ssid = result.ssid;
    lastScan = now;
    if (result.gatewayIp != null && result.gatewayIp != gatewayIp) {
      gatewayIp = result.gatewayIp;
      await repository?.setSetting('gateway_ip', gatewayIp!);
    }

    final before = {for (final d in _devices.values) if (d.isOnline) d.id: d.ip};
    final known = _devices.keys.toSet();
    final baseline = known.isEmpty; // first scan ever: everything is just "the network"
    final after = <String, String>{};

    for (final host in result.hosts) {
      var id = Device.keyFor(ip: host.ip, mac: host.mac, hostname: host.hostname);
      if (!_devices.containsKey(id) && host.mac == null) {
        // A name lookup can fail one scan and work the next: same IP without a MAC = same device.
        id = _devices.values
                .where((d) => d.ip == host.ip && d.mac == null && !after.containsKey(d.id))
                .map((d) => d.id)
                .firstOrNull ??
            id;
      }
      after[id] = host.ip;

      final device = _devices[id];
      if (device == null) {
        _devices[id] = Device(
          id: id,
          ip: host.ip,
          mac: host.mac,
          hostname: host.hostname,
          vendor: host.vendor,
          firstSeen: now,
          lastSeen: now,
          isNew: !baseline,
          trusted: baseline, // the network as it was on day one is "mine"
          openPorts: host.openPorts,
          latencyMs: host.latencyMs,
        );
      } else {
        device
          ..ip = host.ip
          ..mac = host.mac ?? device.mac
          ..hostname = host.hostname ?? device.hostname
          ..vendor = host.vendor ?? device.vendor
          ..openPorts = host.openPorts
          ..latencyMs = host.latencyMs
          ..lastSeen = now
          ..isOnline = true;
      }
    }
    for (final d in _devices.values) {
      if (after.containsKey(d.id)) {
        d.missedScans = 0;
      } else if (d.isOnline && ++d.missedScans >= missThreshold) {
        d.isOnline = false;
      }
    }
    // A device that missed one scan is still online: phones and IoT radios sleep.
    final online = {for (final d in _devices.values) if (d.isOnline) d.id: d.ip};

    final changes = DiffEngine.diff(before: before, after: online, known: known, at: now, baseline: baseline);
    final scanEvent = DeviceEvent(
        type: EventType.scan, at: now, detail: '${after.length} devices on ${result.cidr}');
    _events.insertAll(0, [scanEvent, ...changes.reversed]);

    await repository?.saveScan(
        at: now, cidr: result.cidr, devices: _devices.values, seen: after, events: [...changes, scanEvent]);

    // Alert for devices that are not trusted: brand new ones, and untrusted ones coming back.
    final unknown = [
      for (final e in changes)
        if (e.type == EventType.newDevice || e.type == EventType.joined) _devices[e.deviceId]!,
    ].where((d) => !d.trusted).toList();
    if (unknown.isNotEmpty && notificationsEnabled) await onNewDevices?.call(unknown);
  }

  /// "It's mine": no more alerts for this device, and it is no longer New.
  Future<void> setTrusted(String id, bool trusted) async {
    final device = _devices[id];
    if (device == null) return;
    device.trusted = trusted;
    if (trusted) device.isNew = false;
    await repository?.setTrusted(device);
    notifyListeners();
    unawaited(onDeviceEdited?.call(device, trusted: trusted));
  }

  /// Returns false (and changes nothing) for an empty name or one longer than [maxLabelLength].
  Future<bool> rename(String id, String label) async {
    final device = _devices[id];
    final clean = label.trim();
    if (device == null || clean.isEmpty || clean.length > maxLabelLength) return false;
    final event = DeviceEvent(type: EventType.renamed, at: DateTime.now(), deviceId: id, detail: '${device.name} → $clean');
    device.label = clean;
    _events.insert(0, event);
    await repository?.rename(device, event);
    notifyListeners();
    unawaited(onDeviceEdited?.call(device, label: clean));
    return true;
  }

  /// The user opened the device: it is no longer "New".
  Future<void> markSeen(String id) async {
    final device = _devices[id];
    if (device == null || !device.isNew) return;
    device.isNew = false;
    await repository?.saveDevice(device);
    notifyListeners();
  }

  Future<void> delete(String id) async {
    _devices.remove(id);
    _events.removeWhere((e) => e.deviceId == id);
    await repository?.deleteDevice(id);
    notifyListeners();
  }

  Future<void> clearHistory() async {
    _events.clear();
    await repository?.clearHistory();
    notifyListeners();
  }

  Future<void> setNotifications(bool value) => _setting('notifications', value, () => notificationsEnabled = value);
  Future<void> setDarkMode(bool value) => _setting('dark_mode', value, () => darkMode = value);
  Future<void> setScanOnStart(bool value) => _setting('scan_on_start', value, () => scanOnStart = value);

  /// Automatic monitoring: one scan now, then one every [monitorInterval].
  Future<void> setMonitoring(bool value) async {
    await _setting('monitoring', value, () => monitoring = value);
    _restartMonitor();
    if (monitoring) unawaited(runScan());
  }

  // shortcut: a Dart timer only runs while the app is open; use WorkManager to scan with the app closed.
  void _restartMonitor() {
    _monitorTimer?.cancel();
    _monitorTimer = monitoring ? Timer.periodic(monitorInterval, (_) => runScan()) : null;
  }

  Future<void> completeOnboarding() => _setting('onboarded', true, () => onboarded = true);

  Future<void> _setting(String key, bool value, void Function() apply) async {
    apply();
    notifyListeners();
    await repository?.setSetting(key, '$value');
  }
}
