import 'package:flutter_test/flutter_test.dart';
import 'package:lan_scanner/controllers/scan_controller.dart';
import 'package:lan_scanner/engine/network_scanner.dart';
import 'package:lan_scanner/models/device.dart';
import 'package:lan_scanner/models/device_event.dart';

ScanResult result(List<FoundHost> hosts) => ScanResult(cidr: '192.168.1.0/24', ssid: 'Test', hosts: hosts);

void main() {
  late ScanController c;
  late List<Device> alerted;

  setUp(() {
    alerted = [];
    c = ScanController(scanner: DemoScanner(), onNewDevices: (d) async => alerted.addAll(d));
  });

  test('first scan is the baseline: no device is new, no alert', () async {
    await c.applyResult(result(DemoScanner.demoHosts), DateTime(2026, 1, 1));
    expect(c.devices.length, 4);
    expect(c.newCount, 0);
    expect(alerted, isEmpty);
  });

  test('a device that appears later is new and alerted; one missed scan is not "left"', () async {
    await c.applyResult(result(const [
      FoundHost(ip: '192.168.1.1', mac: 'AA:AA:AA:AA:AA:01'),
      FoundHost(ip: '192.168.1.10', hostname: 'Samsung-TV'),
    ]), DateTime(2026, 1, 1));
    await c.applyResult(result(const [
      FoundHost(ip: '192.168.1.1', mac: 'AA:AA:AA:AA:AA:01'),
      FoundHost(ip: '192.168.1.99', hostname: 'Unknown-Laptop'),
    ]), DateTime(2026, 1, 2));

    expect(alerted.map((d) => d.name), ['Unknown-Laptop']);
    expect(c.newCount, 1);
    expect(c.devices.first.name, 'Unknown-Laptop'); // new devices are listed first
    expect(c.devices.firstWhere((d) => d.name == 'Samsung-TV').statusLabel, 'Online'); // maybe asleep
    expect(c.events.map((e) => e.type), containsAll([EventType.newDevice, EventType.scan]));
    expect(c.events.map((e) => e.type), isNot(contains(EventType.left)));
  });

  test('two missed scans in a row = left and offline; coming back = joined', () async {
    const tv = FoundHost(ip: '192.168.1.10', hostname: 'Samsung-TV');
    const router = FoundHost(ip: '192.168.1.1');
    await c.applyResult(result(const [router, tv]), DateTime(2026, 1, 1));
    await c.applyResult(result(const [router]), DateTime(2026, 1, 2));
    await c.applyResult(result(const [router]), DateTime(2026, 1, 3));
    expect(c.deviceById('host:samsung-tv')!.statusLabel, 'Offline');
    expect(c.events.where((e) => e.type == EventType.left).length, 1);

    await c.applyResult(result(const [router, tv]), DateTime(2026, 1, 4));
    expect(c.deviceById('host:samsung-tv')!.isOnline, isTrue);
    expect(c.events[1].type, EventType.joined); // [0] is the scan line
    expect(alerted, isEmpty); // a known device coming back is not an alert
  });

  test('one miss then back: no left, no joined', () async {
    const tv = FoundHost(ip: '192.168.1.10', hostname: 'Samsung-TV');
    const router = FoundHost(ip: '192.168.1.1');
    await c.applyResult(result(const [router, tv]), DateTime(2026, 1, 1));
    await c.applyResult(result(const [router]), DateTime(2026, 1, 2));
    await c.applyResult(result(const [router, tv]), DateTime(2026, 1, 3));
    expect(c.events.where((e) => e.type != EventType.scan), isEmpty);
  });

  test('rename: 30 characters max, and it is written in the history', () async {
    await c.applyResult(result(const [FoundHost(ip: '192.168.1.10', hostname: 'Samsung-TV')]), DateTime(2026, 1, 1));
    final id = c.devices.single.id;
    expect(await c.rename(id, 'x' * 31), isFalse);
    expect(await c.rename(id, 'x' * 30), isTrue);
    expect(c.events.first.type, EventType.renamed);
    expect(c.events.first.detail, 'Samsung-TV → ${'x' * 30}');
  });

  test('the user label wins over every name found by a scan', () async {
    await c.applyResult(result(const [FoundHost(ip: '192.168.1.10', hostname: 'Samsung-TV')]), DateTime(2026, 1, 1));
    final id = c.devices.single.id;
    await c.rename(id, 'Living room TV');
    await c.applyResult(result(const [FoundHost(ip: '192.168.1.10', hostname: 'Samsung-TV', vendor: 'Samsung')]),
        DateTime(2026, 1, 2));
    expect(c.deviceById(id)!.name, 'Living room TV');
    expect(c.deviceById(id)!.vendor, 'Samsung'); // the scan still updates the vendor
  });

  test('same hostname on another IP is the same device with an IP change', () async {
    await c.applyResult(result(const [FoundHost(ip: '192.168.1.10', hostname: 'Samsung-TV')]), DateTime(2026, 1, 1));
    await c.applyResult(result(const [FoundHost(ip: '192.168.1.12', hostname: 'Samsung-TV')]), DateTime(2026, 1, 2));
    expect(c.devices.length, 1);
    expect(c.devices.single.ip, '192.168.1.12');
    expect(c.events.any((e) => e.type == EventType.ipChanged), isTrue);
  });

  test('a lost hostname on the same IP does not create a duplicate', () async {
    await c.applyResult(result(const [FoundHost(ip: '192.168.1.10', hostname: 'Samsung-TV')]), DateTime(2026, 1, 1));
    await c.applyResult(result(const [FoundHost(ip: '192.168.1.10')]), DateTime(2026, 1, 2));
    expect(c.devices.length, 1);
    expect(c.devices.single.name, 'Samsung-TV');
    expect(alerted, isEmpty);
  });

  test('rename refuses an empty name; opening a device clears New', () async {
    await c.applyResult(result(const [FoundHost(ip: '192.168.1.1')]), DateTime(2026, 1, 1));
    await c.applyResult(
        result(const [FoundHost(ip: '192.168.1.1'), FoundHost(ip: '192.168.1.2')]), DateTime(2026, 1, 2));
    final id = c.devices.first.id;
    expect(await c.rename(id, '   '), isFalse);
    expect(await c.rename(id, ' Sarra phone '), isTrue);
    expect(c.deviceById(id)!.name, 'Sarra phone');
    await c.markSeen(id);
    expect(c.newCount, 0);
  });

  test('no alert when notifications are off', () async {
    await c.setNotifications(false);
    await c.applyResult(result(const [FoundHost(ip: '192.168.1.1')]), DateTime(2026, 1, 1));
    await c.applyResult(
        result(const [FoundHost(ip: '192.168.1.1'), FoundHost(ip: '192.168.1.2')]), DateTime(2026, 1, 2));
    expect(alerted, isEmpty);
    expect(c.newCount, 1);
  });

  test("first-scan devices are trusted; a new one is not until It's mine", () async {
    await c.applyResult(result(const [FoundHost(ip: '192.168.1.1')]), DateTime(2026, 1, 1));
    await c.applyResult(
        result(const [FoundHost(ip: '192.168.1.1'), FoundHost(ip: '192.168.1.2')]), DateTime(2026, 1, 2));
    expect(c.deviceById('ip:192.168.1.1')!.trusted, isTrue);
    final stranger = c.deviceById('ip:192.168.1.2')!;
    expect(stranger.trusted, isFalse);

    await c.setTrusted(stranger.id, true);
    expect(stranger.trusted, isTrue);
    expect(stranger.statusLabel, 'Online'); // no longer New
  });

  test('an untrusted device coming back is alerted again; a trusted one is not', () async {
    const router = FoundHost(ip: '192.168.1.1');
    const a = FoundHost(ip: '192.168.1.2');
    const b = FoundHost(ip: '192.168.1.3');
    await c.applyResult(result(const [router]), DateTime(2026, 1, 1));
    await c.applyResult(result(const [router, a, b]), DateTime(2026, 1, 2));
    await c.setTrusted('ip:192.168.1.3', true);
    alerted.clear();
    for (var day = 3; day <= 4; day++) {
      await c.applyResult(result(const [router]), DateTime(2026, 1, day)); // both leave (2 missed scans)
    }
    await c.applyResult(result(const [router, a, b]), DateTime(2026, 1, 5));
    expect(alerted.map((d) => d.ip), ['192.168.1.2']);
  });
}
