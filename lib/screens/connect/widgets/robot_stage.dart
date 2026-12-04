import 'package:material_ui/material_ui.dart';

/// Sonar rings going out from where the robot stands.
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
