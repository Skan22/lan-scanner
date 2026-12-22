import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../controllers/scan_controller.dart';
import '../models/device.dart';
import '../widgets/status_chip.dart';

class DeviceDetailScreen extends StatefulWidget {
  const DeviceDetailScreen({super.key, required this.deviceId, required this.controller});

  final String deviceId;
  final ScanController controller;

  @override
  State<DeviceDetailScreen> createState() => _DeviceDetailScreenState();
}

class _DeviceDetailScreenState extends State<DeviceDetailScreen> {
  @override
  void initState() {
    super.initState();
    widget.controller.markSeen(widget.deviceId); // opening it = the user knows about it
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final device = widget.controller.deviceById(widget.deviceId);
        if (device == null) return const Scaffold(); // just deleted, the page is closing
        return Scaffold(
          appBar: AppBar(title: Text(device.name)),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(device.name, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  ),
                  StatusChip(label: device.statusLabel),
                ],
              ),
              const SizedBox(height: 20),
              _DetailRow('Type', device.typeOn(widget.controller.gatewayIp).label),
              _DetailRow('IP address', device.ip),
              _DetailRow('MAC address', device.mac ?? 'Hidden by Android'),
              _DetailRow('Vendor', device.hasPrivateMac ? 'Private address (random MAC)' : device.vendor ?? 'Unknown'),
              _DetailRow('Hostname', device.hostname ?? 'Unknown'),
              _DetailRow('Latency', device.latencyMs == null ? 'Unknown' : '${device.latencyMs} ms'),
              _DetailRow('Open ports', device.openPorts.isEmpty ? 'None found' : device.openPorts.join(', ')),
              _DetailRow('First seen', formatDateTime(device.firstSeen)),
              _DetailRow('Last seen', device.isOnline ? 'Now' : formatDateTime(device.lastSeen)),
              _DetailRow('Trusted', device.trusted ? "Yes, it's mine: no alerts" : 'No: alerts when it joins'),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: () {
                  HapticFeedback.lightImpact();
                  widget.controller.setTrusted(device.id, !device.trusted);
                },
                icon: Icon(device.trusted ? Icons.remove_moderator_outlined : Icons.verified_user_outlined),
                label: Text(device.trusted ? 'Not mine' : "It's mine"),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _rename(device),
                      icon: const Icon(Icons.edit),
                      label: const Text('Rename'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _delete,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Delete'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _rename(Device device) async {
    final text = TextEditingController(text: device.label ?? '');
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: StatefulBuilder(
          builder: (context, setSheetState) {
            final empty = text.text.trim().isEmpty;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Rename device', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                TextField(
                  controller: text,
                  autofocus: true,
                  maxLength: ScanController.maxLabelLength,
                  onChanged: (_) => setSheetState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Name',
                    hintText: device.hostname ?? device.ip,
                    errorText: empty ? 'The name cannot be empty' : null,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: empty
                      ? null
                      : () async {
                          await widget.controller.rename(device.id, text.text);
                          if (context.mounted) Navigator.pop(context);
                        },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _delete() async {
    if (!await confirmDelete(context) || !mounted) return;
    Navigator.pop(context);
    await widget.controller.delete(widget.deviceId);
  }
}

/// "Delete device?", also used by the swipe action of the list.
Future<bool> confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete device?'),
        content: const Text('Its name and history will be erased. If it is still on the network, '
            'the next scan will show it again as a new device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
  return ok ?? false;
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: const TextStyle(color: Colors.grey, fontWeight: FontWeight.w600)),
          ),
          Expanded(child: SelectableText(value, style: const TextStyle(fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }
}
