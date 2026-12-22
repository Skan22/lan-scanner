import 'package:flutter_test/flutter_test.dart';
import 'package:lan_scanner/engine/map_layout.dart';
import 'package:lan_scanner/engine/projection.dart';
import 'package:lan_scanner/models/device_type.dart';
import 'package:lan_scanner/models/topology.dart';

TopologyNode node(String id, [DeviceType type = DeviceType.phone]) => TopologyNode(
    id: id, name: id, ip: '10.0.0.$id', type: type, online: true, trusted: true, isNew: false, isGateway: false);

double distance(Vec3 a, Vec3 b) => Vec3(a.x - b.x, a.y - b.y, a.z - b.z).length;

void main() {
  test('each type has its own shell', () {
    final places = MapLayout().place([node('1'), node('2', DeviceType.tv)]);
    expect(places['1']!.length, closeTo(MapLayout.radii[DeviceType.phone]!, 1e-9));
    expect(places['2']!.length, closeTo(MapLayout.radii[DeviceType.tv]!, 1e-9));
  });

  test('a device keeps its place when others arrive, leave or change order', () {
    final layout = MapLayout();
    final before = layout.place([node('1'), node('2'), node('3')]);
    final after = layout.place([node('9'), node('3'), node('2')]);
    expect(distance(after['2']!, before['2']!), 0);
    expect(distance(after['3']!, before['3']!), 0);
    expect(distance(after['9']!, before['1']!), 0); // takes the free place
  });

  test('a device whose type becomes known moves to the right shell', () {
    final layout = MapLayout()..place([node('1', DeviceType.unknown)]);
    expect(layout.place([node('1', DeviceType.printer)])['1']!.length, closeTo(MapLayout.radii[DeviceType.printer]!, 1e-9));
  });

  test('50 devices of one type never sit on each other', () {
    final places = MapLayout().place([for (var i = 0; i < 50; i++) node('$i')]).values.toList();
    for (var i = 0; i < 50; i++) {
      for (var j = 0; j < i; j++) {
        expect(distance(places[i], places[j]), greaterThan(0.1), reason: '$i and $j');
      }
    }
  });
}
