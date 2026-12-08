import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/map/map_paint_cache.dart';
import 'package:flutter_teleop/widgets/map/map_painter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The big map of a Retroid Pocket.
const _size = Size(667, 375);

/// A route of 60 points, a stop every 12 (each stop has a label).
final _route = [for (var i = 0; i < 60; i++) RoutePoint(i * 2.0, 4, i % 12 == 0 ? 30 : 0)];

/// Where the robot has been: [n] points 5 cm apart, winding.
List<Offset> _trail(int n) => [for (var i = 0; i < n; i++) Offset(i * 0.05, math.sin(i / 60) * 3)];

/// What the map's State keeps from paint to paint.
final _cache = MapPaintCache();

/// The map as it is painted after state [i]: the robot at the end of [trail], the view
/// following it.
MapPainter _painter(List<Offset> trail, int i) {
  final at = trail.last;
  return MapPainter(
    scans: const [],
    scanCount: 0,
    colorMode: 'height',
    route: _route,
    trail: trail,
    trailLength: trail.length,
    marks: const [],
    markCount: 0,
    pose: Pose(at.dx, at.dy, 0.3 + i * 0.001),
    center: at,
    scale: 24,
    rotation: 0.2,
    modeColor: Palette.remote,
    compact: false,
    area: Offset.zero & _size,
    cache: _cache,
  );
}

/// Paints [n] times, each into a picture of its own, as each frame does; milliseconds a paint.
double _paint(int n, MapPainter Function(int i) painter) {
  final watch = Stopwatch()..start();
  for (var i = 0; i < n; i++) {
    final recorder = ui.PictureRecorder();
    painter(i).paint(Canvas(recorder), _size);
    recorder.endRecording().dispose();
  }
  watch.stop();
  return watch.elapsedMicroseconds / n / 1000;
}

void main() {
  test('painting the map with a long trail (a benchmark: prints, asserts no time)', () {
    // warm up: the first paints lay out the font and compile
    final warm = _trail(5000);
    _paint(20, (i) => _painter(warm, i));

    // the robot stands: the same 5000 points every paint, the view turning a little
    final standing = _trail(5000);
    final still = _paint(200, (i) => _painter(standing, i));

    // the robot drives: one point more per state
    final moving = _trail(4800);
    final driving = _paint(200, (i) {
      final last = moving.last;
      moving.add(Offset(last.dx + 0.05, math.sin(moving.length / 60) * 3));
      return _painter(moving, i);
    });

    debugPrint(
      'perf: map paint, 5000 trail points, 200 paints: '
      'standing ${still.toStringAsFixed(3)} ms, driving ${driving.toStringAsFixed(3)} ms a paint',
    );
  });
}
