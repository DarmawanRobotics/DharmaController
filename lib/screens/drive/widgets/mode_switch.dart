import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../protocol/robot_state.dart';
import '../../../theme/theme.dart';
import '../../../widgets/segments.dart';
import '../drive_controller.dart';

/// AUTO / REMOTE as the robot reports it (`state.mode`), big enough to hit while driving; a tap
/// asks for the other (`set_mode`), except while the robot's own docking program has the robot.
/// Beside it why the robot may not move as asked: an obstacle that stops or slows it, or a sensor
/// it cannot trust.
class ModeSwitch extends StatelessWidget {
  const ModeSwitch({super.key, required this.c});

  final DriveController c;

  Services get s => c.s;
  TeleopClient get client => c.client;

  /// Why the robot does not move as asked, from its protective field: `blocked` (an obstacle
  /// stops it), `slowed` (an obstacle slows it), `sensor` (its scan is old or missing), else null.
  static String? holdBack(RobotState state) => switch (state.field) {
    'stop' => 'blocked',
    'limited' => 'slowed',
    'stale' || 'blind' => 'sensor',
    _ => null,
  };

  /// The words for [holdBack]: "Diperlambat 40%" when the robot says how much it keeps.
  static String holdBackText(Services s, String why, double? scale) =>
      why == 'slowed' && scale != null && scale >= 0 && scale < 1
      ? s.t('hold_back_slowed_to', {'p': (scale * 100).round()})
      : s.t('hold_back_$why');

  @override
  Widget build(BuildContext context) {
    final state = client.state;
    final connected = client.status == LinkStatus.connected && state.seq != 0;
    final why = holdBack(state);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Segments<String>(
          key: const ValueKey('mode-switch'),
          height: 40,
          minWidth: 76,
          fontSize: 13,
          busy: c.busy.contains('set_mode'),
          segments: [
            Segment('auto', s.t('mode_auto'), color: Palette.auto, icon: Icons.route_rounded),
            Segment(
              'remote',
              s.t('mode_remote'),
              color: Palette.remote,
              icon: Icons.sports_esports_rounded,
            ),
          ],
          selected: state.remote ? 'remote' : 'auto',
          onSelect: connected && !state.dockLocked ? c.setMode : null,
        ),
        if (why != null) ...[
          const SizedBox(width: 6),
          Container(
            key: ValueKey('hold-back-$why'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: (why == 'blocked' ? Palette.stop : Palette.caution).withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(Shape.control),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  switch (why) {
                    'blocked' => Icons.block_rounded,
                    'slowed' => Icons.speed_rounded,
                    _ => Icons.sensors_off_rounded,
                  },
                  size: 15,
                  color: Colors.white,
                ),
                const SizedBox(width: 4),
                Text(
                  holdBackText(s, why, state.speedScale),
                  style: Txt.label.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
