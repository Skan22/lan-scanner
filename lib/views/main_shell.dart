import 'package:material_ui/material_ui.dart';

import '../controllers/hub_controller.dart';
import '../controllers/scan_controller.dart';
import '../main.dart';
import 'history_view.dart';
import 'home_view.dart';
import 'map_view.dart';
import 'scan_view.dart';
import 'settings_view.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key, required this.controller, required this.hub});

  final ScanController controller;
  final HubController hub;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _currentIndex = 0;

  static const _items = [
    BottomNavigationBarItem(icon: Icon(Icons.devices), label: 'Devices'),
    BottomNavigationBarItem(icon: Icon(Icons.hub_outlined), label: 'Map'),
    BottomNavigationBarItem(icon: Icon(Icons.radar), label: 'Scan'),
    BottomNavigationBarItem(icon: Icon(Icons.history), label: 'History'),
    BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final hub = widget.hub;
    return Scaffold(
      // Redraws the current tab whenever a controller changes (scan progress, rename, hub status...).
      body: ListenableBuilder(
        listenable: Listenable.merge([c, hub]),
        builder: (context, _) => Column(
          children: [
            if (hub.banner case final alert?) _HubBanner(alert: alert, onClose: hub.dismissBanner),
            Expanded(
              // The banner already sits under the status bar: the page below must not leave room for it again.
              child: MediaQuery.removePadding(
                context: context,
                removeTop: hub.banner != null,
                child: IndexedStack(
                  index: _currentIndex,
                  children: [
                    DashboardScreen(controller: c, hub: hub, onScan: () => setState(() => _currentIndex = 2)),
                    MapScreen(controller: c, hub: hub, active: _currentIndex == 1),
                    ScanScreen(controller: c),
                    HistoryScreen(controller: c),
                    SettingsScreen(controller: c, hub: hub),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) => setState(() => _currentIndex = index),
        type: BottomNavigationBarType.fixed,
        selectedItemColor: Theme.of(context).colorScheme.primary,
        items: _items,
      ),
    );
  }
}

/// An alert pushed by the hub while the app is open.
class _HubBanner extends StatelessWidget {
  const _HubBanner({required this.alert, required this.onClose});

  final HubAlert alert;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: amber,
      child: SafeArea(
        bottom: false,
        child: Semantics(
          liveRegion: true,
          child: ListTile(
            textColor: Colors.black,
            iconColor: Colors.black,
            leading: const Icon(Icons.notification_important_outlined),
            title: Text(alert.title, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(alert.body),
            trailing: IconButton(tooltip: 'Close', onPressed: onClose, icon: const Icon(Icons.close)),
          ),
        ),
      ),
    );
  }
}
