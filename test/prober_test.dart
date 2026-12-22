import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lan_scanner/engine/prober.dart';

/// Replaces the network with a fake: each address answers after a short wait.
class FakeProber extends Prober {
  FakeProber(this.aliveIps, {super.concurrency});

  final Set<String> aliveIps;
  int inFlight = 0;
  int maxInFlight = 0;

  @override
  Future<bool> isAlive(String ip) async {
    maxInFlight = ++inFlight > maxInFlight ? inFlight : maxInFlight;
    await Future<void>.delayed(const Duration(milliseconds: 2));
    inFlight--;
    return aliveIps.contains(ip);
  }
}

/// Real isAlive(), with the ping and TCP answers chosen by the test.
class ScriptedProber extends Prober {
  ScriptedProber({required this.pingOk, required this.openPorts}) : super(ports: const [22, 80, 443]);

  final bool pingOk;
  final Set<int> openPorts;

  @override
  Future<bool> ping(String ip) async => pingOk;

  @override
  Future<bool> tcp(String ip, int port) async => openPorts.contains(port);
}

void main() {
  final ips = [for (var i = 1; i <= 120; i++) '10.0.0.$i'];

  test('never more than `concurrency` probes in flight', () async {
    final prober = FakeProber({}, concurrency: 7);
    await prober.sweep(ips);
    expect(prober.maxInFlight, 7);
  });

  test('returns the alive hosts in sweep order and reports every step', () async {
    final steps = <int>[];
    final alive = await FakeProber({'10.0.0.90', '10.0.0.3'})
        .sweep(ips, onProgress: (done, total) {
      expect(total, 120);
      steps.add(done);
    });
    expect(alive, ['10.0.0.3', '10.0.0.90']);
    expect(steps, List.generate(120, (i) => i + 1));
  });

  test('one answer from ping OR any port = alive; none = not alive', () async {
    expect(await ScriptedProber(pingOk: false, openPorts: {443}).isAlive('x'), isTrue); // ICMP blocked
    expect(await ScriptedProber(pingOk: true, openPorts: {}).isAlive('x'), isTrue);
    expect(await ScriptedProber(pingOk: false, openPorts: {}).isAlive('x'), isFalse);
  });

  test('TCP: an open port and a refused port both mean "a machine is there"', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final openPort = server.port;
    final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final closedPort = closed.port;
    await closed.close(); // nothing listens here any more: the OS answers "connection refused"

    // Windows retries a refused connect for ~2 s before giving up; Linux and Android answer at once.
    final prober = Prober(timeout: const Duration(seconds: 5));
    expect(await prober.tcp('127.0.0.1', openPort), isTrue);
    expect(await prober.tcp('127.0.0.1', closedPort), isTrue);
    await server.close();
  });

  test('inspect: open ports only, and the time of the fastest answer', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final details = await Prober(ports: [server.port]).inspect('127.0.0.1');
    expect(details.openPorts, contains(server.port));
    expect(details.latencyMs, inInclusiveRange(0, 1000));
    await server.close();
  });

  test('ping time in Linux, Windows and French Windows output', () {
    expect(Prober.parsePingTime('64 bytes from 10.0.0.1: icmp_seq=1 ttl=64 time=12.6 ms'), 13);
    expect(Prober.parsePingTime('Reply from 10.0.0.1: bytes=32 time<1ms TTL=64'), 1);
    expect(Prober.parsePingTime('octets=32 temps=7 ms TTL=64'), 7);
    expect(Prober.parsePingTime('Request timed out.'), isNull);
  });

  test('the sweep names each address as soon as it answers', () async {
    final found = <String>[];
    await FakeProber({'10.0.0.90', '10.0.0.3'}).sweep(ips, onFound: found.add);
    expect(found, ['10.0.0.3', '10.0.0.90']);
  });
}
