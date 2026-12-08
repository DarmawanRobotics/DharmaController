import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/map/lidar_scan.dart';
import 'package:flutter_teleop/widgets/map/map_paint_cache.dart';
import 'package:flutter_teleop/widgets/map/map_painter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _size = Size(667, 375);

MapPainter _painter(
  MapPaintCache cache, {
  List<Offset> trail = const [],
  List<LidarScan> scans = const [],
  int scanCount = 0,
  List<RoutePoint> route = const [],
  Pose pose = const Pose(1, 2, 0.3),
}) => MapPainter(
  scans: scans,
  scanCount: scanCount,
  colorMode: 'height',
  route: route,
  trail: trail,
  trailLength: trail.length,
  marks: const [],
  markCount: 0,
  pose: pose,
  center: Offset(pose.x, pose.y),
  scale: 24,
  rotation: 0.2,
  modeColor: Palette.remote,
  compact: false,
  area: Offset.zero & _size,
  cache: cache,
);

void _paint(MapPainter painter) {
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), _size);
  recorder.endRecording().dispose();
}

void main() {
  test('two paints with the same trail build its path once; a new point only adds to it', () {
    final cache = MapPaintCache();
    addTearDown(cache.dispose);
    final trail = [for (var i = 0; i < 50; i++) Offset(i * 0.1, 0)];
    _paint(_painter(cache, trail: trail));
    _paint(_painter(cache, trail: trail, pose: const Pose(1.5, 2, 0.4)));
    expect(cache.trailBuilds, 1);
    final path = cache.trail(trail);

    // the robot drove on: the same path, one line longer
    trail.add(const Offset(5, 0.2));
    _paint(_painter(cache, trail: trail));
    expect(cache.trailBuilds, 1);
    expect(identical(cache.trail(trail), path), isTrue);
    expect(path.getBounds().right, 5);
    expect(path.getBounds().bottom, closeTo(0.2, 1e-6));

    // the oldest points dropped (the client keeps 3000): built again from the new first point
    trail.removeRange(0, 10);
    _paint(_painter(cache, trail: trail));
    expect(cache.trailBuilds, 2);
    expect(cache.trail(trail).getBounds().left, closeTo(1, 1e-6));

    // cleared and driven again, as far: built again, not added to
    trail
      ..clear()
      ..addAll([for (var i = 0; i < 60; i++) Offset(0, i * 0.1)]);
    _paint(_painter(cache, trail: trail));
    expect(cache.trailBuilds, 3);
    expect(cache.trail(trail).getBounds().right, 0);

    // another list (another session): built again
    _paint(_painter(cache, trail: List.of(trail)));
    expect(cache.trailBuilds, 4);
  });

  test('the trail\'s transform puts map points where the view does', () {
    Offset at(Float64List m, double x, double y) =>
        MatrixUtils.transformPoint(Matrix4.fromFloat64List(m), Offset(x, y));

    // north up: the middle of the view in the middle of the area, east right, north up
    var m = MapPainter.mapToCanvas(
      center: const Offset(2, 3),
      scale: 10,
      rotation: 0,
      origin: const Offset(100, 50),
    );
    expect(at(m, 2, 3), const Offset(100, 50));
    expect(at(m, 3, 3), const Offset(110, 50));
    expect(at(m, 2, 4), const Offset(100, 40));

    // the map turned a quarter counter-clockwise: east up the screen, north to the left
    m = MapPainter.mapToCanvas(
      center: const Offset(2, 3),
      scale: 10,
      rotation: 1.5707963267948966,
      origin: const Offset(100, 50),
    );
    expect(at(m, 3, 3).dx, closeTo(100, 1e-9));
    expect(at(m, 3, 3).dy, closeTo(40, 1e-9));
    expect(at(m, 2, 4).dx, closeTo(90, 1e-9));
    expect(at(m, 2, 4).dy, closeTo(50, 1e-9));
  });

  test('a label is laid out once and kept while among the last 64 used', () {
    final cache = MapPaintCache();
    addTearDown(cache.dispose);
    const route = [RoutePoint(0, 0, 30), RoutePoint(1, 0, 0), RoutePoint(2, 0, 45)];
    _paint(_painter(cache, route: route));
    final laidOut = cache.labelLayouts;
    expect(laidOut, greaterThanOrEqualTo(3)); // the rings, the scale bar, the stops
    _paint(_painter(cache, route: route, pose: const Pose(1.2, 2, 0.5)));
    expect(cache.labelLayouts, laidOut);

    final style = Txt.small.copyWith(color: Palette.text);
    final first = cache.label('7 s', style);
    expect(identical(cache.label('7 s', style), first), isTrue);
    // another colour is another label
    expect(identical(cache.label('7 s', style.copyWith(color: Palette.muted)), first), isFalse);

    // 64 others used since: the first is dropped, laid out again when it comes back
    for (var i = 0; i < MapPaintCache.labels; i++) {
      cache.label('$i m', style);
    }
    final before = cache.labelLayouts;
    expect(identical(cache.label('7 s', style), first), isFalse);
    expect(cache.labelLayouts, before + 1);
  });

  test('the scans repaint by their version, the list itself is not copied', () {
    final cache = MapPaintCache();
    addTearDown(cache.dispose);
    final scans = [
      LidarScan(Float32List.fromList([1, 0, 0.5]), null),
    ];
    final a = _painter(cache, scans: scans, scanCount: 1);
    expect(_painter(cache, scans: scans, scanCount: 1).shouldRepaint(a), isFalse);
    expect(_painter(cache, scans: scans, scanCount: 2).shouldRepaint(a), isTrue);
    // the lidar turned off: no scans, the same version
    expect(_painter(cache, scanCount: 1).shouldRepaint(a), isTrue);
  });
}
