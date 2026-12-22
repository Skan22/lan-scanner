import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'controllers/hub_controller.dart';
import 'controllers/scan_controller.dart';
import 'data/device_repository.dart';
import 'engine/android_net.dart';
import 'engine/naming_ladder.dart';
import 'engine/network_scanner.dart';
import 'services/notification_service.dart';
import 'views/main_shell.dart';
import 'views/onboarding_view.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final ScanController controller;
  final HubController hub;
  if (kIsWeb) {
    // The browser cannot open raw sockets or SQLite: show the app with a demo network.
    controller = ScanController(scanner: DemoScanner());
    hub = HubController(defaultClientName: 'Web demo');
  } else {
    final notifications = NotificationService();
    await notifications.init();
    final repository = await DeviceRepository.open();
    controller = ScanController(
      scanner: NetworkScanner(NamingLadder.fromCsv(await rootBundle.loadString('assets/oui.csv'))),
      repository: repository,
      onNewDevices: notifications.notifyNewDevices,
    );
    hub = HubController(
      repository: repository,
      defaultClientName: await AndroidNet.deviceName() ?? 'My phone',
      prepareNetwork: AndroidNet.useWifi,
      onAlert: (alert) async {
        if (controller.notificationsEnabled) await notifications.notifyFromHub(alert.title, alert.body);
      },
    );
    await controller.load();
  }
  connectHub(controller, hub);

  runApp(LanScannerApp(controller: controller, hub: hub));
  unawaited(hub.load());
  if (controller.onboarded && controller.scanOnStart) controller.runScan();
}

/// Every finished scan and every edit on the phone goes to the hub too (when there is one).
void connectHub(ScanController controller, HubController hub) {
  controller.onScanFinished = hub.scanFinished;
  controller.onDeviceEdited = hub.pushDevice;
}

const indigo = Color(0xFF4A3FCB);
const amber = Color(0xFFE8A33D);

ThemeData appTheme(Brightness brightness) => ThemeData(
      colorScheme: ColorScheme.fromSeed(
          seedColor: indigo, brightness: brightness, dynamicSchemeVariant: DynamicSchemeVariant.fidelity),
      useMaterial3: true,
      appBarTheme: const AppBarTheme(backgroundColor: indigo, foregroundColor: Colors.white),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            backgroundColor: indigo, foregroundColor: Colors.white, minimumSize: const Size(64, 48)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(64, 48))),
    );

class LanScannerApp extends StatelessWidget {
  LanScannerApp({super.key, required this.controller, HubController? hub}) : hub = hub ?? HubController();

  final ScanController controller;
  final HubController hub;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => MaterialApp(
        title: 'LAN Scanner',
        debugShowCheckedModeBanner: false,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        themeMode: switch (controller.darkMode) {
          null => ThemeMode.system,
          true => ThemeMode.dark,
          false => ThemeMode.light,
        },
        home: controller.onboarded
            ? MainShell(controller: controller, hub: hub)
            : OnboardingScreen(
                onStart: () async {
                  await AndroidNet.requestPermissions();
                  await controller.completeOnboarding();
                  controller.runScan();
                },
              ),
      ),
    );
  }
}
