import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../protocol/messages.dart';
import '../../theme/theme.dart';
import 'lidar_scan.dart';
import 'map_paint_cache.dart';

class MapPainter extends CustomPainter {
  MapPainter({
    required this.scans,
    required this.scanCount,
    required this.colorMode,
    required this.route,
    required this.trail,
    required this.trailLength,
    required this.marks,
    required this.markCount,
    required this.pose,
    required this.center,
    required this.scale,
    required this.rotation,
    required this.modeColor,
    required this.compact,
    required this.area,
    required this.cache,
    this.cloud,
    this.field,
    this.plan,
    this.pathShift,
    this.tags = const [],
    this.sideCamera,
  });

  /// Kept by the map's State from paint to paint: the trail's path, the laid-out labels.
  final MapPaintCache cache;

  /// The part of the canvas that shows; [center] is drawn in its middle.
  final Rect area;

  /// Lidar scans, oldest first; the newest is drawn brightest. The map's own list, not a copy.
  final List<LidarScan> scans;

  /// Bumped whenever [scans] changes: tells shouldRepaint that it did.
  final int scanCount;
  final String colorMode;
  final List<RoutePoint> route;
  final List<Offset> trail;
  final List<Offset> marks;

  /// The trail and mark lists grow in place; their lengths tell shouldRepaint that they changed.
  final int trailLength;
  final int markCount;
  final Pose? pose;

  /// Middle of the view in map metres, pixels per metre, and the turn of the map on screen
  /// (radians counter-clockwise).
  final Offset center;
  final double scale;
  final double rotation;
  final Color modeColor;
  final bool compact;

  /// The map of the registered clouds: x, y, z per point in metres, map frame; null for none.
  /// Drawn under everything else, and only with a [pose] (without one no map comes).
  final Float32List? cloud;

  /// The protective field's view, robot frame: drawn over the robot as it stands now ([pose]),
  /// around the robot when it is not localized; null for none.
  final FieldView? field;

  /// NeuPAN's plan: x, y pairs in the map frame, the poses it drives next; null for none. A new
  /// plan is a new list.
  final Float32List? plan;

  /// Path shift: while it has the robot beside the route ([PathShift.shown]) the lane it takes
  /// is drawn along the route ahead of the robot, with a faint band out to its limit; null for
  /// none. Equal path shifts are no change.
  final PathShift? pathShift;

  /// The active site's tags: each one surveyed drawn where it is saved, a small square with a
  /// tick the way it faces and its name; equal lists are no change.
  final List<SiteTag> tags;

  /// The side cameras' points, robot frame: purple over the field, `near` ones hollow; never a
  /// field stop. Null for none.
  final SideCameraView? sideCamera;

  /// The side cameras' points: purple, apart from the field's colours and the tags' violet.
  static Color get sideCameraColor =>
      Palette.light ? const Color(0xFFA21CAF) : const Color(0xFFE879F9);

  /// The field view's still obstacles (`static`): a calm grey-blue, apart from the amber and red
  /// of the moving ones, which keep the field's colours.
  static Color get stillColor => Palette.light ? const Color(0xFF52677F) : const Color(0xFF8FA6BF);

  /// A moving obstacle in the field's legend: the stop red it turns when it stops the robot.
  static const movingColor = _stopRed;

  /// How far ahead of the robot path shift's lane is drawn along the route, in metres: the
  /// stretch it passes an obstacle on, not the rest of the route.
  static const shiftAhead = 5.0;

  /// The colours of the map and of the field view: its points grey, the zones green while the
  /// way is clear, else the limited zone yellow and the stop zone red, as the obstacles in them.
  static const _cloudGrey = Color(0xFF9AA0A6);
  static const _clearGreen = Color(0xFF30A46C);
  static const _limitedYellow = Color(0xFFF6C343);
  static const _limitedEdge = Color(0xFF8A6100);
  static const _stopRed = Color(0xFFE5484D);

  /// The map's points in this many shades by height, the higher ones lighter (on the dark look).
  static const _cloudShades = 3;

  /// How far a blind sector's wedge reaches from the robot, in metres.
  static const _blindReach = 1.5;

  /// Height (floor blue to head-high red) and range colours, a turbo-like ramp.
  static const _ramp = [
    Color(0xFF4A5BD6),
    Color(0xFF3388F0),
    Color(0xFF1FB5E8),
    Color(0xFF1FD8B5),
    Color(0xFF4FE58A),
    Color(0xFF9BEA5C),
    Color(0xFFE2DC45),
    Color(0xFFF8B23C),
    Color(0xFFF57A3A),
    Color(0xFFEA4640),
  ];

