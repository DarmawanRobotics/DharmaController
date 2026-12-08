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
                  child: LayoutBuilder(builder: (context, box) => _tabs(tabs, box.maxHeight)),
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

  /// The way back, the sections and leaving the robot, in a column [height] high. On a short
  /// screen (a Retroid's 375) the tabs are a finger high and closer, so that leaving stays in
  /// view; where even that does not fit the column scrolls.
  Widget _tabs(List<(String, IconData, String)> tabs, double height) {
    final short = height < 380;
    return SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        // leaving sits at the foot of a tall column
        child: IntrinsicHeight(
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
                  selected: _tab == id,
                  compact: short,
                  onTap: () => setState(() => _tab = id),
                ),
              const Spacer(),
              if (widget.onLeave != null) ...[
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
