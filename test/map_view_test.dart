import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lan_scanner/controllers/hub_controller.dart';
import 'package:lan_scanner/controllers/scan_controller.dart';
import 'package:lan_scanner/engine/network_scanner.dart';
import 'package:lan_scanner/engine/projection.dart';
import 'package:lan_scanner/views/device_detail_view.dart';
import 'package:lan_scanner/views/map_view.dart';
import 'package:lan_scanner/widgets/network_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

void main() {
  late ScanController c;

  setUp(() async {
    c = ScanController(scanner: DemoScanner());
    await c.applyResult(
        const ScanResult(cidr: '192.168.1.0/24', ssid: 'Test', gatewayIp: '192.168.1.1', hosts: DemoScanner.demoHosts),
        DateTime(2026, 1, 1));
  });

  Future<void> show(WidgetTester tester,
      {HubController? hub, ScanController? controller, bool active = true, bool still = true}) async {
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: const Size(800, 600), disableAnimations: still),
        child: MapScreen(controller: controller ?? c, hub: hub ?? HubController(), active: active),
      ),
    ));
    await tester.pump();
  }

  NetworkMapState map(WidgetTester tester) => tester.state(find.byType(NetworkMap));

  Future<void> tapDevice(WidgetTester tester, String id) async {
    final origin = tester.getTopLeft(find.byType(NetworkMap));
    await tester.tapAt(origin + map(tester).scene.screen[id]!.at);
    await tester.pump(const Duration(milliseconds: 400)); // a second tap could still make it a double tap
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('every device is on the map and in the spoken description', (tester) async {
    await show(tester);
    expect(map(tester).scene.screen.length, 4);
    final semantics = tester.getSemantics(find.byType(NetworkMap));
    expect(semantics.label, allOf(contains('Samsung-TV, TV, Trusted'), contains('3 devices')));
  });

  testWidgets('tap a device: rename and trust from the sheet, then open it', (tester) async {
    await show(tester);
    await tapDevice(tester, 'host:samsung-tv');
    expect(find.text('9 ms'), findsOneWidget);

    await tester.tap(find.text('Not mine'));
    await tester.pumpAndSettle();
    expect(c.deviceById('host:samsung-tv')!.trusted, isFalse);
    expect(find.text("It's mine"), findsOneWidget);

    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save')).onPressed, isNull); // empty
    await tester.enterText(find.byType(TextField), 'Living room');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(c.deviceById('host:samsung-tv')!.name, 'Living room');

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(DeviceDetailScreen), findsOneWidget);
  });

  testWidgets('drag turns, double-tap resets', (tester) async {
    await show(tester);
    final camera = map(tester).scene.camera;
    await tester.drag(find.byType(NetworkMap), const Offset(120, 0));
    expect(camera.yaw, isNot(MapCamera.homeYaw));
    await tester.tap(find.byType(NetworkMap));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.byType(NetworkMap));
    await tester.pump(const Duration(milliseconds: 400));
    expect(camera.yaw, MapCamera.homeYaw);
  });

  testWidgets('pinch zooms in', (tester) async {
    await show(tester);
    final middle = tester.getCenter(find.byType(NetworkMap));
    final a = await tester.startGesture(middle - const Offset(40, 0));
    final b = await tester.startGesture(middle + const Offset(40, 0));
    for (var i = 0; i < 4; i++) {
      await a.moveBy(const Offset(-20, 0));
      await b.moveBy(const Offset(20, 0));
    }
    expect(map(tester).scene.camera.zoom, greaterThan(1.2));
    await a.up();
    await b.up();
    await tester.pump(const Duration(milliseconds: 400)); // lets the double-tap timer end
  });

  testWidgets('turns by itself, but not when hidden and not with reduced motion', (tester) async {
    await show(tester, still: false);
    final yaw = map(tester).scene.camera.yaw;
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pump(const Duration(milliseconds: 40));
    expect(map(tester).scene.camera.yaw, isNot(yaw));

    await show(tester, still: false, active: false);
    expect(map(tester).animating, isFalse);
    await show(tester, still: true);
    expect(map(tester).animating, isFalse);
  });

  testWidgets('first scan: dots appear as addresses answer, devices replace them', (tester) async {
    final fresh = ScanController(scanner: DemoScanner());
    await show(tester, controller: fresh);
    expect(find.text('No devices yet. Scan to build the map.'), findsOneWidget);

    fresh.runScan();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(map(tester).scene.nodes.map((n) => n.id), contains('found:192.168.1.1'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(map(tester).scene.center.ip, '192.168.1.1');
    expect(map(tester).scene.nodes.map((n) => n.id), isNot(contains(startsWith('found:'))));
  });

  testWidgets('device list button: same devices, same sheet', (tester) async {
    await show(tester);
    await tester.tap(find.byTooltip('Device list'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DESKTOP-OFFICE'));
    await tester.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget);
  });

  testWidgets('without a hub the whole-network view is off, and says why', (tester) async {
    await show(tester);
    expect(find.text('Pair with a hub in Settings to see the whole network.'), findsOneWidget);
    await tester.tap(find.text('Whole network'));
    await tester.pump();
    expect(map(tester).scene.nodes.map((n) => n.name), contains('Samsung-TV'));
  });

  testWidgets('hub view shows the hub devices; a refused change is said', (tester) async {
    final hub = HubController(
      connectSocket: (_) => throw WebSocketChannelException('no live link in this test'),
      httpClient: () => MockClient((request) async {
        Object body = {'token': 't', 'hubName': 'Test hub'};
        if (request.url.path.endsWith('/topology')) {
          body = {
            'nodes': [
              {'id': 7, 'name': 'Office printer', 'ip': '192.168.1.60', 'type': 'printer', 'online': true, 'trusted': false, 'isNew': false, 'isGateway': false, 'latencyMs': 5},
            ],
            'links': <Object>[],
          };
        }
        if (request.method == 'PATCH') return http.Response('{"detail":"Device not found"}', 404);
        return http.Response(jsonEncode(body), 200);
      }),
    );
    await tester.runAsync(() => hub.pair(address: '10.0.0.2', code: '123456', phoneName: 'Test'));
    await show(tester, hub: hub);
    await tester.tap(find.text('Whole network'));
    await tester.pump();
    expect(map(tester).scene.nodes.single.name, 'Office printer');

    await tapDevice(tester, '7');
    expect(find.text('Open'), findsNothing); // the details page only knows this phone's devices
    await tester.tap(find.text("It's mine"));
    await tester.pumpAndSettle();
    expect(find.text('Device not found'), findsOneWidget);
    hub.dispose();
  });
}
