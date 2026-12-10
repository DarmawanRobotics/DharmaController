import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/app_settings.dart';
import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import '../../../widgets/form_rows.dart';
import '../widgets/settings_page.dart';

/// Patrol: the robot's patrol speed, its path controller when it offers a choice, how tags
/// localize it when it offers `tag_localization` (Manual or Auto, read when the tab opens), and
/// how long it waits at a stop point.
class PatrolSection extends StatefulWidget {
  const PatrolSection({super.key, required this.services});

  final Services services;

  @override
  State<PatrolSection> createState() => _PatrolSectionState();
}

class _PatrolSectionState extends State<PatrolSection> {
  /// The patrol speed while the slider moves (the robot's own once it lets go).
  double? _patrolSpeed;

  /// The time at a stop point while its slider moves: saved once the finger lets go, not at every
  /// step of the slider.
  late double _dwell = _settings.stopDwell.clamp(5, 120);

  /// The path controller asked for: shown as chosen until the robot refuses it or its state says
  /// it drives.
  String? _controllerAsked;

  /// `set_controller` waits for the robot's answer.
  bool _controllerBusy = false;

  /// How tags localize the robot, as it said last (`tag_localization`): `manual`, `auto` or
  /// `mixed`; null until it said.
  String? _tagMode;

  /// `tag_localization` waits for the robot's answer.
  bool _tagModeBusy = false;

  /// The robot's refusal of the last `tag_localization`, in its words.
  String? _tagModeRefusal;

  AppSettings get _settings => widget.services.settings;
  String t(String key, [Map<String, Object> args = const {}]) => widget.services.t(key, args);

  TeleopClient get _client => widget.services.client;

  /// The robot sets how tags localize it.
  bool get _tagModeOffered => _client.welcome?.has('tag_localization') ?? false;

  @override
  void initState() {
    super.initState();
    // the tab opened: the mode the robot keeps
    if (_tagModeOffered) {
      _tagModeBusy = true;
      _askTagMode(const {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = widget.services.client;
    return SettingsPage(
      title: t('section_patrol'),
      children: [
        // the patrol speed: the robot's own, within the range it allows
        ListenableBuilder(
          listenable: client,
          builder: (context, _) {
            final speed = client.state.speed;
            final can = speed != null && (client.welcome?.has('nav_speed') ?? false);
            final value = (_patrolSpeed ?? speed?.target ?? 0.5).clamp(
              speed?.min ?? 0.1,
              speed?.max ?? 1.0,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  can
                      ? t('patrol_speed_value', {'v': value.toStringAsFixed(2)})
                      : t('patrol_speed'),
                  style: Txt.body,
                ),
                if (can)
                  Slider(
                    value: value,
                    min: speed.min,
                    max: speed.max,
                    divisions: math.max(1, ((speed.max - speed.min) / 0.05).round()),
                    onChanged: (v) => setState(() => _patrolSpeed = v),
                    onChangeEnd: (v) async {
                      await client.command('nav_speed', {'speed': v});
                      if (mounted) setState(() => _patrolSpeed = null);
                    },
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 12),
                    child: Text(t('speed_unsupported'), style: Txt.small),
                  ),
                ?_pathController(client),
              ],
            );
          },
        ),
        ?_tagLocalization(),
        Text(t('stop_dwell_value', {'s': _dwell.round()}), style: Txt.body),
        Slider(
          value: _dwell,
          min: 5,
          max: 120,
          divisions: 23,
          onChanged: (v) => setState(() => _dwell = v.roundToDouble()),
          onChangeEnd: (v) => _settings.update(stopDwell: v.roundToDouble()),
        ),
        Text(t('stop_dwell_hint'), style: Txt.small),
      ],
    );
  }

