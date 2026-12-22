import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import '../engine/map_layout.dart';
import '../engine/projection.dart';
import '../models/device_type.dart';
import '../models/topology.dart';

/// How a device looks on the map. Always a colour and a badge, never colour alone.
enum NodeLook {
  isNew('New', Color(0xFFFF5A6E), Icons.priority_high),
  trusted('Trusted', Color(0xFF4ADE80), Icons.check),
  unconfirmed('Not confirmed', Color(0xFFE8A33D), Icons.question_mark),
  offline('Offline', Color(0xFF94A3B8), Icons.power_settings_new);

  const NodeLook(this.label, this.color, this.badge);

  final String label;
  final Color color;
  final IconData badge;

  static NodeLook of(TopologyNode n) => !n.online
      ? offline
      : n.isNew
          ? isNew
          : n.trusted
              ? trusted
              : unconfirmed;
}

Color latencyColor(int? ms) => switch (ms) {
      null => const Color(0xFF64748B),
      < 20 => const Color(0xFF4ADE80),
      < 100 => const Color(0xFFE8A33D),
      _ => const Color(0xFFFF5A6E),
    };

/// Interactive 3D star map: drag to turn, pinch or wheel to zoom, double-tap to reset, tap a device.
class NetworkMap extends StatefulWidget {
  const NetworkMap({
    super.key,
    required this.topology,
    required this.onTap,
    this.scanning = false,
    this.foundIps,
    this.active = true,
  });

  final Topology topology;
  final void Function(TopologyNode node) onTap;
  final bool scanning;
  final Set<String>? foundIps; // during a scan, devices not in it yet are dimmed; null = no dimming
  final bool active; // false = hidden tab: no animation

  @override
  State<NetworkMap> createState() => NetworkMapState();
}

class NetworkMapState extends State<NetworkMap> with SingleTickerProviderStateMixin {
  final _scene = MapScene();
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  double _zoomAtStart = 1;

  @visibleForTesting
  MapScene get scene => _scene;
  @visibleForTesting
  bool get animating => _ticker.isActive;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(NetworkMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  void _update() {
    final still = MediaQuery.disableAnimationsOf(context);
    _scene
      ..still = still
      ..fontFamily = DefaultTextStyle.of(context).style.fontFamily
      ..textScaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6)
      ..show(widget.topology, scanning: widget.scanning, foundIps: widget.foundIps);
    final run = widget.active && !still;
    if (run && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _tick(Duration elapsed) {
    final seconds = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _scene.advance(math.min(seconds, 0.05)); // after a hiccup, continue instead of jumping
  }

  @override
  void dispose() {
    _ticker.dispose();
    _scene.dispose();
    super.dispose();
  }

  String get _description {
    final others = widget.topology.others;
    return 'Network map. ${widget.topology.center.name} in the center, ${others.length} devices around it. '
        '${others.map((n) => '${n.name}, ${n.type.label}, ${NodeLook.of(n).label}').join('. ')}';
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: _description,
      hint: 'Use the device list button to open a device',
      image: true,
      excludeSemantics: true,
      child: Listener(
        onPointerSignal: (e) {
          if (e is PointerScrollEvent) _scene.zoomTo(_scene.camera.zoom * math.exp(-e.scrollDelta.dy / 500));
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: (_) {
            _zoomAtStart = _scene.camera.zoom;
            _scene.touching = true;
          },
          onScaleUpdate: (d) {
            _scene.drag(d.focalPointDelta);
            if (d.pointerCount > 1) _scene.zoomTo(_zoomAtStart * d.scale);
          },
          onScaleEnd: (d) => _scene.release(d.velocity.pixelsPerSecond),
          onDoubleTap: _scene.reset,
          onTapUp: (d) {
            final node = _scene.nodeAt(d.localPosition);
            if (node != null) widget.onTap(node);
          },
          child: RepaintBoundary(child: CustomPaint(painter: MapPainter(_scene), size: Size.infinite)),
        ),
      ),
    );
  }
}

/// Everything that changes from frame to frame. The painter repaints when it notifies.
class MapScene extends ChangeNotifier {
  final camera = MapCamera();
  final _layout = MapLayout();

  bool still = false; // reduced motion
  bool touching = false;
  TextScaler textScaler = TextScaler.noScaling;
  String? fontFamily;

