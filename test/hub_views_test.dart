import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lan_scanner/controllers/hub_controller.dart';
import 'package:lan_scanner/hub/hub_log.dart';
import 'package:lan_scanner/main.dart';
import 'package:lan_scanner/views/hub_activity_view.dart';
import 'package:lan_scanner/views/hub_settings_view.dart';
import 'package:material_ui/material_ui.dart';

Widget app(Widget home, {Brightness brightness = Brightness.light, double textScale = 1}) => MaterialApp(
      theme: appTheme(brightness),
      home: Builder(
          builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: home)),
    );

void main() {
  HubController hubAnswering(int pairStatus) => HubController(
        connectSocket: (_) => throw StateError('no live link in this test'),
        retryDelay: const Duration(days: 1),
        httpClient: () => MockClient((r) async => switch (r.url.pathSegments.last) {
              'health' => http.Response(jsonEncode({'hubName': 'Home hub'}), 200),
              'pair' when pairStatus != 200 => http.Response(jsonEncode({'detail': 'Wrong pairing code'}), pairStatus),
              'pair' => http.Response(jsonEncode({'token': 't', 'hubName': 'Home hub'}), 200),
              _ => http.Response(jsonEncode({'nodes': <Object?>[], 'links': <Object?>[]}), 200),
            }),
      );

  testWidgets('hub settings: test, pair, disconnect', (tester) async {
    final hub = hubAnswering(200);
    await tester.pumpWidget(app(HubSettingsScreen(hub: hub)));
    final pair = find.widgetWithText(FilledButton, 'Pair');
    expect(tester.widget<FilledButton>(pair).onPressed, isNull); // needs 6 digits

    await tester.enterText(find.widgetWithText(TextField, 'Hub address'), '192.168.1.20');
    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Found "Home hub"'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Pairing code'), '123456');
    await tester.pump();
    await tester.tap(pair);
    await tester.pumpAndSettle();
    expect(find.text('Home hub'), findsOneWidget);
    expect(find.textContaining('Connected'), findsOneWidget);

    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(pair, findsOneWidget);
    hub.dispose();
  });

  testWidgets('hub settings: a wrong code is explained', (tester) async {
    final hub = hubAnswering(403);
    await tester.pumpWidget(app(HubSettingsScreen(hub: hub)));
    await tester.enterText(find.widgetWithText(TextField, 'Hub address'), '192.168.1.20');
    await tester.enterText(find.widgetWithText(TextField, 'Pairing code'), '999999');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Pair'));
    await tester.pumpAndSettle();
    expect(find.text('Wrong pairing code'), findsOneWidget);
    hub.dispose();
  });

  testWidgets('hub activity: empty, then method, path, status, time and JSON', (tester) async {
    final hub = HubController();
    await tester.pumpWidget(app(HubActivityScreen(hub: hub), brightness: Brightness.dark, textScale: 2));
    expect(find.text('Nothing yet'), findsOneWidget);

    hub.log.add(HubLogEntry(kind: HubLogKind.http, method: 'POST', path: '/api/v1/scans', at: DateTime(2026, 1, 1, 9, 5, 7),
        status: 201, ms: 42, sent: '{"cidr":"10.0.0.0/24"}', received: '{"scanId":1}'));
    hub.log.add(HubLogEntry(kind: HubLogKind.socketIn, method: 'WS', path: 'newDevice', at: DateTime(2026)));
    hub.log.add(HubLogEntry(kind: HubLogKind.http, method: 'GET', path: '/api/v1/devices', at: DateTime(2026)));
    await tester.pump();
    for (final text in ['POST', '/api/v1/scans', '201', '09:05:07', ' · 42 ms', 'WS', 'newDevice', 'No answer']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await tester.tap(find.text('/api/v1/scans'));
    await tester.pumpAndSettle();
    expect(find.textContaining('"scanId": 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
    hub.dispose();
  });
}
