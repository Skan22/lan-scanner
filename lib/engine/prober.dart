import 'dart:async';
import 'dart:io';

enum PortState { open, closed, silent }

/// What a closer look at one host found.
typedef HostDetails = ({List<int> openPorts, int? latencyMs});

/// Finds which addresses answer, using ICMP ping + TCP connects in parallel.
class Prober {
  Prober({
    this.timeout = const Duration(seconds: 1),
    this.concurrency = 50,
    this.ports = const [80, 443, 22, 53, 139, 445, 554, 8080, 62078],
  });

  final Duration timeout;
  final int concurrency; // hosts probed at the same time
  final List<int> ports; // common ports; 62078 = iPhone sync

  /// Checked only on hosts that answered: IPP and raw printing, Chromecast, Windows remote desktop.
  static const extraPorts = [631, 9100, 8009, 3389];

  // "Connection refused" means a machine is there and replied: Linux/Android, macOS, Windows
  // (Winsock 10061; Dart on Windows actually reports ERROR_CONNECTION_REFUSED 1225).
  static const _refusedCodes = {111, 61, 10061, 1225};

  /// Returns the addresses that answered, in sweep order.
  Future<List<String>> sweep(
    List<String> hosts, {
    void Function(int done, int total)? onProgress,
    void Function(String ip)? onFound,
  }) async {
    final alive = List<bool>.filled(hosts.length, false);
    var next = 0;
    var done = 0;

    // Dart runs on one thread, so the shared `next` counter needs no lock.
    Future<void> worker() async {
      while (next < hosts.length) {
        final i = next++;
        alive[i] = await isAlive(hosts[i]);
        if (alive[i]) onFound?.call(hosts[i]);
        onProgress?.call(++done, hosts.length);
      }
    }

    await Future.wait(List.generate(concurrency, (_) => worker()));
    return [for (var i = 0; i < hosts.length; i++) if (alive[i]) hosts[i]];
  }

  /// True as soon as any probe gets an answer; false when all of them fail.
  Future<bool> isAlive(String ip) {
    final probes = [ping(ip), for (final port in ports) tcp(ip, port)];
    final result = Completer<bool>();
    var left = probes.length;
    for (final probe in probes) {
      probe.then((ok) {
        left--;
        if (result.isCompleted) return;
        if (ok || left == 0) result.complete(ok);
      });
    }
    return result.future;
  }

  /// Second look at a host that is alive: every port is tried to the end ([isAlive] stops at the
  /// first answer). Latency = fastest TCP answer, or the ping time when no port answers.
  Future<HostDetails> inspect(String ip) async {
    final open = <int>[];
    int? best;
    await Future.wait([...ports, ...extraPorts].map((port) async {
      final watch = Stopwatch()..start();
      final state = await connect(ip, port);
      if (state == PortState.silent) return;
      if (state == PortState.open) open.add(port);
      final ms = watch.elapsedMilliseconds;
      if (best == null || ms < best!) best = ms;
    }));
    return (openPorts: open..sort(), latencyMs: best ?? await pingTime(ip));
  }

  Future<bool> tcp(String ip, int port) async => await connect(ip, port) != PortState.silent;

  Future<PortState> connect(String ip, int port) async {
    try {
      final socket = await Socket.connect(ip, port, timeout: timeout);
      socket.destroy();
      return PortState.open;
    } on SocketException catch (e) {
      return _refusedCodes.contains(e.osError?.errorCode) ? PortState.closed : PortState.silent;
    } catch (_) {
      return PortState.silent;
    }
  }

  /// Uses the system `ping` program: apps cannot send raw ICMP without root.
  Future<bool> ping(String ip) async => await _pingOutput(ip) != null;

  Future<int?> pingTime(String ip) async => parsePingTime(await _pingOutput(ip) ?? '');

  /// "time=12.3 ms", "time<1ms" and the French Windows "temps=12 ms".
  static int? parsePingTime(String output) {
    final ms = RegExp(r'[=<]\s?(\d+(?:\.\d+)?)\s?ms').firstMatch(output)?.group(1);
    return ms == null ? null : double.parse(ms).round();
  }

  /// What `ping` printed, or null when nothing answered.
  Future<String?> _pingOutput(String ip) async {
    final seconds = timeout.inSeconds < 1 ? 1 : timeout.inSeconds;
    final args = Platform.isWindows
        ? ['-n', '1', '-w', '${timeout.inMilliseconds}', ip]
        : ['-c', '1', '-W', '$seconds', ip];
    try {
      final result = await Process.run('ping', args)
          .timeout(timeout + const Duration(seconds: 1));
      // Windows returns 0 for "Destination host unreachable" too, so check for a real reply.
      final ok = result.exitCode == 0 && (!Platform.isWindows || '${result.stdout}'.contains('TTL='));
      return ok ? '${result.stdout}' : null;
    } catch (_) {
      return null;
    }
  }

  /// IP → MAC from the system neighbour table. Empty on Android 10+, which hides it.
  static Future<Map<String, String>> readArpTable() async {
    final table = <String, String>{};
    final macPattern = RegExp(r'([0-9a-f]{2}[:-]){5}[0-9a-f]{2}', caseSensitive: false);
    try {
      final text = Platform.isWindows
          ? '${(await Process.run('arp', ['-a'])).stdout}'
          : await File('/proc/net/arp').readAsString();
      for (final line in text.split('\n')) {
        final parts = line.trim().split(RegExp(r'\s+'));
        final mac = parts.firstWhere(macPattern.hasMatch, orElse: () => '');
        if (parts.isEmpty || mac.isEmpty) continue;
        final normalized = mac.toUpperCase().replaceAll('-', ':');
        if (normalized == '00:00:00:00:00:00' || normalized == 'FF:FF:FF:FF:FF:FF') continue;
        table[parts.first] = normalized;
      }
    } catch (_) {
      // Permission denied on recent Android: no MACs, the app still works.
    }
    return table;
  }
}
