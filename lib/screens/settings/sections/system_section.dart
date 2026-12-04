import 'package:material_ui/material_ui.dart';

import '../../../app/app_settings.dart';
import '../../../app/services.dart';
import '../../../widgets/form_rows.dart';
import '../widgets/settings_page.dart';

/// System: the language.
class SystemSection extends StatelessWidget {
  const SystemSection({super.key, required this.services});

  final Services services;

  AppSettings get _settings => services.settings;
  String t(String key, [Map<String, Object> args = const {}]) => services.t(key, args);

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: t('section_system'),
      children: [
        ChoiceRow(
          t('language'),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'id', label: Text('Indonesia')),
              ButtonSegment(value: 'en', label: Text('English')),
            ],
            selected: {_settings.language},
            showSelectedIcon: false,
            expandedInsets: EdgeInsets.zero,
            onSelectionChanged: (selection) => _settings.update(language: selection.first),
          ),
        ),
      ],
    );
  }
}