  /// Floor and ceiling returns are left out (metres, robot frame).
  static const _zLow = -0.25, _zHigh = 1.6;
  static const _rangeFar = 12.0;

  // scratch buffers shared by every paint: no garbage per scan
  static Float32List _xy = Float32List(0);
  static Float32List _sorted = Float32List(0);
  static Uint8List _bucket = Uint8List(0);
  static final _counts = Int32List(_ramp.length);
  static final _offsets = Int32List(_ramp.length);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.drawRect(Offset.zero & size, Paint()..color = Palette.night);
    final pose = this.pose;
    if (pose == null) {
      _robotCentric(canvas, size);
      return;
    }
    final cx = center.dx, cy = center.dy;
    final rc = math.cos(rotation), rs = math.sin(rotation);
    Offset toScreen(double x, double y) {
      final dx = x - cx, dy = y - cy;
      return Offset(
        area.center.dx + (dx * rc - dy * rs) * scale,
        area.center.dy - (dx * rs + dy * rc) * scale,
      );
    }

    _grid(canvas, size, toScreen);
    final at = toScreen(pose.x, pose.y);
    if (!compact) _rings(canvas, size, at);

    // the map of the registered clouds, under the live scan and everything else
    final cloud = this.cloud;
    if (cloud != null && cloud.length >= 3) _mapCloud(canvas, cloud);

    for (var i = 0; i < scans.length; i++) {
      final scan = scans[i];
      final from = scan.pose ?? pose;
      // robot frame -> screen in one affine map: x' = a x + b y + tx, y' = d x + e y + ty
      final theta = rotation + from.yaw;
      final k = scale;
      final dx = from.x - cx, dy = from.y - cy;
      _cloud(
        canvas,
        size,
        scan.points,
        a: k * math.cos(theta),
        b: -k * math.sin(theta),
        d: -k * math.sin(theta),
        e: -k * math.cos(theta),
        tx: area.center.dx + (dx * rc - dy * rs) * k,
        ty: area.center.dy - (dx * rs + dy * rc) * k,
        age: scans.length - 1 - i,
      );
    }

    if (trail.length > 1) _trail(canvas);

