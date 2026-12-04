import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A floor in perspective under the robot, lit around it, and sonar rings going out from where
/// it stands.
class RobotStage extends CustomPainter {
  RobotStage({required this.phase, required this.floor, required this.accent});

  /// 0..1 through the loop.
  final double phase;

  /// Where the floor meets the robot's feet.
  final double floor;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, floor);
    // light on the floor
    canvas.drawOval(
      Rect.fromCenter(center: center, width: size.width * 1.1, height: size.height * 0.5),
      Paint()
        ..shader =
            RadialGradient(
              colors: [accent.withValues(alpha: 0.16), accent.withValues(alpha: 0)],
            ).createShader(
              Rect.fromCenter(center: center, width: size.width * 1.1, height: size.height * 0.5),
            ),
    );
    // the floor's lines: towards a vanishing point above, and across, closer together far off
    final horizon = floor - size.height * 0.42;
    final vanish = Offset(size.width / 2, horizon);
    final line = Paint()..strokeWidth = 1;
    for (var i = -6; i <= 6; i++) {
      final foot = Offset(size.width / 2 + i * size.width * 0.16, size.height + 20);
      line.shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [accent.withValues(alpha: 0.12), accent.withValues(alpha: 0)],
      ).createShader(Rect.fromPoints(vanish, foot));
      canvas.drawLine(foot, Offset.lerp(foot, vanish, 0.55)!, line);
    }
    for (var k = 0; k < 7; k++) {
      final f = math.pow(0.72, k).toDouble();
      final y = horizon + (size.height + 20 - horizon) * (0.45 + 0.55 * f);
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()
          ..color = accent.withValues(alpha: 0.07 * f + 0.01)
          ..strokeWidth = 1,
      );
    }
    // sonar rings going out from the robot's feet
    for (var r = 0; r < 3; r++) {
      final p = (phase + r / 3) % 1;
      final w = size.width * (0.3 + 0.8 * p);
      canvas.drawOval(
        Rect.fromCenter(center: center, width: w, height: w * 0.22),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = accent.withValues(alpha: 0.45 * (1 - p)),
      );
    }
  }

  @override
  bool shouldRepaint(RobotStage old) =>
      old.phase != phase || old.floor != floor || old.accent != accent;
}
