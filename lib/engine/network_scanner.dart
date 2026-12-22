import 'package:network_info_plus/network_info_plus.dart';

import '../data/oui_lookup_service.dart';
import 'android_net.dart';
import 'naming_ladder.dart';
import 'prober.dart';
import 'subnet.dart';

class FoundHost {
  const FoundHost({required this.ip, this.mac, this.hostname, this.vendor});
  final String ip;
  final String? mac;
  final String? hostname;
  final String? vendor;
}

class ScanResult {
  const ScanResult({required this.cidr, required this.ssid, required this.hosts});
  final String cidr;
  final String ssid;
  final List<FoundHost> hosts;
}

class NoWifiException implements Exception {}

typedef Progress = void Function(int done, int total);

/// One full scan: find our subnet → sweep it → read MACs → name each host.
class NetworkScanner {
  NetworkScanner(this.naming, {Prober? prober}) : prober = prober ?? Prober();

  final NamingLadder naming;
  final Prober prober;

  Future<ScanResult> scan(Progress onProgress) async {
    final info = NetworkInfo();
    final String ip;
    String? gateway;
    SubnetCalculator subnet;
    if (AndroidNet.isAndroid) {
      // network_info_plus gives the default network's IP: mobile data when the Wi-Fi has no internet.
      final wifi = await AndroidNet.wifi();
      if (wifi == null) throw NoWifiException();
      ip = wifi.ip;
      gateway = wifi.gateway;
      subnet = SubnetCalculator.fromCidr('${wifi.ip}/${wifi.prefix}');
    } else {
      final wifiIp = await info.getWifiIP();
      if (wifiIp == null || wifiIp.isEmpty) throw NoWifiException();
      ip = wifiIp;
      final mask = await info.getWifiSubmask();
      subnet = SubnetCalculator.fromIpAndMask(ip, (mask == null || mask.isEmpty) ? '255.255.255.0' : mask);
    }
    // shortcut: networks bigger than /22 (1022 addresses, ~20 s) are cut to our own /24; add a setting if users need more.
    if (subnet.prefixLength < 22) subnet = SubnetCalculator.fromCidr('$ip/24');

    // SSID needs the location permission on Android; without it we just say "Wi-Fi".
    final rawSsid = (await info.getWifiName())?.replaceAll('"', '');
    final ssid = (rawSsid == null || rawSsid.isEmpty || rawSsid == '<unknown ssid>') ? 'Wi-Fi' : rawSsid;

    final hosts = await scanSubnet(subnet, onProgress);
    return ScanResult(cidr: subnet.cidr, ssid: ssid, hosts: nameOwnHosts(hosts, ownIp: ip, gateway: gateway));
  }

  /// The two devices we can always recognise: this phone, and the router (the Wi-Fi's gateway).
  static List<FoundHost> nameOwnHosts(List<FoundHost> hosts, {required String ownIp, String? gateway}) => [
        for (final h in hosts)
          if (h.ip == ownIp)
            FoundHost(ip: h.ip, mac: h.mac, vendor: h.vendor, hostname: 'This phone')
          else if (h.ip == gateway)
            // Never just "Router": the name is the device's identity, and every network has a router.
            FoundHost(ip: h.ip, mac: h.mac, vendor: h.vendor, hostname: 'Router (${h.hostname ?? h.ip})')
          else
            h,
      ];

  Future<List<FoundHost>> scanSubnet(SubnetCalculator subnet, Progress onProgress) async {
    final alive = await prober.sweep(subnet.hosts(), onProgress: onProgress);
    final macs = await Prober.readArpTable();
    await AndroidNet.multicastLock(true);
    final Map<String, String> names;
    try {
      names = await naming.hostnames(alive);
    } finally {
      await AndroidNet.multicastLock(false);
    }
    return [
      for (final ip in alive)
        FoundHost(ip: ip, mac: macs[ip], hostname: names[ip], vendor: naming.vendorFor(macs[ip])),
    ];
  }
}

/// Fake network used in the browser (no raw sockets there) and in widget tests.
class DemoScanner implements NetworkScanner {
  DemoScanner({this.hosts = demoHosts});

  final List<FoundHost> hosts;

  static const demoHosts = [
    FoundHost(ip: '192.168.1.1', vendor: 'TP-Link', mac: '50:C7:BF:12:34:56'),
    FoundHost(ip: '192.168.1.10', hostname: 'Samsung-TV'),
    FoundHost(ip: '192.168.1.23', hostname: 'Sarras-iPhone'),
    FoundHost(ip: '192.168.1.42', hostname: 'DESKTOP-OFFICE'),
  ];

  @override
  NamingLadder get naming => NamingLadder(OuiLookupService(const {}));
  @override
  Prober get prober => Prober();

  @override
  Future<ScanResult> scan(Progress onProgress) async {
    for (var i = 1; i <= 254; i += 23) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      onProgress(i, 254);
    }
    onProgress(254, 254);
    return ScanResult(cidr: '192.168.1.0/24', ssid: 'Dar_WiFi 5G (demo)', hosts: hosts);
  }

  @override
  Future<List<FoundHost>> scanSubnet(SubnetCalculator subnet, Progress onProgress) async => hosts;
}
