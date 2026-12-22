import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../controllers/scan_controller.dart';
import '../models/device.dart';
import '../widgets/radar.dart';
import 'history_view.dart';
import 'home_view.dart';

/// Scan tab: start a scan, watch its progress, see what the last one found.
class ScanScreen extends StatelessWidget {
  const ScanScreen({super.key, required this.controller});

  final ScanController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final progress = c.progressTotal == 0 ? null : c.progressDone / c.progressTotal;
    final lastChanges = c.events.take(8).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Scan')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (c.noWifi) NoWifiCard(onRetry: c.runScan),
          const SizedBox(height: 8),
          Center(
            child: Radar(
              active: c.scanning,
              progress: progress,
              child: Text(
                c.scanning ? '${c.progressDone}/${c.progressTotal}' : '${c.onlineCount} online',
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            c.scanning
                ? 'Checking every address on ${c.cidr.isEmpty ? 'your network' : c.cidr}…'
                : c.lastScan == null
                    ? 'No scan yet in this session.'
                    : 'Last scan ${formatDateTime(c.lastScan!)} · ${c.cidr}',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: c.scanning
                ? null
                : () {
                    HapticFeedback.mediumImpact();
                    c.runScan();
                  },
            icon: const Icon(Icons.radar),
            label: Text(c.scanning ? 'Scanning…' : 'Scan now'),
          ),
          const SizedBox(height: 24),
          const Text('Latest changes', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          if (lastChanges.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('Nothing yet.')),
          for (final e in lastChanges) EventTile(event: e, controller: c),
        ],
      ),
    );
  }
}
