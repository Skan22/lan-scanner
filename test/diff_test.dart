import 'package:flutter_test/flutter_test.dart';
import 'package:lan_scanner/engine/diff.dart';
import 'package:lan_scanner/models/device_event.dart';

void main() {
  final at = DateTime(2026, 11, 16);

  test('first scan creates no events', () {
    expect(DiffEngine.diff(before: {}, after: {'a': '1'}, known: {}, at: at, baseline: true), isEmpty);
  });

  test('detects new, joined, left and IP changed', () {
    final events = DiffEngine.diff(
      before: {'tv': '192.168.1.10', 'pc': '192.168.1.42'},
      after: {'tv': '192.168.1.11', 'phone': '192.168.1.23', 'printer': '192.168.1.25'},
      known: {'tv', 'pc', 'printer'},
      at: at,
    );
    final byDevice = {for (final e in events) e.deviceId: e.type};
    expect(byDevice, {
      'tv': EventType.ipChanged,
      'phone': EventType.newDevice,
      'printer': EventType.joined,
      'pc': EventType.left,
    });
    expect(events.firstWhere((e) => e.deviceId == 'tv').detail, '192.168.1.10 → 192.168.1.11');
  });
}
