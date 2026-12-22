import 'device_type.dart';

/// A machine seen on the network. Fields change as new scans see it.
class Device {
  Device({
    required this.id,
    required this.ip,
    required this.firstSeen,
    required this.lastSeen,
    this.mac,
    this.hostname,
    this.vendor,
    this.label,
    this.isOnline = true,
    this.isNew = false,
    this.trusted = false,
    this.openPorts = const [],
    this.latencyMs,
  });

  /// Stable key across scans: the MAC when we have it, else the hostname, else the IP.
  static String keyFor({required String ip, String? mac, String? hostname}) =>
      mac != null ? 'mac:$mac' : hostname != null ? 'host:${hostname.toLowerCase()}' : 'ip:$ip';

  final String id;
  String ip;
  String? mac;
  String? hostname;
  String? vendor;
  String? label; // name the user typed
  DateTime firstSeen;
  DateTime lastSeen;
  bool isOnline;
  bool isNew; // amber until the user opens it
  bool trusted; // "It's mine": never alerted
  List<int> openPorts; // from the last scan that saw it
  int? latencyMs; // answer time in the last scan that saw it
  int missedScans = 0; // scans in a row without an answer; memory only (all devices start offline)

  /// The naming ladder: the best name we know.
  String get name => label ?? hostname ?? vendor ?? ip;

  DeviceType typeOn(String? gatewayIp) => DeviceType.classify(
      isGateway: ip == gatewayIp, hostname: hostname, vendor: vendor, openPorts: openPorts);

  /// Phones pick a random "private" MAC per network: its 2nd hex digit is 2, 6, A or E. No vendor then.
  bool get hasPrivateMac => mac != null && mac!.length > 1 && '26AE'.contains(mac![1].toUpperCase());

  String get statusLabel => isNew ? 'New' : (isOnline ? 'Online' : 'Offline');

  String get lastSeenLabel => isOnline ? 'Now' : timeAgo(lastSeen);

  Map<String, Object?> toMap() => {
        'id': id,
        'ip': ip,
        'mac': mac,
        'hostname': hostname,
        'vendor': vendor,
        'label': label,
        'first_seen': firstSeen.millisecondsSinceEpoch,
        'last_seen': lastSeen.millisecondsSinceEpoch,
        'is_online': isOnline ? 1 : 0,
        'is_new': isNew ? 1 : 0,
        'trusted': trusted ? 1 : 0,
        'open_ports': openPorts.join(','),
        'latency_ms': latencyMs,
      };

  factory Device.fromMap(Map<String, Object?> m) => Device(
        id: m['id'] as String,
        ip: m['ip'] as String,
        mac: m['mac'] as String?,
        hostname: m['hostname'] as String?,
        vendor: m['vendor'] as String?,
        label: m['label'] as String?,
        firstSeen: DateTime.fromMillisecondsSinceEpoch(m['first_seen'] as int),
        lastSeen: DateTime.fromMillisecondsSinceEpoch(m['last_seen'] as int),
        isOnline: m['is_online'] == 1,
        isNew: m['is_new'] == 1,
        trusted: m['trusted'] == 1,
        openPorts: [for (final p in ((m['open_ports'] as String?) ?? '').split(',')) ?int.tryParse(p)],
        latencyMs: m['latency_ms'] as int?,
      );
}

String two(int n) => n.toString().padLeft(2, '0');

String formatDateTime(DateTime t) => '${two(t.day)}/${two(t.month)}/${t.year} ${two(t.hour)}:${two(t.minute)}';

String timeAgo(DateTime time, [DateTime? now]) {
  final diff = (now ?? DateTime.now()).difference(time);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inHours < 1) return '${diff.inMinutes} min ago';
  if (diff.inDays < 1) return '${diff.inHours} h ago';
  return '${diff.inDays} d ago';
}
