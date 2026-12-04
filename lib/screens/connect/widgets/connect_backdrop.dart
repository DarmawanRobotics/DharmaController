import 'package:flutter/material.dart';

import '../../../theme/theme.dart';

/// A faint grid that fades away from a soft light where the robot stands.
class ConnectBackdrop extends CustomPainter {
  const ConnectBackdrop();

  @override
  void paint(Canvas canvas, Size size) {
    final light = Offset(size.width * 0.3, size.height * 0.5);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          colors: const [Color(0xFF14232A), Palette.night],
          stops: const [0, 1],
        ).createShader(Rect.fromCircle(center: light, radius: size.width * 0.45)),
    );
  }

  @override
  bool shouldRepaint(ConnectBackdrop oldDelegate) => false;
}
