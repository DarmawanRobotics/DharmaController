import 'package:material_ui/material_ui.dart';

import '../../../app/app_name.dart';
import '../../../app/app_settings.dart';
import '../../../app/services.dart';
import '../../../app/version.dart';
import '../../../robots/robots.dart';
import '../../../theme/theme.dart';
import '../widgets/settings_page.dart';

/// About: what this app and the robot are (versions, the robot's serial number, where it is).
class AboutSection extends StatelessWidget {
  const AboutSection({super.key, required this.services});

  final Services services;

  AppSettings get _settings => services.settings;
  String t(String key, [Map<String, Object> args = const {}]) => services.t(key, args);

  @override
  Widget build(BuildContext context) {
    final client = services.client;
    final welcome = client.welcome;
    final settings = _settings;
    final robot = robotByKind(welcome?.robot ?? '') ?? settings.robot;
    final skydroid = services.skydroid;
    String or(String v) => v.isEmpty ? '–' : v;
    final rows = <(String, String)>[
      (t('about_app'), '$appName $appVersion'),
      (t('about_robot'), '${robot.maker} ${robot.name}'.trim()),
      (t('about_robot_name'), or(welcome?.name ?? '')),
      (t('about_serial'), or(welcome?.serial ?? '')),
      (t('about_software'), or(welcome?.version ?? '')),
      (t('about_address'), client.isLive ? '${client.host}:${settings.port}' : '–'),
      (
        t('about_link'),
        client.isLive ? t(client.protocol == 2 ? 'link_sealed' : 'link_clear') : '–',
      ),
      (t('about_controller'), settings.controller.label),
      (t('about_device'), or(skydroid.model)),
      (t('about_handheld'), settings.handheldName),
    ];
    return SettingsPage(
      title: t('section_about'),
      children: [
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                SizedBox(width: 150, child: Text(label, style: Txt.small)),
                Expanded(child: Text(value, style: Txt.body)),
              ],
            ),
          ),
      ],
    );
  }
}
