import 'dart:convert';
import 'dart:io';

/// A tiny hub on this computer: real HTTP and WebSocket, canned answers.
class FakeHub {
  FakeHub._(this._server) {
    _server.listen(_handle);
  }

  static Future<FakeHub> start() async => FakeHub._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final List<String> requests = []; // "POST /scans"
  final List<Map<String, dynamic>> scans = [];
  final List<WebSocket> sockets = [];
  int failScansWith = 0; // answer POST /scans with this status when not 0
  bool acceptToken = true;

  String get address => '127.0.0.1:${_server.port}';

  void push(Map<String, Object?> event) {
    for (final s in sockets) {
      s.add(jsonEncode(event));
    }
  }

  Future<void> stop() async {
    for (final s in sockets) {
      await s.close();
    }
    await _server.close(force: true);
  }

  static const device = {
    'id': 7, 'key': 'host:samsung-tv', 'name': 'Samsung-TV', 'ip': '192.168.1.10', 'type': 'tv', 'online': true,
    'trusted': false, 'isNew': true, 'isGateway': false, 'latencyMs': 12,
  };

  Future<void> _handle(HttpRequest r) async {
    final path = r.uri.path.replaceFirst('/api/v1', '');
    if (path == '/ws') {
      final socket = await WebSocketTransformer.upgrade(r);
      sockets.add(socket);
      socket.add(jsonEncode({'type': 'hello', 'hubName': 'Test hub'}));
      return;
    }
    final body = await utf8.decoder.bind(r).join();
    requests.add('${r.method} $path');
    var status = 200;
    Object? answer;
    final authorized = acceptToken && r.headers.value('Authorization') == 'Bearer secret-token';
    if (path == '/health') {
      answer = {'status': 'ok', 'hubName': 'Test hub'};
    } else if (path == '/pair') {
      final ok = (jsonDecode(body) as Map)['code'] == '123456';
      status = ok ? 200 : 403;
      answer = ok ? {'token': 'secret-token', 'hubName': 'Test hub'} : {'detail': 'Wrong pairing code'};
    } else if (!authorized) {
      status = 401;
      answer = {'detail': 'Invalid token'};
    } else if (path == '/scans') {
      if (failScansWith != 0) {
        status = failScansWith;
        answer = {'detail': 'refused'};
      } else {
        scans.add(jsonDecode(body) as Map<String, dynamic>);
        status = 201;
        answer = {'scanId': scans.length, 'summary': <String, Object?>{}, 'events': <Object?>[]};
      }
    } else if (path == '/topology') {
      answer = {'nodes': [device], 'links': <Object?>[]};
    } else if (path == '/devices') {
      answer = [device];
    } else {
      answer = device; // PATCH /devices/7
    }
    r.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(answer));
    await r.response.close();
  }
}
