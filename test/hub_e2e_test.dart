// The real app code against a real hub. Start one, then run it on purpose (PowerShell):
//   $env:HUB_URL='127.0.0.1:8000'; $env:PAIRING_CODE='123456'; flutter test test/hub_e2e_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lan_scanner/controllers/hub_controller.dart';
import 'package:lan_scanner/engine/network_scanner.dart';

void main() {
  final url = Platform.environment['HUB_URL'];
  test('two phones: pair, sync, live alert, trust', () async {
    final code = Platform.environment['PAIRING_CODE'] ?? '123456';
    final alerts = <HubAlert>[];
    final run = DateTime.now().millisecondsSinceEpoch;
    final a = HubController(defaultClientName: 'e2e-A-$run', onAlert: (x) async => alerts.add(x));
    final b = HubController(defaultClientName: 'e2e-B-$run');
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    await a.load();
    await b.load();
    expect(await a.pair(address: url!, code: code, phoneName: a.clientName), isTrue, reason: '${a.error}');
    expect(await b.pair(address: url, code: code, phoneName: b.clientName), isTrue, reason: '${b.error}');

    // A network of its own, so the hub's other data does not matter.
    final cidr = '10.${run % 200}.${run ~/ 1000 % 250}.0/24';
    final net = cidr.replaceFirst('.0/24', '');
    final router = FoundHost(ip: '$net.1', hostname: 'router-$run');
    final stranger = FoundHost(ip: '$net.66', hostname: 'stranger-$run', openPorts: const [445], latencyMs: 8);
    Future<void> scan(HubController hub, List<FoundHost> hosts) {
      final now = DateTime.now();
      return hub.scanFinished(ScanResult(cidr: cidr, ssid: 'e2e', gatewayIp: '$net.1', hosts: hosts), now, now);
    }

    await scan(a, [router]); // baseline
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await scan(b, [router, stranger]);
    for (var i = 0; i < 100 && alerts.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(alerts.single.body, contains('stranger-$run'));

    final node = b.topology!.others.firstWhere((n) => n.name == 'stranger-$run');
    expect([node.trusted, node.isNew, node.latencyMs], [false, true, 8]);
    expect(await b.patchDevice(int.parse(node.id), trusted: true, label: 'Known now'), isTrue);
    expect(b.topology!.others.firstWhere((n) => n.id == node.id).name, 'Known now');
  }, skip: url == null ? 'set HUB_URL to test against a running hub' : false);
}
