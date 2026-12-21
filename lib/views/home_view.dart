import 'package:material_ui/material_ui.dart';

import '../controllers/scan_controller.dart';
import '../main.dart';
import '../widgets/device_card.dart';
import 'device_detail_view.dart';

/// Devices tab: the network summary and every device we know.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key, required this.controller, required this.onScan});

  final ScanController controller;
  final VoidCallback onScan; // switches to the Scan tab

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final devices = c.devices;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Devices'),
        backgroundColor: indigo,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          if (c.scanning) LinearProgressIndicator(value: c.progressTotal == 0 ? null : c.progressDone / c.progressTotal),
          if (c.noWifi) NoWifiCard(onRetry: c.runScan),
          if (c.error != null)
            ListTile(
              leading: const Icon(Icons.error_outline, color: Colors.red),
              title: Text(c.error!),
            ),
          Container(
            width: double.infinity,
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: amber.withAlpha(28),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.ssid.isEmpty ? 'Your network' : c.ssid,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(c.cidr.isEmpty ? 'Not scanned yet' : c.cidr),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _Count('Online', c.onlineCount, Colors.green.shade700),
                    _Count('Offline', c.offlineCount, Colors.grey.shade600),
                    _Count('New', c.newCount, amber),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: devices.isEmpty
                ? const Center(child: Text('No devices yet. Tap the scan button.'))
                : ListView(
                    padding: const EdgeInsets.only(bottom: 88),
                    children: [
                      for (final device in devices)
                        DeviceCard(
                          device: device,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => DeviceDetailScreen(deviceId: device.id, controller: c),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: c.scanning
            ? null
            : () {
                c.runScan();
                onScan();
              },
        backgroundColor: indigo,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.radar),
        label: Text(c.scanning ? 'Scanning…' : 'Scan'),
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.label, this.value, this.color);

  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text('$value', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: color)),
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class NoWifiCard extends StatelessWidget {
  const NoWifiCard({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: ListTile(
        leading: const Icon(Icons.wifi_off, color: Colors.red),
        title: const Text('No Wi-Fi'),
        subtitle: const Text('Connect to a Wi-Fi network to scan it.'),
        trailing: TextButton(onPressed: onRetry, child: const Text('Retry')),
      ),
    );
  }
}
