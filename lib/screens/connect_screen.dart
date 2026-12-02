import 'package:flutter/material.dart';

import '../net/teleop_client.dart';
import '../protocol/messages.dart';
import '../robots.dart';
import '../settings.dart';
import '../theme.dart';
import '../widgets/robot_art.dart';
import 'drive_screen.dart';
import 'settings_screen.dart';

const appVersion = '3.0.0'; // the version in pubspec.yaml (test/version_test.dart)

/// Start screen: the controller in the operator's hands, then one tap on the robot to drive.
/// Each robot model has its card at its own address; robots heard on the LAN light their card
/// up, and any other robot that answers is listed under them.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key, required this.services});

  final Services services;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  String? _target;
  int _versionTaps = 0;
  DateTime _firstTap = DateTime.fromMillisecondsSinceEpoch(0);

  Services get s => widget.services;

  @override
  void initState() {
    super.initState();
    s.client.addListener(_onClient);
    _startScan();
  }

  @override
  void dispose() {
    s.client.removeListener(_onClient);
    s.discovery.stop();
    super.dispose();
  }

  void _startScan() {
    s.discovery.start(
      port: s.settings.port,
      directHosts: [for (final robot in robots) s.settings.hostOf(robot)],
    );
  }

  void _stopScan() => s.discovery.stop();

  /// Where a robot model answers: its own address, else a robot on the LAN that names the model
  /// (the dummy robot on a laptop, a robot that got another address).
  (String host, Beacon? beacon) _whereIs(RobotProfile robot) {
    final host = s.settings.hostOf(robot);
    final own = s.discovery.beaconOf(host);
    if (own != null) return (host, own);
    for (final beacon in s.discovery.robots) {
      if (beacon.robot == robot.id) return (beacon.host, beacon);
    }
    return (host, null);
  }

  void _connect(String host, {RobotProfile? robot}) {
    final settings = s.settings;
    if (robot != null) settings.update(robot: robot.id);
    final client =
        s.client
          ..handheldName = settings.handheldName
          ..setStreams(camera: settings.video, lidar: settings.lidar, fps: settings.cameraFps);
    setState(() => _target = host);
    client.connect(host: host, port: settings.port, token: settings.token);
  }

  void _onClient() {
    if (_target == null || !mounted) return;
    switch (s.client.status) {
      case LinkStatus.connected:
        _target = null;
        _stopScan();
        Navigator.of(context)
            .push(
              PageRouteBuilder<void>(
                transitionDuration: const Duration(milliseconds: 260),
                pageBuilder: (context, animation, secondary) => DriveScreen(services: s),
                transitionsBuilder:
                    (context, animation, secondary, child) =>
                        FadeTransition(opacity: animation, child: child),
              ),
            )
            .then((_) {
              if (mounted) setState(_startScan);
            });
      case LinkStatus.denied:
      case LinkStatus.busy:
      case LinkStatus.unreachable:
        setState(() => _target = null);
      case LinkStatus.idle:
      case LinkStatus.connecting:
      case LinkStatus.lost:
        break;
    }
  }

  void _onVersionTap() {
    if (_target != null) return; // connecting: the drive screen opens next
    final now = DateTime.now();
    if (now.difference(_firstTap) > const Duration(milliseconds: 1500)) {
      _firstTap = now;
      _versionTaps = 0;
    }
    _versionTaps++;
    if (_versionTaps < 3) return;
    _versionTaps = 0;
    _stopScan();
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(builder: (context) => SettingsScreen(services: s, admin: true)),
        )
        .then((_) {
          if (mounted) setState(_startScan);
        });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.night,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-0.8, -1.2),
            radius: 1.6,
            colors: [Color(0xFF16252C), Palette.night],
          ),
        ),
        child: SafeArea(
          child: ListenableBuilder(
            listenable: Listenable.merge([s.discovery, s.client, s.settings]),
            builder:
                (context, _) => Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _header(),
                      const SizedBox(height: 10),
                      Expanded(child: _cards()),
                      const SizedBox(height: 8),
                      _footer(),
                    ],
                  ),
                ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: [
        Image.asset('assets/images/logo.png', width: 34, height: 34),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'PASHUPATI',
                style: Txt.display.copyWith(fontSize: 24, letterSpacing: 3),
                maxLines: 1,
              ),
              const SizedBox(height: 2),
              Text(s.t('tagline'), style: Txt.small, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        const SizedBox(width: 16),
        _ControllerBadge(
          controller: s.settings.controller,
          auto: s.settings.chosenController == null,
          autoLabel: s.t('controller_auto'),
          detectedLabel: s.t('controller_detected'),
          detected: s.settings.detected,
          onChoose:
              (c) =>
                  c == null
                      ? s.settings.update(autoController: true)
                      : s.settings.update(controller: c),
        ),
      ],
    );
  }

  Widget _cards() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, robot) in robots.indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: _card(robot)),
        ],
      ],
    );
  }

  Widget _card(RobotProfile robot) {
    final (host, beacon) = _whereIs(robot);
    final recommended = robot.recommended;
    return _RobotCard(
      robot: robot,
      host: host,
      beacon: beacon,
      selected: s.settings.robot.id == robot.id,
      connecting: _target == host,
      onlineLabel: s.t('online'),
      offlineLabel: s.t('offline'),
      inUseLabel: _inUse,
      hint:
          recommended == null || recommended == s.settings.controller
              ? null
              : s.t('for_controller', {'c': recommended.label}),
      onTap: _target == null ? () => _connect(host, robot: robot) : null,
    );
  }

  Widget _footer() {
    final client = s.client;
    final known = {for (final robot in robots) _whereIs(robot).$1};
    final others = s.discovery.robots.where((b) => !known.contains(b.host)).toList();
    final error = switch (client.status) {
      LinkStatus.denied => '${s.t('denied')}. ${s.t('denied_hint')}',
      LinkStatus.busy =>
        client.statusDetail.isEmpty ? s.t('busy') : '${s.t('busy')}: ${client.statusDetail}',
      LinkStatus.unreachable =>
        '${s.t('unreachable')}. ${s.t('unreachable_hint', {'host': client.host})}',
      _ => null,
    };
    return SizedBox(
      height: 34,
      child: Row(
        children: [
          if (s.discovery.scanning) ...[
            const SizedBox.square(
              dimension: 12,
              child: CircularProgressIndicator(strokeWidth: 1.6, color: Palette.auto),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child:
                error != null
                    ? Row(
                      children: [
                        const Icon(Icons.error_outline_rounded, color: Palette.stop, size: 16),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            error,
                            style: Txt.small.copyWith(color: Palette.text),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    )
                    : ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        Center(
                          child: Text(
                            others.isEmpty ? s.t('scanning') : '${s.t('other_robots')}:',
                            style: Txt.small,
                          ),
                        ),
                        for (final beacon in others)
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: ActionChip(
                              avatar: Icon(
                                Icons.circle,
                                size: 10,
                                color: beacon.inUseBy.isEmpty ? Palette.ok : Palette.caution,
                              ),
                              label: Text('${beacon.name}  ${beacon.host}', style: Txt.small),
                              visualDensity: VisualDensity.compact,
                              onPressed: _target == null ? () => _connect(beacon.host) : null,
                            ),
                          ),
                      ],
                    ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _onVersionTap,
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Center(child: Text(s.t('version', {'v': appVersion}), style: Txt.small)),
            ),
          ),
        ],
      ),
    );
  }

  String _inUse(String who) => s.t('in_use_by', {'who': who});
}

