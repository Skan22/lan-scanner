import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../controllers/hub_controller.dart';
import '../controllers/scan_controller.dart';
import '../main.dart';
import '../models/device.dart';
import '../models/device_type.dart';
import '../widgets/device_card.dart';
import '../widgets/empty_state.dart';
import '../widgets/radar.dart';
import '../widgets/status_chip.dart';
import 'device_detail_view.dart';
import 'hub_settings_view.dart';

/// Devices tab: the network summary and every device we know.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.controller, required this.hub, required this.onScan});

  final ScanController controller;
  final HubController hub;
  final VoidCallback onScan; // switches to the Scan tab

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

enum _Filter {
  online('Online'),
  offline('Offline'),
  isNew('New'),
  untrusted('Not trusted');

  const _Filter(this.label);
  final String label;

  bool matches(Device d) => switch (this) {
        online => d.isOnline,
        offline => !d.isOnline,
        isNew => d.isNew,
        untrusted => !d.trusted,
      };
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _search = TextEditingController();
  _Filter? _filter;
  DeviceType? _type;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clearFilters() => setState(() {
        _search.clear();
        _filter = null;
        _type = null;
      });

  bool _matches(Device d) {
    final query = _search.text.trim().toLowerCase();
    return (_filter?.matches(d) ?? true) &&
        (_type == null || d.typeOn(widget.controller.gatewayIp) == _type) &&
        (query.isEmpty ||
            [d.name, d.ip, d.hostname, d.vendor, d.mac].any((v) => v != null && v.toLowerCase().contains(query)));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final devices = c.devices;
    final shown = devices.where(_matches).toList();
    final types = {for (final d in devices) d.typeOn(c.gatewayIp)}.toList()
      ..sort((a, b) => a.index.compareTo(b.index));

    return Scaffold(
      appBar: AppBar(title: const Text('Devices')),
      body: Column(
        children: [
          if (c.scanning) LinearProgressIndicator(value: c.progressTotal == 0 ? null : c.progressDone / c.progressTotal),
          Expanded(
            child: RefreshIndicator(
              onRefresh: c.runScan,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 88),
                children: [
                  if (c.noWifi) NoWifiCard(onRetry: c.runScan),
                  if (c.error != null)
                    ListTile(
                      leading: const Icon(Icons.error_outline, color: Colors.red),
                      title: Text(c.error!),
                      trailing: TextButton(onPressed: c.runScan, child: const Text('Retry')),
                    ),
                  _NetworkCard(controller: c, hub: widget.hub),
                  if (devices.isEmpty)
                    c.scanning
                        ? Column(children: [
                            Radar(active: true, progress: c.progressTotal == 0 ? null : c.progressDone / c.progressTotal),
                            const SizedBox(height: 12),
                            const Text('Looking for devices…'),
                          ])
                        : const EmptyState(
                            icon: Icons.devices_other,
                            title: 'No devices yet',
                            text: 'Tap Scan, or pull down, to see who is on your Wi-Fi.')
                  else ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          hintText: 'Search a name, IP or maker',
                          border: const OutlineInputBorder(),
                          suffixIcon: _search.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear search',
                                  icon: const Icon(Icons.close),
                                  onPressed: () => setState(_search.clear)),
                        ),
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        spacing: 8,
                        children: [
                          for (final f in _Filter.values)
                            FilterChip(
                              label: Text(f.label),
                              selected: _filter == f,
                              onSelected: (on) => setState(() => _filter = on ? f : null),
                            ),
                          for (final t in types)
                            FilterChip(
                              avatar: Icon(t.icon, size: 18),
                              label: Text(t.label),
                              selected: _type == t,
                              onSelected: (on) => setState(() => _type = on ? t : null),
                            ),
                        ],
                      ),
                    ),
                    if (shown.isEmpty)
                      EmptyState(
                        icon: Icons.search_off,
                        title: 'No match',
                        text: 'No device fits this search and these filters.',
                        action: OutlinedButton(onPressed: _clearFilters, child: const Text('Show all')),
                      ),
                    for (final device in shown)
                      DeviceCard(
                        device: device,
                        type: device.typeOn(c.gatewayIp),
                        onToggleTrust: () {
                          HapticFeedback.lightImpact();
                          c.setTrusted(device.id, !device.trusted);
                        },
                        onDelete: () async {
                          if (await confirmDelete(context)) await c.delete(device.id);
                        },
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => DeviceDetailScreen(deviceId: device.id, controller: c)),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: c.scanning
            ? null
            : () {
                HapticFeedback.mediumImpact();
                c.runScan();
                widget.onScan();
              },
        backgroundColor: indigo,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.radar),
        label: Text(c.scanning ? 'Scanning…' : 'Scan'),
      ),
    );
  }
}

class _NetworkCard extends StatelessWidget {
  const _NetworkCard({required this.controller, required this.hub});

  final ScanController controller;
  final HubController hub;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), color: amber.withAlpha(28)),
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
              _Count('Online', c.onlineCount),
              _Count('Offline', c.offlineCount),
              _Count('New', c.newCount),
            ],
          ),
          if (hub.isPaired) ...[
            const SizedBox(height: 12),
            HubStatusChip(hub: hub),
          ],
        ],
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.label, this.value);

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text('$value',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: StatusChip.colorFor(context, label))),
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
