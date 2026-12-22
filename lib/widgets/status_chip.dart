import 'package:material_ui/material_ui.dart';

/// Online green / Offline grey / New amber. Always with a text label, never color alone.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label});

  final String label;

  /// Dark text on light themes and light text on dark ones, so it stays readable.
  static Color colorFor(BuildContext context, String label) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (label) {
      'New' => dark ? const Color(0xFFFFC46B) : const Color(0xFF8A5A00),
      'Online' => dark ? Colors.green.shade300 : Colors.green.shade800,
      _ => dark ? Colors.grey.shade400 : Colors.grey.shade700,
    };
  }

  @override
  Widget build(BuildContext context) {
    final color = colorFor(context, label);
    return Chip(
      label: Text(label),
      backgroundColor: color.withAlpha(30),
      labelStyle: TextStyle(color: color, fontWeight: FontWeight.w700),
      side: BorderSide(color: color.withAlpha(80)),
    );
  }
}
