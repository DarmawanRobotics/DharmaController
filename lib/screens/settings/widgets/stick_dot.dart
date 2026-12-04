import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// One stick of the physical gamepad as a dot in a circle.
class StickDot extends StatelessWidget {
  const StickDot({super.key, required this.x, required this.y});

  final double x;
  final double y;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(dimension: 70, child: CustomPaint(painter: _StickDotPainter(x, y)));
  }
}

class _StickDotPainter extends CustomPainter {
  _StickDotPainter(this.x, this.y);

  final double x;
  final double y;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 4;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Palette.line,
    );
    canvas.drawCircle(center + Offset(x * radius, -y * radius), 6, Paint()..color = Palette.remote);
  }

  @override
  bool shouldRepaint(_StickDotPainter oldDelegate) => oldDelegate.x != x || oldDelegate.y != y;
}
