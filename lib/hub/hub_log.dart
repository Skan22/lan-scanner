import 'package:material_ui/material_ui.dart';

enum HubLogKind { http, socketIn, socketState }

/// One line of the "Hub activity" screen: a request with its answer, or a WebSocket message.
class HubLogEntry {
  const HubLogEntry({
    required this.kind,
    required this.method,
    required this.path,
    required this.at,
    this.status,
    this.ms,
    this.sent,
    this.received,
  });

  final HubLogKind kind;
  final String method; // GET, POST… or WS
  final String path; // route, or the WebSocket event type
  final DateTime at;
  final int? status; // null: no answer (or a WebSocket message)
  final int? ms;
  final String? sent;
  final String? received;

  bool get failed => kind == HubLogKind.http && (status == null || status! >= 400);
}

/// The last [max] exchanges with the hub, newest first. In memory only.
class HubLog extends ChangeNotifier {
  static const max = 200;
  static const _maxBody = 4000;

  final List<HubLogEntry> _entries = [];
  List<HubLogEntry> get entries => List.unmodifiable(_entries);

  void add(HubLogEntry e) {
    String? cut(String? s) => s == null || s.length <= _maxBody ? s : '${s.substring(0, _maxBody)}…';
    _entries.insert(0, HubLogEntry(kind: e.kind, method: e.method, path: e.path, at: e.at, status: e.status,
        ms: e.ms, sent: cut(e.sent), received: cut(e.received)));
    if (_entries.length > max) _entries.removeLast();
    notifyListeners();
  }

  void clear() {
    _entries.clear();
    notifyListeners();
  }
}

/// The log is shown on screen and filmed: the token and the pairing code never appear in it.
String hideSecrets(String json) => json.replaceAllMapped(
    RegExp(r'"(token|code)"\s*:\s*"[^"]*"'), (m) => '"${m[1]}":"••••••"');
