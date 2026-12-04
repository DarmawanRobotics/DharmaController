import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:gamepads/gamepads.dart';

import '../app/app_settings.dart';
import '../app/services.dart';
import '../net/webrtc_video.dart';
import '../robots/robot_actions.dart';
import '../robots/robots.dart';
import '../theme/theme.dart';
import 'connect_screen.dart' show appVersion;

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
  late final _hosts = {
    for (final robot in robots) robot.id: TextEditingController(text: _settings.hostOf(robot)),
  };
  late final _port = TextEditingController(text: '${_settings.port}');
  late final _token = TextEditingController(text: _settings.token);
  late final _name = TextEditingController(text: _settings.handheldName);
  final _pin = TextEditingController();
  late double _fps = _settings.cameraFps;
  bool _showToken = false;

  /// The patrol speed while the slider moves (the robot's own once it lets go).
  double? _patrolSpeed;

  /// The section shown: the admin page is the connection alone; while driving control,
  /// display, patrol, system and about.
  late String _tab = widget.admin ? 'connection' : 'control';

  String t(String key, [Map<String, Object> args = const {}]) => widget.services.t(key, args);

  @override
  void dispose() {
    for (final field in _hosts.values) {
      field.dispose();
    }
    _port.dispose();
    _token.dispose();
    _name.dispose();
    _pin.dispose();
    super.dispose();
  }

  /// Keeps the connection fields: on Save and when leaving the page.
  Future<void> _saveConnection() async {
    final hosts = {
      for (final robot in robots)
        robot.id: _hosts[robot.id]!.text.trim() == robot.host ? '' : _hosts[robot.id]!.text.trim(),
    };
    final parsed = int.tryParse(_port.text.trim());
    final port = parsed != null && parsed > 0 && parsed < 65536 ? parsed : AppSettings.defaultPort;
    final name = _name.text.trim();
    final token = _token.text;
    final pin = _pin.text.trim();
    if (RegExp(r'^\d{4,6}$').hasMatch(pin) && pin != _settings.adminPin) {
      await _settings.update(adminPin: pin);
      _pin.clear();
    }
    if (robots.every(
          (robot) =>
              _settings.hostOf(robot) == (hosts[robot.id]!.isEmpty ? robot.host : hosts[robot.id]),
        ) &&
        port == _settings.port &&
        token == _settings.token &&
        name == _settings.handheldName) {
      return;
    }
    await _settings.update(hosts: hosts, port: port, token: token, handheldName: name);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('saved'))));
  }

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
    return PopScope<Object?>(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop && widget.admin) _saveConnection();
      },
      child: Scaffold(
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
                          _TabTile(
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
                      child: KeyedSubtree(key: ValueKey(_tab), child: _page(tabs)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The card of the section shown.
  Widget _page(List<(String, IconData, String)> tabs) {
    final title = tabs.firstWhere((tab) => tab.$1 == _tab).$3;
    final List<Widget> items = switch (_tab) {
      'connection' => _connection(),
      'display' => _displayItems(),
      'patrol' => _patrolItems(),
      'system' => _systemItems(),
      'about' => _aboutItems(),
      _ => _controlItems(),
    };
    return Material(
      color: Palette.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Palette.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        children: [
          Text(title, style: Txt.title.copyWith(fontSize: 20)),
          const SizedBox(height: 12),
          ...items,
        ],
      ),
    );
  }

  List<Widget> _controlItems() {
    final gear = _settings.gear;
    final share = AppSettings.speedScale[gear - 1];
    final limits = widget.services.client.welcome?.limits;
    return [
      _choice(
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
      _switch(t('deadman'), _settings.deadman, (value) => _settings.update(deadman: value)),
      if (_settings.controller == Controller.g12) ...[_section(t('h12_sticks')), _h12Mapping()],
      _section(t('controls')),
      _controls(),
    ];
  }

  List<Widget> _displayItems() => [
    _switch(t('video'), _settings.video, (value) => _settings.update(video: value)),
    _videoStatus(),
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
    Text(t('panel_opacity', {'p': (_settings.panelOpacity * 100).round()}), style: Txt.body),
    Slider(
      value: _settings.panelOpacity,
      min: 0.3,
      max: 1,
      divisions: 7,
      onChanged: (value) => _settings.update(panelOpacity: value),
    ),
    _switch(t('lidar_on_map'), _settings.lidar, (value) => _settings.update(lidar: value)),
    if (_settings.lidar) ...[
      _choice(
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
      _switch(
        t('lidar_trail'),
        _settings.lidarTrail,
        (value) => _settings.update(lidarTrail: value),
      ),
    ],
    _switch(t('show_load'), _settings.showLoad, (value) => _settings.update(showLoad: value)),
    _switch(t('show_trip'), _settings.showTrip, (value) => _settings.update(showTrip: value)),
  ];

  List<Widget> _systemItems() => [
    _choice(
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
  ];

  /// What this app and the robot are: versions, the robot's serial number, where it is.
  List<Widget> _aboutItems() {
    final client = widget.services.client;
    final welcome = client.welcome;
    final settings = _settings;
    final robot = robotByKind(welcome?.robot ?? '') ?? settings.robot;
    final skydroid = widget.services.skydroid;
    String or(String v) => v.isEmpty ? '–' : v;
    final rows = <(String, String)>[
      (t('about_app'), 'Pashupati Controller $appVersion'),
      (t('about_robot'), '${robot.maker} ${robot.name}'.trim()),
      (t('about_robot_name'), or(welcome?.name ?? '')),
      (t('about_serial'), or(welcome?.serial ?? '')),
      (t('about_software'), or(welcome?.version ?? '')),
      (t('about_address'), client.isLive ? '${client.host}:${settings.port}' : '–'),
      (t('about_controller'), settings.controller.label),
      (t('about_device'), or(skydroid.model)),
      (t('about_handheld'), settings.handheldName),
    ];
    return [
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
    ];
  }

  List<Widget> _patrolItems() {
    final client = widget.services.client;
    return [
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
                can ? t('patrol_speed_value', {'v': value.toStringAsFixed(2)}) : t('patrol_speed'),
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
      Text(t('stop_dwell_value', {'s': _settings.stopDwell.round()}), style: Txt.body),
      Slider(
        value: _settings.stopDwell.clamp(5, 120),
        min: 5,
        max: 120,
        divisions: 23,
        onChanged: (v) => _settings.update(stopDwell: v.roundToDouble()),
      ),
      Text(t('stop_dwell_hint'), style: Txt.small),
    ];
  }

  List<Widget> _connection() {
    InputDecoration field(String label, {Widget? suffix}) =>
        InputDecoration(labelText: label, isDense: true, suffixIcon: suffix);
    return [
      _choice(
        t('robot_choice'),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'auto', label: Text(t('robot_auto'))),
            for (final robot in robots) ButtonSegment(value: robot.id, label: Text(robot.name)),
          ],
          selected: {_settings.chosenRobot?.id ?? 'auto'},
          showSelectedIcon: false,
          expandedInsets: EdgeInsets.zero,
          onSelectionChanged: (selection) => _settings.update(robotChoice: selection.first),
        ),
        hint: t('robot_choice_hint'),
      ),
      _choice(
        t('controller'),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(
              value: 'auto',
              icon: const Icon(Icons.auto_awesome_rounded, size: 18),
              label: Text(t('controller_auto')),
            ),
            for (final c in Controller.values)
              ButtonSegment(value: c.name, icon: Icon(c.icon, size: 18), label: Text(c.shortName)),
          ],
          selected: {_settings.chosenController?.name ?? 'auto'},
          showSelectedIcon: false,
          expandedInsets: EdgeInsets.zero,
          onSelectionChanged: (selection) => selection.first == 'auto'
              ? _settings.update(autoController: true)
              : _settings.update(controller: Controller.values.byName(selection.first)),
        ),
        hint: '${_settings.controller.label}: ${t('controller_hint_${_settings.controller.name}')}',
      ),

      for (final robot in robots) ...[
        TextField(
          controller: _hosts[robot.id],
          keyboardType: TextInputType.url,
          decoration: field('${robot.maker} ${robot.name}  ·  ${t('robot_address')}'),
        ),
        const SizedBox(height: 10),
      ],
      TextField(
        controller: _port,
        keyboardType: TextInputType.number,
        decoration: field(t('port')),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _token,
        obscureText: !_showToken,
        autocorrect: false,
        enableSuggestions: false,
        decoration: field(
          t('token'),
          suffix: IconButton(
            onPressed: () => setState(() => _showToken = !_showToken),
            icon: Icon(_showToken ? Icons.visibility_off_rounded : Icons.visibility_rounded),
          ),
        ),
      ),
      const SizedBox(height: 12),
      TextField(controller: _name, decoration: field(t('handheld_name'))),
      const SizedBox(height: 12),
      TextField(
        controller: _pin,
        keyboardType: TextInputType.number,
        obscureText: true,
        maxLength: 6,
        decoration: field(t('pin_new')).copyWith(counterText: '', helperText: t('pin_hint')),
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton.icon(
          onPressed: _saveConnection,
          icon: const Icon(Icons.check_rounded),
          label: Text(t('save')),
        ),
      ),
    ];
  }

  /// How the camera arrives now: WebRTC, or JPEG frames over the teleop link.
  Widget _videoStatus() {
    final video = widget.services.video;
    final client = widget.services.client;
    return ListenableBuilder(
      listenable: Listenable.merge([video, client]),
      builder: (context, _) {
        final String? text = !_settings.video || !client.isLive
            ? null
            : switch (video.link) {
                VideoLink.playing => t('video_webrtc'),
                VideoLink.connecting => t('video_connecting'),
                VideoLink.failed => t('video_failed', {'why': video.error}),
                VideoLink.off => client.welcome?.video == null ? t('video_jpeg') : null,
              };
        if (text == null) return const SizedBox.shrink();
        final color = video.link == VideoLink.failed ? Palette.caution : Palette.muted;
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(text, style: Txt.small.copyWith(color: color)),
        );
      },
    );
  }

  Widget _section(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Text(
        title.toUpperCase(),
        style: Txt.small.copyWith(
          color: Palette.auto,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _choice(String label, Widget control, {String? hint}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Txt.body),
          const SizedBox(height: 6),
          control,
          if (hint != null) ...[const SizedBox(height: 4), Text(hint, style: Txt.small)],
        ],
      ),
    );
  }

  Widget _switch(String title, bool value, ValueChanged<bool> onChanged) {
    return SwitchListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: Txt.body),
      value: value,
      onChanged: onChanged,
    );
  }

  /// Gamepad controls; with the gamepad test in admin mode (pressing buttons here while
  /// connected would drive the robot).
  Widget _controls() {
    final language = _settings.language;
    final help = [
      ('G12', t('help_h12')),
      ('L stick', t('help_left')),
      ('R stick', t('help_right')),
      ('B', t('help_b')),
      ('Start', t('help_start')),
      ('Select', t('help_select')),
      ('D-pad', t('help_dpad')),
      ('L2 / R2', t('help_ptz_zoom')),
      ('Y', t('help_ptz_joy')),
      ('L1 + A', robotAction('stand_up').label(language)),
      ('L1 + Y', robotAction('sit_down').label(language)),
      ('R1', t('help_r1')),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_skydroidReads) ...[_h12Test(), const SizedBox(height: 14)],
        if (widget.admin) ...[_gamepadTest(), const SizedBox(height: 14)],
        for (final (control, meaning) in help)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              children: [
                SizedBox(width: 72, child: Text(control, style: Txt.label)),
                Expanded(child: Text(meaning, style: Txt.small)),
              ],
            ),
          ),
      ],
    );
  }

  /// The Skydroid sticks are read: on a handheld the SDK knows, or with the G12 picked by hand on
  /// one it does not know (never without the SDK in the build).
  bool get _skydroidReads =>
      widget.services.skydroid.available ||
      (_settings.controller == Controller.g12 && widget.services.skydroid.device != 'none');

  /// Which H12 channel drives, strafes and turns, and which are reversed.
  Widget _h12Mapping() {
    final skydroid = widget.services.skydroid;
    final channels = _settings.skydroidChannels;
    final invert = _settings.skydroidInvert;
    final rows = [('h12_forward', 0), ('h12_right', 1), ('h12_turn', 2)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _skydroidReads
              ? t('h12_state', {'state': skydroid.state.isEmpty ? '…' : skydroid.state})
              : t(skydroid.device == 'none' ? 'h12_none' : 'h12_not_here'),
          style: Txt.small,
        ),
        for (final (key, i) in rows)
          Row(
            children: [
              Expanded(child: Text(t(key), style: Txt.body)),
              DropdownButton<int>(
                value: channels[i],
                items: [
                  for (var c = 1; c <= 12; c++)
                    DropdownMenuItem(value: c, child: Text('${t('h12_channel')} $c')),
                ],
                onChanged: (c) {
                  if (c == null) return;
                  _settings.update(skydroidChannels: [...channels]..[i] = c);
                },
              ),
              const SizedBox(width: 8),
              Text(t('h12_invert'), style: Txt.small),
              Checkbox(
                value: invert[i],
                onChanged: (value) =>
                    _settings.update(skydroidInvert: [...invert]..[i] = value ?? false),
              ),
            ],
          ),
      ],
    );
  }

  /// The H12's channels as bars, to find which stick, key and switch is which.
  Widget _h12Test() {
    final skydroid = widget.services.skydroid;
    return ListenableBuilder(
      listenable: skydroid,
      builder: (context, _) {
        final values = skydroid.channels;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('h12_sticks'), style: Txt.title),
            const SizedBox(height: 6),
            for (var c = 1; c <= values.length && c <= 12; c++)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  children: [
                    SizedBox(width: 34, child: Text('CH$c', style: Txt.small)),
                    Expanded(
                      child: LinearProgressIndicator(
                        value: ((values[c - 1] - 1000) / 1000).clamp(0.0, 1.0),
                        minHeight: 6,
                        color: Palette.remote,
                        backgroundColor: Palette.line,
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text('${values[c - 1]}', style: Txt.small, textAlign: TextAlign.end),
                    ),
                  ],
                ),
              ),
            if (values.isEmpty) Text(skydroid.state, style: Txt.small),
          ],
        );
      },
    );
  }

  Widget _gamepadTest() {
    final pad = widget.services.gamepad;
    return ListenableBuilder(
      listenable: pad,
      builder: (context, _) {
        final pressed = GamepadButton.values.where(pad.pressed).map((b) => b.name).join('  ');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('gamepad_test'), style: Txt.title),
            const SizedBox(height: 8),
            SizedBox(
              height: 74,
              child: Row(
                children: [
                  _StickDot(
                    x: pad.axis(GamepadAxis.leftStickX),
                    y: pad.axis(GamepadAxis.leftStickY),
                  ),
                  const SizedBox(width: 12),
                  _StickDot(
                    x: pad.axis(GamepadAxis.rightStickX),
                    y: pad.axis(GamepadAxis.rightStickY),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      pressed.isEmpty ? t('gamepad_none') : pressed,
                      style: Txt.small.copyWith(color: Palette.text),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(pad.lastEvent, style: Txt.small),
          ],
        );
      },
    );
  }
}

/// One stick of the physical gamepad as a dot in a circle.
class _StickDot extends StatelessWidget {
  const _StickDot({required this.x, required this.y});

  final double x;
  final double y;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(dimension: 70, child: CustomPaint(painter: _StickDotPainter(x, y)));
  }
}

class _StickDotPainter extends CustomPainter {
  _StickDotPainter(this.x, this.y);

  final double x;
  final double y;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 4;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Palette.line,
    );
    canvas.drawCircle(center + Offset(x * radius, -y * radius), 6, Paint()..color = Palette.remote);
  }

  @override
  bool shouldRepaint(_StickDotPainter oldDelegate) => oldDelegate.x != x || oldDelegate.y != y;
}

/// A section in the column on the left: its icon and name, lit when shown.
class _TabTile extends StatelessWidget {
  const _TabTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? Palette.auto.withValues(alpha: 0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                Icon(icon, size: 19, color: selected ? Palette.auto : Palette.muted),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: Txt.label.copyWith(
                      fontSize: 14,
                      color: selected ? Palette.text : Palette.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
