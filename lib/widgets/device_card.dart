import 'package:material_ui/material_ui.dart';

import '../models/device.dart';
import '../models/device_type.dart';
import 'status_chip.dart';

/// One device in the list. Swipe right = "It's mine" / "Not mine", swipe left = delete.
/// Both actions are also buttons on the device page, for people who cannot swipe.
class DeviceCard extends StatelessWidget {
  const DeviceCard({super.key, required this.device, required this.type, this.onTap, this.onToggleTrust, this.onDelete});

  final Device device;
  final DeviceType type;
  final VoidCallback? onTap;
  final VoidCallback? onToggleTrust;
  final VoidCallback? onDelete; // asks for confirmation itself

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      device.ip,
      if (device.vendor != null && device.name != device.vendor) device.vendor!,
      if (device.isOnline && device.latencyMs != null) '${device.latencyMs} ms',
    ].join(' · ');
    final color = device.isOnline ? Theme.of(context).colorScheme.primary : Colors.grey;
    return Dismissible(
      key: ValueKey(device.id),
      background: _SwipeHint(
        color: Colors.green.shade800,
        icon: device.trusted ? Icons.remove_moderator_outlined : Icons.verified_user_outlined,
        text: device.trusted ? 'Not mine' : "It's mine",
        alignment: Alignment.centerLeft,
      ),
      secondaryBackground: _SwipeHint(
          color: Colors.red.shade800, icon: Icons.delete_outline, text: 'Delete', alignment: Alignment.centerRight),
      // The list itself changes when the action is done, so the card never dismisses on its own.
      confirmDismiss: (direction) async {
        (direction == DismissDirection.startToEnd ? onToggleTrust : onDelete)?.call();
        return false;
      },
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: ListTile(
          onTap: onTap,
          leading: CircleAvatar(
            backgroundColor: color.withAlpha(30),
            child: Icon(type.icon, color: color, semanticLabel: type.label),
          ),
          title: Text(device.name, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text('$subtitle\n${device.lastSeenLabel}'),
          isThreeLine: true,
          trailing: StatusChip(label: device.statusLabel),
        ),
      ),
    );
  }
}

class _SwipeHint extends StatelessWidget {
  const _SwipeHint({required this.color, required this.icon, required this.text, required this.alignment});

  final Color color;
  final IconData icon;
  final String text;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: color,
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white),
          const SizedBox(width: 8),
          Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
