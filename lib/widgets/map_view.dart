import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../protocol/messages.dart';
import '../theme/theme.dart';

/// What the map shows.
enum MapMode {
  /// The loaded route, where the robot has been and the robot.
  fit,

  /// A fixed span around the robot, moving with it.
  follow,

  /// Where the operator dragged and zoomed it.
  free,
}

/// [angle] in (-pi, pi].
double wrapAngle(double angle) => math.atan2(math.sin(angle), math.cos(angle));

/// The map's view, shared by the big and the small map and the buttons under the small one.
class MapViewport extends ChangeNotifier {
  static const minSpan = 2.0;
  static const maxSpan = 5000.0;

  MapMode _mode = MapMode.fit;
  Offset _center = Offset.zero;
  double _span = 12;
  double _rotation = 0;
  bool _headingUp = false;

  MapMode get mode => _mode;

  /// Middle of the view in map metres (free mode).
  Offset get center => _center;

  /// Metres across the shorter side of the view (follow and free mode).
  double get span => _span;

  /// The map turned by hand, radians counter-clockwise; 0 is north up (map y up, x right).
  double get rotation => _rotation;

  /// The map turns with the robot, which then always drives up the screen.
  bool get headingUp => _headingUp;

  /// The turn of the map on screen while the robot heads [yaw] (map frame).
  double rotationFor(double? yaw) =>
      _headingUp && yaw != null ? wrapAngle(math.pi / 2 - yaw) : _rotation;

  static double clampSpan(double span) => math.min(maxSpan, math.max(minSpan, span));

  void fit() => _set(MapMode.fit, _center, _span, headingUp: false);

  void follow() => _set(MapMode.follow, _center, _span);

  /// Zoom (and turn) while following the robot.
  void zoom(double span, {double? rotation}) => _set(
    MapMode.follow,
    _center,
    span,
    rotation: rotation,
    headingUp: rotation == null ? null : false,
  );

  /// Show [center] with [span] metres across the shorter side, turned by [rotation].
  void moveTo(Offset center, double span, double rotation) =>
      _set(MapMode.free, center, span, rotation: rotation, headingUp: false);

  /// North up again.
  void northUp() => _set(_mode, _center, _span, rotation: 0, headingUp: false);

  /// Follow the robot with its heading up.
  void trackHeading() => _set(MapMode.follow, _center, _span, headingUp: true);

  void _set(MapMode mode, Offset center, double span, {double? rotation, bool? headingUp}) {
    _mode = mode;
    _center = center;
    _span = clampSpan(span);
    if (rotation != null) _rotation = wrapAngle(rotation);
    if (headingUp != null) _headingUp = headingUp;
    notifyListeners();
  }
}

/// Top-down map in the map frame: the loaded route with its waypoints and stop points, where the
/// robot has been, the lidar returns and the robot itself.
///
/// The big map zooms with a pinch, moves with a drag and turns with a two-finger twist (nearly
/// north snaps north); a double tap follows the robot again. The small one only shows. Without a
/// pose (not localized) it shows the lidar around the robot, which looks up the screen.
class MapView extends StatefulWidget {
  const MapView({
    super.key,
    required this.viewport,
    required this.points,
    required this.route,
    required this.trail,
    required this.pose,
    required this.modeColor,
    required this.lidar,
    required this.notLocalizedText,
    this.marks = const [],
    this.compact = false,
    this.colorMode = 'height',
    this.afterglow = true,
    this.statsText,
    this.insets = EdgeInsets.zero,
  });

  final MapViewport viewport;
  final ValueListenable<Float32List?> points;
  final ValueListenable<List<RoutePoint>> route;
  final List<Offset> trail;

  /// Stop points marked in the route being recorded (not in the route stream yet).
  final List<Offset> marks;
  final Pose? pose;
  final Color modeColor;
  final bool lidar;
  final String notLocalizedText;

