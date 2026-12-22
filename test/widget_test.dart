import 'package:flutter_test/flutter_test.dart';
import 'package:lan_scanner/controllers/scan_controller.dart';
import 'package:lan_scanner/engine/network_scanner.dart';
import 'package:lan_scanner/main.dart';
import 'package:lan_scanner/models/device_event.dart';
import 'package:lan_scanner/views/device_detail_view.dart';
import 'package:material_ui/material_ui.dart';

/// The test window is a small landscape screen by default: use a phone's size.
void usePhoneScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('onboarding, then a scan fills the device list', (tester) async {
    usePhoneScreen(tester);
    final controller = ScanController(scanner: DemoScanner());
    await tester.pumpWidget(LanScannerApp(controller: controller));

    expect(find.text('Who is on my network?'), findsOneWidget);
    await tester.tap(find.text('Start my first scan'));
    await tester.pump(const Duration(seconds: 2)); // the demo scan takes ~0.7 s
    await tester.pumpAndSettle();

    expect(find.text('Samsung-TV'), findsOneWidget);
    expect(find.text('Sarras-iPhone'), findsOneWidget);
    expect(find.text('4'), findsOneWidget); // 4 online
  });

  testWidgets('device detail: hidden MAC is said in words, rename shows the new name', (tester) async {
    usePhoneScreen(tester);
    final controller = ScanController(scanner: DemoScanner());
    await controller.applyResult(
        const ScanResult(cidr: '192.168.1.0/24', ssid: 'Test', hosts: [FoundHost(ip: '192.168.1.10', hostname: 'Samsung-TV')]),
        DateTime(2026, 1, 1));
    final id = controller.devices.single.id;
    await tester.pumpWidget(MaterialApp(home: DeviceDetailScreen(deviceId: id, controller: controller)));

    expect(find.text('Hidden by Android'), findsOneWidget);
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Living room TV');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Living room TV'), findsWidgets);
    expect(controller.events.first.type, EventType.renamed);
  });

  testWidgets('automatic monitoring scans now, every 5 minutes, and stops when switched off', (tester) async {
    usePhoneScreen(tester);
    final controller = ScanController(scanner: DemoScanner())..onboarded = true;
    int scans() => controller.events.where((e) => e.type == EventType.scan).length;
    await tester.pumpWidget(LanScannerApp(controller: controller));
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Automatic monitoring'));
    await tester.pump(const Duration(seconds: 2)); // the demo scan takes ~0.7 s
    expect(scans(), 1);
    await tester.pump(ScanController.monitorInterval);
    await tester.pump(const Duration(seconds: 2));
    expect(scans(), 2);

    await tester.tap(find.text('Automatic monitoring'));
    await tester.pump(ScanController.monitorInterval * 2);
    expect(scans(), 2);
  });

  testWidgets('devices: search, filter, swipe to trust, dark mode, large text', (tester) async {
    usePhoneScreen(tester);
    final controller = ScanController(scanner: DemoScanner())..onboarded = true;
    await controller.applyResult(
        const ScanResult(cidr: 'c', ssid: 'Home', gatewayIp: '192.168.1.1', hosts: DemoScanner.demoHosts), DateTime(2026));
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(LanScannerApp(controller: controller));
    await controller.setDarkMode(true);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'iphone');
    await tester.pumpAndSettle();
    expect(find.text('Sarras-iPhone'), findsOneWidget);
    expect(find.text('DESKTOP-OFFICE'), findsNothing);

    await tester.ensureVisible(find.text('Sarras-iPhone'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Sarras-iPhone'), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(controller.deviceById('host:sarras-iphone')!.trusted, isFalse);

    await tester.enterText(find.byType(TextField), 'nobody');
    await tester.pumpAndSettle();
    expect(find.text('No match'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
