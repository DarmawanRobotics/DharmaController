import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../widgets/status_banner.dart';
import '../drive_controller.dart';

/// What the protective field does now, while the robot offers its field view and the driver
/// wants it on the map ([DriveController.fieldShown]): it slows the robot, stops it, cannot see
/// some directions, has no safety scan, is off, or rests while the robot's own charging program
/// runs. Nothing while the way is clear. The map draws why: the zones and what is in them; a robot
/// that says why in words (the field view's `why`) has it under the state.
class FieldBanner extends StatelessWidget {
  const FieldBanner({super.key, required this.c, required this.why});

  final DriveController c;

  /// [of]: `limited`, `stop`, `blind`, `stale`, `off` or `charging`.
  final String why;

  Services get s => c.s;

  /// The banner for [c] now, or null for none. The field's word is the field view's while one
  /// came in the last 2 s (`blind`, where the state says `stale` for older apps), else the
  /// state's. While the robot's own charging program runs the field is off: "Charging".
  static String? of(DriveController c) {
    if (!c.fieldShown) return null;
    final state = c.client.state;
    if (state.dockLocked) return state.docking?.state == 'program' ? 'charging' : null;
    return switch (c.client.fieldWord) {
      'limited' => 'limited',
      'stop' => 'stop',
      'blind' => 'blind',
      'stale' => 'stale',
      // in REMOTE the avoidance banner says it, with the button that turns it on again
      'off' => c.avoidanceOff ? null : 'off',
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final (tone, icon) = switch (why) {
      'limited' => (BannerTone.caution, Icons.speed_rounded),
      'stop' => (BannerTone.danger, Icons.block_rounded),
      'blind' => (BannerTone.caution, Icons.visibility_off_rounded),
      'stale' => (BannerTone.danger, Icons.sensors_off_rounded),
      'charging' => (BannerTone.info, Icons.battery_charging_full_rounded),
      _ => (BannerTone.danger, Icons.warning_rounded),
    };
    return StatusBanner(
      key: ValueKey('field-banner-$why'),
      tone: tone,
      icon: icon,
      text: s.t('field_banner_$why'),
      // what the robot does about the directions it cannot see; why it stops or slows the robot,
      // in its own English (at most one change a second)
      detail: switch (why) {
        'blind' => s.t(
          c.client.state.remote ? 'field_banner_blind_remote' : 'field_banner_blind_auto',
        ),
        'limited' || 'stop' => c.fieldWhy.shown,
        _ => null,
      },
    );
  }
}
