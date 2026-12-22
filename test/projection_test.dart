import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lan_scanner/engine/projection.dart';

void main() {
  const size = Size(400, 800);

  test('rotations: a quarter turn moves one axis onto another and keeps the length', () {
    final y = const Vec3(0, 0, 1).rotateY(math.pi / 2);
    expect([y.x, y.y, y.z], [closeTo(1, 1e-9), closeTo(0, 1e-9), closeTo(0, 1e-9)]);
    final x = const Vec3(0, 1, 0).rotateX(math.pi / 2);
    expect([x.x, x.y, x.z], [closeTo(0, 1e-9), closeTo(0, 1e-9), closeTo(1, 1e-9)]);
    expect(const Vec3(1, 2, 3).rotateY(0.7).rotateX(-1.1).length, closeTo(const Vec3(1, 2, 3).length, 1e-9));
  });

  test('the router is always at the center of the screen', () {
    final camera = MapCamera()..rotate(1, 0.4)..zoomTo(2);
    final p = camera.project(Vec3.zero, size, 2.7);
    expect((p.at, p.scale), (const Offset(200, 400), 1.0));
  });

  test('perspective: closer is bigger and further from the center', () {
    final camera = MapCamera()..yaw = 0..pitch = 0;
    final near = camera.project(const Vec3(1, 0, -2), size, 2.7);
    final far = camera.project(const Vec3(1, 0, 2), size, 2.7);
    expect(near.scale, greaterThan(far.scale));
    expect(near.at.dx, greaterThan(far.at.dx));
  });

  test('zoom and tilt stay in their limits, reset goes home', () {
    final camera = MapCamera()..zoomTo(99)..rotate(3, 99);
    expect((camera.zoom, camera.pitch), (MapCamera.maxZoom, MapCamera.maxPitch));
    camera.zoomTo(0);
    expect(camera.zoom, MapCamera.minZoom);
    camera.reset();
    expect((camera.zoom, camera.pitch, camera.yaw), (1.0, MapCamera.homePitch, MapCamera.homeYaw));
  });

  test('hit test: the closest wins, then the one in front, nothing when too far', () {
    final points = {
      'back': (at: const Offset(100, 100), scale: 0.8, depth: 2.0),
      'front': (at: const Offset(100, 100), scale: 1.2, depth: -2.0),
      'side': (at: const Offset(140, 100), scale: 1.0, depth: 0.0),
    };
    expect(hitTest(points, const Offset(102, 100)), 'front');
    expect(hitTest(points, const Offset(135, 100)), 'side');
    expect(hitTest(points, const Offset(300, 300)), isNull);
  });
}
