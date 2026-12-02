import 'dart:async';

import 'package:flutter/material.dart';

import '../net/robot_finder.dart';
import '../net/teleop_client.dart';
import '../protocol/messages.dart';
import '../robots.dart';
import '../settings.dart';
import '../theme.dart';
import '../widgets/robot_art.dart';
import 'drive_screen.dart';
import 'settings_screen.dart';

const appVersion = '3.0.0'; // the version in pubspec.yaml (test/version_test.dart)

/// Start screen: the one robot this handheld drives, connected by itself.
///
/// The robot is the one set in the admin settings, or else the one whose network the handheld's
/// Wi-Fi is on. The app connects as soon as it knows, and keeps trying while the robot does not
/// answer. Another robot or controller: tap the version three times (admin settings).
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key, required this.services, this.autoConnect = true});

  final Services services;

  /// Connect by itself on start (off in screenshots).
  final bool autoConnect;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  static const _every = Duration(seconds: 3);

  late bool _auto = widget.autoConnect;
  List<String> _local = const [];
  late RobotProfile _robot = s.settings.chosenRobot ?? s.settings.robot;
  String? _target;
  Timer? _timer;
  int _versionTaps = 0;
  DateTime _firstTap = DateTime.fromMillisecondsSinceEpoch(0);

  Services get s => widget.services;

  @override
  void initState() {
    super.initState();
    s.client.addListener(_onClient);
    s.discovery.addListener(_onDiscovery);
    _startScan();
    _timer = Timer.periodic(_every, (_) => _tick());
    unawaited(_resolve(thenConnect: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    s.client.removeListener(_onClient);
    s.discovery.removeListener(_onDiscovery);
    s.discovery.stop();
    super.dispose();
  }

  void _startScan() => s.discovery.start(
    port: s.settings.port,
    directHosts: [for (final robot in robots) s.settings.hostOf(robot)],
  );

  /// Robot models that answer discovery now (at their address, or naming their model).
  Set<String> get _answering => {
    for (final robot in robots)
      if (s.discovery.beaconOf(s.settings.hostOf(robot)) != null ||
          s.discovery.robots.any((b) => b.robot == robot.id))
        robot.id,
  };

  /// Which robot, from the settings and the Wi-Fi; connects when asked and allowed.
  Future<void> _resolve({bool thenConnect = false}) async {
    final local = await localAddresses();
    if (!mounted) return;
    final settings = s.settings;
    final robot = pickRobot(
      chosen: settings.chosenRobot,
      onNetwork: robotsOnNetwork(local, settings.hostOf),
      answering: _answering,
      last: settings.robot,
    );
    setState(() {
      _local = local;
      _robot = robot;
    });
    if (thenConnect && _auto && _target == null && !s.client.isLive) _connect();
  }

  void _onDiscovery() {
    // the robot answering may settle which of several on this network it is
    if (s.settings.chosenRobot == null && _target == null) unawaited(_resolve());
  }

  /// Every few seconds: follow the Wi-Fi, and try again while the robot does not answer.
  void _tick() {
    if (!mounted || _target != null || s.client.isLive) return;
    final status = s.client.status;
    final retry = status == LinkStatus.unreachable || status == LinkStatus.busy;
    unawaited(_resolve(thenConnect: _auto && (retry || status == LinkStatus.idle)));
  }

  /// Where the robot answers: its own address, else a robot on the LAN naming its model (the
  /// dummy robot on a laptop, a robot that got another address).
  (String host, Beacon? beacon) _whereIs(RobotProfile robot) {
    final host = s.settings.hostOf(robot);
    final own = s.discovery.beaconOf(host);
    if (own != null) return (host, own);
    for (final beacon in s.discovery.robots) {
      if (beacon.robot == robot.id) return (beacon.host, beacon);
    }
    return (host, null);
  }

  void _connect() {
    final settings = s.settings;
    final (host, _) = _whereIs(_robot);
    if (settings.robot.id != _robot.id) settings.update(robot: _robot.id);
    final client =
        s.client
          ..handheldName = settings.handheldName
          ..setStreams(camera: settings.video, lidar: settings.lidar, fps: settings.cameraFps);
    setState(() {
      _auto = true;
      _target = host;
    });
    client.connect(host: host, port: settings.port, token: settings.token);
  }

  void _cancel() {
    s.client.disconnect();
    setState(() {
      _auto = false;
      _target = null;
    });
  }

  void _onClient() {
    if (_target == null || !mounted) return;
    switch (s.client.status) {
      case LinkStatus.connected:
        _target = null;
        s.discovery.stop();
        Navigator.of(context)
            .push(
              PageRouteBuilder<void>(
                transitionDuration: const Duration(milliseconds: 220),
                pageBuilder: (context, animation, secondary) => DriveScreen(services: s),
                transitionsBuilder:
                    (context, animation, secondary, child) =>
                        FadeTransition(opacity: animation, child: child),
              ),
            )
            .then((_) {
              // left the robot on purpose: stay here until asked again
              if (mounted) setState(() => _auto = false);
              _startScan();
            });
      case LinkStatus.denied:
        setState(() {
          _target = null;
          _auto = false; // the same token would be refused again
        });
      case LinkStatus.busy:
      case LinkStatus.unreachable:
        setState(() => _target = null);
      case LinkStatus.idle:
      case LinkStatus.connecting:
      case LinkStatus.lost:
        setState(() {});
    }
  }

  void _onVersionTap() {
    final now = DateTime.now();
    if (now.difference(_firstTap) > const Duration(milliseconds: 1500)) {
      _firstTap = now;
      _versionTaps = 0;
    }
    _versionTaps++;
    if (_versionTaps < 3) return;
    _versionTaps = 0;
    if (_target != null) _cancel();
    s.discovery.stop();
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(builder: (context) => SettingsScreen(services: s, admin: true)),
        )
        .then((_) {
          if (!mounted) return;
          _startScan();
          setState(() => _auto = true);
          unawaited(_resolve(thenConnect: true));
        });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.night,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([s.discovery, s.client, s.settings]),
          builder:
              (context, _) => Padding(
                padding: const EdgeInsets.fromLTRB(28, 18, 28, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _header(),
                    const SizedBox(height: 16),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 5, child: _picture()),
                          const SizedBox(width: 28),
                          Expanded(flex: 6, child: _details()),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _footer(),
                  ],
                ),
              ),
        ),
      ),
    );
  }

  Widget _header() {
    final wifi = _local.isEmpty ? s.t('no_network') : _local.first;
    return Row(
      children: [
        Image.asset('assets/images/logo.png', width: 26, height: 26),
        const SizedBox(width: 10),
        Text('PASHUPATI', style: Txt.title.copyWith(fontSize: 15, letterSpacing: 2.4)),
        const Spacer(),
        Icon(
          _local.isEmpty ? Icons.wifi_off_rounded : Icons.wifi_rounded,
          size: 15,
          color: Palette.muted,
        ),
        const SizedBox(width: 6),
        Text(wifi, style: Txt.figure.copyWith(fontSize: 12.5, color: Palette.muted)),
      ],
    );
  }

  Widget _picture() {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Palette.line),
      ),
      child: Padding(padding: const EdgeInsets.all(18), child: RobotArt(robot: _robot)),
    );
  }

  Widget _details() {
    final settings = s.settings;
    final client = s.client;
    final (host, beacon) = _whereIs(_robot);
    final subnet = subnetOf(host);
    final onNetwork = host == '127.0.0.1' || _local.any((a) => subnetOf(a) == subnet);
    final connecting = _target != null;
    final status = client.status;
    final failed =
        !connecting &&
        const {LinkStatus.unreachable, LinkStatus.denied, LinkStatus.busy}.contains(status);
    final battery = beacon?.battery;
    final inUseBy = beacon?.inUseBy ?? '';

    final (linkState, linkText) =
        connecting
            ? (_Step.busy, s.t('connecting_to', {'robot': _robot.name}))
            : switch (status) {
              LinkStatus.denied => (_Step.failed, s.t('denied')),
              LinkStatus.busy => (
                _Step.failed,
                client.statusDetail.isEmpty
                    ? s.t('busy')
                    : '${s.t('busy')}: ${client.statusDetail}',
              ),
              LinkStatus.unreachable => (
                _Step.failed,
                _auto ? s.t('unreachable_retrying') : s.t('unreachable'),
              ),
              _ => (_Step.waiting, s.t('not_connected')),
            };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _robot.maker.toUpperCase(),
          style: Txt.small.copyWith(letterSpacing: 1.6, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(_robot.name, style: Txt.display.copyWith(fontSize: 38, letterSpacing: 0.5)),
        ),
        const SizedBox(height: 6),
        Text(
          [
            host,
            if (settings.chosenRobot == null) s.t('robot_from_wifi') else s.t('robot_set'),
          ].join('   ·   '),
          style: Txt.figure.copyWith(fontSize: 13, color: Palette.muted),
        ),
        const SizedBox(height: 18),
        const Divider(height: 1, color: Palette.line),
        const SizedBox(height: 14),
        _StepRow(
          state: onNetwork ? _Step.done : _Step.warn,
          text:
              onNetwork
                  ? s.t('step_wifi_ok')
                  : s.t(_local.isEmpty ? 'step_wifi_none' : 'step_wifi_other'),
        ),
        _StepRow(
          state: beacon != null ? _Step.done : _Step.waiting,
          text:
              beacon == null
                  ? s.t('step_robot_wait')
                  : [
                    s.t('step_robot_ok'),
                    if (battery != null) '${battery.round()}%',
                    if (inUseBy.isNotEmpty) s.t('in_use_by', {'who': inUseBy}),
                  ].join('  ·  '),
        ),
        _StepRow(state: linkState, text: linkText),
        if (failed && status == LinkStatus.denied)
          Padding(
            padding: const EdgeInsets.only(left: 26, top: 2),
            child: Text(s.t('denied_hint'), style: Txt.small),
          ),
        const Spacer(),
        Row(
          children: [
            if (connecting)
              OutlinedButton(onPressed: _cancel, child: Text(s.t('cancel')))
            else
              FilledButton.icon(
                onPressed: _connect,
                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                label: Text(failed ? s.t('retry') : s.t('connect')),
              ),
          ],
        ),
      ],
    );
  }

  Widget _footer() {
    final settings = s.settings;
    final controller = settings.controller;
    return Row(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _onVersionTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(s.t('version', {'v': appVersion}), style: Txt.small),
          ),
        ),
        const Spacer(),
        Icon(controller.icon, size: 15, color: Palette.muted),
        const SizedBox(width: 6),
        Text(
          '${controller.label}  ·  ${settings.chosenController == null ? s.t('controller_detected') : 'manual'}',
          style: Txt.small,
        ),
      ],
    );
  }
}

enum _Step { done, busy, waiting, warn, failed }

/// One line of the connection: Wi-Fi, the robot answering, the session.
class _StepRow extends StatelessWidget {
  const _StepRow({required this.state, required this.text});

  final _Step state;
  final String text;

  @override
  Widget build(BuildContext context) {
    final (Widget mark, Color color) = switch (state) {
      _Step.done => (const Icon(Icons.check_rounded, size: 16, color: Palette.ok), Palette.text),
      _Step.busy => (
        const SizedBox.square(
          dimension: 13,
          child: CircularProgressIndicator(strokeWidth: 1.8, color: Palette.text),
        ),
        Palette.text,
      ),
      _Step.waiting => (
        const Icon(Icons.radio_button_unchecked_rounded, size: 14, color: Palette.muted),
        Palette.muted,
      ),
      _Step.warn => (
        const Icon(Icons.remove_rounded, size: 16, color: Palette.caution),
        Palette.muted,
      ),
      _Step.failed => (
        const Icon(Icons.close_rounded, size: 16, color: Palette.stop),
        Palette.text,
      ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(width: 18, child: Center(child: mark)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Txt.body.copyWith(color: color),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