/// The handheld in use, found by itself; a tap picks another by hand (or back to automatic).
class _ControllerBadge extends StatelessWidget {
  const _ControllerBadge({
    required this.controller,
    required this.auto,
    required this.autoLabel,
    required this.detectedLabel,
    required this.detected,
    required this.onChoose,
  });

  final Controller controller;
  final bool auto;
  final String autoLabel;
  final String detectedLabel;
  final Controller detected;

  /// null: automatic again.
  final ValueChanged<Controller?> onChoose;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<Controller?>(
      tooltip: '',
      color: Palette.panel,
      position: PopupMenuPosition.under,
      onSelected: onChoose,
      itemBuilder:
          (context) => [
            PopupMenuItem<Controller?>(
              value: null,
              child: _row(Icons.auto_awesome_rounded, '$autoLabel  ·  ${detected.label}', auto),
            ),
            for (final c in Controller.values)
              PopupMenuItem<Controller?>(
                value: c,
                child: _row(c.icon, c.label, !auto && c == controller),
              ),
          ],
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 7, 10, 7),
        decoration: BoxDecoration(
          color: Palette.panel,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Palette.remote.withValues(alpha: 0.6)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(controller.icon, size: 18, color: Palette.remote),
            const SizedBox(width: 8),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(controller.label, style: Txt.label),
                Text(
                  auto ? detectedLabel : 'manual',
                  style: Txt.small.copyWith(
                    fontSize: 10,
                    color: auto ? Palette.ok : Palette.caution,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 6),
            const Icon(Icons.expand_more_rounded, size: 18, color: Palette.muted),
          ],
        ),
      ),
    );
  }

  Widget _row(IconData icon, String text, bool on) => Row(
    children: [
      Icon(icon, size: 18, color: on ? Palette.remote : Palette.muted),
      const SizedBox(width: 10),
      Expanded(child: Text(text, style: Txt.body)),
      if (on) const Icon(Icons.check_rounded, size: 18, color: Palette.remote),
    ],
  );
}

