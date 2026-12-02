import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../robots.dart';

/// The robot's picture (`assets/images/robots/<id>.png`), or a drawn quadruped in its colour
/// while there is none.
class RobotArt extends StatelessWidget {
  const RobotArt({super.key, required this.robot, this.lit = false});

  final RobotProfile robot;

  /// Online: a brighter glow under it.
  final bool lit;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // a pool of light on the floor under the robot
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, 0.55),
              radius: 0.75,
              colors: [
                robot.accent.withValues(alpha: lit ? 0.34 : 0.16),
                robot.accent.withValues(alpha: 0),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
          child: Image.asset(
            robot.image,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            errorBuilder:
                (context, error, stack) =>
                    CustomPaint(painter: QuadrupedPainter(robot.accent, seed: robot.id.hashCode)),
          ),
        ),
      ],
    );
  }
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

    final shade = Paint()..color = Colors.black.withValues(alpha: 0.35);
    canvas.drawOval(Rect.fromPoints(p(x0 - 0.05, 0.9), p(x1 + 0.05, 0.97)), shade);

    final limb =
        Paint()
          ..color = Color.lerp(color, Colors.black, 0.45)!
          ..strokeWidth = s * 0.06
          ..strokeCap = StrokeCap.round;
    final limbNear =
        Paint()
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
