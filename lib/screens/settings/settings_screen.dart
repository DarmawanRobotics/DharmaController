import 'package:material_ui/material_ui.dart';

import '../../app/app_settings.dart';
import '../../app/services.dart';
import '../../theme/theme.dart';
import '../../widgets/select.dart';
import 'sections/about_section.dart';
import 'sections/connection_section.dart';
import 'sections/control_section.dart';
import 'sections/display_section.dart';
import 'sections/features_section.dart';
import 'sections/field_section.dart';
import 'sections/patrol_section.dart';
import 'sections/system_section.dart';
import 'widgets/tab_tile.dart';

/// Settings. Control, display and patrol apply at once (the gear while driving), and the
/// protective field's size on a robot that offers it; the robot connection and the gamepad test
/// only in [admin] mode (three taps on the version).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.services, this.admin = false, this.onLeave});

  final Services services;
  final bool admin;

  /// Leave the robot (opened while driving): a button for it at the foot of the sections.
  final VoidCallback? onLeave;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final AppSettings _settings = widget.services.settings;

  /// The section chosen: the admin page is the connection alone; while driving control,
  /// display, patrol, field (on a robot that offers it), system and about.
  late String _tab = widget.admin ? 'connection' : 'control';

  /// The robot offers the protective field's size: the Field tab shows.
  late final _field = Selected(
    widget.services.client,
    () => FieldSection.offeredBy(widget.services.client),
  );

  /// The robot offers its safety features (`features`): the Fitur tab shows.
  late final _features = Selected(
    widget.services.client,
    () => FeaturesSection.offeredBy(widget.services.client),
  );

  String t(String key, [Map<String, Object> args = const {}]) => widget.services.t(key, args);

  @override
  void dispose() {
    _field.dispose();
    _features.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.night,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([_settings, _field, _features]),
          builder: (context, _) {
            final tabs = widget.admin
                ? [('connection', Icons.lan_rounded, t('section_connection'))]
                : [
                    ('control', Icons.sports_esports_rounded, t('section_control')),
                    ('display', Icons.monitor_rounded, t('section_display')),
                    ('patrol', Icons.route_rounded, t('section_patrol')),
                    if (_field.value) ('field', Icons.shield_rounded, t('section_field')),
                    if (_features.value) ('features', Icons.tune_rounded, t('section_features')),
                    ('system', Icons.settings_suggest_rounded, t('section_system')),
                    ('about', Icons.info_outline_rounded, t('section_about')),
                  ];
            // a tab no longer offered (the robot left) gives way to the first
            final tab = tabs.any((tab) => tab.$1 == _tab) ? _tab : tabs.first.$1;
            return Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 188,
                    child: LayoutBuilder(
                      builder: (context, box) => _tabs(tabs, tab, box.maxHeight),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: KeyedSubtree(key: ValueKey(tab), child: _section(tab)),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// The way back and the sections, [selected] lit, and leaving the robot at the foot, in a
  /// column [height] high. Where the tabs do not fit a glove high (a Retroid's 375, a robot with
  /// every section) they are a finger high and closer; where even that does not fit they scroll,
  /// and leaving stays in view.
  Widget _tabs(List<(String, IconData, String)> tabs, String selected, double height) {
    final leave = widget.onLeave != null;
    // the way back, the gap under it, the tabs a glove high and leaving
    final tall = Hit.min + 10 + tabs.length * (52 + Gap.xs) + (leave ? Gap.xs + Hit.min : 0);
    final short = height < 380 || height < tall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconButton(
                      key: const ValueKey('settings-back'),
                      tooltip: t('back'),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    Expanded(
                      child: Text(
                        t('settings'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Txt.title.copyWith(fontSize: 20),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: short ? Gap.xs : 10),
                for (final (id, icon, label) in tabs)
                  TabTile(
                    key: ValueKey('tab-$id'),
                    icon: icon,
                    label: label,
                    selected: selected == id,
                    compact: short,
                    onTap: () => setState(() => _tab = id),
                  ),
              ],
            ),
          ),
        ),
        if (leave) ...[
          const SizedBox(height: Gap.xs),
          OutlinedButton.icon(
            key: const ValueKey('settings-leave'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Palette.stop,
              side: BorderSide(color: Palette.stop.withValues(alpha: 0.5)),
              minimumSize: const Size.fromHeight(Hit.min),
            ),
            onPressed: () {
              Navigator.of(context).pop();
              widget.onLeave!();
            },
            icon: const Icon(Icons.logout_rounded, size: 20),
            label: Text(t('leave_robot')),
          ),
        ],
      ],
    );
  }

  /// The card of the section [tab].
  Widget _section(String tab) {
    final services = widget.services;
    return switch (tab) {
      'connection' => ConnectionSection(services: services),
      'display' => DisplaySection(services: services),
      'patrol' => PatrolSection(services: services),
      'field' => FieldSection(services: services),
      'features' => FeaturesSection(services: services),
      'system' => SystemSection(services: services),
      'about' => AboutSection(services: services),
      _ => ControlSection(services: services, admin: widget.admin),
    };
  }
}
