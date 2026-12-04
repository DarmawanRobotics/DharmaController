import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../robots/robots.dart';

/// The robot's picture (`assets/images/robots/<id>.png`), or a plain drawn quadruped while
/// there is none.
class RobotArt extends StatelessWidget {
  const RobotArt({super.key, required this.robot});

  final RobotProfile robot;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      robot.image,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      errorBuilder: (context, error, stack) => CustomPaint(painter: BlueprintRobotPainter()),
    );
  }
}

/// A soft oval shadow on the floor under the robot.
class FloorShadow extends StatelessWidget {
  const FloorShadow({super.key});

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _FloorPainter());
}

class _FloorPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawOval(
      Offset.zero & size,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.6)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.height * 0.45),
    );
  }

  @override
  bool shouldRepaint(_FloorPainter oldDelegate) => false;
}

/// A side view of a four-legged robot: body, head with its sensor, legs with knees, a lidar puck.
/// [seed] varies the proportions a little, so the four placeholders are not identical.
class QuadrupedPainter extends CustomPainter {
  QuadrupedPainter(this.color, {this.seed = 0});

  final Color color;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width / 1.45, size.height * 1.05);
    final origin = Offset((size.width - s * 1.6) / 2, (size.height - s) / 2);
    Offset p(double x, double y) => origin + Offset(x * s, y * s);
    final r = math.Random(seed);
    final bodyTop = 0.22 + r.nextDouble() * 0.05;
    final bodyLength = 0.95 + r.nextDouble() * 0.15;
    final x0 = (1.6 - bodyLength) / 2;
    final x1 = x0 + bodyLength;
    final bodyBottom = bodyTop + 0.21;

    final limb = Paint()
      ..color = Color.lerp(color, Colors.black, 0.45)!
      ..strokeWidth = s * 0.06
      ..strokeCap = StrokeCap.round;
    final limbNear = Paint()
      ..color = Color.lerp(color, Colors.white, 0.08)!
      ..strokeWidth = s * 0.075
      ..strokeCap = StrokeCap.round;
    final joint = Paint()..color = Color.lerp(color, Colors.white, 0.55)!;

    void leg(double hipX, Paint paint, {required bool front, double lift = 0}) {
      final hip = p(hipX, bodyBottom - 0.04);
      // knees bend backwards at the front legs, forwards at the hind legs (as on these robots)
      final knee = p(hipX + (front ? -0.12 : 0.12), bodyBottom + 0.27 - lift);
      final foot = p(hipX + (front ? 0.02 : -0.02), 0.92 - lift);
      canvas.drawLine(hip, knee, paint);
      canvas.drawLine(knee, foot, paint);
      canvas.drawCircle(knee, s * 0.03, joint);
      canvas.drawCircle(foot, s * 0.028, paint..style = PaintingStyle.fill);
    }

    // far legs first, darker
    leg(x0 + 0.16, limb, front: false);
    leg(x1 - 0.16, limb, front: true, lift: 0.03);

    final body = RRect.fromRectAndRadius(
      Rect.fromPoints(p(x0, bodyTop), p(x1, bodyBottom)),
      Radius.circular(s * 0.06),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(color, Colors.white, 0.25)!, Color.lerp(color, Colors.black, 0.3)!],
        ).createShader(body.outerRect),
    );
    // the stripe along its side
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromPoints(p(x0 + 0.08, bodyTop + 0.07), p(x1 - 0.12, bodyTop + 0.095)),
        Radius.circular(s * 0.02),
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.35),
    );
    // head with its camera
    final head = RRect.fromRectAndRadius(
      Rect.fromPoints(p(x1 - 0.04, bodyTop + 0.01), p(x1 + 0.13, bodyTop + 0.15)),
      Radius.circular(s * 0.04),
    );
    canvas.drawRRect(head, Paint()..color = Color.lerp(color, Colors.black, 0.15)!);
    canvas.drawCircle(
      p(x1 + 0.085, bodyTop + 0.07),
      s * 0.022,
      Paint()..color = const Color(0xFF0B1418),
    );
    canvas.drawCircle(
      p(x1 + 0.09, bodyTop + 0.065),
      s * 0.008,
      Paint()..color = Colors.white.withValues(alpha: 0.8),
    );
    // lidar puck on the back
    final puck = Rect.fromPoints(p(x0 + 0.30, bodyTop - 0.07), p(x0 + 0.46, bodyTop + 0.005));
    canvas.drawRRect(
      RRect.fromRectAndRadius(puck, Radius.circular(s * 0.02)),
      Paint()..color = const Color(0xFF1B262C),
    );
    canvas.drawLine(
      p(x0 + 0.31, bodyTop - 0.035),
      p(x0 + 0.45, bodyTop - 0.035),
      Paint()
        ..color = color.withValues(alpha: 0.9)
        ..strokeWidth = s * 0.012,
    );

    // near legs, over the body
    leg(x0 + 0.20, limbNear, front: false, lift: 0.02);
    leg(x1 - 0.20, limbNear, front: true);
  }

  @override
  bool shouldRepaint(QuadrupedPainter old) => old.color != color || old.seed != seed;
}