  /// Who drives the routes, Standard or NeuPAN (`set_controller`): only when the robot offers
  /// both, off while a route runs or a patrol from the dock is under way.
  Widget? _pathController(TeleopClient client) {
    final controllers = PathControllers.of(client.welcome, client.state);
    if (!controllers.switchable) return null;
    final active = controllers.active;
    // the robot's state says what was asked: from here on the state alone says
    if (!_controllerBusy && _controllerAsked == active) _controllerAsked = null;
    final shown = _controllerAsked ?? active;
    // a patrol from the dock is a route too, also while it undocks, starts, returns or docks
    final running = routeRunning(client.state.nav) || client.state.dockPatrolRunning;
    return ChoiceRow(
      t('path_controller'),
      SegmentedButton<String>(
        key: const ValueKey('path-controller'),
        segments: [
          ButtonSegment(value: PathController.standard, label: Text(t('path_controller_standard'))),
          ButtonSegment(value: PathController.neupan, label: Text(t('path_controller_neupan'))),
        ],
        // none while the robot names neither
        selected: {if (shown == PathController.standard || shown == PathController.neupan) shown},
        emptySelectionAllowed: true,
        showSelectedIcon: false,
        expandedInsets: EdgeInsets.zero,
        onSelectionChanged: running || _controllerBusy
            ? null
            : (selection) {
                if (selection.isNotEmpty) _setController(client, selection.first);
              },
      ),
      hint: _controllerBusy
          ? t('path_controller_asking')
          : t(running ? 'path_controller_route_runs' : 'path_controller_hint'),
    );
  }

  /// How tags localize the robot (`tag_localization`), only when it offers it: Manual (only on
  /// "Lokalisasi tag") or Auto (any tag in view, by itself); neither while the robot says `mixed`,
  /// with a note. The robot keeps it across restarts.
  Widget? _tagLocalization() {
    if (!_tagModeOffered) return null;
    final mode = _tagMode;
    final hint = [
      if (_tagModeBusy) t('tag_mode_asking'),
      ?_tagModeRefusal,
      if (mode == 'mixed') t('tag_mode_mixed'),
      t('tag_mode_hint'),
    ].join('\n');
    return ChoiceRow(
      t('tag_mode'),
      SegmentedButton<String>(
        key: const ValueKey('tag-mode'),
        segments: [
          ButtonSegment(value: 'manual', label: Text(t('tag_mode_manual'))),
          ButtonSegment(value: 'auto', label: Text(t('tag_mode_auto'))),
        ],
        // none until the robot said, and while it says mixed
        selected: {if (mode == 'manual' || mode == 'auto') mode!},
        emptySelectionAllowed: true,
        showSelectedIcon: false,
        expandedInsets: EdgeInsets.zero,
        onSelectionChanged: _tagModeBusy
            ? null
            : (selection) {
                if (selection.isNotEmpty) _sendTagMode({'mode': selection.first});
              },
      ),
      hint: hint,
    );
  }

  /// Sends `tag_localization` with [args], the mode picked.
  void _sendTagMode(Map<String, Object?> args) {
    setState(() {
      _tagModeBusy = true;
      _tagModeRefusal = null;
    });
    _askTagMode(args);
  }

  /// `tag_localization` with [args] (none: only read the mode). The answer's `data.mode` is the
  /// mode from then on; a refusal shows as the robot said it.
  Future<void> _askTagMode(Map<String, Object?> args) async {
    final result = await _client.command('tag_localization', args);
    if (!mounted) return;
    setState(() {
      _tagModeBusy = false;
      final data = result.data;
      final mode = data is Map ? data['mode'] : null;
      if (result.ok) {
        _tagMode = mode is String ? mode : (args['mode'] as String? ?? _tagMode);
      } else if (!result.cancelled) {
        _tagModeRefusal = result.message.isEmpty ? t('failed') : result.message;
      }
    });
  }

  /// Asks the robot for the path controller [name]; a refusal shows as the robot said it.
  Future<void> _setController(TeleopClient client, String name) async {
    setState(() {
      _controllerAsked = name;
      _controllerBusy = true;
    });
    final result = await client.command('set_controller', {'name': name});
    if (!mounted) return;
    setState(() {
      _controllerBusy = false;
      if (!result.ok) _controllerAsked = null;
    });
    if (!result.ok && !result.cancelled) {
      _refused(result.message.isEmpty ? t('failed') : result.message);
    }
  }

  /// The robot's reason at the foot of the screen, word for word: a route runs, an unknown name,
  /// NeuPAN is not installed on the robot.
  void _refused(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const ValueKey('path-controller-refused'),
          content: Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 18, color: Palette.caution),
              const SizedBox(width: 10),
              Expanded(child: Text(text, style: Txt.body)),
            ],
          ),
        ),
      );
  }
}
