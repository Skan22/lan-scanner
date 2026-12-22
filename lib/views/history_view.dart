import 'package:material_ui/material_ui.dart';

import '../controllers/scan_controller.dart';
import '../main.dart';
import '../models/device.dart';
import '../models/device_event.dart';
import '../widgets/empty_state.dart';

/// History tab: every scan and every device that came, left or changed IP.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key, required this.controller});

  final ScanController controller;

  @override
  Widget build(BuildContext context) {
    final events = controller.events;
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: events.isEmpty
          ? const Center(
              child: SingleChildScrollView(
                  child: EmptyState(
                      icon: Icons.history, title: 'No history yet', text: 'Run a scan: joins, leaves and renames appear here.')))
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
    final main = Theme.of(context).colorScheme.primary;
    final (icon, color, title) = switch (event.type) {
      EventType.newDevice => (Icons.fiber_new, amber, 'New device: $name'),
      EventType.joined => (Icons.login, Colors.green.shade700, '$name joined'),
      EventType.left => (Icons.logout, Colors.grey.shade600, '$name left'),
      EventType.ipChanged => (Icons.swap_horiz, main, '$name changed IP'),
      EventType.renamed => (Icons.edit, main, 'Renamed'),
      EventType.scan => (Icons.radar, main, 'Scan finished'),
    };
    return ListTile(
      leading: CircleAvatar(backgroundColor: color.withAlpha(30), child: Icon(icon, color: color)),
      title: Text(title),
      subtitle: Text(event.detail),
      trailing: Text(formatDateTime(event.at), style: const TextStyle(fontSize: 12)),
    );
  }
}
