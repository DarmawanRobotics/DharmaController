import 'package:material_ui/material_ui.dart';

import '../../../app/app_settings.dart';
import '../../../app/services.dart';
import '../../../widgets/form_rows.dart';
import '../widgets/controls_help.dart';
import '../widgets/h12_mapping.dart';
import '../widgets/settings_page.dart';

/// Control: the speed level, the dead-man key, the G12's stick channels and what each control
/// does.
class ControlSection extends StatelessWidget {
  const ControlSection({super.key, required this.services, required this.admin});

  final Services services;

  /// Opened from the start screen, not while driving: the gamepad test is shown too.
  final bool admin;

  AppSettings get _settings => services.settings;
  String t(String key, [Map<String, Object> args = const {}]) => services.t(key, args);

  @override
  Widget build(BuildContext context) {
    final gear = _settings.gear;
    final share = AppSettings.speedScale[gear - 1];
    final limits = services.client.welcome?.limits;
    return SettingsPage(
      title: t('section_control'),
      children: [
        ChoiceRow(
          t('speed'),
          SegmentedButton<int>(
            segments: [
              for (var level = 1; level <= 3; level++)
                ButtonSegment(value: level, label: Text('$level  ${t('speed_$level')}')),
            ],
            selected: {gear},
            showSelectedIcon: false,
            expandedInsets: EdgeInsets.zero,
            onSelectionChanged: (selection) => _settings.update(gear: selection.first),
          ),
          hint: limits == null
              ? t('speed_share', {'p': (share * 100).round()})
              : t('speed_max', {'v': (limits[0] * share).toStringAsFixed(2)}),
        ),
        SwitchRow(t('deadman'), _settings.deadman, (value) => _settings.update(deadman: value)),
        if (_settings.controller == Controller.g12) ...[
          SectionTitle(t('h12_sticks')),
          H12Mapping(services: services),
        ],
        SectionTitle(t('controls')),
        ControlsHelp(services: services, admin: admin),
      ],
    );
  }
}
