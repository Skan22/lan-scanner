import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The scan animation: a beam that turns over rings. Still when the phone asks for reduced motion.
class Radar extends StatefulWidget {
  const Radar({super.key, required this.active, this.progress, this.child, this.size = 200});

  final bool active;
  final double? progress; // 0 to 1, drawn as the outer ring
  final Widget? child;
  final double size;

  @override
  State<Radar> createState() => _RadarState();
}

class _RadarState extends State<Radar> with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(vsync: this, duration: const Duration(seconds: 2));

  void _update() {
    final run = widget.active && !MediaQuery.disableAnimationsOf(context);
    if (run && !_turn.isAnimating) _turn.repeat();
    if (!run && _turn.isAnimating) _turn.stop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(Radar old) {
    super.didUpdateWidget(old);
    _update();
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: widget.size,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _RadarPainter(_turn, widget.active, widget.progress, Theme.of(context).colorScheme.primary),
          child: Center(child: widget.child),
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter(this.turn, this.active, this.progress, this.color) : super(repaint: turn);

  final Animation<double> turn;
  final bool active;
  final double? progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 6;
    final circle = Rect.fromCircle(center: center, radius: radius);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..color = color.withAlpha(60);
    for (var i = 1; i <= 3; i++) {
      canvas.drawCircle(center, radius * i / 3, ring);
    }
    if (!active) return;
    canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = SweepGradient(
            colors: [color.withAlpha(0), color.withAlpha(0), color.withAlpha(130)],
            stops: const [0, 0.65, 1],
            transform: GradientRotation(turn.value * 2 * math.pi),
          ).createShader(circle));
    canvas.drawArc(
        circle,
        -math.pi / 2,
        2 * math.pi * (progress ?? 0),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round
          ..color = color);
  }

  @override
  bool shouldRepaint(_RadarPainter old) =>
      old.active != active || old.progress != progress || old.color != color;
}
