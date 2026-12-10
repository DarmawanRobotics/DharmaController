import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../protocol/messages.dart';
import '../../theme/theme.dart';
import 'lidar_scan.dart';
import 'lidar_stats.dart';
import 'map_paint_cache.dart';
import 'map_painter.dart';
import 'map_viewport.dart';

/// Top-down map in the map frame: the map of the robot's registered clouds, the loaded route with
/// its waypoints and stop points, where the robot has been, the lidar returns, the site's tags,
/// the protective field's view, NeuPAN's plan, the lane path shift takes beside the route and the
/// robot itself.
///
/// The big map zooms with a pinch, moves with a drag and turns with a two-finger twist (nearly
/// north snaps north); a double tap follows the robot again. The small one only shows. Without a
/// pose (not localized) it shows the lidar and the field around the robot, which looks up the
/// screen.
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
    this.cloud,
    this.field,
    this.fieldShown = true,
    this.plan,
    this.pathShift,
    this.tags = const [],
    this.sideCamera,
    this.fieldLegend,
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

  /// The map of the registered clouds (x, y, z per point, map frame), the whole of it; null
  /// inside: none.
  final ValueListenable<Float32List?>? cloud;

  /// The protective field's view (robot frame); null inside: none.
  final ValueListenable<FieldView?>? field;

  /// The field view is drawn; false while the robot's own charging program has the robot.
  final bool fieldShown;

  /// NeuPAN's plan (map frame), drawn from the robot ahead; the map is painted again when it
  /// changes.
  final ValueListenable<Float32List?>? plan;

  /// Path shift: while it has the robot beside the loaded route, the lane it takes is drawn along
  /// the route (the state's, so the map is painted again with the robot's next state).
  final PathShift? pathShift;

  /// The active site's tags (the state's): those surveyed are drawn where they are saved, above
  /// the route and below the zones and the robot.
  final List<SiteTag> tags;

  /// The side cameras' points (robot frame), while the layer is listed and on; null inside: none.
  final ValueListenable<SideCameraView?>? sideCamera;

  /// The words of the field's legend, still and moving: shown on the big map while the field
  /// view says which obstacles are still (`static`). Null: no legend.
  final (String, String)? fieldLegend;

  @override
  State<MapView> createState() => _MapViewState();
}

class _MapViewState extends State<MapView> {
  static const _keep = 4;

  late Listenable _changes = _merge();
  Size _size = Size.zero;

  /// The newest scans, oldest first. The painter gets this list, not a copy: [_scansVersion] tells
  /// it that the list changed, and [_tick] repaints when a scan arrives.
  final _scans = <LidarScan>[];
  int _scansVersion = 0;
  final _tick = ValueNotifier<int>(0);

  /// The trail's path and the labels, from one paint to the next.
  final _paintCache = MapPaintCache();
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
    _paintCache.dispose();
    super.dispose();
  }

  void _onScan() {
    final points = widget.points.value;
    if (points == null) {
      _scans.clear();
      _hz = 0;
      _tick.value = ++_scansVersion;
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
    _tick.value = ++_scansVersion;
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

  Listenable _merge() => Listenable.merge([
    widget.viewport,
    _tick,
    widget.route,
    widget.cloud,
    widget.field,
    widget.plan,
    widget.sideCamera,
  ]);

  @override
  void didUpdateWidget(MapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points != widget.points) {
      oldWidget.points.removeListener(_onScan);
      widget.points.addListener(_onScan);
      _scans.clear();
      _scansVersion++; // built next: no notice needed
    }
    if (oldWidget.viewport != widget.viewport ||
        oldWidget.route != widget.route ||
        oldWidget.cloud != widget.cloud ||
        oldWidget.field != widget.field ||
        oldWidget.plan != widget.plan ||
        oldWidget.sideCamera != widget.sideCamera) {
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

  /// The field's legend, still and moving, while the drawn field view says which obstacles are
  /// still; null otherwise and on the small map.
  Widget? _legend() {
    final words = widget.fieldLegend;
    final field = widget.fieldShown ? widget.field?.value : null;
    if (words == null || widget.compact || field == null || !field.hasStatic) return null;
    final (still, moving) = words;
    Widget dot(Color color) => Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
    final style = Txt.figure.copyWith(fontSize: 11.5, color: Palette.muted);
    return IgnorePointer(
      key: const ValueKey('field-legend'),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Palette.glass,
          borderRadius: BorderRadius.circular(Shape.control),
          border: Border.all(color: Palette.line),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              dot(MapPainter.stillColor),
              const SizedBox(width: 4),
              Text(still, style: style),
              const SizedBox(width: 10),
              dot(MapPainter.movingColor),
              const SizedBox(width: 4),
              Text(moving, style: style),
            ],
          ),
        ),
      ),
    );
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
                    painter: MapPainter(
                      scans: widget.lidar ? _scans : const [],
                      scanCount: _scansVersion,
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
                      cache: _paintCache,
                      cloud: widget.cloud?.value,
                      field: widget.fieldShown ? widget.field?.value : null,
                      plan: widget.plan?.value,
                      pathShift: widget.pathShift,
                      tags: widget.tags,
                      sideCamera: widget.sideCamera?.value,
                    ),
                  ),
                  if (!widget.compact &&
                      widget.lidar &&
                      widget.statsText != null &&
                      _scans.isNotEmpty)
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: LidarStats(
                        text: widget.statsText!(_scans.last.points.length ~/ 3, _hz),
                      ),
                    ),
                  if (_legend() case final legend?)
                    Positioned(left: widget.insets.left, top: widget.insets.top, child: legend),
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
