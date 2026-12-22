import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lan_scanner/hub/hub_client.dart';
import 'package:lan_scanner/hub/hub_log.dart';
import 'package:lan_scanner/models/device_type.dart';

void main() {
  late HubLog log;
  late http.Request sent;

  HubClient client(int status, Object? answer, {String? token = 'secret-token'}) => HubClient(
        baseUrl: '192.168.1.20',
        token: token,
        log: log,
        httpClient: MockClient((r) async {
          sent = r;
          return http.Response(answer is String ? answer : jsonEncode(answer), status);
        }),
      );

  setUp(() => log = HubLog());

  test('address: default port, typed port, full URL, nonsense', () {
    expect('${HubClient.normalizeUrl(' 192.168.1.20 ')}', 'http://192.168.1.20:8000');
    expect(HubClient.normalizeUrl('hub.local:9000').port, 9000);
    expect(HubClient.normalizeUrl('http://10.0.0.5:80/').port, 80);
    expect(HubClient.normalizeUrl('https://hub.lan').port, 443);
    for (final bad in ['', 'ftp://x', 'http://']) {
      expect(() => HubClient.normalizeUrl(bad), throwsFormatException, reason: bad);
    }
  });

  test('pair sends the code without a token; neither secret is logged', () async {
    final answer = await client(200, {'token': 'secret-token', 'hubName': 'Home'}, token: null).pair('123456', 'Pixel');
    expect(answer.token, 'secret-token');
    expect('${sent.method} ${sent.url}', 'POST http://192.168.1.20:8000/api/v1/pair');
    expect(sent.headers.containsKey('Authorization'), isFalse);
    expect(jsonDecode(sent.body), {'code': '123456', 'clientName': 'Pixel'});
    final entry = log.entries.single;
    expect('${entry.sent}${entry.received}', isNot(anyOf(contains('123456'), contains('secret-token'))));
    expect([entry.method, entry.path, entry.status], ['POST', '/api/v1/pair', 200]);
  });

  test('requests carry the bearer token; PATCH sends only what changes', () async {
    final hub = client(200, {'id': 7, 'key': 'ip:1', 'name': 'TV', 'ip': '192.168.1.10', 'trusted': true});
    expect((await hub.patchDevice(7, trusted: true)).trusted, isTrue);
    expect(sent.headers['Authorization'], 'Bearer secret-token');
    expect(jsonDecode(sent.body), {'trusted': true});
  });

  test('topology becomes typed nodes', () async {
    final map = await client(200, {
      'nodes': [
        {'id': 1, 'name': 'Router', 'ip': '192.168.1.1', 'type': 'router', 'online': true, 'trusted': true, 'isGateway': true},
        {'id': 2, 'name': 'TV', 'ip': '192.168.1.10', 'type': 'tv', 'online': false, 'trusted': false, 'latencyMs': 12},
      ],
      'links': <Object?>[],
    }).topology();
    expect(map.center.name, 'Router');
    expect([map.others.single.type, map.others.single.latencyMs], [DeviceType.tv, 12]);
  });

  test('errors: the hub message, its meaning, and a failed line in the log', () async {
    await expectLater(client(401, {'detail': 'Invalid token'}).devices(),
        throwsA(isA<HubException>().having((e) => e.unauthorized, 'unauthorized', isTrue).having((e) => e.message, 'message', 'Invalid token')));
    await expectLater(client(422, {'detail': <Object?>[]}).uploadScan('{}'),
        throwsA(isA<HubException>().having((e) => e.rejected, 'rejected', isTrue)));
    await expectLater(client(200, '<html>a router page</html>').health(), throwsA(isA<HubException>()));
    expect(log.entries[1].failed, isTrue);
  });

  test('no network and no answer are errors without a status', () async {
    final down = HubClient(baseUrl: 'h', log: log, httpClient: MockClient((_) => throw http.ClientException('down')));
    await expectLater(down.health(), throwsA(isA<HubException>().having((e) => e.status, 'status', isNull)));
    final slow = HubClient(baseUrl: 'h', log: log, timeout: const Duration(milliseconds: 20),
        httpClient: MockClient((_) => Future.delayed(const Duration(milliseconds: 200), () => http.Response('{}', 200))));
    await expectLater(slow.health(), throwsA(isA<HubException>()));
    expect(log.entries.every((e) => e.failed), isTrue);
  });

  test('the log keeps the last 200 lines', () {
    for (var i = 0; i < 205; i++) {
      log.add(HubLogEntry(kind: HubLogKind.http, method: 'GET', path: '$i', at: DateTime(2026)));
    }
    expect([log.entries.length, log.entries.first.path], [200, '204']);
  });
}
