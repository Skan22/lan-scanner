import 'dart:math' as math;

import '../models/device_type.dart';
import '../models/topology.dart';
import 'projection.dart';

/// Gives every device a place on the shell of its type. Remembers the places, so a device does
/// not move when others arrive or leave.
class MapLayout {
  static const radii = {
    DeviceType.router: 0.75, // a second router or repeater; the main one is the center
    DeviceType.phone: 1.05,
    DeviceType.computer: 1.35,
    DeviceType.tv: 1.65,
    DeviceType.iot: 1.95,
    DeviceType.printer: 2.2,
    DeviceType.unknown: 2.45,
  };

  /// What must fit on the screen: the last shell and a margin for its labels.
  static const worldRadius = 3.05;

  final Map<String, ({DeviceType type, int slot})> _places = {};

  Map<String, Vec3> place(List<TopologyNode> nodes) {
    final ids = {for (final n in nodes) n.id};
    _places.removeWhere((id, _) => !ids.contains(id));
    final taken = <DeviceType, Set<int>>{for (final t in DeviceType.values) t: {}};
    for (final n in nodes) {
      final place = _places[n.id];
      if (place == null) continue;
      if (place.type == n.type) {
        taken[n.type]!.add(place.slot);
      } else {
        _places.remove(n.id); // now known to be a TV: it moves to the TV shell
      }
    }
    return {
      for (final n in nodes)
        n.id: _position(n.type, (_places[n.id] ??= (type: n.type, slot: _firstFree(taken[n.type]!))).slot),
    };
  }

  static int _firstFree(Set<int> taken) {
    var slot = 0;
    while (!taken.add(slot)) {
      slot++;
    }
    return slot;
  }

  /// Slots turn by the golden angle, which spreads any number of points without lining them up.
  static Vec3 _position(DeviceType type, int slot) {
    const golden = 2.399963;
    final angle = slot * golden + type.index * 1.1;
    final height = (_halves(slot + 1) - 0.5) * 1.5; // -0.75..0.75 of the radius: a thick disc
    final flat = math.sqrt(1 - height * height);
    final r = radii[type]!;
    return Vec3(math.cos(angle) * flat * r, height * r, math.sin(angle) * flat * r);
  }

  /// 1/2, 1/4, 3/4, 1/8, 5/8…: each new value falls in the largest gap left.
  static double _halves(int n) {
    var value = 0.0;
    for (var part = 0.5; n > 0; n >>= 1, part /= 2) {
      if (n.isOdd) value += part;
    }
    return value;
  }
}
