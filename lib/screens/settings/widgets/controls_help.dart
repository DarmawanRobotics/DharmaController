import 'package:material_ui/material_ui.dart';

import '../../../app/app_settings.dart';
import '../../../app/services.dart';
import '../../../robots/robot_actions.dart';
import '../../../theme/theme.dart';
import 'gamepad_test.dart';
import 'h12_mapping.dart';
import 'h12_test.dart';

/// What each control does; over it the G12's channels when they are read, and the gamepad test
/// in admin mode (pressing buttons here while connected would drive the robot).
class ControlsHelp extends StatelessWidget {
  const ControlsHelp({super.key, required this.services, required this.admin});

  final Services services;
  final bool admin;

  AppSettings get _settings => services.settings;
  String t(String key, [Map<String, Object> args = const {}]) => services.t(key, args);

  @override
  Widget build(BuildContext context) {
    final language = _settings.language;
    final help = [
      ('G12', t('help_h12')),
      ('L stick', t('help_left')),
      ('R stick', t('help_right')),
      ('B', t('help_b')),
      ('Start', t('help_start')),
      ('Select', t('help_select')),
      ('D-pad', t('help_dpad')),
      ('L2 / R2', t('help_ptz_zoom')),
      ('Y', t('help_ptz_joy')),
      ('L1 + A', robotAction('stand_up').label(language)),
      ('L1 + Y', robotAction('sit_down').label(language)),
      ('R1', t('help_r1')),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (skydroidReads(services)) ...[H12Test(services: services), const SizedBox(height: 14)],
        if (admin) ...[GamepadTest(services: services), const SizedBox(height: 14)],
        for (final (control, meaning) in help)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              children: [
                SizedBox(width: 72, child: Text(control, style: Txt.label)),
                Expanded(child: Text(meaning, style: Txt.small)),
              ],
            ),
          ),
      ],
    );
  }
}
