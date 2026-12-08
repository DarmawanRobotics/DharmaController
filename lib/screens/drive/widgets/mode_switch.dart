import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../protocol/robot_state.dart';
import '../../../theme/theme.dart';
import '../../../widgets/segments.dart';
import '../drive_controller.dart';

/// AUTO / REMOTE as the robot reports it (`state.mode`), big enough to hit while driving; a tap
/// asks for the other (`set_mode`), except while the robot's own docking program has the robot.
/// Why the robot may not move as asked shows over the picture ([HoldBackChip]), so the bar's
/// buttons never move with it.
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
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Opacity(
          // the robot's own charging program has the robot: greyed, a tap does nothing
          opacity: state.dockLocked ? 0.4 : 1,
          // as tall as the bar inside its edge: each side a whole finger high
          child: Segments<String>(
            key: const ValueKey('mode-switch'),
            height: 54,
            minWidth: 76,
            fontSize: 14,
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
        ),
      ],
    );
  }
}

/// Why the robot does not move as asked while it is driven in REMOTE: an obstacle stops it
/// ("Terhalang"), slows it ("Diperlambat 40%"), or its scan cannot be trusted ("Sensor"). A
/// solid chip, so its words read on any picture.
class HoldBackChip extends StatelessWidget {
  const HoldBackChip({super.key, required this.s, required this.why, this.scale});

  /// The chip's fill for [why]; its words are [Palette.onCaution] on either.
  static Color fill(String why) => why == 'blocked' ? Palette.stop : Palette.caution;

  final Services s;

  /// [ModeSwitch.holdBack].
  final String why;

  /// The share of the asked speed the robot keeps, when it says.
  final double? scale;

  @override
  Widget build(BuildContext context) {
    final ink = Palette.onCaution;
    return Container(
      key: ValueKey('hold-back-$why'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: fill(why),
        borderRadius: BorderRadius.circular(Shape.control),
        boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 8, offset: Offset(0, 2))],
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
            size: 18,
            color: ink,
          ),
          const SizedBox(width: 6),
          Text(
            ModeSwitch.holdBackText(s, why, scale),
            style: Txt.label.copyWith(fontSize: 14, color: ink, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