class _RobotCard extends StatelessWidget {
  const _RobotCard({
    required this.robot,
    required this.host,
    required this.beacon,
    required this.selected,
    required this.connecting,
    required this.onlineLabel,
    required this.offlineLabel,
    required this.inUseLabel,
    required this.onTap,
    this.hint,
  });

  final RobotProfile robot;
  final String host;
  final Beacon? beacon;
  final bool selected;
  final bool connecting;
  final String onlineLabel;
  final String offlineLabel;
  final String Function(String who) inUseLabel;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final beacon = this.beacon;
    final online = beacon != null;
    final inUseBy = beacon?.inUseBy ?? '';
    final battery = beacon?.battery;
    final accent = robot.accent;
    final statusColor = !online ? Palette.muted : (inUseBy.isEmpty ? Palette.ok : Palette.caution);
    final status = !online ? offlineLabel : (inUseBy.isEmpty ? onlineLabel : inUseLabel(inUseBy));
    final edge =
        connecting || selected ? accent : (online ? accent.withValues(alpha: 0.45) : Palette.line);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: edge, width: connecting || selected ? 1.6 : 1),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(Palette.panel, accent, 0.10)!, Palette.panel],
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: statusColor,
                        boxShadow:
                            online ? [BoxShadow(color: statusColor, blurRadius: 6)] : const [],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        status,
                        style: Txt.small.copyWith(color: online ? Palette.text : Palette.muted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (battery != null)
                      Text('${battery.round()}%', style: Txt.figure.copyWith(fontSize: 12)),
                  ],
                ),
                Expanded(child: RobotArt(robot: robot, lit: online)),
                Text(
                  robot.maker.toUpperCase(),
                  style: Txt.small.copyWith(color: accent, letterSpacing: 1.2, fontSize: 10.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        robot.name,
                        style: Txt.title.copyWith(fontSize: 19),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (connecting)
                      SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: accent),
                      )
                    else
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 18,
                        color: onTap == null ? Palette.line : accent,
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  hint ?? (robot.note.isEmpty ? host : '$host · ${robot.note}'),
                  style: Txt.small.copyWith(
                    fontSize: 10.5,
                    color: hint != null ? Palette.caution : Palette.muted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
