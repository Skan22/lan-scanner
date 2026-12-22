import 'package:flutter/services.dart' show FilteringTextInputFormatter, HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../controllers/hub_controller.dart';
import '../models/device.dart';
import 'hub_activity_view.dart';

/// Settings → Hub: pair this phone with a LAN Scanner Hub, see the link, sync, disconnect.
class HubSettingsScreen extends StatefulWidget {
  const HubSettingsScreen({super.key, required this.hub});

  final HubController hub;

  @override
  State<HubSettingsScreen> createState() => _HubSettingsScreenState();
}

class _HubSettingsScreenState extends State<HubSettingsScreen> {
  late final _url = TextEditingController(text: widget.hub.url);
  late final _name = TextEditingController(
      text: widget.hub.clientName.isEmpty ? widget.hub.defaultClientName : widget.hub.clientName);
  final _code = TextEditingController();
  bool _busy = false;
  String? _found; // name of the hub that answered "Test connection"

  @override
  void dispose() {
    _url.dispose();
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _found = null;
    });
    await action();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _test() => _run(() async => _found = await widget.hub.testConnection(_url.text));

  Future<void> _pair() => _run(() async {
        final ok = await widget.hub.pair(address: _url.text, code: _code.text, phoneName: _name.text);
        if (ok) {
          HapticFeedback.mediumImpact();
          _code.clear();
        }
      });

  @override
  Widget build(BuildContext context) {
    final hub = widget.hub;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hub'),
        actions: [
          IconButton(
            tooltip: 'Hub activity',
            icon: const Icon(Icons.swap_vert),
            onPressed: () => openHubActivity(context, hub),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: hub,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text('Your own server, on your own Wi-Fi. It merges the scans of several phones and '
                'warns them all when a stranger joins. The app also works without it.'),
            const SizedBox(height: 20),
            if (hub.isPaired) ..._paired(hub),
            if (!hub.isPaired || hub.status == HubStatus.refused) ..._form(),
            if (hub.error != null) _Message(icon: Icons.error_outline, color: Theme.of(context).colorScheme.error, text: hub.error!),
            if (_found != null)
              _Message(icon: Icons.check_circle_outline, color: Colors.green, text: 'Found "$_found". Enter its code to pair.'),
          ],
        ),
      ),
    );
  }

  List<Widget> _form() => [
        TextField(
          controller: _url,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: const InputDecoration(
              labelText: 'Hub address', hintText: '192.168.1.20:8000', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _code,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 6,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
              labelText: 'Pairing code', helperText: 'The 6 digits the hub shows when it starts', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          maxLength: 40,
          decoration: const InputDecoration(labelText: 'Name of this phone', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: OutlinedButton(onPressed: _busy ? null : _test, child: const Text('Test connection'))),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: _busy || _code.text.length != 6 ? null : _pair,
                child: Text(_busy ? 'Please wait…' : 'Pair'),
              ),
            ),
          ],
        ),
      ];

  List<Widget> _paired(HubController hub) => [
        Card(
          child: Column(
            children: [
              ListTile(
                leading: Icon(hubIcon(hub.status), color: hubColor(context, hub.status)),
                title: Text(hub.hubName, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('${hub.status.label}\n${hub.url}'),
                isThreeLine: true,
              ),
              ListTile(
                title: const Text('Last sync'),
                trailing: Text(hub.lastSync == null ? 'Never' : timeAgo(hub.lastSync!)),
              ),
              ListTile(title: const Text('Scans waiting to be sent'), trailing: Text('${hub.pending}')),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: hub.syncing ? null : hub.syncNow,
                icon: const Icon(Icons.sync),
                label: Text(hub.syncing ? 'Syncing…' : 'Sync now'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: hub.disconnect,
                icon: const Icon(Icons.link_off),
                label: const Text('Disconnect'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => openHubActivity(context, hub),
          icon: const Icon(Icons.swap_vert),
          label: const Text('See the live activity'),
        ),
        const SizedBox(height: 20),
      ];
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: ListTile(leading: Icon(icon, color: color), title: Text(text)),
      );
}

IconData hubIcon(HubStatus status) => switch (status) {
      HubStatus.connected => Icons.cloud_done_outlined,
      HubStatus.connecting => Icons.sync,
      HubStatus.notPaired => Icons.link_off,
      HubStatus.unreachable || HubStatus.refused => Icons.cloud_off_outlined,
    };

Color hubColor(BuildContext context, HubStatus status) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (status) {
    HubStatus.connected => dark ? Colors.green.shade300 : Colors.green.shade800,
    HubStatus.unreachable || HubStatus.refused => Theme.of(context).colorScheme.error,
    _ => Theme.of(context).colorScheme.onSurfaceVariant,
  };
}

/// The small "Hub: Connected" chip of the Devices screen. Tap = hub settings.
class HubStatusChip extends StatelessWidget {
  const HubStatusChip({super.key, required this.hub});

  final HubController hub;

  @override
  Widget build(BuildContext context) {
    final waiting = hub.pending == 0 ? '' : ' · ${hub.pending} waiting';
    final label = hub.syncing ? 'Syncing…' : '${hub.status.label}$waiting';
    return ActionChip(
      avatar: Icon(hubIcon(hub.status), color: hubColor(context, hub.status), size: 18),
      label: Text('Hub: $label'),
      onPressed: () =>
          Navigator.push(context, MaterialPageRoute<void>(builder: (_) => HubSettingsScreen(hub: hub))),
    );
  }
}
