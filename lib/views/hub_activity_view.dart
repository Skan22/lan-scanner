import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../controllers/hub_controller.dart';
import '../hub/hub_log.dart';
import '../models/device.dart';
import '../widgets/empty_state.dart';
import 'hub_settings_view.dart';

void openHubActivity(BuildContext context, HubController hub) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => HubActivityScreen(hub: hub)));

/// Live log of everything the app and the hub say to each other. Tap a line to read the JSON.
class HubActivityScreen extends StatelessWidget {
  const HubActivityScreen({super.key, required this.hub});

  final HubController hub;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hub activity'),
        actions: [
          IconButton(tooltip: 'Sync now', icon: const Icon(Icons.sync), onPressed: hub.syncNow),
          IconButton(tooltip: 'Clear the log', icon: const Icon(Icons.delete_sweep_outlined), onPressed: hub.log.clear),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([hub, hub.log]),
        builder: (context, _) {
          final entries = hub.log.entries;
          return Column(
            children: [
              ListTile(
                leading: Icon(hubIcon(hub.status), color: hubColor(context, hub.status)),
                title: Text(hub.isPaired ? '${hub.hubName} · ${hub.status.label}' : hub.status.label),
                subtitle: Text(hub.isPaired ? 'Phone ⇄ http://${hub.url.replaceFirst('http://', '')}/api/v1' : 'Pair with a hub in Settings.'),
              ),
              const Divider(height: 1),
              Expanded(
                child: entries.isEmpty
                    ? const SingleChildScrollView(
                        child: EmptyState(
                            icon: Icons.swap_vert,
                            title: 'Nothing yet',
                            text: 'Requests to the hub and its live messages appear here as they happen.'))
                    : ListView.separated(
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, i) => _LogTile(key: ObjectKey(entries[i]), entry: entries[i]),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LogTile extends StatelessWidget {
  const _LogTile({super.key, required this.entry});

  final HubLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final hue = switch (e.method) {
      'GET' => Colors.blue,
      'POST' => Colors.green,
      'PATCH' => Colors.orange,
      'DELETE' => Colors.red,
      _ => Colors.purple,
    };
    final color = dark ? hue.shade200 : hue.shade900;
    final statusColor = e.failed
        ? Theme.of(context).colorScheme.error
        : (dark ? Colors.green.shade300 : Colors.green.shade800);
    final (arrow, meaning) = switch (e.kind) {
      HubLogKind.http => (Icons.swap_horiz, 'Request and answer'),
      HubLogKind.socketIn => (Icons.south_west, 'Live message from the hub'),
      HubLogKind.socketState => (Icons.cable, 'Live link'),
    };
    return ExpansionTile(
      leading: Container(
        width: 64,
        padding: const EdgeInsets.symmetric(vertical: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: color.withAlpha(32), borderRadius: BorderRadius.circular(8)),
        child: FittedBox(child: Text(e.method, style: TextStyle(color: color, fontWeight: FontWeight.bold))),
      ),
      title: Text(e.path, style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w600)),
      subtitle: Row(
        children: [
          Icon(arrow, size: 16, semanticLabel: meaning),
          const SizedBox(width: 6),
          Text('${two(e.at.hour)}:${two(e.at.minute)}:${two(e.at.second)}'),
          if (e.ms != null) Text(' · ${e.ms} ms'),
        ],
      ),
      trailing: e.kind == HubLogKind.http
          ? Text(e.status?.toString() ?? 'No answer', style: TextStyle(color: statusColor, fontWeight: FontWeight.bold))
          : null,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (e.sent != null) _Body('Sent', e.sent!),
        if (e.received != null && e.received!.isNotEmpty) _Body('Received', e.received!),
      ],
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.title, this.text);

  final String title;
  final String text;

  static String _pretty(String text) {
    try {
      return const JsonEncoder.withIndent('  ').convert(jsonDecode(text));
    } on FormatException {
      return text; // cut because it was long, or not JSON
    }
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          SelectableText(_pretty(text), style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          const SizedBox(height: 8),
        ],
      );
}
