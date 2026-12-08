import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/app_settings.dart';
import '../../../app/services.dart';
import '../../../theme/theme.dart';
import '../widgets/settings_page.dart';

/// Patrol: the robot's patrol speed and how long it waits at a stop point.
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

  AppSettings get _settings => widget.services.settings;
  String t(String key, [Map<String, Object> args = const {}]) => widget.services.t(key, args);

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
              ],
            );
          },
        ),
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
}
