import 'package:material_ui/material_ui.dart';

import '../controllers/hub_controller.dart';
import '../controllers/scan_controller.dart';
import '../main.dart';
import '../models/device_type.dart';
import '../models/topology.dart';
import '../widgets/network_map.dart';
import 'device_detail_view.dart';

/// Map tab: the network in 3D, as this phone sees it or as the hub does.
class MapScreen extends StatefulWidget {
  const MapScreen({super.key, required this.controller, required this.hub, this.active = true});

  final ScanController controller;
  final HubController hub;
  final bool active; // false while another tab is shown: stops the animation

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  bool _wantHub = false;

  bool get _hubMode => _wantHub && widget.hub.isPaired;

  /// A dot for an address that just answered and has no name yet.
  static const _dotPrefix = 'found:';

  static bool _hasDetails(TopologyNode n) => n.id != Topology.virtualRouterId && !n.id.startsWith(_dotPrefix);

  Topology? _topology() {
    if (_hubMode) return widget.hub.topology;
    final c = widget.controller;
    final known = {for (final d in c.devices) d.ip};
    return Topology.fromNodes([
      for (final d in c.devices) TopologyNode.fromDevice(d, gatewayIp: c.gatewayIp),
      if (c.scanning)
        for (final ip in c.foundIps)
          if (!known.contains(ip))
            TopologyNode(
                id: '$_dotPrefix$ip', name: ip, ip: ip, type: DeviceType.unknown,
                online: true, trusted: false, isNew: false, isGateway: ip == c.gatewayIp),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, widget.hub]),
      builder: (context, _) {
        final c = widget.controller;
        final topology = _topology();
        final hasDevices = topology != null && (topology.others.isNotEmpty || topology.center.ip.isNotEmpty);
        return Scaffold(
          appBar: AppBar(
            title: const Text('Map'),
            backgroundColor: indigo,
            foregroundColor: Colors.white,
            actions: [
              IconButton(
                icon: const Icon(Icons.list),
                tooltip: 'Device list',
                onPressed: hasDevices ? () => _showList(topology) : null,
              ),
              IconButton(
                icon: const Icon(Icons.radar),
                tooltip: 'Scan',
                onPressed: c.scanning ? null : c.runScan,
              ),
            ],
          ),
          backgroundColor: MapPainter.space,
          body: Column(
            children: [
              _toggle(),
              if (c.scanning)
                LinearProgressIndicator(
                    value: c.progressTotal == 0 ? null : c.progressDone / c.progressTotal, semanticsLabel: 'Scanning'),
              if (_problem() case final problem? when hasDevices) _Note(problem),
              Expanded(
                child: hasDevices || c.scanning && !_hubMode
                    ? NetworkMap(
                        topology: topology!,
                        scanning: c.scanning,
                        foundIps: _hubMode ? null : c.foundIps,
                        active: widget.active,
                        onTap: _open,
                      )
                    : _empty(),
              ),
              const _Legend(),
            ],
          ),
        );
      },
    );
  }

  Widget _toggle() {
    final paired = widget.hub.isPaired;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          SegmentedButton<bool>(
            segments: [
              const ButtonSegment(value: false, label: Text('This phone'), icon: Icon(Icons.smartphone)),
              ButtonSegment(value: true, label: const Text('Whole network'), icon: const Icon(Icons.hub), enabled: paired),
            ],
            selected: {_hubMode},
            onSelectionChanged: (choice) => setState(() => _wantHub = choice.single),
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white54,
              selectedBackgroundColor: indigo,
              selectedForegroundColor: Colors.white,
              minimumSize: const Size(0, 48),
            ),
          ),
          if (!paired) const _Note('Pair with a hub in Settings to see the whole network.'),
        ],
      ),
    );
  }

  /// What went wrong, for the current mode. Shown even when an older map is still on screen.
  String? _problem() {
    final hub = widget.hub, c = widget.controller;
    if (_hubMode) {
      return switch (hub.status) {
        HubStatus.unreachable || HubStatus.refused => '${hub.status.label}. This is the last known map.',
        _ => null,
      };
    }
    return c.noWifi ? 'No Wi-Fi. Connect to a network to scan it.' : c.error;
  }

  Widget _empty() {
    final hub = widget.hub, c = widget.controller;
    if (_hubMode) {
      if (hub.status == HubStatus.unreachable || hub.status == HubStatus.refused) {
        return _Message(Icons.cloud_off, hub.error ?? hub.status.label, 'Retry', hub.syncNow);
      }
      if (hub.topology == null) return const Center(child: CircularProgressIndicator(semanticsLabel: 'Loading the map'));
      return _Message(Icons.hub, 'The hub has no devices yet. Scan to send it some.', 'Scan', c.runScan);
    }
    return _Message(
        c.noWifi ? Icons.wifi_off : Icons.radar, _problem() ?? 'No devices yet. Scan to build the map.', 'Scan', c.runScan);
  }

  void _open(TopologyNode node) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _NodeSheet(
        node: node,
        controller: widget.controller,
        hub: widget.hub,
        hubMode: _hubMode,
        hasDetails: _hasDetails(node),
        current: () {
          final t = _topology();
          return t == null ? null : [t.center, ...t.others].where((n) => n.id == node.id).firstOrNull;
        },
      ),
    );
  }

  /// The same devices without 3D: for screen readers, and for a dot that is hard to hit.
  Future<void> _showList(Topology topology) async {
    final node = await showModalBottomSheet<TopologyNode>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          for (final n in [topology.center, ...topology.others])
            ListTile(
              minTileHeight: 56,
              leading: Icon(n.type.icon),
              title: Text(n.name),
              subtitle: Text([if (n.ip.isNotEmpty) n.ip, n.type.label, NodeLook.of(n).label].join(' · ')),
              onTap: () => Navigator.pop(context, n),
            ),
        ],
      ),
    );
    if (node != null && mounted) _open(node);
  }
}

