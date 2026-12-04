import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/services.dart';
import '../../app/version.dart';
import '../../net/robot_finder.dart';
import '../../net/teleop_client.dart';
import '../../protocol/messages.dart';
import '../../robots/robots.dart';
import '../../theme/theme.dart';
import '../../widgets/pin_pad.dart';
import '../../widgets/robot_art.dart';
import '../drive_screen.dart';
import '../settings_screen.dart';
import 'widgets/connect_backdrop.dart';
import 'widgets/connect_button.dart';
import 'widgets/header_pill.dart';
import 'widgets/link_stepper.dart';
import 'widgets/robot_fact.dart';
import 'widgets/robot_stage.dart';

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

class _ConnectScreenState extends State<ConnectScreen> with SingleTickerProviderStateMixin {
  static const _every = Duration(seconds: 3);

  /// The slow loop of the start screen: the robot floating, sonar rings going out under it.
  late final AnimationController _life = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..repeat();

  late bool _auto = widget.autoConnect;
  List<String> _local = const [];
  late RobotProfile _robot = s.settings.chosenRobot ?? s.settings.robot;
  String? _target;
  Timer? _timer;
  int _versionTaps = 0;
  DateTime _firstTap = DateTime.fromMillisecondsSinceEpoch(0);

  Services get s => widget.services;

  /// The drive screen is open over this one.
  bool _driving = false;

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
    _life.dispose();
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
    // the drive screen let the robot go itself (the app in the background, leaving): not behind it
    if (_driving && status == LinkStatus.idle) return;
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
        // connected again under the drive screen (after busy or unreachable): it is already there
        if (_driving) return;
        _driving = true;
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
              _driving = false;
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
    unawaited(_openAdmin());
  }

  /// The admin settings, behind the PIN.
  Future<void> _openAdmin() async {
    final ok = await askPin(
      context,
      pin: s.settings.adminPin,
      title: s.t('pin_title'),
      wrong: s.t('pin_wrong'),
    );
    if (!ok || !mounted) return;
    if (_target != null) _cancel();
    s.discovery.stop();
    await Navigator.of(context)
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
      body: ListenableBuilder(
        listenable: Listenable.merge([s.discovery, s.client, s.settings]),
        builder: (context, _) => Stack(
          children: [
            // a soft light on the robot, and a faint grid fading out around it
            const Positioned.fill(child: CustomPaint(painter: ConnectBackdrop())),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 14, 28, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _header(),
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(flex: 12, child: _picture()),
                          const SizedBox(width: 20),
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
                    _footer(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final controller = s.settings.controller;
    return Row(
      children: [
        Image.asset('assets/images/logo.png', width: 26, height: 26),
        const SizedBox(width: 10),
        Text('PASHUPATI', style: Txt.title.copyWith(fontSize: 14, letterSpacing: 3.2)),
        const Spacer(),
        HeaderPill(
          icon: _local.isEmpty ? Icons.wifi_off_rounded : Icons.wifi_rounded,
          text: _local.isEmpty ? s.t('no_network') : _local.first,
          color: _local.isEmpty ? Palette.caution : Palette.muted,
        ),
        const SizedBox(width: 8),
        HeaderPill(icon: controller.icon, text: controller.label, color: Palette.muted),
      ],
    );
  }

  /// The robot floating over a perspective floor, sonar rings going out from under it.
  Widget _picture() {
    final still = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, box) => AnimatedBuilder(
        animation: _life,
        builder: (context, child) {
          final t = still ? 0.0 : _life.value;
          final lift = math.sin(t * 2 * math.pi) * 5;
          return Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: RobotStage(
                    phase: t,
                    floor: box.maxHeight * 0.8,
                    accent: s.client.status == LinkStatus.connecting || _target != null
                        ? Palette.remote
                        : Palette.auto,
                  ),
                ),
              ),
              Positioned(
                bottom: box.maxHeight * 0.17,
                left: box.maxWidth * (0.16 + lift.abs() * 0.004),
                right: box.maxWidth * (0.16 + lift.abs() * 0.004),
                height: 18,
                child: Opacity(opacity: 0.9 - lift.abs() * 0.04, child: const FloorShadow()),
              ),
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    box.maxWidth * 0.04,
                    box.maxHeight * 0.08 - lift,
                    box.maxWidth * 0.04,
                    box.maxHeight * 0.18 + lift,
                  ),
                  child: child,
                ),
              ),
            ],
          );
        },
        child: RobotArt(robot: _robot),
      ),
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

    final wifi = onNetwork ? LinkStep.done : LinkStep.warn;
    final robot = beacon != null ? LinkStep.done : (connecting ? LinkStep.busy : LinkStep.waiting);
    final link = connecting ? LinkStep.busy : (failed ? LinkStep.failed : LinkStep.waiting);
    final message = connecting
        ? s.t('connecting_to', {'robot': _robot.name})
        : switch (status) {
            LinkStatus.denied => '${s.t('denied')}. ${s.t('denied_hint')}',
            LinkStatus.busy =>
              client.statusDetail.isEmpty ? s.t('busy') : '${s.t('busy')}: ${client.statusDetail}',
            LinkStatus.unreachable => _auto ? s.t('unreachable_retrying') : s.t('unreachable'),
            _ =>
              !onNetwork
                  ? s.t(_local.isEmpty ? 'step_wifi_none' : 'step_wifi_other')
                  : (beacon == null ? s.t('step_robot_wait') : s.t('ready_to_connect')),
          };
    final messageColor = failed ? Palette.stop : (onNetwork ? Palette.muted : Palette.caution);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: Palette.auto.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Palette.auto.withValues(alpha: 0.35)),
          ),
          child: Text(
            _robot.maker.toUpperCase(),
            style: Txt.micro.copyWith(fontSize: 10.5, color: Palette.auto, letterSpacing: 2),
          ),
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (rect) => const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Colors.white, Color(0xFFBFEFEA)],
            ).createShader(rect),
            child: Text(
              _robot.name,
              style: Txt.display.copyWith(fontSize: 48, letterSpacing: 0.2, height: 1),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            RobotFact(icon: Icons.lan_outlined, text: host),
            if (battery != null) BatteryFact(percent: battery),
            if (inUseBy.isNotEmpty)
              RobotFact(
                icon: Icons.person_rounded,
                text: s.t('in_use_by', {'who': inUseBy}),
                color: Palette.caution,
              ),
            RobotFact(
              icon: settings.chosenRobot == null
                  ? Icons.wifi_find_rounded
                  : Icons.push_pin_outlined,
              text: settings.chosenRobot == null ? s.t('robot_from_wifi') : s.t('robot_set'),
            ),
          ],
        ),
        const SizedBox(height: 22),
        LinkStepper(
          steps: [(wifi, s.t('step_wifi')), (robot, s.t('step_robot')), (link, s.t('step_link'))],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 34,
          child: Text(
            message,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Txt.body.copyWith(color: messageColor, fontSize: 14),
          ),
        ),
        const SizedBox(height: 10),
        ConnectButton(
          connecting: connecting,
          label: connecting ? s.t('cancel') : (failed ? s.t('retry') : s.t('connect')),
          onPressed: connecting ? _cancel : _connect,
        ),
      ],
    );
  }

  Widget _footer() {
    return Row(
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
        Text(
          s.settings.chosenController == null ? s.t('controller_detected') : 'manual',
          style: Txt.small.copyWith(color: Palette.muted.withValues(alpha: 0.6)),
        ),
      ],
    );
  }
}
