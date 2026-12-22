import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lan_scanner/engine/naming_ladder.dart';
import 'package:lan_scanner/engine/network_scanner.dart';

void main() {
  final ladder = NamingLadder.fromCsv(File('assets/oui.csv').readAsStringSync());

  test('finds the vendor from the MAC prefix', () {
    expect(ladder.vendorFor('F0:D1:A9:12:34:56'), 'Apple');
    expect(ladder.vendorFor('f0-d1-a9-12-34-56'), 'Apple');
    expect(ladder.vendorFor(null), isNull);
  });

  test('no vendor for random private MACs', () {
    expect(ladder.vendorFor('F2:D1:A9:12:34:56'), isNull);
  });

  test('cleans hostnames', () {
    expect(NamingLadder.cleanName('Mahmouds-iPhone.local.'), 'Mahmouds-iPhone');
    expect(NamingLadder.cleanName('android-1234.lan'), 'android-1234');
    expect(NamingLadder.cleanName('printer'), 'printer');
  });

  test('reads the LOCATION header of an SSDP answer', () {
    const answer = 'HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=1800\r\n'
        'Location: http://192.168.1.10:9197/dmr\r\nST: upnp:rootdevice\r\n\r\n';
    expect(NamingLadder.ssdpLocation(answer), 'http://192.168.1.10:9197/dmr');
    expect(NamingLadder.ssdpLocation('HTTP/1.1 200 OK\r\n\r\n'), isNull);
  });

  test('reads the friendlyName of a UPnP description', () {
    const xml = '<root><device><deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>'
        '<friendlyName> [TV] Samsung &amp; Co </friendlyName></device></root>';
    expect(NamingLadder.friendlyName(xml), '[TV] Samsung & Co');
    expect(NamingLadder.friendlyName('<root><friendlyName> </friendlyName></root>'), isNull);
    expect(NamingLadder.friendlyName('<root/>'), isNull);
  });

  test('vendor lookup ignores case, separators and short input', () {
    expect(ladder.vendorFor('f0d1a9123456'), 'Apple');
    expect(ladder.vendorFor('F0:D1'), isNull);
    expect(ladder.vendorFor('00:00:01:00:00:00'), 'Xerox');
    expect(ladder.vendorFor('FC:FF:FF:00:00:00'), isNull); // not in the list
  });

  test('NetBIOS: takes the computer name, not the workgroup; bad packets give nothing', () {
    List<int> entry(String name, int suffix, int flags) => [...name.padRight(15).codeUnits, suffix, flags, 0];
    Uint8List answer(List<List<int>> entries) => Uint8List.fromList([
          ...List.filled(46, 0), 0, 0x21, 0, 1, 0, 0, 0, 0, 0, 0, // header, name, type, class, ttl, length
          entries.length, ...entries.expand((e) => e),
        ]);
    final good = answer([entry('WORKGROUP', 0, 0x84), entry('OFFICE-PC', 0x20, 4), entry('OFFICE-PC', 0, 4)]);
    expect(NamingLadder.netbiosName(good), 'OFFICE-PC');
    expect(NamingLadder.netbiosName(good.sublist(0, 80)), isNull); // cut in the middle
    expect(NamingLadder.netbiosName(Uint8List(0)), isNull);
    expect(NamingLadder.netbiosName(answer([entry('BAD\x01NAME', 0, 4)])), isNull);
  });

  test('this phone and the router are named; the others are left alone', () {
    final hosts = NetworkScanner.nameOwnHosts(const [
      FoundHost(ip: '192.168.1.1', hostname: 'dev.opt'),
      FoundHost(ip: '192.168.1.5'),
      FoundHost(ip: '192.168.1.9'),
    ], ownIp: '192.168.1.5', gateway: '192.168.1.1');
    expect(hosts.map((h) => h.hostname), ['Router (dev.opt)', 'This phone', null]);
    final nameless = NetworkScanner.nameOwnHosts(const [FoundHost(ip: '192.168.1.1')],
        ownIp: '192.168.1.5', gateway: '192.168.1.1');
    expect(nameless.single.hostname, 'Router (192.168.1.1)');
  });
}
