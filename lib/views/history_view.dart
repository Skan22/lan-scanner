import 'package:material_ui/material_ui.dart';

import '../controllers/scan_controller.dart';
import '../main.dart';
import '../models/device.dart';
import '../models/device_event.dart';

/// History tab: every scan and every device that came, left or changed IP.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key, required this.controller});

  final ScanController controller;

  @override
  Widget build(BuildContext context) {
    final events = controller.events;
    return Scaffold(
      appBar: AppBar(title: const Text('History'), backgroundColor: indigo, foregroundColor: Colors.white),
      body: events.isEmpty
          ? const Center(child: Text('No history yet. Run a scan.'))
          : ListView.separated(
              padding: const EdgeInsets.all(8),
              itemCount: events.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) => EventTile(event: events[i], controller: controller),
            ),
    );
  }
}

class EventTile extends StatelessWidget {
  const EventTile({super.key, required this.event, required this.controller});

  final DeviceEvent event;
  final ScanController controller;

  @override
  Widget build(BuildContext context) {
    final name = controller.deviceById(event.deviceId)?.name ?? 'A device';
    final (icon, color, title) = switch (event.type) {
      EventType.newDevice => (Icons.fiber_new, amber, 'New device: $name'),
      EventType.joined => (Icons.login, Colors.green.shade700, '$name joined'),
      EventType.left => (Icons.logout, Colors.grey.shade600, '$name left'),
      EventType.ipChanged => (Icons.swap_horiz, indigo, '$name changed IP'),
      EventType.renamed => (Icons.edit, indigo, 'Renamed'),
      EventType.scan => (Icons.radar, indigo, 'Scan finished'),
    };
    return ListTile(
      leading: CircleAvatar(backgroundColor: color.withAlpha(30), child: Icon(icon, color: color)),
      title: Text(title),
      subtitle: Text(event.detail),
      trailing: Text(formatDateTime(event.at), style: const TextStyle(fontSize: 12)),
    );
  }
}