  /// Small box: thinner lines, no labels, no gestures (a tap there swaps the views).
  final bool compact;

  /// Lidar colours: height (floor blue to head-high red), range (near red to far blue) or mono.
  final String colorMode;

  /// The last few scans fade out behind the newest.
  final bool afterglow;

  /// The lidar's point count and scan rate as text, in the corner of the big map.
  final String Function(int points, double hz)? statsText;

  /// Parts of the map under other things (the left column): the robot and the route are kept
  /// in the rest.
  final EdgeInsets insets;

  @override
  State<MapView> createState() => _MapViewState();
}

/// One lidar scan and where the robot stood when it arrived.
class LidarScan {
  const LidarScan(this.points, this.pose);

  /// x, y, z per point in metres, robot frame.
  final Float32List points;
  final Pose? pose;
}

class _MapViewState extends State<MapView> {
  static const _keep = 4;

  late Listenable _changes = _merge();
  Size _size = Size.zero;

  /// The newest scans, oldest first; [_tick] repaints when one arrives.
  final _scans = <LidarScan>[];
  final _tick = ValueNotifier<int>(0);
  DateTime? _lastScan;
  double _hz = 0;

  @override
  void initState() {
    super.initState();
    widget.points.addListener(_onScan);
    final points = widget.points.value;
    if (points != null) _scans.add(LidarScan(points, widget.pose)); // the scan already there
  }

  @override
  void dispose() {
    widget.points.removeListener(_onScan);
    _tick.dispose();
    super.dispose();
  }

  void _onScan() {
    final points = widget.points.value;
    if (points == null) {
      _scans.clear();
      _hz = 0;
      _tick.value++;
      return;
    }
    final now = DateTime.now();
    final last = _lastScan;
    if (last != null) {
      final gap = now.difference(last).inMicroseconds / 1e6;
      if (gap > 0) _hz = _hz == 0 ? 1 / gap : _hz * 0.8 + (1 / gap) * 0.2;
    }
    _lastScan = now;
    _scans.add(LidarScan(points, widget.pose));
    final keep = widget.afterglow ? _keep : 1;
    if (_scans.length > keep) _scans.removeRange(0, _scans.length - keep);
    _tick.value++;
  }

  /// Twist of the fingers before the map starts turning, and the turn that snaps north.
  static const _twistThreshold = 0.2;
  static const _snapNorth = 0.12;

  // the gesture: where it started, the view then, and the map point held under the fingers
  Offset _startFocal = Offset.zero;
  double _baseScale = 1;
  double _baseRotation = 0;
  Offset _anchor = Offset.zero;

  /// Pinching and twisting around the followed robot, until the fingers move away.
  bool _aroundRobot = false;

  /// Finger twist when the map started turning in this gesture; null while it does not turn.
  double? _twistFrom;

  Listenable _merge() => Listenable.merge([widget.viewport, _tick, widget.route]);