/// A robot dog as a technical line drawing: outlined body, legs and joints, its sensors in the
/// accent colour, on a dimensioned floor line. Stands in for a picture that is not there.
class BlueprintRobotPainter extends CustomPainter {
  static const _line = Color(0xFF8FA6B0);
  static const _dim = Color(0xFF4A5C65);
  static const _fill = Color(0xFF111B21);
  static const _accent = Color(0xFF4FD1C5);

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width / 1.6, size.height);
    final o = Offset((size.width - s * 1.6) / 2, (size.height - s) / 2);
    Offset p(double x, double y) => o + Offset(x * s, y * s);
    final hair = s * 0.006 + 0.6;

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = hair * 1.6
      ..strokeJoin = StrokeJoin.round
      ..color = _line;
    final fill = Paint()..color = _fill;

    // the floor: a line with ticks and the robot's length measured under it
    final floor = Paint()
      ..color = _dim
      ..strokeWidth = hair;
    canvas.drawLine(p(0.12, 0.9), p(1.48, 0.9), floor);
    for (var x = 0.12; x <= 1.481; x += 0.08) {
      canvas.drawLine(p(x, 0.9), p(x, 0.915), floor);
    }
    final dim = Paint()
      ..color = _dim
      ..strokeWidth = hair;
    canvas.drawLine(p(0.30, 0.97), p(1.36, 0.97), dim);
    canvas.drawLine(p(0.30, 0.95), p(0.30, 0.99), dim);
    canvas.drawLine(p(1.36, 0.95), p(1.36, 0.99), dim);

    // a leg: outlined thigh and calf, joints as rings, the foot in the accent colour
    void leg(double hipX, {required bool front, required bool far, double lift = 0}) {
      final hip = p(hipX, 0.43);
      final knee = p(hipX + (front ? -0.11 : 0.11), 0.66 - lift);
      final foot = p(hipX + (front ? 0.02 : -0.02), 0.875 - lift);
      final width = s * (far ? 0.045 : 0.055);
      final edge = Paint()
        ..strokeWidth = width + hair * 3
        ..strokeCap = StrokeCap.round
        ..color = far ? _dim : _line;
      final body = Paint()
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..color = _fill;
      for (final paint in [edge, body]) {
        canvas.drawLine(hip, knee, paint);
        canvas.drawLine(knee, foot, paint);
      }
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hair * 1.4
        ..color = far ? _dim : _line;
      canvas.drawCircle(hip, width * 0.55, fill);
      canvas.drawCircle(hip, width * 0.55, ring);
      canvas.drawCircle(knee, width * 0.45, fill);
      canvas.drawCircle(knee, width * 0.45, ring);
      canvas.drawCircle(foot, width * 0.42, Paint()..color = far ? _dim : _accent);
    }

    leg(0.44, front: false, far: true);
    leg(1.10, front: true, far: true, lift: 0.02);

    // the body with its seams and vents, the head with the camera, the lidar on top
    final body = RRect.fromRectAndRadius(
      Rect.fromPoints(p(0.30, 0.27), p(1.22, 0.46)),
      Radius.circular(s * 0.05),
    );
    canvas.drawRRect(body, fill);
    canvas.drawRRect(body, stroke);
    final seam = Paint()
      ..color = _dim
      ..strokeWidth = hair;
    canvas.drawLine(p(0.36, 0.335), p(1.15, 0.335), seam);
    for (var i = 0; i < 4; i++) {
      final x = 0.40 + i * 0.03;
      canvas.drawLine(p(x, 0.37), p(x, 0.42), seam);
    }
    final head = RRect.fromRectAndRadius(
      Rect.fromPoints(p(1.17, 0.26), p(1.37, 0.44)),
      Radius.circular(s * 0.045),
    );
    canvas.drawRRect(head, fill);
    canvas.drawRRect(head, stroke);
    canvas.drawCircle(
      p(1.30, 0.35),
      s * 0.032,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hair * 1.4
        ..color = _accent,
    );
    canvas.drawCircle(p(1.30, 0.35), s * 0.012, Paint()..color = _accent);
    final puck = RRect.fromRectAndRadius(
      Rect.fromPoints(p(0.56, 0.19), p(0.74, 0.27)),
      Radius.circular(s * 0.015),
    );
    canvas.drawRRect(puck, fill);
    canvas.drawRRect(puck, stroke);
    canvas.drawLine(
      p(0.58, 0.225),
      p(0.72, 0.225),
      Paint()
        ..color = _accent
        ..strokeWidth = hair * 1.6,
    );

    leg(0.50, front: false, far: false, lift: 0.015);
    leg(1.04, front: true, far: false);
  }

  @override
  bool shouldRepaint(BlueprintRobotPainter oldDelegate) => false;
}
