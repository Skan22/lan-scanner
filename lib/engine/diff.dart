import '../models/device_event.dart';

/// Compares two scans. `before` and `after` map device id → IP of the devices online.
/// `known` = every id ever stored. On the very first scan (`baseline`) nothing is "new".
/// Pure: same input, same events. The 2-missed-scans rule is applied before, in ScanController.
class DiffEngine {
  static List<DeviceEvent> diff({
    required Map<String, String> before,
    required Map<String, String> after,
    required Set<String> known,
    required DateTime at,
    bool baseline = false,
  }) {
    final events = <DeviceEvent>[];
    if (baseline) return events;

    after.forEach((id, ip) {
      if (!known.contains(id)) {
        events.add(DeviceEvent(type: EventType.newDevice, at: at, deviceId: id, detail: ip));
      } else if (!before.containsKey(id)) {
        events.add(DeviceEvent(type: EventType.joined, at: at, deviceId: id, detail: ip));
      } else if (before[id] != ip) {
        events.add(DeviceEvent(type: EventType.ipChanged, at: at, deviceId: id, detail: '${before[id]} → $ip'));
      }
    });
    before.forEach((id, ip) {
      if (!after.containsKey(id)) {
        events.add(DeviceEvent(type: EventType.left, at: at, deviceId: id, detail: ip));
      }
    });
    return events;
  }
}
