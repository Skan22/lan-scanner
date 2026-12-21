import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models/device.dart';
import 'status_chip.dart';

class DeviceCard extends StatelessWidget {
  const DeviceCard({super.key, required this.device, this.onTap});

  final Device device;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final subtitle = [device.ip, if (device.vendor != null && device.name != device.vendor) device.vendor!]
        .join(' · ');
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: (device.isOnline ? indigo : Colors.grey).withAlpha(25),
          child: Icon(Icons.devices, color: device.isOnline ? indigo : Colors.grey),
        ),
        title: Text(device.name, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('$subtitle\n${device.lastSeenLabel}'),
        isThreeLine: true,
        trailing: StatusChip(label: device.statusLabel),
      ),
    );
  }
}
