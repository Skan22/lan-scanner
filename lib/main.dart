import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'services/notification_service.dart';
import 'controllers/scan_controller.dart';
import 'data/device_repository.dart';
import 'engine/android_net.dart';
import 'engine/naming_ladder.dart';
import 'engine/network_scanner.dart';
import 'views/main_shell.dart';
import 'views/onboarding_view.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final ScanController controller;
  if (kIsWeb) {
    // The browser cannot open raw sockets or SQLite: show the app with a demo network.
    controller = ScanController(scanner: DemoScanner());
  } else {
    final notifications = NotificationService();
    await notifications.init();
    controller = ScanController(
      scanner: NetworkScanner(NamingLadder.fromCsv(await rootBundle.loadString('assets/oui.csv'))),
      repository: await DeviceRepository.open(),
      onNewDevices: notifications.notifyNewDevices,
    );
    await controller.load();
  }

  runApp(LanScannerApp(controller: controller));
  if (controller.onboarded && controller.scanOnStart) controller.runScan();
}

const indigo = Color(0xFF4A3FCB);
const amber = Color(0xFFE8A33D);

class LanScannerApp extends StatelessWidget {
  const LanScannerApp({super.key, required this.controller});

  final ScanController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LAN Scanner',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: indigo),
        useMaterial3: true,
      ),
      home: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => controller.onboarded
            ? MainShell(controller: controller)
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
