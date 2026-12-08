import 'package:material_ui/material_ui.dart';

import '../../../app/app_settings.dart';
import '../../../app/services.dart';
import '../../../theme/theme.dart';
import '../../../widgets/form_rows.dart';
import '../widgets/settings_page.dart';
import '../widgets/video_status.dart';

/// Display: the camera and its rate, how solid the panels are, the lidar on the map and which
/// figures the driving screen shows.
class DisplaySection extends StatefulWidget {
  const DisplaySection({super.key, required this.services});

  final Services services;

  @override
  State<DisplaySection> createState() => _DisplaySectionState();
}

class _DisplaySectionState extends State<DisplaySection> {
  /// The camera rate while its slider moves.
  late double _fps = _settings.cameraFps;

  /// The panels' opacity while its slider moves: saved (and applied) once the finger lets go, not
  /// at every step of the slider.
  late double _opacity = _settings.panelOpacity;

  AppSettings get _settings => widget.services.settings;
  String t(String key, [Map<String, Object> args = const {}]) => widget.services.t(key, args);

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: t('section_display'),
      children: [
        ChoiceRow(
          t('look'),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(
                value: 'light',
                icon: const Icon(Icons.light_mode_rounded),
                label: Text(t('look_light')),
              ),
              ButtonSegment(
                value: 'dark',
                icon: const Icon(Icons.dark_mode_rounded),
                label: Text(t('look_dark')),
              ),
            ],
            selected: {_settings.look},
            showSelectedIcon: false,
            expandedInsets: EdgeInsets.zero,
            onSelectionChanged: (selection) => _settings.update(look: selection.first),
          ),
          hint: t('look_hint'),
        ),
        SwitchRow(t('video'), _settings.video, (value) => _settings.update(video: value)),
        VideoStatus(services: widget.services),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            t('camera_rate', {'n': _fps.round()}),
            style: Txt.body.copyWith(color: _settings.video ? Palette.text : Palette.muted),
          ),
        ),
        Slider(
          value: _fps,
          min: 2,
          max: 15,
          divisions: 13,
          label: '${_fps.round()}',
          onChanged: _settings.video ? (value) => setState(() => _fps = value) : null,
          onChangeEnd: (value) => _settings.update(cameraFps: value),
        ),
        Text(t('panel_opacity', {'p': (_opacity * 100).round()}), style: Txt.body),
        // 60 % and more: a panel less solid loses its words on a bright picture
        Slider(
          value: _opacity,
          min: AppSettings.minPanelOpacity,
          max: 1,
          divisions: 4,
          onChanged: (value) => setState(() => _opacity = value),
          onChangeEnd: (value) => _settings.update(panelOpacity: value),
        ),
        SwitchRow(t('lidar_on_map'), _settings.lidar, (value) => _settings.update(lidar: value)),
        if (_settings.lidar) ...[
          ChoiceRow(
            t('lidar_color'),
            SegmentedButton<String>(
              segments: [
                for (final mode in const ['height', 'range', 'mono'])
                  ButtonSegment(value: mode, label: Text(t('lidar_color_$mode'))),
              ],
              selected: {_settings.lidarColor},
              showSelectedIcon: false,
              expandedInsets: EdgeInsets.zero,
              onSelectionChanged: (selection) => _settings.update(lidarColor: selection.first),
            ),
          ),
          SwitchRow(
            t('lidar_trail'),
            _settings.lidarTrail,
            (value) => _settings.update(lidarTrail: value),
          ),
        ],
        SwitchRow(t('show_load'), _settings.showLoad, (value) => _settings.update(showLoad: value)),
        SwitchRow(t('show_trip'), _settings.showTrip, (value) => _settings.update(showTrip: value)),
        SwitchRow(
          t('show_warnings'),
          _settings.showWarnings,
          (value) => _settings.update(showWarnings: value),
          hint: t('show_warnings_hint'),
        ),
      ],
    );
  }
}