class _NodeSheet extends StatefulWidget {
  const _NodeSheet({
    required this.node,
    required this.controller,
    required this.hub,
    required this.hubMode,
    required this.hasDetails,
    required this.current,
  });

  final TopologyNode node;
  final ScanController controller;
  final HubController hub;
  final bool hubMode;
  final bool hasDetails; // false: a drawn router, or a dot with no device behind it yet
  final TopologyNode? Function() current; // the same device, as it is now

  @override
  State<_NodeSheet> createState() => _NodeSheetState();
}

class _NodeSheetState extends State<_NodeSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _change({String? label, bool? trusted}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final c = widget.controller, id = widget.node.id;
    var ok = true;
    if (widget.hubMode) {
      ok = await widget.hub.patchDevice(int.parse(id), label: label, trusted: trusted);
    } else {
      if (label != null) ok = await c.rename(id, label);
      if (trusted != null) await c.setTrusted(id, trusted);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) _error = widget.hubMode ? widget.hub.error ?? 'The hub refused the change.' : 'This name was refused.';
    });
  }

  Future<void> _rename(TopologyNode n) async {
    final label = await showDialog<String>(context: context, builder: (_) => _RenameDialog(name: n.name));
    if (label != null && mounted) await _change(label: label);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, widget.hub]),
      builder: (context, _) {
        final now = widget.current();
        final n = now ?? widget.node;
        final canEdit = widget.hasDetails && now != null && !_busy; // it may have been deleted meanwhile
        final look = NodeLook.of(n);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                      backgroundColor: indigo, child: Icon(n.type.icon, color: Colors.white, semanticLabel: n.type.label)),
                  title: Text(n.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  subtitle: Text([if (n.ip.isNotEmpty) n.ip, n.type.label].join(' · ')),
                ),
                if (widget.hasDetails) ...[
                  Wrap(
                    spacing: 8,
                    children: [
                      Chip(avatar: Icon(look.badge, size: 18), label: Text(look.label)),
                      Chip(
                          avatar: const Icon(Icons.speed, size: 18),
                          label: Text(n.latencyMs == null ? 'Latency unknown' : '${n.latencyMs} ms')),
                      if (look != NodeLook.trusted && n.trusted) const Chip(label: Text('Trusted')),
                    ],
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (!widget.hubMode)
                        FilledButton.icon(
                          onPressed: canEdit ? () => _openDetails(n) : null,
                          icon: const Icon(Icons.open_in_new),
                          label: const Text('Open'),
                        ),
                      OutlinedButton.icon(
                        onPressed: canEdit ? () => _change(trusted: !n.trusted) : null,
                        icon: Icon(n.trusted ? Icons.remove_moderator_outlined : Icons.verified_user_outlined),
                        label: Text(n.trusted ? 'Not mine' : "It's mine"),
                      ),
                      OutlinedButton.icon(
                        onPressed: canEdit ? () => _rename(n) : null,
                        icon: const Icon(Icons.edit),
                        label: const Text('Rename'),
                      ),
                    ],
                  ),
                ] else
                  Text(n.id == Topology.virtualRouterId
                      ? 'Your router has not been identified yet. A scan from a phone finds it.'
                      : 'Just found. Its name comes at the end of the scan.'),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openDetails(TopologyNode n) {
    final navigator = Navigator.of(context)..pop();
    navigator.push(MaterialPageRoute<void>(
        builder: (_) => DeviceDetailScreen(deviceId: n.id, controller: widget.controller)));
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.name});

  final String name;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = _text.text.trim();
    return AlertDialog(
      title: const Text('Rename device'),
      content: TextField(
        controller: _text,
        autofocus: true,
        maxLength: ScanController.maxLabelLength,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: 'Name', hintText: widget.name),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: label.isEmpty ? null : () => Navigator.pop(context, label), child: const Text('Save')),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(6),
        child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
      );
}

class _Message extends StatelessWidget {
  const _Message(this.icon, this.text, this.action, this.onPressed);

  final IconData icon;
  final String text;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(icon, size: 56, color: Colors.white54),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
            const SizedBox(height: 16),
            FilledButton(onPressed: onPressed, child: Text(action)),
          ],
        ),
      ),
    );
  }
}

/// The badges and link colours, in words.
class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    Widget item(IconData icon, Color color, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Text(text, style: const TextStyle(color: Colors.white, fontSize: 12)),
          ],
        );
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: [
          for (final look in NodeLook.values) item(look.badge, look.color, look.label),
          item(Icons.horizontal_rule, latencyColor(10), '< 20 ms'),
          item(Icons.horizontal_rule, latencyColor(50), '< 100 ms'),
          item(Icons.horizontal_rule, latencyColor(200), 'slower'),
        ],
      ),
    );
  }
}
