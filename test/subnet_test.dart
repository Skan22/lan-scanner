import 'package:flutter_test/flutter_test.dart';
import 'package:lan_scanner/engine/subnet.dart';

void main() {
  group('SubnetCalculator', () {
    test('returns 254 host addresses for a /24 network', () {
      final subnet = SubnetCalculator.fromCidr('192.168.1.0/24');
      expect(subnet.hostCount, 254);
      final hosts = subnet.hosts();
      expect(hosts.length, 254);
      expect(hosts.first, '192.168.1.1');
      expect(hosts.last, '192.168.1.254');
    });

    test('returns 2 host addresses for a /30 network', () {
      final subnet = SubnetCalculator.fromCidr('192.168.1.0/30');
      expect(subnet.hostCount, 2);
      expect(subnet.hosts(), ['192.168.1.1', '192.168.1.2']);
    });

    test('finds the network from a phone IP and netmask', () {
      final subnet = SubnetCalculator.fromIpAndMask('10.0.5.37', '255.255.252.0');
      expect(subnet.cidr, '10.0.4.0/22');
      expect(subnet.hosts().first, '10.0.4.1');
      expect(subnet.hosts().last, '10.0.7.254');
    });

    test('rejects invalid input', () {
      expect(() => SubnetCalculator.fromCidr('not-a-cidr'), throwsArgumentError);
      expect(() => SubnetCalculator.fromCidr('192.168.1.0'), throwsArgumentError);
      expect(() => SubnetCalculator.fromCidr('192.168.1.300/24'), throwsArgumentError);
      expect(() => SubnetCalculator.fromIpAndMask('192.168.1.5', '255.0.255.0'), throwsArgumentError);
    });

    test('a /16 has 65534 hosts', () {
      final subnet = SubnetCalculator.fromCidr('172.16.40.1/16');
      expect(subnet.cidr, '172.16.0.0/16');
      expect(subnet.hostCount, 65534);
      expect(subnet.hosts().first, '172.16.0.1');
      expect(subnet.hosts().last, '172.16.255.254');
    });

    test('a host address is rounded down to its network', () {
      expect(SubnetCalculator.fromCidr('192.168.1.77/24').cidr, '192.168.1.0/24');
      expect(SubnetCalculator.fromCidr('192.168.1.77/26').cidr, '192.168.1.64/26');
    });

    test("a /23 (this PC's network) spans two /24 blocks", () {
      final hosts = SubnetCalculator.fromIpAndMask('192.168.4.39', '255.255.254.0').hosts();
      expect(hosts.length, 510);
      expect(hosts, containsAll(['192.168.4.255', '192.168.5.0'])); // valid hosts inside a /23
      expect(hosts.last, '192.168.5.254');
    });

    test('/31 and /32 edge cases', () {
      expect(SubnetCalculator.fromCidr('10.0.0.0/31').hosts(), ['10.0.0.0', '10.0.0.1']);
      expect(SubnetCalculator.fromCidr('10.0.0.9/32').hosts(), ['10.0.0.9']);
    });

    test('empty input and a bad prefix are refused', () {
      expect(() => SubnetCalculator.fromCidr('  '), throwsFormatException);
      expect(() => SubnetCalculator.fromCidr('10.0.0.0/33'), throwsArgumentError);
      expect(() => SubnetCalculator.fromIpAndMask('10.0.0.1', 'abc'), throwsArgumentError);
    });
  });
}
