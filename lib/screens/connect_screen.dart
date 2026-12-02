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

  /// Probes every robot's address; off the robots' networks (a hotspot) the whole network too.
  void _startScan() => s.discovery.start(
    port: s.settings.port,
    directHosts: [for (final robot in robots) s.settings.hostOf(robot)],
    sweep: robotsOnNetwork(_local, s.settings.hostOf).isEmpty
        ? {for (final a in _local) subnetOf(a)}.whereType<String>().toList()
        : const [],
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
    final networkChanged = local.join() != _local.join();
    setState(() {
      _local = local;
      _robot = robot;
    });
    if (networkChanged && _target == null && !s.client.isLive) _startScan();
    if (thenConnect && _auto && _target == null && !s.client.isLive && _reachable(robot, local)) {
      _connect();
    }
  }

  /// Worth trying by itself: the robot answers discovery, or its address is on this network
  /// (off it, wait for the robot to answer from wherever it is instead of a sure timeout).
  bool _reachable(RobotProfile robot, List<String> local) {
    final (host, beacon) = _whereIs(robot);
    if (beacon != null || host == '127.0.0.1') return true;
    final subnet = subnetOf(host);
    return local.any((a) => subnetOf(a) == subnet);
  }

  void _onDiscovery() {
    // the robot answering may settle which of several on this network it is
    if (_target != null || s.client.isLive) return;
    unawaited(_resolve(thenConnect: _auto && s.client.status == LinkStatus.idle));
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
    final client = s.client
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
                transitionsBuilder: (context, animation, secondary, child) =>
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
          builder: (context, _) => Padding(
            padding: const EdgeInsets.fromLTRB(32, 16, 32, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(flex: 11, child: _picture()),
                      const SizedBox(width: 36),
                      // on a short screen the column shrinks as a whole instead of overflowing
                      Expanded(
                        flex: 10,
                        child: LayoutBuilder(
                          builder: (context, box) => FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: SizedBox(width: box.maxWidth, child: _details()),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Palette.line),
                _footer(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: [
        Image.asset('assets/images/logo.png', width: 24, height: 24),
        const SizedBox(width: 10),
        Text('PASHUPATI', style: Txt.title.copyWith(fontSize: 14, letterSpacing: 3)),
        const SizedBox(width: 10),
        Container(width: 1, height: 14, color: Palette.line),
        const SizedBox(width: 10),
        Text(s.t('app_role'), style: Txt.small),
        const Spacer(),
        _Chip(
          icon: _local.isEmpty ? Icons.wifi_off_rounded : Icons.wifi_rounded,
          text: _local.isEmpty ? s.t('no_network') : _local.first,
          color: _local.isEmpty ? Palette.caution : Palette.muted,
        ),
      ],
    );
  }

  /// The robot standing on a soft floor shadow.
  Widget _picture() {
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        return Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              bottom: box.maxHeight * 0.15,
              left: width * 0.15,
              right: width * 0.15,
              height: 22,
              child: const FloorShadow(),
            ),
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.fromLTRB(8, box.maxHeight * 0.12, 8, box.maxHeight * 0.18),
                child: RobotArt(robot: _robot),
              ),
            ),
          ],
        );
      },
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

    final (linkState, linkText) = connecting
        ? (_Step.busy, s.t('connecting_to', {'robot': _robot.name}))
        : switch (status) {
            LinkStatus.denied => (_Step.failed, s.t('denied')),
            LinkStatus.busy => (
              _Step.failed,
              client.statusDetail.isEmpty ? s.t('busy') : '${s.t('busy')}: ${client.statusDetail}',
            ),
            LinkStatus.unreachable => (
              _Step.failed,
              _auto ? s.t('unreachable_retrying') : s.t('unreachable'),
            ),
            _ => (_Step.waiting, s.t('not_connected')),
          };
    final steps = [
      (
        onNetwork ? _Step.done : _Step.warn,
        onNetwork
            ? s.t('step_wifi_ok')
            : s.t(_local.isEmpty ? 'step_wifi_none' : 'step_wifi_other'),
      ),
      (
        beacon != null ? _Step.done : (connecting ? _Step.busy : _Step.waiting),
        beacon == null
            ? s.t('step_robot_wait')
            : [
                s.t('step_robot_ok'),
                if (battery != null) '${battery.round()}%',
                if (inUseBy.isNotEmpty) s.t('in_use_by', {'who': inUseBy}),
              ].join('  ·  '),
      ),
      (linkState, linkText),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _robot.maker.toUpperCase(),
          style: Txt.small.copyWith(
            letterSpacing: 2,
            fontWeight: FontWeight.w700,
            color: Palette.auto,
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(_robot.name, style: Txt.display.copyWith(fontSize: 40, letterSpacing: 0.4)),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text(host, style: Txt.figure.copyWith(fontSize: 13, color: Palette.muted)),
            const SizedBox(width: 10),
            _Chip(
              text: settings.chosenRobot == null ? s.t('robot_from_wifi') : s.t('robot_set'),
              color: Palette.muted,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Palette.panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Palette.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 2,
                child: connecting
                    ? const LinearProgressIndicator(
                        minHeight: 2,
                        color: Palette.auto,
                        backgroundColor: Colors.transparent,
                      )
                    : null,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Column(
                  children: [
                    for (final (i, (state, text)) in steps.indexed)
                      _StepRow(state: state, text: text, last: i == steps.length - 1),
                  ],
                ),
              ),
              if (status == LinkStatus.denied && !connecting)
                Padding(
                  padding: const EdgeInsets.fromLTRB(46, 0, 14, 12),
                  child: Text(s.t('denied_hint'), style: Txt.small),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          height: 46,
          child: connecting
              ? OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    side: const BorderSide(color: Palette.line),
                    foregroundColor: Palette.text,
                  ),
                  onPressed: _cancel,
                  child: Text(s.t('cancel'), style: Txt.label.copyWith(fontSize: 15)),
                )
              : FilledButton(
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: _connect,
                  child: Text(
                    failed ? s.t('retry') : s.t('connect'),
                    style: Txt.label.copyWith(fontSize: 15, color: const Color(0xFF221303)),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _footer() {
    final settings = s.settings;
    final controller = settings.controller;
    return SizedBox(
      height: 34,
      child: Row(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _onVersionTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(s.t('version', {'v': appVersion}), style: Txt.small),
            ),
          ),
          const Spacer(),
          Icon(controller.icon, size: 14, color: Palette.muted),
          const SizedBox(width: 6),
          Text(controller.label, style: Txt.small.copyWith(color: Palette.text)),
          const SizedBox(width: 6),
          Text(
            settings.chosenController == null ? s.t('controller_detected') : 'manual',
            style: Txt.small,
          ),
        ],
      ),
    );
  }
}

