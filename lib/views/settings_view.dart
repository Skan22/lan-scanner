import 'package:material_ui/material_ui.dart';

import '../controllers/scan_controller.dart';
import '../controllers/hub_controller.dart';
import 'hub_activity_view.dart';
import 'hub_settings_view.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller, required this.hub});

  final ScanController controller;
  final HubController hub;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          SwitchListTile(
            value: c.scanOnStart,
            onChanged: c.setScanOnStart,
            title: const Text('Scan when the app opens'),
          ),
          SwitchListTile(
            value: c.monitoring,
            onChanged: c.setMonitoring,
            title: const Text('Automatic monitoring'),
            subtitle: Text('Scan every ${ScanController.monitorInterval.inMinutes} minutes while the app is open.'),
          ),
          SwitchListTile(
            value: c.notificationsEnabled,
            onChanged: c.setNotifications,
            title: const Text('New device alerts'),
            subtitle: const Text('Notify me when an unknown device joins.'),
          ),
          SwitchListTile(
            value: Theme.of(context).brightness == Brightness.dark,
            onChanged: c.setDarkMode,
            title: const Text('Dark mode'),
          ),
          ListTile(
            leading: Icon(hubIcon(hub.status), color: hubColor(context, hub.status)),
            title: const Text('Hub'),
            subtitle: Text(hub.isPaired
                ? '${hub.hubName} · ${hub.status.label}'
                : 'Optional: share scans between phones through your own server.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                Navigator.push(context, MaterialPageRoute<void>(builder: (_) => HubSettingsScreen(hub: hub))),
          ),
          ListTile(
            leading: const Icon(Icons.swap_vert),
            title: const Text('Hub activity'),
            subtitle: const Text('Live log of requests, answers and alerts.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openHubActivity(context, hub),
          ),
          ListTile(
            leading: const Icon(Icons.wifi),
            title: const Text('Network'),
            subtitle: Text(c.cidr.isEmpty ? 'Not scanned yet' : '${c.ssid} · ${c.cidr}'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: Colors.red),
            title: const Text('Delete history'),
            subtitle: const Text('Keeps your devices and their names.'),
            onTap: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Delete all history?'),
                  content: const Text('Past scans and events will be erased. This cannot be undone.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
                  ],
                ),
              );
              if (ok == true) await c.clearHistory();
            },
          ),
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text('Privacy'),
            subtitle: Text(hub.isPaired
                ? 'No account, no cloud. Your scans go only to your own hub.'
                : 'No account, no cloud. All data stays on this phone.'),
          ),
        ],
      ),
    );
  }
}
