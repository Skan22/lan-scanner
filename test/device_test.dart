import 'package:flutter_test/flutter_test.dart';
import 'package:lan_scanner/models/device.dart';
import 'package:lan_scanner/models/device_event.dart';

Device device({String? mac, String? hostname, String? vendor, String? label}) => Device(
    id: 'x', ip: '192.168.1.5', mac: mac, hostname: hostname, vendor: vendor, label: label,
    firstSeen: DateTime(2026), lastSeen: DateTime(2026));

void main() {
  test('name ladder: label → hostname → vendor → IP', () {
    expect(device(label: 'Mine', hostname: 'h', vendor: 'v').name, 'Mine');
    expect(device(hostname: 'h', vendor: 'v').name, 'h');
    expect(device(vendor: 'v').name, 'v');
    expect(device().name, '192.168.1.5');
  });

  test('identity key: MAC, else hostname (any case), else IP', () {
    expect(Device.keyFor(ip: '1.1.1.1', mac: 'AA:BB', hostname: 'h'), 'mac:AA:BB');
    expect(Device.keyFor(ip: '1.1.1.1', hostname: 'Samsung-TV'), 'host:samsung-tv');
    expect(Device.keyFor(ip: '1.1.1.1'), 'ip:1.1.1.1');
  });

  test('private (random) MAC: 2nd hex digit 2, 6, A or E', () {
    for (final mac in ['02:00:00:00:00:01', 'A6:11:22:33:44:55', 'da:11:22:33:44:55', 'FE:00:00:00:00:00']) {
      expect(device(mac: mac).hasPrivateMac, isTrue, reason: mac);
    }
    expect(device(mac: 'F0:D1:A9:12:34:56').hasPrivateMac, isFalse);
    expect(device().hasPrivateMac, isFalse); // hidden by Android is not "private"
  });

  test('device and event survive a trip through the database format', () {
    final d = device(mac: 'F0:D1:A9:12:34:56', label: 'Phone')..isNew = true;
    final back = Device.fromMap(d.toMap());
    expect([back.mac, back.label, back.isNew, back.firstSeen], [d.mac, 'Phone', true, d.firstSeen]);

    final e = DeviceEvent(type: EventType.renamed, at: DateTime(2026, 2, 3), deviceId: 'x', detail: 'a → b');
    final eBack = DeviceEvent.fromMap(e.toMap());
    expect([eBack.type, eBack.at, eBack.detail], [EventType.renamed, e.at, 'a → b']);
  });

  test('time ago', () {
    final now = DateTime(2026, 1, 2, 12);
    expect(timeAgo(now.subtract(const Duration(seconds: 20)), now), 'Just now');
    expect(timeAgo(now.subtract(const Duration(minutes: 5)), now), '5 min ago');
    expect(timeAgo(now.subtract(const Duration(hours: 3)), now), '3 h ago');
    expect(timeAgo(now.subtract(const Duration(days: 2)), now), '2 d ago');
  });
}
