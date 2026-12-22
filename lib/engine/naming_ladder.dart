import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:multicast_dns/multicast_dns.dart';

import '../data/oui_lookup_service.dart';

/// Finds a human name for each address. The display order is:
/// user label → mDNS name → SSDP (UPnP) name → reverse DNS (often the DHCP hostname) → NetBIOS (Windows PCs) → vendor → IP.
class NamingLadder {
  NamingLadder(this.oui);

  factory NamingLadder.fromCsv(String csv) => NamingLadder(OuiLookupService.fromCsv(csv));

  final OuiLookupService oui;

  /// Step 1 of the ladder: the maker, from the MAC prefix.
  String? vendorFor(String? mac) => oui.vendorFor(mac);

  /// Hostnames for many addresses at once: mDNS, then SSDP, then reverse DNS and NetBIOS for the rest.
  Future<Map<String, String>> hostnames(List<String> ips,
      {Duration timeout = const Duration(seconds: 2)}) async {
    // Both are multicast and wait `timeout` for answers: ask in parallel.
    final multicast = await Future.wait([_mdnsNames(ips, timeout), _ssdpNames(ips.toSet(), timeout)]);
    final names = {...multicast[1], ...multicast[0]}; // mDNS wins over SSDP
    final missing = ips.where((ip) => !names.containsKey(ip)).toList();
    final netbios = netbiosNames(missing.toSet(), timeout); // runs while reverse DNS waits
    final reverse = await Future.wait(missing.map((ip) => reverseDns(ip, timeout)));
    for (var i = 0; i < missing.length; i++) {
      if (reverse[i] != null) names[missing[i]] = reverse[i]!;
    }
    return {...await netbios, ...names}; // reverse DNS wins over NetBIOS
  }

  static Future<String?> reverseDns(String ip, Duration timeout) async {
    try {
      final host = (await InternetAddress(ip).reverse().timeout(timeout)).host;
      return host == ip ? null : cleanName(host);
    } catch (_) {
      return null;
    }
  }

  /// NetBIOS "node status" question: "which names do you have?". Always the same 50 bytes.
  static final _netbiosQuery = [
    0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, // header: one question
    32, ...'CK'.codeUnits, ...('A' * 30).codeUnits, 0, // the name "*", encoded
    0, 0x21, 0, 1, // type NBSTAT, class IN
  ];

  /// Asks each address for its Windows computer name (UDP port 137).
  static Future<Map<String, String>> netbiosNames(Set<String> ips, Duration timeout) async {
    final names = <String, String>{};
    if (ips.isEmpty) return names;
    RawDatagramSocket? socket;
    try {
      final s = socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      s.listen((event) {
        final packet = event == RawSocketEvent.read ? s.receive() : null;
        if (packet == null || !ips.contains(packet.address.address)) return;
        final name = netbiosName(packet.data);
        if (name != null) names[packet.address.address] = name;
      }, onError: (_) {}); // Windows reports a closed port here: that host just has no name
      for (final ip in ips) {
        s.send(_netbiosQuery, InternetAddress(ip), 137);
      }
      await Future<void>.delayed(timeout);
    } catch (_) {
      // UDP refused: no NetBIOS names, the other steps still count.
    } finally {
      socket?.close();
    }
    return names;
  }

  /// The computer name in a node status answer: the entry with suffix 0 that is not a group (workgroup).
  static String? netbiosName(Uint8List data) {
    const count = 56, entrySize = 18; // 15 characters, 1 suffix byte, 2 flag bytes
    if (data.length <= count || data[46] != 0 || data[47] != 0x21) return null;
    for (var i = 0; i < data[count]; i++) {
      final start = count + 1 + i * entrySize;
      if (start + entrySize > data.length) return null;
      final isGroup = data[start + 16] & 0x80 != 0;
      if (data[start + 15] != 0 || isGroup) continue;
      final name = String.fromCharCodes(data, start, start + 15).trim();
      return RegExp(r'^[\x20-\x7E]+$').hasMatch(name) ? name : null;
    }
    return null;
  }

