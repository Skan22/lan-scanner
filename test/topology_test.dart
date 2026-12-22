import 'package:flutter_test/flutter_test.dart';
import 'package:lan_scanner/models/device.dart';
import 'package:lan_scanner/models/device_type.dart';
import 'package:lan_scanner/models/topology.dart';

void main() {
  final now = DateTime(2026, 12, 22);
  Device device(String ip, {String? hostname, bool trusted = false}) => Device(
      id: 'ip:$ip', ip: ip, hostname: hostname, firstSeen: now, lastSeen: now, trusted: trusted, latencyMs: 7);

  test('the gateway is the center, the others go around with their type and state', () {
    final t = Topology.fromDevices(
        [device('192.168.1.9', hostname: 'Samsung-TV', trusted: true), device('192.168.1.1')],
        gatewayIp: '192.168.1.1');
    expect(t.center.id, 'ip:192.168.1.1');
    expect(t.center.type, DeviceType.router);
    final tv = t.others.single;
    expect((tv.type, tv.trusted, tv.online, tv.latencyMs), (DeviceType.tv, true, true, 7));
  });

  test('no known gateway: a drawn router takes the center and no device is lost', () {
    final t = Topology.fromDevices([device('192.168.1.1'), device('192.168.1.2')]);
    expect(t.center.id, Topology.virtualRouterId);
    expect(t.others.length, 2);
    expect(Topology.fromDevices(const []).others, isEmpty);
  });

  test('reads the hub answer; an unknown type does not break the map', () {
    final t = Topology.fromJson({
      'nodes': [
        {'id': 1, 'name': 'Box', 'ip': '192.168.1.1', 'type': 'router', 'online': true, 'trusted': true, 'isNew': false, 'isGateway': true, 'latencyMs': 2},
        {'id': 2, 'name': 'Thing', 'ip': '192.168.1.8', 'type': 'toaster', 'online': false, 'trusted': false, 'isNew': true, 'isGateway': false, 'latencyMs': null},
      ],
      'links': <Object>[],
    });
    expect(t.center.name, 'Box');
    expect((t.others.single.id, t.others.single.type, t.others.single.isNew), ('2', DeviceType.unknown, true));
  });
}
