import 'package:material_ui/material_ui.dart';

import '../main.dart';

/// Online green / Offline grey / New amber. Always with a text label, never color alone.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final color = switch (label) {
      'New' => amber,
      'Online' => Colors.green.shade700,
      _ => Colors.grey.shade600,
    };
    return Chip(
      label: Text(label),
      backgroundColor: color.withAlpha(30),
      labelStyle: TextStyle(color: color, fontWeight: FontWeight.w700),
      side: BorderSide(color: color.withAlpha(80)),
    );
  }
}
