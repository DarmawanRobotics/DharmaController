import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';

/// A route's shape: its path, the start (ring) and the way it goes (arrow), its stop points.
class RoutePainter extends CustomPainter {
  RoutePainter(this.points, {this.room = defaultRoom});

  final List<RoutePoint> points;

  /// What the words over the picture take at its edges: the route is drawn inside.
  final EdgeInsets room;

  /// Room for a title above and the figures below.
  static const defaultRoom = EdgeInsets.fromLTRB(32, 64, 32, 80);

  @override
  void paint(Canvas canvas, Size size) {
    var minX = double.infinity, maxX = -double.infinity;
    var minY = double.infinity, maxY = -double.infinity;
    for (final p in points) {
      minX = math.min(minX, p.x);
      maxX = math.max(maxX, p.x);
      minY = math.min(minY, p.y);
      maxY = math.max(maxY, p.y);
    }
    // inside what the words over it take
    final area = room.deflateRect(Offset.zero & size);
    if (area.width <= 0 || area.height <= 0) return;
    final scale = math.min(
      area.width / math.max(1, maxX - minX),
      area.height / math.max(1, maxY - minY),
    );
    final cx = (minX + maxX) / 2, cy = (minY + maxY) / 2;
    Offset at(RoutePoint p) => area.center + Offset((p.x - cx) * scale, -(p.y - cy) * scale);

    // a metre grid, faint
    final grid = Paint()
      ..color = Palette.tint.withAlpha(0x0F)
      ..strokeWidth = 1;
    final step = scale >= 24 ? 1.0 : (scale >= 6 ? 5.0 : 10.0);
    for (var x = (minX / step).floor() * step; x <= maxX + step; x += step) {
      final o = at(RoutePoint(x, cy, 0));
      canvas.drawLine(Offset(o.dx, 0), Offset(o.dx, size.height), grid);
    }
    for (var y = (minY / step).floor() * step; y <= maxY + step; y += step) {
      final o = at(RoutePoint(cx, y, 0));
      canvas.drawLine(Offset(0, o.dy), Offset(size.width, o.dy), grid);
    }

    final path = Path()..moveTo(at(points.first).dx, at(points.first).dy);
    for (final p in points.skip(1)) {
      final o = at(p);
      path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = Palette.auto.withValues(alpha: 0.15),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = Palette.auto,
    );

    // the way it goes, a little after the start
    final start = at(points.first);
    final next = at(points[math.min(points.length - 1, 4)]);
    final dir = next - start;
    if (dir.distance > 1) {
      final u = dir / dir.distance;
      final tip = start + u * 26;
      final side = Offset(-u.dy, u.dx) * 6;
      canvas.drawPath(
        Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo((tip - u * 11 + side).dx, (tip - u * 11 + side).dy)
          ..lineTo((tip - u * 11 - side).dx, (tip - u * 11 - side).dy)
          ..close(),
        Paint()..color = Palette.text,
      );
    }
    for (final p in points.where((p) => p.isStop)) {
      final o = at(p);
      canvas.drawCircle(o, 6, Paint()..color = Palette.caution);
      canvas.drawCircle(
        o,
        6,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Palette.night,
      );
    }
    canvas.drawCircle(start, 9, Paint()..color = Palette.night);
    canvas.drawCircle(
      start,
      9,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Palette.ok,
    );
  }

  @override
  bool shouldRepaint(RoutePainter old) => old.points != points || old.room != room;
}