    // path shift's lane and band with the route, under it
    if (route.length > 1 && (pathShift?.shown ?? false)) _pathShift(canvas, pose, toScreen);
    if (route.length > 1) _route(canvas, toScreen);
    for (final m in marks) {
      _stopPoint(canvas, toScreen(m.dx, m.dy));
    }
    // the site's tags over the route, under the zones and the robot
    for (final tag in tags) {
      if (tag.placed) _tag(canvas, tag, toScreen(tag.x!, tag.y!));
    }
    // the field over the robot as it stands now, NeuPAN's plan over it, the robot on top
    final field = this.field;
    if (field != null) _field(canvas, field, _robotFrame(pose));
    if (sideCamera != null) _sideCamera(canvas, sideCamera!, _robotFrame(pose));
    if (plan != null) _plan(canvas, at, toScreen);
    _robot(canvas, at, pose.yaw + rotation);
    if (!compact) _scaleBar(canvas, size);
  }

  /// The robot frame (x ahead, y left, metres) of the robot at [from] on the canvas: the same
  /// affine map as a scan's points.
  Offset Function(double x, double y) _robotFrame(Pose from) {
    final rc = math.cos(rotation), rs = math.sin(rotation);
    final theta = rotation + from.yaw;
    final a = scale * math.cos(theta), b = -scale * math.sin(theta);
    final dx = from.x - center.dx, dy = from.y - center.dy;
    final tx = area.center.dx + (dx * rc - dy * rs) * scale;
    final ty = area.center.dy - (dx * rs + dy * rc) * scale;
    return (x, y) => Offset(a * x + b * y + tx, b * x - a * y + ty);
  }

  /// The map's points in map metres, drawn through the view's transform as small as on screen
  /// whatever the zoom: grey, the higher ones lighter on the dark look (deeper on the light one).
  void _mapCloud(Canvas canvas, Float32List cloud) {
    final shades = cache.cloud(cloud, _cloudShades);
    final grey = Palette.light ? Color.lerp(_cloudGrey, Palette.text, 0.35)! : _cloudGrey;
    final paint = Paint()
      ..strokeWidth = (compact ? 1.4 : 2.0) / scale
      ..strokeCap = StrokeCap.square;
    canvas
      ..save()
      ..transform(
        mapToCanvas(center: center, scale: scale, rotation: rotation, origin: area.center),
      );
    for (var k = 0; k < shades.length; k++) {
      if (shades[k].isEmpty) continue;
      paint.color = Color.lerp(grey, Palette.text, k * 0.15)!.withValues(alpha: 0.5);
      canvas.drawRawPoints(ui.PointMode.points, shades[k], paint);
    }
    canvas.restore();
  }

  /// The field view through [toScreen] (robot frame to the canvas): its zones (green while the
  /// way is clear, else the limited one yellow and the stop one red, stronger while it stops the
  /// robot; none while the field is stale or off), the sectors it cannot see, then the obstacles
  /// that slow the robot (amber) and those that stop it (red, with a halo). Level 0 is left to
  /// the live scan. A view that says which obstacles are still (`static`) draws those grey-blue
  /// (with a halo where they stop the robot); the moving ones keep the colours.
  void _field(Canvas canvas, FieldView field, Offset Function(double x, double y) toScreen) {
    final width = compact ? 1.0 : 1.5;
    switch (field.state) {
      case 'clear':
        _zone(canvas, field.limitedZone, toScreen, _clearGreen, 0.10, 0.40, width);
        _zone(canvas, field.stopZone, toScreen, _clearGreen, 0.10, 0.40, width);
      case 'limited' || 'stop' || 'blind':
        final stopping = field.state == 'stop';
        _zone(canvas, field.limitedZone, toScreen, _limitedYellow, 0.15, 0.60, width);
        _zone(
          canvas,
          field.stopZone,
          toScreen,
          _stopRed,
          stopping ? 0.30 : 0.20,
          stopping ? 0.95 : 0.70,
          stopping ? width * 1.8 : width,
        );
    }
    if (field.blind.isNotEmpty) _blind(canvas, field, toScreen);
    final k = compact ? 0.7 : 1.0;
    final amber = Paint()..color = _limitedYellow;
    final amberEdge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = _limitedEdge;
    for (final point in field.points) {
      if (point.level != 1 || point.still == true) continue;
      final at = toScreen(point.x, point.y);
      canvas
        ..drawCircle(at, 2 * k, amber)
        ..drawCircle(at, 2 * k, amberEdge);
    }
    final halo = Paint()..color = _stopRed.withValues(alpha: 0.3);
    final red = Paint()..color = _stopRed;
    for (final point in field.points) {
      if (point.level < 2 || point.still == true) continue;
      final at = toScreen(point.x, point.y);
      canvas
        ..drawCircle(at, 6 * k, halo)
        ..drawCircle(at, 2.5 * k, red);
    }
    final still = Paint()..color = stillColor;
    final stillHalo = Paint()..color = stillColor.withValues(alpha: 0.3);
    for (final point in field.points) {
      if (point.level < 1 || point.still != true) continue;
      final at = toScreen(point.x, point.y);
      if (point.level >= 2) canvas.drawCircle(at, 6 * k, stillHalo);
      canvas.drawCircle(at, 2.5 * k, still);
    }
  }

  /// The side cameras' points through [toScreen] (robot frame to the canvas): purple dots, the
  /// `near` ones hollow rings.
  void _sideCamera(Canvas canvas, SideCameraView view, Offset Function(double, double) toScreen) {
    final k = compact ? 0.7 : 1.0;
    final fill = Paint()..color = sideCameraColor;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 * k
      ..color = sideCameraColor;
    for (final point in view.points) {
      canvas.drawCircle(toScreen(point.x, point.y), 2.5 * k, point.near ? ring : fill);
    }
  }

  /// A zone of the field: [polygon] (robot frame) filled and outlined in [color].
  void _zone(
    Canvas canvas,
    List<(double, double)> polygon,
    Offset Function(double x, double y) toScreen,
    Color color,
    double fill,
    double stroke,
    double width,
  ) {
    if (polygon.length < 3) return;
    final path = Path();
    for (var i = 0; i < polygon.length; i++) {
      final (x, y) = polygon[i];
      final at = toScreen(x, y);
      i == 0 ? path.moveTo(at.dx, at.dy) : path.lineTo(at.dx, at.dy);
    }
    path.close();
    canvas
      ..drawPath(path, Paint()..color = color.withValues(alpha: fill))
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeJoin = StrokeJoin.round
          ..color = color.withValues(alpha: stroke),
      );
  }

  /// The sectors the field cannot see as red hatched wedges from the robot out to
  /// [_blindReach]; neighbouring sectors make one wedge.
  void _blind(Canvas canvas, FieldView field, Offset Function(double x, double y) toScreen) {
    final centre = toScreen(0, 0);
    final fill = Paint()..color = _stopRed.withValues(alpha: 0.12);
    final hatch = Paint()
      ..strokeWidth = compact ? 1 : 1.2
      ..color = _stopRed.withValues(alpha: 0.6);
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = _stopRed.withValues(alpha: 0.7);
    final gap = compact ? 4.0 : 6.0;
    for (final (from, to) in blindArcs(field.blind, field.sector)) {
      final path = Path()..moveTo(centre.dx, centre.dy);
      final steps = math.max(2, ((to - from) / 0.08).ceil());
      for (var i = 0; i <= steps; i++) {
        final angle = from + (to - from) * i / steps;
        final at = toScreen(math.cos(angle) * _blindReach, math.sin(angle) * _blindReach);
        path.lineTo(at.dx, at.dy);
      }
      path.close();
      canvas.drawPath(path, fill);
      // hatched: lines across it, as far apart on screen whatever the zoom
      final box = path.getBounds();
      canvas
        ..save()
        ..clipPath(path);
      for (var x = box.left - box.height; x < box.right; x += gap) {
        canvas.drawLine(Offset(x, box.bottom), Offset(x + box.height, box.top), hatch);
      }
      canvas
        ..restore()
        ..drawPath(path, edge);
    }
  }

  /// The arcs (from, to; radians, robot frame) of the blind sectors centred at [blind], each
  /// [sector] wide (1 degree when the robot does not say): sectors next to each other make one
  /// arc, also across the back of the robot, where the angles turn from pi to -pi.
  @visibleForTesting
  static List<(double, double)> blindArcs(List<double> blind, double sector) {
    if (blind.isEmpty) return const [];
    final width = sector > 0 ? sector : math.pi / 180;
    final half = width / 2;
    final angles = [for (final a in blind) math.atan2(math.sin(a), math.cos(a))]..sort();
    final arcs = <(double, double)>[];
    var first = angles.first, last = angles.first;
    for (final angle in angles.skip(1)) {
      if (angle - last <= width * 1.5) {
        last = angle;
        continue;
      }
      arcs.add((first - half, last + half));
      first = last = angle;
    }
    arcs.add((first - half, last + half));
    // the last arc reaches round the back of the robot to the first
    if (arcs.length > 1 && angles.first + 2 * math.pi - angles.last <= width * 1.5) {
      final (from, _) = arcs.removeLast();
      arcs[0] = (from - 2 * math.pi, arcs[0].$2);
    }
    return arcs;
  }

  /// The view's map from map metres to the canvas, as a 4x4 matrix (column-major): what toScreen
  /// in [paint] does, [center] in [origin], [scale] pixels a metre, the map turned [rotation]
  /// counter-clockwise, north up the screen.
  static Float64List mapToCanvas({
    required Offset center,
    required double scale,
    required double rotation,
    required Offset origin,
  }) {
    // x' = c x - s y + tx, y' = -s x - c y + ty
    final c = math.cos(rotation) * scale, s = math.sin(rotation) * scale;
    return Float64List.fromList([
      c, -s, 0, 0, //
      -s, -c, 0, 0, //
      0, 0, 1, 0, //
      origin.dx - c * center.dx + s * center.dy,
      origin.dy + s * center.dx + c * center.dy,
      0,
      1,
    ]);
  }

  /// Where the robot has been: the path in map metres [cache] keeps, drawn through the view's
  /// transform, its line as wide on screen as ever.
  void _trail(Canvas canvas) {
    canvas
      ..save()
      ..transform(
        mapToCanvas(center: center, scale: scale, rotation: rotation, origin: area.center),
      )
      ..drawPath(
        cache.trail(trail),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (compact ? 1.2 : 1.8) / scale
          ..strokeJoin = StrokeJoin.round
          ..color = Palette.remote.withValues(alpha: 0.6),
      )
      ..restore();
  }

  /// One scan as coloured points: transformed, culled and sorted into colour buckets in flat
  /// buffers, then one drawRawPoints per colour. [age] 0 is the newest scan.
  void _cloud(
    Canvas canvas,
    Size size,
    Float32List cloud, {
    required double a,
    required double b,
    required double d,
    required double e,
    required double tx,
    required double ty,
    required int age,
  }) {
    final n = cloud.length ~/ 3;
    if (n == 0) return;
    if (_xy.length < n * 2) {
      _xy = Float32List(n * 2);
      _sorted = Float32List(n * 2);
      _bucket = Uint8List(n);
    }
    final buckets = _ramp.length;
    final mono = colorMode == 'mono';
    final byRange = colorMode == 'range';
    _counts.fillRange(0, buckets, 0);
    final w = size.width, h = size.height;
    var m = 0;
    for (var i = 0; i < n; i++) {
      final x = cloud[3 * i], y = cloud[3 * i + 1], z = cloud[3 * i + 2];
      if (z < _zLow || z > _zHigh) continue;
      final sx = a * x + b * y + tx;
      final sy = d * x + e * y + ty;
      if (sx < 0 || sy < 0 || sx > w || sy > h) continue;
      final double t;
      if (mono) {
        t = 0;
      } else if (byRange) {
        t = 1 - math.min(1.0, math.sqrt(x * x + y * y) / _rangeFar); // near is hot
      } else {
        t = ((z - _zLow) / (_zHigh - _zLow)).clamp(0.0, 1.0);
      }
      final k = math.min(buckets - 1, (t * buckets).floor());
      _xy[2 * m] = sx;
      _xy[2 * m + 1] = sy;
      _bucket[m] = k;
      _counts[k]++;
      m++;
    }
    if (m == 0) return;
    var offset = 0;
    for (var k = 0; k < buckets; k++) {
      _offsets[k] = offset;
      offset += _counts[k];
    }
    for (var i = 0; i < m; i++) {
      final at = _offsets[_bucket[i]]++;
      _sorted[2 * at] = _xy[2 * i];
      _sorted[2 * at + 1] = _xy[2 * i + 1];
    }
    final alpha = const [1.0, 0.5, 0.28, 0.15][math.min(age, 3)];
    final base = compact ? 1.6 : (scale * 0.045).clamp(2.0, 4.2);
    final paint = Paint()
      ..strokeWidth = age == 0 ? base : base * 0.8
      ..strokeCap = StrokeCap.round;
    var start = 0;
    for (var k = 0; k < buckets; k++) {
      final count = _counts[k];
      if (count == 0) continue;
      // the ramp is made for a dark map: deeper on a light one
      final ramp = Palette.light ? Color.lerp(_ramp[k], Palette.text, 0.35)! : _ramp[k];
      final color = mono ? Palette.text : ramp;
      paint.color = color.withValues(alpha: alpha * (mono ? 0.75 : 0.95));
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(_sorted, 2 * start, 2 * (start + count)),
        paint,
      );
      start += count;
    }
  }

  /// Range rings around the robot, labelled, fading outwards.
  void _rings(Canvas canvas, Size size, Offset at) {
    final step = _step * 2;
    final reach = size.longestSide / scale;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    var i = 0;
    for (var r = step; r <= reach && i < 6; r += step, i++) {
      ring.color = Palette.auto.withValues(alpha: 0.16 - i * 0.02);
      canvas.drawCircle(at, r * scale, ring);
      if (i < 3) {
        _label(
          canvas,
          '${r.round()} m',
          at + Offset(r * scale * 0.707 + 3, -r * scale * 0.707 - 8),
          color: Palette.muted,
        );
      }
    }
  }

  /// Grid lines at least ~28 px apart, in round metres.
  double get _step {
    for (final step in const [1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0, 200.0, 500.0]) {
      if (step * scale >= 28) return step;
    }
    return 1000;
  }

  /// Map grid lines over the whole view, however the map is turned.
  void _grid(Canvas canvas, Size size, Offset Function(double, double) toScreen) {
    final step = _step;
    final paint = Paint()
      ..color = Palette.tint.withAlpha(0x14)
      ..strokeWidth = 1;
    final reach = size.longestSide / scale; // more than half the diagonal, in metres
    final cx = center.dx, cy = center.dy;
    for (var x = ((cx - reach) / step).floor() * step; x <= cx + reach; x += step) {
      canvas.drawLine(toScreen(x, cy - reach), toScreen(x, cy + reach), paint);
    }
    for (var y = ((cy - reach) / step).floor() * step; y <= cy + reach; y += step) {
      canvas.drawLine(toScreen(cx - reach, y), toScreen(cx + reach, y), paint);
    }
  }

  void _route(Canvas canvas, Offset Function(double, double) toScreen) {
    final points = [for (final p in route) toScreen(p.x, p.y)];
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final o in points.skip(1)) {
      path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = compact ? 2 : 3
        ..strokeJoin = StrokeJoin.round
        ..color = Palette.auto.withValues(alpha: 0.85),
    );

    final waypoint = Paint()..color = Palette.auto;
    if (!compact && points.length <= 400) {
      for (final o in points) {
        canvas.drawCircle(o, 2.2, waypoint);
      }
    }

    // start ring, then the stop points with their inspection time
    canvas.drawCircle(
      points.first,
      compact ? 4 : 6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Palette.ok,
    );
    for (var i = 0; i < route.length; i++) {
      if (!route[i].isStop) continue;
      _stopPoint(canvas, points[i]);
      if (!compact) _label(canvas, '${route[i].dwell.round()} s', points[i] + const Offset(9, -18));
    }
  }

  /// Path shift's lane: the route's colour, fainter.
  static Color get shiftColor => Palette.auto.withValues(alpha: 0.55);

  /// Its band out to the limit on both sides of the route: fainter still.
  static Color get shiftBandColor => Palette.auto.withValues(alpha: 0.08);

  /// The lane path shift takes: [shiftAhead] metres of the route from the robot's place on it,
  /// as far beside it as the robot is now (dashed, as long on screen whatever the zoom), over a
  /// band as wide as the robot may go from the route on either side. No lane while the robot
  /// cannot say how far.
  void _pathShift(Canvas canvas, Pose pose, Offset Function(double, double) toScreen) {
    final shift = pathShift!;
    final ahead = routeAhead(route, pose);
    if (ahead.length < 2) return;
    Path through(List<Offset> line) {
      final path = Path();
      for (var i = 0; i < line.length; i++) {
        final o = toScreen(line[i].dx, line[i].dy);
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      return path;
    }

    final limit = shift.limit;
    if (limit != null && limit > 0) {
      canvas.drawPath(
        through(ahead),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 * limit * scale
          ..strokeJoin = StrokeJoin.round
          ..color = shiftBandColor,
      );
    }
    final offset = shift.offset;
    if (offset == null) return;
    final lane = parallel(ahead, offset);
    if (lane.length < 2) return;
    final dash = compact ? 5.0 : 8.0, gap = compact ? 4.0 : 6.0;
    final dashed = Path();
    for (final metric in through(lane).computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += dash + gap) {
        dashed.addPath(metric.extractPath(d, math.min(d + dash, metric.length)), Offset.zero);
      }
    }
    canvas.drawPath(
      dashed,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = compact ? 1.5 : 2.5
        ..strokeCap = StrokeCap.round
        ..color = shiftColor,
    );
  }

  /// [ahead] metres of [route] from the robot's place on it, in the map frame, no point twice in
  /// a row; empty without a route of two points. The robot's place is the route's point nearest
  /// to it, a leg that runs against the way the robot looks counted up to a metre further (a
  /// route that comes back along itself).
  @visibleForTesting
  static List<Offset> routeAhead(List<RoutePoint> route, Pose pose, {double ahead = shiftAhead}) {
    if (route.length < 2) return const [];
    final robot = Offset(pose.x, pose.y);
    final lookX = math.cos(pose.yaw), lookY = math.sin(pose.yaw);
    var best = double.infinity;
    var leg = 0;
    var from = robot;
    for (var i = 0; i + 1 < route.length; i++) {
      final a = Offset(route[i].x, route[i].y);
      final d = Offset(route[i + 1].x, route[i + 1].y) - a;
      final length = d.distance;
      final r = robot - a;
      final t = length == 0 ? 0.0 : (r.dx * d.dx + r.dy * d.dy) / (length * length);
      final at = a + d * t.clamp(0.0, 1.0);
      final along = length == 0 ? 1.0 : (d.dx * lookX + d.dy * lookY) / length;
      final cost = (robot - at).distance + (1 - along) / 2;
      if (cost < best) {
        best = cost;
        leg = i;
        from = at;
      }
    }
    final line = [from];
    var left = ahead;
    for (var i = leg + 1; i < route.length && left > 0; i++) {
      final next = Offset(route[i].x, route[i].y);
      final step = (next - line.last).distance;
      if (step == 0) continue;
      line.add(step > left ? line.last + (next - line.last) * (left / step) : next);
      left -= step;
    }
    return line;
  }

  /// [points] (none twice in a row) moved [offset] metres to its left (+; - to its right),
  /// each corner mitred so both legs stay as far away (at most twice that at a sharp turn, so it
  /// draws no spike).
  @visibleForTesting
  static List<Offset> parallel(List<Offset> points, double offset) {
    if (points.length < 2) return const [];
    // the unit normal to the left of each leg
    final normals = [
      for (var i = 0; i + 1 < points.length; i++)
        Offset(points[i].dy - points[i + 1].dy, points[i + 1].dx - points[i].dx) /
            (points[i + 1] - points[i]).distance,
    ];
    Offset out(int i) {
      if (i == 0) return normals.first;
      if (i == normals.length) return normals.last;
      final sum = normals[i - 1] + normals[i];
      if (sum.distance < 1e-6) return normals[i - 1]; // the route turns right back
      final mitre = sum / sum.distance;
      final half = mitre.dx * normals[i].dx + mitre.dy * normals[i].dy;
      return mitre / math.max(half, 0.5);
    }

    return [for (var i = 0; i < points.length; i++) points[i] + out(i) * offset];
  }

  void _stopPoint(Canvas canvas, Offset at) {
    final radius = compact ? 3.5 : 6.0;
    canvas.drawCircle(at, radius, Paint()..color = Palette.caution);
    canvas.drawCircle(
      at,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );
  }

  /// A site's tag on the map: violet, apart from the route, the plan and the zones.
  static Color get tagColor => Palette.light ? const Color(0xFF7C3AED) : const Color(0xFFC4B5FD);

  /// Half the side of a tag's square on screen, and how far its tick reaches from its middle.
  double get _tagHalf => compact ? 3.0 : 5.0;
  double get tagTick => _tagHalf * 2.6;

  /// [tag] at [at]: a small square turned the way it faces, a tick from its middle that way
  /// (screen y down, the map turned [rotation]), and its name beside it on the big map.
  void _tag(Canvas canvas, SiteTag tag, Offset at) {
    final facing = tag.yaw! + rotation;
    final c = math.cos(facing), s = math.sin(facing);
    Offset turn(double x, double y) => at + Offset(x * c - y * s, -(x * s + y * c));
    final h = _tagHalf;
    final square = Path()
      ..moveTo(turn(h, h).dx, turn(h, h).dy)
      ..lineTo(turn(-h, h).dx, turn(-h, h).dy)
      ..lineTo(turn(-h, -h).dx, turn(-h, -h).dy)
      ..lineTo(turn(h, -h).dx, turn(h, -h).dy)
      ..close();
    final color = tagColor;
    canvas
      ..drawPath(square, Paint()..color = color.withValues(alpha: 0.35))
      ..drawPath(
        square,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = compact ? 1.2 : 1.6
          ..color = color,
      )
      ..drawLine(
        at,
        turn(tagTick, 0),
        Paint()
          ..strokeWidth = compact ? 1.5 : 2
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    if (!compact) _label(canvas, tag.name, at + Offset(h + 4, h + 2), color: color);
  }

  /// The line of NeuPAN's plan: cyan, apart from the route's colour.
  static Color get planColor => Palette.light ? const Color(0xFF0891B2) : const Color(0xFF22D3EE);

  /// NeuPAN's plan: a cyan line from the robot at [at] through the poses it drives next, over
  /// everything on the map but the robot. A dark edge keeps it apart from the route under it.
  void _plan(Canvas canvas, Offset at, Offset Function(double, double) toScreen) {
    final plan = this.plan!;
    final path = Path()..moveTo(at.dx, at.dy);
    for (var i = 0; i + 1 < plan.length; i += 2) {
      final o = toScreen(plan[i], plan[i + 1]);
      path.lineTo(o.dx, o.dy);
    }
    Paint line(double width, Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = color;
    final width = compact ? 2.0 : 3.0;
    canvas
      ..drawPath(path, line(width + 2, Palette.night.withValues(alpha: 0.7)))
      ..drawPath(path, line(width, planColor));
  }

  void _robot(Canvas canvas, Offset at, double yaw) {
    final r = compact ? 7.0 : 10.0;
    // screen y points down, map yaw turns counter-clockwise
    Offset dir(double a, double len) => at + Offset(math.cos(a) * len, -math.sin(a) * len);
    // the way it looks: a soft cone ahead
    if (!compact) {
      final cone = Path()
        ..moveTo(at.dx, at.dy)
        ..arcTo(Rect.fromCircle(center: at, radius: r * 6), -yaw - 0.45, 0.9, false)
        ..close();
      canvas.drawPath(
        cone,
        Paint()
          ..shader = ui.Gradient.radial(at, r * 6, [
            modeColor.withValues(alpha: 0.28),
            modeColor.withValues(alpha: 0),
          ]),
      );
    }
    final body = Path()
      ..moveTo(dir(yaw, r * 1.4).dx, dir(yaw, r * 1.4).dy)
      ..lineTo(dir(yaw + 2.5, r).dx, dir(yaw + 2.5, r).dy)
      ..lineTo(dir(yaw + math.pi, r * 0.35).dx, dir(yaw + math.pi, r * 0.35).dy)
      ..lineTo(dir(yaw - 2.5, r).dx, dir(yaw - 2.5, r).dy)
      ..close();
    canvas.drawCircle(at, r * 2.2, Paint()..color = modeColor.withValues(alpha: 0.16));
    canvas.drawPath(body, Paint()..color = modeColor);
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white,
    );
  }

  void _scaleBar(Canvas canvas, Size size) {
    var metres = 1.0;
    for (final m in const [1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0, 200.0, 500.0, 1000.0]) {
      metres = m;
      if (m * scale >= 60) break;
    }
    final length = metres * scale;
    final left = Offset(area.right - length - 34, area.bottom - 8); // the corner of what shows
    final paint = Paint()
      ..color = Palette.text.withValues(alpha: 0.8)
      ..strokeWidth = 2;
    canvas.drawLine(left, left.translate(length, 0), paint);
    canvas.drawLine(left.translate(0, -4), left.translate(0, 4), paint);
    canvas.drawLine(left.translate(length, -4), left.translate(length, 4), paint);
    _label(canvas, '${metres.round()} m', left.translate(length + 6, -8));
  }

  /// [text] at [at], laid out once while [cache] keeps it.
  void _label(Canvas canvas, String text, Offset at, {Color? color}) =>
      cache.label(text, Txt.small.copyWith(color: color ?? Palette.text)).paint(canvas, at);

  /// Not localized: lidar and the field view around the robot, robot low in the middle looking
  /// up. No map: it has no place without a pose.
  void _robotCentric(Canvas canvas, Size size) {
    final at = Offset(area.center.dx, area.top + area.height * 0.62);
    _rings(canvas, size, at);
    for (var i = 0; i < scans.length; i++) {
      // robot frame: x ahead (up the screen), y left
      _cloud(
        canvas,
        size,
        scans[i].points,
        a: 0,
        b: -scale,
        d: -scale,
        e: 0,
        tx: at.dx,
        ty: at.dy,
        age: scans.length - 1 - i,
      );
    }
    // the robot frame around the robot, which looks up the screen: ahead is up, left is left
    final field = this.field;
    if (field != null) {
      _field(canvas, field, (x, y) => Offset(at.dx - scale * y, at.dy - scale * x));
    }
    if (sideCamera != null) {
      _sideCamera(canvas, sideCamera!, (x, y) => Offset(at.dx - scale * y, at.dy - scale * x));
    }
    _robot(canvas, at, math.pi / 2);
    if (!compact) _scaleBar(canvas, size);
  }

  @override
  bool shouldRepaint(MapPainter old) =>
      old.scanCount != scanCount ||
      !identical(old.scans, scans) || // the lidar turned on or off
      !identical(old.trail, trail) ||
      old.colorMode != colorMode ||
      old.route != route ||
      old.trailLength != trailLength ||
      old.markCount != markCount ||
      old.pose?.x != pose?.x ||
      old.pose?.y != pose?.y ||
      old.pose?.yaw != pose?.yaw ||
      old.center != center ||
      old.scale != scale ||
      old.rotation != rotation ||
      old.modeColor != modeColor ||
      old.compact != compact ||
      old.area != area ||
      !identical(old.cloud, cloud) ||
      !identical(old.field, field) ||
      !identical(old.plan, plan) ||
      !identical(old.sideCamera, sideCamera) ||
      old.pathShift != pathShift ||
      !listEquals(old.tags, tags);
}
