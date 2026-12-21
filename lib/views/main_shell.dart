import 'package:material_ui/material_ui.dart';

import '../controllers/scan_controller.dart';
import '../main.dart';
import 'history_view.dart';
import 'home_view.dart';
import 'scan_view.dart';
import 'settings_view.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key, required this.controller});

  final ScanController controller;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _currentIndex = 0;

  static const _items = [
    BottomNavigationBarItem(icon: Icon(Icons.devices), label: 'Devices'),
    BottomNavigationBarItem(icon: Icon(Icons.radar), label: 'Scan'),
    BottomNavigationBarItem(icon: Icon(Icons.history), label: 'History'),
    BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Scaffold(
      // Redraws the current tab whenever the controller changes (scan progress, rename...).
      body: ListenableBuilder(
        listenable: c,
        builder: (context, _) => IndexedStack(
          index: _currentIndex,
          children: [
            DashboardScreen(controller: c, onScan: () => setState(() => _currentIndex = 1)),
            ScanScreen(controller: c),
            HistoryScreen(controller: c),
            SettingsScreen(controller: c),
          ],
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) => setState(() => _currentIndex = index),
        type: BottomNavigationBarType.fixed,
        selectedItemColor: indigo,
        unselectedItemColor: Colors.grey,
        items: _items,
      ),
    );
  }
}
