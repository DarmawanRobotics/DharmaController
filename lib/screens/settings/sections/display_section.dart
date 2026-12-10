import 'package:material_ui/material_ui.dart';

import '../../../app/app_settings.dart';
import '../../../app/map_layers.dart';
import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../protocol/layers.dart' show Layers;
import '../../../theme/theme.dart';
import '../../../widgets/form_rows.dart';
import '../widgets/settings_page.dart';
import '../widgets/video_status.dart';

/// Display: the camera and its rate, how solid the panels are, the lidar and the layers on the
/// map (those the connected robot offers) and which figures the driving screen shows.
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
  TeleopClient get _client => widget.services.client;
  String t(String key, [Map<String, Object> args = const {}]) => widget.services.t(key, args);

  /// The lidar points show on the map: the LiDAR layer of a robot that offers it, else the
  /// display setting alone.
  bool get _lidarShown => MapLayers.offered(widget.services).contains(Layers.lidar)
      ? MapLayers.on(widget.services, Layers.lidar)
      : _settings.lidar;

  /// The lidar switch, and the map's layers the robot offers ([layers]): display switches only,
  /// what the map draws and which streams the app asks for; nothing is switched on the robot.
  /// Without a robot, or from an older bridge that offers none, only the lidar switch.
  Widget _layers(List<String> layers) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!layers.contains(Layers.lidar))
          SwitchRow(t('lidar_on_map'), _settings.lidar, (value) => _settings.update(lidar: value)),
        if (layers.isNotEmpty) ...[
          SectionTitle(t('map_layers')),
          Text(t('map_layers_hint'), style: Txt.small),
          for (final layer in layers)
            SwitchRow(
              key: ValueKey('layer-$layer'),
              t('layer_$layer'),
              MapLayers.on(widget.services, layer),
              (value) => MapLayers.set(widget.services, layer, value),
              hint: layer == Layers.sideCamera ? t('layer_side_camera_hint') : null,
            ),
        ],
      ],
    );
  }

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
        // the map's layers the connected robot offers; on one that offers its live scan as a
        // layer, its LiDAR row stands for the lidar switch below
        ListenableBuilder(
          listenable: _client,
          builder: (context, _) => _layers(MapLayers.offered(widget.services)),
        ),
        if (_lidarShown) ...[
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