/// A small rounded label.
class _Chip extends StatelessWidget {
  const _Chip({required this.text, required this.color, this.icon});

  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Palette.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 5)],
          Text(text, style: Txt.figure.copyWith(fontSize: 11.5, color: color)),
        ],
      ),
    );
  }
}

enum _Step { done, busy, waiting, warn, failed }

/// One step of the connection on a thin timeline: Wi-Fi, the robot answering, the session.
class _StepRow extends StatelessWidget {
  const _StepRow({required this.state, required this.text, this.last = false});

  final _Step state;
  final String text;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final (Widget mark, Color color) = switch (state) {
      _Step.done => (_dot(Palette.ok, Icons.check_rounded), Palette.text),
      _Step.busy => (
        const SizedBox.square(
          dimension: 18,
          child: Padding(
            padding: EdgeInsets.all(2),
            child: CircularProgressIndicator(strokeWidth: 1.8, color: Palette.auto),
          ),
        ),
        Palette.text,
      ),
      _Step.waiting => (_ring(), Palette.muted),
      _Step.warn => (_dot(Palette.caution, Icons.priority_high_rounded), Palette.muted),
      _Step.failed => (_dot(Palette.stop, Icons.close_rounded), Palette.text),
    };
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 20,
            child: Column(
              children: [
                const SizedBox(height: 7),
                mark,
                if (!last)
                  Expanded(
                    child: Container(
                      width: 1,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      color: Palette.line,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: 7, bottom: last ? 3 : 11),
              child: Text(
                text,
                style: Txt.body.copyWith(color: color),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _dot(Color color, IconData icon) => Container(
    width: 18,
    height: 18,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.16)),
    child: Icon(icon, size: 12, color: color),
  );

  static Widget _ring() => Container(
    width: 18,
    height: 18,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: Palette.muted.withValues(alpha: 0.6), width: 1.4),
    ),
  );
}
