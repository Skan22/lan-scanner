import 'device.dart';
import 'device_type.dart';

/// One dot on the 3D map: a device of this phone, or one the hub knows.
class TopologyNode {
  const TopologyNode({
    required this.id,
    required this.name,
    required this.ip,
    required this.type,
    required this.online,
    required this.trusted,
    required this.isNew,
    required this.isGateway,
    this.latencyMs,
  });

  final String id; // the app's device id, or the hub's number as text
  final String name;
  final String ip;
  final DeviceType type;
  final bool online;
  final bool trusted;
  final bool isNew;
  final bool isGateway;
  final int? latencyMs;

  factory TopologyNode.fromDevice(Device d, {String? gatewayIp}) => TopologyNode(
        id: d.id,
        name: d.name,
        ip: d.ip,
        type: d.typeOn(gatewayIp),
        online: d.isOnline,
        trusted: d.trusted,
        isNew: d.isNew,
        isGateway: d.ip == gatewayIp,
        latencyMs: d.latencyMs,
      );

  factory TopologyNode.fromJson(Map<String, dynamic> j) => TopologyNode(
        id: '${j['id']}',
        name: j['name'] as String,
        ip: (j['ip'] as String?) ?? '',
        type: DeviceType.fromName(j['type'] as String?),
        online: j['online'] == true,
        trusted: j['trusted'] == true,
        isNew: j['isNew'] == true,
        isGateway: j['isGateway'] == true,
        latencyMs: (j['latencyMs'] as num?)?.round(),
      );
}

/// The network as a star: the router in the middle ([center]), everything else around it.
class Topology {
  const Topology({required this.center, required this.others});

  /// The id of the drawn-only router used when no scan has told us the real one yet.
  static const virtualRouterId = '0';

  final TopologyNode center;
  final List<TopologyNode> others;

  factory Topology.fromNodes(Iterable<TopologyNode> nodes) {
    final center = nodes.where((n) => n.isGateway).firstOrNull;
    return Topology(
      center: center ??
          const TopologyNode(
              id: virtualRouterId, name: 'Router', ip: '', type: DeviceType.router,
              online: true, trusted: true, isNew: false, isGateway: true),
      others: [for (final n in nodes) if (!identical(n, center)) n],
    );
  }

  factory Topology.fromDevices(Iterable<Device> devices, {String? gatewayIp}) =>
      Topology.fromNodes([for (final d in devices) TopologyNode.fromDevice(d, gatewayIp: gatewayIp)]);

  /// The hub's `GET /topology` answer.
  factory Topology.fromJson(Map<String, dynamic> json) => Topology.fromNodes(
      [for (final n in json['nodes'] as List) TopologyNode.fromJson(n as Map<String, dynamic>)]);
}
