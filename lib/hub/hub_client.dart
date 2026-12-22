import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/topology.dart';
import 'hub_log.dart';

/// The hub answered with an error, or did not answer at all ([status] null).
class HubException implements Exception {
  const HubException(this.message, {this.status});

  final String message;
  final int? status;

  bool get unauthorized => status == 401;

  /// The hub read the request and refuses its content: sending it again cannot work.
  bool get rejected => status == 400 || status == 413 || status == 422;

  @override
  String toString() => message;
}

/// A device as the hub describes it: the fields the app uses.
class HubDevice {
  const HubDevice({required this.id, required this.key, required this.name, required this.ip, required this.trusted});

  factory HubDevice.fromJson(Map<String, dynamic> j) => HubDevice(
        id: j['id'] as int,
        key: j['key'] as String,
        name: j['name'] as String,
        ip: j['ip'] as String,
        trusted: j['trusted'] == true,
      );

  final int id;
  final String key; // same identity as Device.id in the app
  final String name;
  final String ip;
  final bool trusted;
}

/// Typed access to the hub's REST API. One method per route the app uses; every exchange is logged.
class HubClient {
  HubClient({required String baseUrl, this.token, http.Client? httpClient, this.log, this.timeout = const Duration(seconds: 6)})
      : root = normalizeUrl(baseUrl),
        _http = httpClient ?? http.Client();

  final Uri root; // http://192.168.1.20:8000
  final String? token;
  final HubLog? log;
  final Duration timeout;
  final http.Client _http;

  static const _prefix = '/api/v1';

  /// "192.168.1.20" → http://192.168.1.20:8000. Throws [FormatException] when it is not an address.
  static Uri normalizeUrl(String input) {
    var text = input.trim();
    if (!text.contains('://')) text = 'http://$text';
    final uri = Uri.parse(text);
    if (!const {'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty || uri.host.contains(' ')) {
      throw const FormatException('Enter an address like 192.168.1.20:8000');
    }
    // Dart drops a typed ":80" because it is the default of http, so look at the text itself.
    final typedPort = RegExp(r'^\w+://[^/]*:\d+').hasMatch(text);
    return Uri(scheme: uri.scheme, host: uri.host, port: typedPort || uri.scheme == 'https' ? uri.port : 8000);
  }

  Uri get webSocketUri => root.replace(
      scheme: root.scheme == 'https' ? 'wss' : 'ws', path: '$_prefix/ws', queryParameters: {'token': token ?? ''});

  Future<String> health() async => (await _json('GET', '/health'))['hubName'] as String;

  Future<({String token, String hubName})> pair(String code, String clientName) async {
    final j = await _json('POST', '/pair', body: {'code': code, 'clientName': clientName});
    return (token: j['token'] as String, hubName: j['hubName'] as String);
  }

  /// [payload] is the JSON text made by `scanPayload`: it may have waited in the offline queue.
  Future<int> uploadScan(String payload) async =>
      (await _json('POST', '/scans', body: jsonDecode(payload)))['scanId'] as int;

  Future<List<HubDevice>> devices() async =>
      [for (final d in await _send('GET', '/devices') as List) HubDevice.fromJson(d as Map<String, dynamic>)];

  Future<HubDevice> patchDevice(int id, {String? label, bool? trusted}) async =>
      HubDevice.fromJson(await _json('PATCH', '/devices/$id', body: {'label': ?label, 'trusted': ?trusted}));

  Future<Topology> topology() async => Topology.fromJson(await _json('GET', '/topology'));

  void close() => _http.close();

  Future<Map<String, dynamic>> _json(String method, String path, {Object? body}) async =>
      await _send(method, path, body: body) as Map<String, dynamic>;

  Future<Object?> _send(String method, String path, {Object? body}) async {
    final request = http.Request(method, root.replace(path: '$_prefix$path'));
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final watch = Stopwatch()..start();
    void record(int? status, String answer) => log?.add(HubLogEntry(
          kind: HubLogKind.http, method: method, path: '$_prefix$path', at: DateTime.now(),
          status: status, ms: watch.elapsedMilliseconds,
          sent: body == null ? null : hideSecrets(request.body), received: hideSecrets(answer)));

    final http.Response response;
    try {
      response = await _http.send(request).then(http.Response.fromStream).timeout(timeout);
    } on TimeoutException {
      record(null, 'No answer in ${timeout.inSeconds} s');
      throw const HubException('The hub did not answer in time.');
    } catch (e) {
      record(null, '$e');
      throw const HubException('Cannot reach the hub. Same Wi-Fi? Is it running?');
    }
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    record(response.statusCode, text);
    Object? decoded;
    try {
      decoded = text.isEmpty ? null : jsonDecode(text);
    } on FormatException {
      throw HubException('This address answered, but it is not a LAN Scanner Hub.', status: response.statusCode);
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return decoded;
    final detail = decoded is Map ? decoded['detail'] : null;
    throw HubException(detail is String ? detail : 'The hub refused the request (${response.statusCode}).',
        status: response.statusCode);
  }
}