  /// Asks the LAN "who is 192.168.1.10?" over multicast DNS (Apple, Chromecast, printers answer).
  static Future<Map<String, String>> _mdnsNames(List<String> ips, Duration timeout) async {
    final names = <String, String>{};
    final client = MDnsClient(rawDatagramSocketFactory: _bind);
    try {
      await client.start();
      await Future.wait(ips.map((ip) async {
        final query = '${ip.split('.').reversed.join('.')}.in-addr.arpa';
        await for (final record in client.lookup<PtrResourceRecord>(
            ResourceRecordQuery.serverPointer(query),
            timeout: timeout)) {
          names[ip] = cleanName(record.domainName);
          break;
        }
      }));
    } catch (_) {
      // Multicast blocked (some Wi-Fi networks, the emulator): fall back to reverse DNS.
    } finally {
      client.stop();
    }
    return names;
  }

  /// Some Android phones refuse SO_REUSEPORT ("Protocol not available"): retry without it.
  static Future<RawDatagramSocket> _bind(dynamic host, int port,
      {bool reuseAddress = true, bool reusePort = false, int ttl = 1}) async {
    try {
      return await RawDatagramSocket.bind(host, port, reuseAddress: reuseAddress, reusePort: reusePort, ttl: ttl);
    } on SocketException {
      return RawDatagramSocket.bind(host, port, reuseAddress: reuseAddress, ttl: ttl);
    }
  }

  /// Asks UPnP devices (smart TVs, routers, media boxes) to announce themselves, then reads their
  /// `<friendlyName>` from the description file each one points to.
  static Future<Map<String, String>> _ssdpNames(Set<String> ips, Duration timeout) async {
    final locations = <String, String>{}; // ip → description URL
    RawDatagramSocket? socket;
    try {
      final s = socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      s.listen((event) {
        final packet = event == RawSocketEvent.read ? s.receive() : null;
        if (packet == null) return;
        final ip = packet.address.address;
        final location = ssdpLocation(String.fromCharCodes(packet.data));
        // Only follow a URL on the device that answered: a LAN device must not send us elsewhere.
        if (ips.contains(ip) && location != null && Uri.tryParse(location)?.host == ip) {
          locations.putIfAbsent(ip, () => location);
        }
      }, onError: (_) {}); // no multicast route, e.g. when this phone is the hotspot: no SSDP names
      const search = 'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\n'
          'MAN: "ssdp:discover"\r\nMX: 1\r\nST: ssdp:all\r\n\r\n';
      for (var i = 0; i < 2; i++) {
        s.send(search.codeUnits, InternetAddress('239.255.255.250'), 1900); // UDP: send twice
      }
      await Future<void>.delayed(timeout);
    } catch (_) {
      // Multicast blocked: no SSDP names, reverse DNS still runs.
    } finally {
      socket?.close();
    }

    final names = <String, String>{};
    final http = HttpClient()..connectionTimeout = timeout;
    await Future.wait(locations.entries.map((e) async {
      try {
        final response = await (await http.getUrl(Uri.parse(e.value))).close().timeout(timeout);
        final name = friendlyName(await response.transform(utf8.decoder).join().timeout(timeout));
        if (name != null) names[e.key] = name;
      } catch (_) {
        // Description file unreachable: no name from this device.
      }
    }));
    http.close(force: true);
    return names;
  }

  /// The `LOCATION:` header of an SSDP answer.
  static String? ssdpLocation(String response) =>
      RegExp(r'^location:\s*(\S+)', caseSensitive: false, multiLine: true).firstMatch(response)?.group(1);

  /// `<friendlyName>Living Room TV</friendlyName>` → "Living Room TV"
  static String? friendlyName(String xml) {
    final name = RegExp(r'<friendlyName>([^<]+)</friendlyName>').firstMatch(xml)?.group(1)?.trim();
    return (name == null || name.isEmpty) ? null : name.replaceAll('&amp;', '&');
  }

  /// "Mahmouds-iPhone.local." → "Mahmouds-iPhone"
  static String cleanName(String host) {
    var name = host.endsWith('.') ? host.substring(0, host.length - 1) : host;
    for (final suffix in ['.local', '.lan', '.home', '.localdomain']) {
      if (name.toLowerCase().endsWith(suffix)) {
        name = name.substring(0, name.length - suffix.length);
      }
    }
    return name;
  }
}