  TopologyNode center = Topology.fromNodes(const []).center;
  List<TopologyNode> nodes = [];
  Map<String, Vec3> positions = {};
  Set<DeviceType> shells = {};
  bool scanning = false;
  Set<String>? foundIps;

  double time = 0;
  double _idle = _resumeAfter; // seconds since the last touch
  Offset _spin = Offset.zero; // inertia after a drag, radians per second
  final Map<String, double> _appearedAt = {}; // by IP: a dot found by a scan becomes a device after it
  Map<String, Projected> screen = {}; // where the last frame drew each device

  static const _resumeAfter = 2.5;
  static const _autoRotate = 0.12;
  static const _radiansPerPixel = 0.008;

  void show(Topology topology, {required bool scanning, Set<String>? foundIps}) {
    if (scanning && !this.scanning) _appearedAt.clear();
    final atOnce = !scanning && (this.scanning || nodes.isEmpty); // first map, or end of a scan
    this.scanning = scanning;
    this.foundIps = scanning ? foundIps : null;
    center = topology.center;
    nodes = topology.others;
    positions = _layout.place(nodes);
    shells = {for (final n in nodes) n.type};
    for (final n in nodes) {
      if (isFound(n)) _appearedAt.putIfAbsent(n.ip, () => atOnce ? -1 : time);
    }
    notifyListeners();
  }

  bool isFound(TopologyNode n) => foundIps?.contains(n.ip) ?? true;

  /// 0 → 1 with a small overshoot, in half a second.
  double popOf(TopologyNode n) {
    final since = time - (_appearedAt[n.ip] ?? -1);
    if (still || since >= 0.5) return 1;
    return Curves.easeOutBack.transform((since / 0.5).clamp(0, 1));
  }

  void advance(double seconds) {
    time += seconds;
    if (!touching) {
      _idle += seconds;
      camera.rotate(_spin.dx * seconds, _spin.dy * seconds);
      _spin *= math.exp(-3 * seconds);
      if (_idle > _resumeAfter) camera.rotate(_autoRotate * seconds, 0);
    }
    notifyListeners();
  }

  void drag(Offset pixels) {
    camera.rotate(-pixels.dx * _radiansPerPixel, pixels.dy * _radiansPerPixel);
    notifyListeners();
  }

  void release(Offset pixelsPerSecond) {
    touching = false;
    _idle = 0;
    final v = Offset(-pixelsPerSecond.dx, pixelsPerSecond.dy) * _radiansPerPixel;
    _spin = v.distance > 8 ? v / v.distance * 8 : v;
  }

  void zoomTo(double zoom) {
    camera.zoomTo(zoom);
    _idle = 0;
    notifyListeners();
  }

  void reset() {
    camera.reset();
    _spin = Offset.zero;
    _idle = 0;
    notifyListeners();
  }

  TopologyNode? nodeAt(Offset tap) {
    final id = hitTest(screen, tap);
    return id == center.id ? center : nodes.where((n) => n.id == id).firstOrNull;
  }

  // Laying out text is the slow part of a frame: each text is laid out once and reused.
  final Map<Object, TextPainter> _texts = {};

  TextPainter text(String value, double size, Color color, {bool halo = false, double maxWidth = 120}) {
    final key = (value, size, color, halo, textScaler);
    return _texts[key] ??= TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          fontSize: size,
          fontFamily: fontFamily,
          fontWeight: FontWeight.w600,
          color: halo ? null : color,
          foreground: halo
              ? (Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 3.5
                ..strokeJoin = StrokeJoin.round
                ..color = MapPainter.space)
              : null,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
  }

  TextPainter icon(IconData icon, double size, Color color) => _texts[(icon, size, color)] ??= TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(fontSize: size, fontFamily: icon.fontFamily, package: icon.fontPackage, color: color),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  void trimTexts() {
    if (_texts.length < 600) return;
    _clearTexts();
  }

  void _clearTexts() {
    for (final t in _texts.values) {
      t.dispose();
    }
    _texts.clear();
  }

  @override
  void dispose() {
    _clearTexts();
    super.dispose();
  }
}

class MapPainter extends CustomPainter {
  MapPainter(this.scene) : super(repaint: scene);

  final MapScene scene;

  static const space = Color(0xFF0B0A1F);
  static const _glow = Color(0xFF8B80FF);
  static const _crowded = 18; // above this many devices, the far half has no label

