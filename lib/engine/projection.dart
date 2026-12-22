import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

/// A point in 3D: x to the right, y down (like the screen), z away from the viewer.
class Vec3 {
  const Vec3(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  static const zero = Vec3(0, 0, 0);

  double get length => math.sqrt(x * x + y * y + z * z);

  /// Turns around the vertical axis (left/right).
  Vec3 rotateY(double angle) {
    final c = math.cos(angle), s = math.sin(angle);
    return Vec3(x * c + z * s, y, z * c - x * s);
  }

  /// Turns around the horizontal axis (tilt).
  Vec3 rotateX(double angle) {
    final c = math.cos(angle), s = math.sin(angle);
    return Vec3(x, y * c - z * s, y * s + z * c);
  }
}

/// Where a 3D point lands on the screen. [scale] > 1 = closer to us than the router.
typedef Projected = ({Offset at, double scale, double depth});

/// The eye looking at the map: two angles and a zoom.
class MapCamera {
  double yaw = homeYaw;
  double pitch = homePitch;
  double zoom = 1;

  static const homeYaw = 0.5;
  static const homePitch = 0.95; // seen a little from above
  static const maxPitch = 1.4; // never upside down
  static const minZoom = 0.5;
  static const maxZoom = 3.0;
  static const _eye = 6.0; // distance to the router; every shell radius is well below it

  void rotate(double dYaw, double dPitch) {
    yaw = (yaw + dYaw) % (2 * math.pi);
    pitch = (pitch + dPitch).clamp(-maxPitch, maxPitch);
  }

  void zoomTo(double value) => zoom = value.clamp(minZoom, maxZoom);

  void reset() {
    yaw = homeYaw;
    pitch = homePitch;
    zoom = 1;
  }

  /// Rotate, then perspective: what is twice as far looks twice as small.
  /// [worldRadius] is the distance from the router that must fit on the screen at zoom 1.
  Projected project(Vec3 point, Size size, double worldRadius) {
    final p = point.rotateY(yaw).rotateX(pitch);
    final scale = _eye / (_eye + p.z);
    final pixels = size.shortestSide / 2 / worldRadius * zoom * scale;
    return (at: size.center(Offset.zero) + Offset(p.x, p.y) * pixels, scale: scale, depth: p.z);
  }
}

/// The key of the point under a finger, or null. The closest to the finger wins; at the same
/// distance, the one in front.
K? hitTest<K>(Map<K, Projected> points, Offset tap, {double radius = 28}) {
  K? best;
  var bestScore = double.infinity;
  for (final MapEntry(:key, value: p) in points.entries) {
    final distance = (p.at - tap).distance;
    final score = distance + p.depth; // depth is a few units at most: it only breaks near ties
    if (distance <= radius && score < bestScore) {
      best = key;
      bestScore = score;
    }
  }
  return best;
}
