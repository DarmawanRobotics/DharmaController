import 'package:material_ui/material_ui.dart';

import '../../protocol/messages.dart';
import '../../theme/theme.dart';

/// AprilTag outlines and ids and person boxes over the video, cropped the way BoxFit.cover
/// crops the frame.
class TagPainter extends CustomPainter {
  TagPainter(this.tags, this.imageSize, [this.people = const [], this.fit = BoxFit.cover]);

  final BoxFit fit;
  final List<Tag> tags;
  final List<PersonBox> people;
  final Size imageSize;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || imageSize.isEmpty) return;
    final fitted = applyBoxFit(fit, imageSize, size);
    final source = Alignment.center.inscribe(fitted.source, Offset.zero & imageSize);
    final shown = Alignment.center.inscribe(fitted.destination, Offset.zero & size);
    Offset toView(double fx, double fy) => Offset(
      shown.left + (fx * imageSize.width - source.left) * shown.width / source.width,
      shown.top + (fy * imageSize.height - source.top) * shown.height / source.height,
    );
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round
      ..color = Palette.auto;
    for (final tag in tags) {
      final c = tag.corners;
      final corners = [for (var i = 0; i < 4; i++) toView(c[2 * i], c[2 * i + 1])];
      canvas.drawPath(Path()..addPolygon(corners, true), outline);
      final top = corners.reduce((a, b) => a.dy <= b.dy ? a : b);
      final bottom = corners.reduce((a, b) => a.dy >= b.dy ? a : b);
      _label(canvas, 'ID ${tag.id}', top, bottom);
    }
    final person = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = Palette.caution;
    for (final p in people) {
      final a = toView(p.x1, p.y1), b = toView(p.x2, p.y2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromPoints(a, b), const Radius.circular(4)),
        person,
      );
      final left = Offset(a.dx < b.dx ? a.dx : b.dx, a.dy < b.dy ? a.dy : b.dy);
      final under = Offset(left.dx, a.dy > b.dy ? a.dy : b.dy);
      _label(canvas, '${(p.score * 100).round()}%', left, under, Palette.caution);
    }
  }

  /// The id above the tag, or under it when the tag is at the top edge.
  void _label(Canvas canvas, String text, Offset top, Offset bottom, [Color? color]) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: Txt.label.copyWith(color: Palette.ink),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width + 10, height = painter.height + 4;
    var box = Rect.fromLTWH(top.dx, top.dy - height - 4, width, height);
    if (box.top < 4) box = Rect.fromLTWH(bottom.dx, bottom.dy + 4, width, height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(4)),
      Paint()..color = color ?? Palette.auto,
    );
    painter.paint(canvas, box.topLeft + const Offset(5, 2));
    painter.dispose();
  }

  @override
  bool shouldRepaint(TagPainter old) =>
      old.tags != tags || old.people != people || old.imageSize != imageSize;
}