  static final _fill = Paint();
  static final _stroke = Paint()..style = PaintingStyle.stroke;
  static final _halo = Paint()
    ..shader = const RadialGradient(colors: [Color(0xCC8B80FF), Color(0x554A3FCB), Color(0x004A3FCB)])
        .createShader(Rect.fromCircle(center: Offset.zero, radius: 1));
  static final _stars = () {
    final random = math.Random(7);
    return [for (var i = 0; i < 90; i++) (random.nextDouble(), random.nextDouble(), random.nextDouble())];
  }();
  static final _circle = [
    for (var i = 0; i <= 64; i++) Vec3(math.cos(i * math.pi / 32), 0, math.sin(i * math.pi / 32)),
  ];

  static Color _fade(Color color, double opacity) => color.withAlpha((255 * opacity.clamp(0, 1)).round());

  /// 1 in front, 0.4 at the back.
  static double _near(double depth) => (0.7 - depth * 0.13).clamp(0.4, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.clipRect(Offset.zero & size);
    scene.trimTexts();
    _paintSpace(canvas, size);

    final camera = scene.camera;
    Projected at(Vec3 v) => camera.project(v, size, MapLayout.worldRadius);
    final router = at(Vec3.zero);
    final points = {for (final n in scene.nodes) n.id: at(scene.positions[n.id]!)};
    scene.screen = {...points, scene.center.id: router};
    final backToFront = [...scene.nodes]..sort((a, b) => points[b.id]!.depth.compareTo(points[a.id]!.depth));

    for (final type in scene.shells) {
      _paintRing(canvas, [for (final v in _circle) at(_scaled(v, MapLayout.radii[type]!)).at]);
    }
    for (final n in backToFront) {
      _paintLink(canvas, n, router.at, points[n.id]!);
    }
    var routerDone = false;
    for (final n in backToFront) {
      final p = points[n.id]!;
      if (!routerDone && p.depth < 0) {
        _paintRouter(canvas, router);
        routerDone = true;
      }
      _paintNode(canvas, n, p);
    }
    if (!routerDone) _paintRouter(canvas, router);
    _paintLabels(canvas, size, backToFront.reversed.toList(), points, router);
  }

  static Vec3 _scaled(Vec3 v, double k) => Vec3(v.x * k, v.y * k, v.z * k);

  void _paintSpace(Canvas canvas, Size size) {
    _fill.color = space;
    canvas.drawRect(Offset.zero & size, _fill);
    for (final (x, y, light) in _stars) {
      _fill.color = _fade(Colors.white, 0.1 + light * 0.4);
      canvas.drawCircle(Offset(x * size.width, y * size.height), 0.5 + light * 0.8, _fill);
    }
  }

  void _paintRing(Canvas canvas, List<Offset> points) {
    _stroke
      ..color = _fade(_glow, 0.2)
      ..strokeWidth = 1;
    canvas.drawPath(Path()..addPolygon(points, true), _stroke);
  }

  double _opacity(TopologyNode n, Projected p) =>
      _near(p.depth) * (n.online ? 1 : 0.6) * (scene.isFound(n) ? 1 : 0.35);

  void _paintLink(Canvas canvas, TopologyNode n, Offset from, Projected p) {
    final color = latencyColor(n.online ? n.latencyMs : null);
    final opacity = _opacity(n, p);
    _stroke
      ..color = _fade(color, opacity * 0.55)
      ..strokeWidth = 1.4 * p.scale;
    canvas.drawLine(from, p.at, _stroke);

    if (scene.scanning && !scene.still) {
      final phase = n.id.hashCode % 100 / 100;
      for (final (shift, outward) in const [(0.0, true), (0.5, false)]) {
        final t = (scene.time * 0.9 + phase + shift) % 1;
        final at = Offset.lerp(from, p.at, outward ? t : 1 - t)!;
        _fill.color = _fade(_glow, 0.35);
        canvas.drawCircle(at, 5 * p.scale, _fill);
        _fill.color = Colors.white;
        canvas.drawCircle(at, 2 * p.scale, _fill);
      }
    }
  }

  double get _grow => math.sqrt(scene.camera.zoom);

