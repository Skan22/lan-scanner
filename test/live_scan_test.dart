// Real scan of the network this PC is on. Run it on purpose (PowerShell):
//   $env:LIVE=1; flutter test test/live_scan_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lan_scanner/engine/naming_ladder.dart';
import 'package:lan_scanner/engine/network_scanner.dart';
import 'package:lan_scanner/engine/subnet.dart';

void main() {
  test(
    'sweeps the local /24 and names what it finds',
    () async {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      // Prefer the Wi-Fi adapter over VirtualBox / VMware virtual ones.
      final wifi = interfaces.where((i) => RegExp('wi-?fi|wlan', caseSensitive: false).hasMatch(i.name));
      final ip = (wifi.isNotEmpty ? wifi : interfaces)
          .expand((i) => i.addresses)
          .map((a) => a.address)
          .firstWhere((a) => a.startsWith('192.168.') || a.startsWith('10.') || a.startsWith('172.'));
      final scanner = NetworkScanner(NamingLadder.fromCsv(File('assets/oui.csv').readAsStringSync()));
      final watch = Stopwatch()..start();
      // LIVE_CIDR picks the network by hand when the guess above is wrong, e.g. 192.168.4.0/23.
      final subnet = SubnetCalculator.fromCidr(Platform.environment['LIVE_CIDR'] ?? '$ip/24');
      final hosts = await scanner.scanSubnet(subnet, (_, _) {});
      final lines = hosts.map((h) => '  ${h.ip}  ${h.mac ?? '-'}  ${h.vendor ?? '-'}  ${h.hostname ?? '-'}');
      // ignore: avoid_print
      print('${hosts.length} hosts in ${watch.elapsed.inSeconds}s from $ip:\n${lines.join('\n')}');
      expect(hosts, isNotEmpty);
    },
    skip: Platform.environment['LIVE'] == null ? 'set LIVE=1 to scan the real network' : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