  @override
  void didUpdateWidget(MapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points != widget.points) {
      oldWidget.points.removeListener(_onScan);
      widget.points.addListener(_onScan);
      _scans.clear();
    }
    if (oldWidget.viewport != widget.viewport || oldWidget.route != widget.route) {
      _changes = _merge();
    }
  }

  /// The part of the view that shows (all of it on the small map).
  Rect get _area {
    final all = Offset.zero & _size;
    if (widget.compact) return all;
    final area = widget.insets.deflateRect(all);
    return area.width < 80 || area.height < 80 ? all : area;
  }

  Offset get _focus => _area.center;

  /// Middle of the view (map metres), pixels per metre and the turn of the map on screen.
  ({Offset center, double scale, double rotation}) _view() {
    final viewport = widget.viewport;
    final shorter = math.max(1.0, _area.shortestSide);
    final pose = widget.pose;
    if (pose == null) return (center: Offset.zero, scale: shorter / viewport.span, rotation: 0.0);
    final rotation = viewport.rotationFor(pose.yaw);
    switch (viewport.mode) {
      case MapMode.follow:
        // heading up: the robot sits low on the screen, so more of the way ahead shows
        final ahead = viewport.headingUp ? viewport.span * 0.18 : 0.0;
        return (
          center: Offset(pose.x + math.cos(pose.yaw) * ahead, pose.y + math.sin(pose.yaw) * ahead),
          scale: shorter / viewport.span,
          rotation: rotation,
        );
      case MapMode.free:
        return (center: viewport.center, scale: shorter / viewport.span, rotation: rotation);
      case MapMode.fit:
        // the bounding box as the map is turned on screen
        final c = math.cos(rotation), s = math.sin(rotation);
        var minX = double.infinity, maxX = -double.infinity;
        var minY = double.infinity, maxY = -double.infinity;
        void include(double x, double y) {
          final tx = x * c - y * s, ty = x * s + y * c;
          minX = math.min(minX, tx);
          maxX = math.max(maxX, tx);
          minY = math.min(minY, ty);
          maxY = math.max(maxY, ty);
        }

        include(pose.x, pose.y);
        for (final p in widget.route.value) {
          include(p.x, p.y);
        }
        for (final p in widget.trail) {
          include(p.dx, p.dy);
        }
        const margin = 1.5;
        final least = widget.compact ? 6.0 : 8.0;
        final width = math.max(maxX - minX + 2 * margin, least);
        final height = math.max(maxY - minY + 2 * margin, least);
        final mx = (minX + maxX) / 2, my = (minY + maxY) / 2;
        return (
          center: Offset(mx * c + my * s, -mx * s + my * c),
          scale: math.min(math.max(1.0, _area.width) / width, math.max(1.0, _area.height) / height),
          rotation: rotation,
        );
    }
  }

  /// Map metres of a screen offset from the middle of the view.
  static Offset _toMap(Offset screen, double scale, double rotation) {
    final x = screen.dx / scale, y = -screen.dy / scale;
    final c = math.cos(rotation), s = math.sin(rotation);
    return Offset(x * c + y * s, -x * s + y * c);
  }

  /// The map point under [focal] in the view as it is now.
  Offset _mapPointAt(Offset focal) {
    final view = _view();
    return view.center + _toMap(focal - _focus, view.scale, view.rotation);
  }

  void _onScaleStart(ScaleStartDetails details) {
    final view = _view();
    _startFocal = details.localFocalPoint;
    _baseScale = view.scale;
    _baseRotation = view.rotation;
    _anchor = _mapPointAt(details.localFocalPoint);
    _aroundRobot = widget.viewport.mode == MapMode.follow;
    _twistFrom = null;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final viewport = widget.viewport;
    final shorter = math.max(1.0, _area.shortestSide);
    final span = MapViewport.clampSpan(shorter / (_baseScale * details.scale));
    if (widget.pose == null) {
      viewport.zoom(span); // around the robot, which looks up the screen
      return;
    }
    // two fingers turning (clockwise is positive on screen) turn the map with them
    final twist = wrapAngle(details.rotation);
    if (_twistFrom == null && details.pointerCount >= 2 && twist.abs() > _twistThreshold) {
      _twistFrom = twist;
    }
    final twistFrom = _twistFrom;
    final turned = twistFrom == null ? null : _baseRotation - (twist - twistFrom);
    if (_aroundRobot) {
      if ((details.localFocalPoint - _startFocal).distance < 24) {
        viewport.zoom(span, rotation: turned);
        return;
      }
      // the fingers moved away: from here on the map point under them stays under them
      _aroundRobot = false;
      _anchor = _mapPointAt(details.localFocalPoint);
    }
    final rotation = turned ?? _baseRotation;
    final focal = details.localFocalPoint - _focus;
    viewport.moveTo(_anchor - _toMap(focal, shorter / span, rotation), span, rotation);
  }

  void _onScaleEnd(ScaleEndDetails details) {
    final viewport = widget.viewport;
    if (_twistFrom != null && !viewport.headingUp && viewport.rotation.abs() < _snapNorth) {
      viewport.northUp();
    }
    _twistFrom = null;
  }

  @override
  Widget build(BuildContext context) {
    final interactive = !widget.compact;
    return LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        return GestureDetector(
          onScaleStart: interactive ? _onScaleStart : null,
          onScaleUpdate: interactive ? _onScaleUpdate : null,
          onScaleEnd: interactive ? _onScaleEnd : null,
          onDoubleTap: interactive ? widget.viewport.follow : null,
          child: ListenableBuilder(
            listenable: _changes,
            builder: (context, _) {
              final view = _view();
              final pose = widget.pose;
              return Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(
                    painter: _MapPainter(
                      scans: widget.lidar ? List.of(_scans) : const [],
                      scanCount: _tick.value,
                      colorMode: widget.colorMode,
                      route: widget.route.value,
                      trail: widget.trail,
                      trailLength: widget.trail.length,
                      marks: widget.marks,
                      markCount: widget.marks.length,
                      pose: pose,
                      center: view.center,
                      scale: view.scale,
                      rotation: view.rotation,
                      modeColor: widget.modeColor,
                      compact: widget.compact,
                      area: _area,
                    ),
                  ),
                  if (!widget.compact &&
                      widget.lidar &&
                      widget.statsText != null &&
                      _scans.isNotEmpty)
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: _LidarStats(
                        text: widget.statsText!(_scans.last.points.length ~/ 3, _hz),
                      ),
                    ),
                  if (pose == null && !widget.compact)
                    Align(
                      alignment: const Alignment(0, 0.55),
                      child: Text(
                        widget.notLocalizedText,
                        style: Txt.small.copyWith(color: Palette.caution),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _MapPainter extends CustomPainter {
  _MapPainter({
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
  });

  /// The part of the canvas that shows; [center] is drawn in its middle.
  final Rect area;

  /// Lidar scans, oldest first; the newest is drawn brightest.
  final List<LidarScan> scans;

  /// Bumped per scan: tells shouldRepaint that [scans] changed.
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

    if (trail.length > 1) {
      final first = toScreen(trail.first.dx, trail.first.dy);
      final path = Path()..moveTo(first.dx, first.dy);
      for (final p in trail.skip(1)) {
        final o = toScreen(p.dx, p.dy);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = compact ? 1.2 : 1.8
          ..strokeJoin = StrokeJoin.round
          ..color = Palette.remote.withValues(alpha: 0.6),
      );
    }

    if (route.length > 1) _route(canvas, toScreen);
    for (final m in marks) {
      _stopPoint(canvas, toScreen(m.dx, m.dy));
    }
    _robot(canvas, at, pose.yaw + rotation);
    if (!compact) _scaleBar(canvas, size);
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
      final color = mono ? Palette.text : _ramp[k];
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
      ..color = const Color(0x14FFFFFF)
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

  void _label(Canvas canvas, String text, Offset at, {Color color = Palette.text}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: Txt.small.copyWith(color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, at);
    painter.dispose();
  }

  /// Not localized: lidar around the robot, robot low in the middle looking up.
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
    _robot(canvas, at, math.pi / 2);
    if (!compact) _scaleBar(canvas, size);
  }

  @override
  bool shouldRepaint(_MapPainter old) =>
      old.scanCount != scanCount ||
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
      old.area != area;
}

/// The lidar's point count and rate, small in the corner of the big map.
class _LidarStats extends StatelessWidget {
  const _LidarStats({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Palette.glass,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Palette.line),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.radar_rounded, size: 13, color: Palette.auto),
              const SizedBox(width: 5),
              Text(text, style: Txt.figure.copyWith(fontSize: 11.5, color: Palette.muted)),
            ],
          ),
        ),
      ),
    );
  }
}