  void _paintRouter(Canvas canvas, Projected p) {
    final breathe = scene.still ? 1.0 : 1 + 0.08 * math.sin(scene.time * 2);
    canvas
      ..save()
      ..translate(p.at.dx, p.at.dy)
      ..scale(62 * _grow * breathe)
      ..drawCircle(Offset.zero, 1, _halo)
      ..restore();
    _fill.color = const Color(0xFF4A3FCB);
    canvas.drawCircle(p.at, 20 * _grow, _fill);
    _stroke
      ..color = Colors.white
      ..strokeWidth = 2;
    canvas.drawCircle(p.at, 20 * _grow, _stroke);
    _paintIcon(canvas, DeviceType.router.icon, p.at, 24 * _grow, Colors.white);
  }

  void _paintNode(Canvas canvas, TopologyNode n, Projected p) {
    final look = NodeLook.of(n);
    final opacity = _opacity(n, p);
    final radius = 14 * p.scale * _grow * scene.popOf(n);
    if (radius <= 0) return;

    if (look == NodeLook.isNew) {
      final t = scene.still ? 0.4 : scene.time * 0.8 % 1;
      _stroke
        ..color = _fade(look.color, (1 - t) * opacity)
        ..strokeWidth = 2.5;
      canvas.drawCircle(p.at, radius * (1.1 + t * 1.3), _stroke);
    }
    _fill.color = space; // hides the link behind the device
    canvas.drawCircle(p.at, radius, _fill);
    if (look != NodeLook.offline) {
      _fill.color = _fade(look.color, opacity * 0.35);
      canvas.drawCircle(p.at, radius, _fill);
    }
    _stroke
      ..color = _fade(look.color, opacity)
      ..strokeWidth = look == NodeLook.offline ? 1 : 2;
    canvas.drawCircle(p.at, radius, _stroke);
    _paintIcon(canvas, n.type.icon, p.at, radius * 1.15, _step(Colors.white, opacity));

    final badge = p.at + Offset(radius * 0.8, -radius * 0.8);
    _fill.color = Color.lerp(space, look.color, opacity)!;
    canvas.drawCircle(badge, radius * 0.45, _fill);
    _paintIcon(canvas, look.badge, badge, radius * 0.7, space);
  }

  /// Opacity in 10 steps, so that the icon cache stays small.
  static Color _step(Color color, double opacity) => _fade(color, (opacity * 10).round() / 10);

  /// Icons are laid out once at 32 px and scaled.
  void _paintIcon(Canvas canvas, IconData icon, Offset center, double size, Color color) {
    final painter = scene.icon(icon, 32, color);
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(size / 32);
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
  }

  /// Nearest first; a label that would cover another one is left out.
  void _paintLabels(
      Canvas canvas, Size size, List<TopologyNode> frontToBack, Map<String, Projected> points, Projected router) {
    final used = <Rect>[Rect.fromCircle(center: router.at, radius: 20 * _grow)];
    void label(String text, Offset center, double fontSize, Color color) {
      final fill = scene.text(text, fontSize, color);
      final rect = Rect.fromCenter(center: center, width: fill.width, height: fill.height);
      if (used.any(rect.overlaps) || !(Offset.zero & size).overlaps(rect)) return;
      used.add(rect.inflate(2));
      scene.text(text, fontSize, color, halo: true).paint(canvas, rect.topLeft);
      fill.paint(canvas, rect.topLeft);
    }

    label(scene.center.name, router.at + Offset(0, 32 * _grow), 13, Colors.white);
    final byUrgency = [
      ...frontToBack.where((n) => NodeLook.of(n) == NodeLook.isNew),
      ...frontToBack.where((n) => NodeLook.of(n) != NodeLook.isNew),
    ];
    final crowded = frontToBack.length > _crowded && scene.camera.zoom < 1.6;
    bool visible(TopologyNode n) => !crowded || points[n.id]!.depth < 0 || NodeLook.of(n) == NodeLook.isNew;
    for (final n in byUrgency) {
      if (!visible(n)) continue;
      final p = points[n.id]!;
      label(n.name, p.at + Offset(0, 14 * p.scale * _grow + 10), 11.5, n.online ? Colors.white : NodeLook.offline.color);
    }
    for (final n in frontToBack) {
      if (!visible(n) || !n.online || n.latencyMs == null) continue;
      label('${n.latencyMs} ms', Offset.lerp(router.at, points[n.id]!.at, 0.55)!, 9.5, latencyColor(n.latencyMs));
    }
  }

  @override
  bool shouldRepaint(MapPainter old) => old.scene != scene;
}
