import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../robots/robots.dart';
import '../../../theme/theme.dart';
import '../../../widgets/robot_art.dart';
import 'robot_stage.dart';

/// The robot floating over a perspective floor, sonar rings going out from under it.
class RobotPicture extends StatelessWidget {
  const RobotPicture({super.key, required this.life, required this.robot, required this.searching});

  /// The slow loop of the start screen, 0..1.
  final Animation<double> life;
  final RobotProfile robot;

  /// The app is connecting: the rings take the colour of the remote.
  final bool searching;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, box) => AnimatedBuilder(
        animation: life,
        builder: (context, child) {
          final t = still ? 0.0 : life.value;
          final lift = math.sin(t * 2 * math.pi) * 5;
          return Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: RobotStage(
                    phase: t,
                    floor: box.maxHeight * 0.8,
                    accent: searching ? Palette.remote : Palette.auto,
                  ),
                ),
              ),
              Positioned(
                bottom: box.maxHeight * 0.17,
                left: box.maxWidth * (0.16 + lift.abs() * 0.004),
                right: box.maxWidth * (0.16 + lift.abs() * 0.004),
                height: 18,
                child: Opacity(opacity: 0.9 - lift.abs() * 0.04, child: const FloorShadow()),
              ),
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    box.maxWidth * 0.04,
                    box.maxHeight * 0.08 - lift,
                    box.maxWidth * 0.04,
                    box.maxHeight * 0.18 + lift,
                  ),
                  child: child,
                ),
              ),
            ],
          );
        },
        child: RobotArt(robot: robot),
      ),
    );
  }
}
