import 'package:flutter_test/flutter_test.dart';
import 'package:lan_scanner/controllers/hub_controller.dart';
import 'package:lan_scanner/controllers/scan_controller.dart';
import 'package:lan_scanner/data/device_repository.dart';
import 'package:lan_scanner/engine/network_scanner.dart';
import 'package:lan_scanner/main.dart' show connectHub;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_hub.dart';

const _scan = ScanResult(cidr: '192.168.1.0/24', ssid: 'Home', ownIp: '192.168.1.5', gatewayIp: '192.168.1.1', hosts: [
  FoundHost(ip: '192.168.1.1', hostname: 'Router (box)', openPorts: [80], latencyMs: 3),
  FoundHost(ip: '192.168.1.5', hostname: 'This phone'),
]);

Future<void> until(bool Function() condition) async {
  for (var i = 0; i < 300 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(condition(), isTrue, reason: 'still false after 3 s');
}

void main() {
  late FakeHub server;
  late HubController hub;
  late DeviceRepository repo;
  late List<HubAlert> alerts;

  HubController make() => HubController(
      repository: repo, defaultClientName: 'Pixel', retryDelay: const Duration(milliseconds: 50),
      onAlert: (a) async => alerts.add(a));
  Future<void> upload(HubController h, [int minute = 0]) =>
      h.scanFinished(_scan, DateTime.utc(2026, 1, 1, 10, minute), DateTime.utc(2026, 1, 1, 10, minute, 9));
  Future<bool> pair([String code = '123456']) => hub.pair(address: server.address, code: code, phoneName: 'Pixel');

  setUp(() async {
    sqfliteFfiInit();
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    repo = await DeviceRepository.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    alerts = [];
    server = await FakeHub.start();
    hub = make();
    await hub.load();
  });
  tearDown(() async {
    hub.dispose();
    await server.stop();
  });

  test('without a hub: nothing is queued, nothing is sent', () async {
    await upload(hub);
    await hub.syncNow();
    expect([hub.status, hub.pending, server.requests], [HubStatus.notPaired, 0, isEmpty]);
  });

  test('test connection: hub name, or an error in words', () async {
    expect(await hub.testConnection(server.address), 'Test hub');
    expect(await hub.testConnection('not an address'), isNull);
    expect(hub.error, isNotNull);
  });

  test('a wrong code leaves the phone unpaired', () async {
    expect(await pair('000000'), isFalse);
    expect([hub.isPaired, hub.error], [false, 'Wrong pairing code']);
  });

  test('pair, upload a scan, and this phone is sent under its own name', () async {
    expect(await pair(), isTrue);
    expect(hub.status, HubStatus.connected);
    await upload(hub);
    final sent = server.scans.single;
    expect([sent['cidr'], sent['gatewayIp'], sent['startedAt']],
        ['192.168.1.0/24', '192.168.1.1', '2026-01-01T10:00:00.000Z']);
    expect([for (final h in sent['hosts'] as List) (h as Map)['hostname']], ['Router (box)', 'Pixel']);
    expect(hub.pending, 0);
    expect(hub.topology!.others.single.name, 'Samsung-TV');
  });

  test('hub down: scans wait in SQLite, survive a restart, and leave in order', () async {
    await pair();
    server.failScansWith = 503;
    await upload(hub, 1);
    await upload(hub, 2);
    expect([hub.pending, hub.status], [2, HubStatus.unreachable]);

    hub.dispose();
    server.failScansWith = 0;
    hub = make(); // the app restarts
    await hub.load();
    await until(() => hub.pending == 0 && hub.isConnected);
    expect([for (final s in server.scans) s['startedAt']], ['2026-01-01T10:01:00.000Z', '2026-01-01T10:02:00.000Z']);
  });

  test('retries on its own when the hub comes back', () async {
    await pair();
    server.failScansWith = 500;
    await upload(hub);
    server.failScansWith = 0;
    await until(() => server.scans.length == 1 && hub.isConnected);
  });

  test('a scan the hub refuses is dropped, it does not block the queue', () async {
    await pair();
    server.failScansWith = 422;
    await upload(hub);
    expect([hub.pending, hub.status], [0, HubStatus.connected]);
  });

  test('a refused token asks to pair again and keeps the waiting scans', () async {
    await pair();
    server.acceptToken = false;
    await upload(hub);
    expect([hub.status, hub.pending], [HubStatus.refused, 1]);
    server.acceptToken = true;
    await pair();
    expect([hub.status, hub.pending, server.scans.length], [HubStatus.connected, 0, 1]);
  });

  test('live events: a stranger seen by another phone alerts; our own, trusted and other events do not', () async {
    await pair();
    await until(() => server.sockets.isNotEmpty);
    Map<String, Object?> event(String type, String by, {bool trusted = false}) => {
          'type': type, 'deviceName': 'Unknown', 'clientName': by, 'device': {'ip': '192.168.1.99', 'trusted': trusted},
        };
    server.push(event('newDevice', 'Pixel'));
    server.push(event('joined', 'Sarra', trusted: true));
    server.push(event('left', 'Sarra'));
    server.push({'type': 'left', 'device': null});
    server.push(event('newDevice', 'Sarra'));
    await until(() => alerts.isNotEmpty);
    expect(alerts.single.body, 'Unknown (192.168.1.99), seen by Sarra');
    expect(hub.banner, alerts.single);
    hub.dismissBanner();
    expect(hub.banner, isNull);
  });

  test('the live link opens again after it is lost', () async {
    await pair();
    await until(() => server.sockets.length == 1);
    await server.sockets.single.close();
    await until(() => server.sockets.length == 2);
  });

  test('a rename on the phone is repeated on the hub', () async {
    await pair();
    final app = ScanController(scanner: DemoScanner());
    connectHub(app, hub);
    await app.applyResult(
        const ScanResult(cidr: 'c', ssid: 's', hosts: [FoundHost(ip: '192.168.1.10', hostname: 'Samsung-TV')]), DateTime(2026));
    await app.rename('host:samsung-tv', 'Living room');
    await until(() => server.requests.contains('PATCH /devices/7'));
  });

  test('disconnect forgets the token and the queue', () async {
    await pair();
    server.failScansWith = 500;
    await upload(hub);
    await hub.disconnect();
    expect([hub.isPaired, hub.pending, await repo.getSetting('hub_token')], [false, 0, '']);
    final next = make();
    await next.load();
    expect(next.isPaired, isFalse);
    next.dispose();
  });
}
