import 'package:material_ui/material_ui.dart';

import '../controllers/scan_controller.dart';
import '../main.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});

  final ScanController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings'), backgroundColor: indigo, foregroundColor: Colors.white),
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
          const ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('Privacy'),
            subtitle: Text('No account, no cloud. All data stays on this phone.'),
          ),
        ],
      ),
    );
  }
}
