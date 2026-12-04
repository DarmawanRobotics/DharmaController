import 'package:material_ui/material_ui.dart';

import '../../app/app_settings.dart';
import '../../app/services.dart';
import '../../theme/theme.dart';
import 'sections/about_section.dart';
import 'sections/connection_section.dart';
import 'sections/control_section.dart';
import 'sections/display_section.dart';
import 'sections/patrol_section.dart';
import 'sections/system_section.dart';
import 'widgets/tab_tile.dart';

/// Settings. Control, display and patrol apply at once (the gear while driving); the robot
/// connection and the gamepad test only in [admin] mode (three taps on the version).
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

  /// The section shown: the admin page is the connection alone; while driving control,
  /// display, patrol, system and about.
  late String _tab = widget.admin ? 'connection' : 'control';

  String t(String key, [Map<String, Object> args = const {}]) => widget.services.t(key, args);

  @override
  Widget build(BuildContext context) {
    final tabs = widget.admin
        ? [('connection', Icons.lan_rounded, t('section_connection'))]
        : [
            ('control', Icons.sports_esports_rounded, t('section_control')),
            ('display', Icons.monitor_rounded, t('section_display')),
            ('patrol', Icons.route_rounded, t('section_patrol')),
            ('system', Icons.settings_suggest_rounded, t('section_system')),
            ('about', Icons.info_outline_rounded, t('section_about')),
          ];
    return Scaffold(
      backgroundColor: Palette.night,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _settings,
          builder: (context, _) => Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 16, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 188,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.arrow_back_rounded),
                          ),
                          Expanded(child: Text(t('settings'), style: Txt.title)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      for (final (id, icon, label) in tabs)
                        TabTile(
                          icon: icon,
                          label: label,
                          selected: _tab == id,
                          onTap: () => setState(() => _tab = id),
                        ),
                      const Spacer(),
                      if (widget.onLeave != null)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Palette.stop,
                            side: BorderSide(color: Palette.stop.withValues(alpha: 0.5)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: () {
                            Navigator.of(context).pop();
                            widget.onLeave!();
                          },
                          icon: const Icon(Icons.logout_rounded, size: 18),
                          label: Text(t('leave_robot')),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: KeyedSubtree(key: ValueKey(_tab), child: _section()),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The card of the section shown.
  Widget _section() {
    final services = widget.services;
    return switch (_tab) {
      'connection' => ConnectionSection(services: services),
      'display' => DisplaySection(services: services),
      'patrol' => PatrolSection(services: services),
      'system' => SystemSection(services: services),
      'about' => AboutSection(services: services),
      _ => ControlSection(services: services, admin: widget.admin),
    };
  }
}
