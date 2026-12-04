import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../net/robot_finder.dart';
import '../net/teleop_client.dart';
import '../protocol/messages.dart';
import '../robots/robots.dart';
import '../theme/theme.dart';
import '../widgets/pin_pad.dart';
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
            const Positioned.fill(child: CustomPaint(painter: _Backdrop())),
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
        _Pill(
          icon: _local.isEmpty ? Icons.wifi_off_rounded : Icons.wifi_rounded,
          text: _local.isEmpty ? s.t('no_network') : _local.first,
          color: _local.isEmpty ? Palette.caution : Palette.muted,
        ),
        const SizedBox(width: 8),
        _Pill(icon: controller.icon, text: controller.label, color: Palette.muted),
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
                  painter: _Stage(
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

    final wifi = onNetwork ? _Step.done : _Step.warn;
    final robot = beacon != null ? _Step.done : (connecting ? _Step.busy : _Step.waiting);
    final link = connecting ? _Step.busy : (failed ? _Step.failed : _Step.waiting);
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
            _Fact(icon: Icons.lan_outlined, text: host),
            if (battery != null) _BatteryFact(percent: battery),
            if (inUseBy.isNotEmpty)
              _Fact(
                icon: Icons.person_rounded,
                text: s.t('in_use_by', {'who': inUseBy}),
                color: Palette.caution,
              ),
            _Fact(
              icon: settings.chosenRobot == null
                  ? Icons.wifi_find_rounded
                  : Icons.push_pin_outlined,
              text: settings.chosenRobot == null ? s.t('robot_from_wifi') : s.t('robot_set'),
            ),
          ],
        ),
        const SizedBox(height: 22),
        _Stepper(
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
        _ConnectButton(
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

/// A faint grid that fades away from a soft light where the robot stands.
class _Backdrop extends CustomPainter {
  const _Backdrop();

  @override
  void paint(Canvas canvas, Size size) {
    final light = Offset(size.width * 0.3, size.height * 0.5);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          colors: const [Color(0xFF14232A), Palette.night],
          stops: const [0, 1],
        ).createShader(Rect.fromCircle(center: light, radius: size.width * 0.45)),
    );
  }

  @override
  bool shouldRepaint(_Backdrop oldDelegate) => false;
}

/// A quiet rounded label in the header.
class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.text, required this.color});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0x0DFFFFFF),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(text, style: Txt.figure.copyWith(fontSize: 12, color: color)),
        ],
      ),
    );
  }
}

/// A fact under the robot's name: its address, battery, who drives it.
class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.text, this.color = Palette.text});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 5, 11, 5),
      decoration: BoxDecoration(
        color: const Color(0x12FFFFFF),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x14FFFFFF)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color.withValues(alpha: 0.75)),
          const SizedBox(width: 6),
          Text(text, style: Txt.figure.copyWith(fontSize: 13, color: color)),
        ],
      ),
    );
  }
}

/// The robot's battery as a little gauge and its percentage.
class _BatteryFact extends StatelessWidget {
  const _BatteryFact({required this.percent});

  final double percent;

  @override
  Widget build(BuildContext context) {
    final color = percent < 20 ? Palette.stop : (percent < 35 ? Palette.caution : Palette.ok);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 5, 11, 5),
      decoration: BoxDecoration(
        color: const Color(0x12FFFFFF),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x14FFFFFF)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 22,
            height: 10,
            padding: const EdgeInsets.all(1.5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: Palette.muted, width: 1.2),
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: (percent / 100).clamp(0.05, 1.0),
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(1.5)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 7),
          Text('${percent.round()}%', style: Txt.figure.copyWith(fontSize: 13)),
        ],
      ),
    );
  }
}

/// A floor in perspective under the robot, lit around it, and sonar rings going out from where
/// it stands.
class _Stage extends CustomPainter {
  _Stage({required this.phase, required this.floor, required this.accent});

  /// 0..1 through the loop.
  final double phase;

  /// Where the floor meets the robot's feet.
  final double floor;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, floor);
    // light on the floor
    canvas.drawOval(
      Rect.fromCenter(center: center, width: size.width * 1.1, height: size.height * 0.5),
      Paint()
        ..shader =
            RadialGradient(
              colors: [accent.withValues(alpha: 0.16), accent.withValues(alpha: 0)],
            ).createShader(
              Rect.fromCenter(center: center, width: size.width * 1.1, height: size.height * 0.5),
            ),
    );
    // the floor's lines: towards a vanishing point above, and across, closer together far off
    final horizon = floor - size.height * 0.42;
    final vanish = Offset(size.width / 2, horizon);
    final line = Paint()..strokeWidth = 1;
    for (var i = -6; i <= 6; i++) {
      final foot = Offset(size.width / 2 + i * size.width * 0.16, size.height + 20);
      line.shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [accent.withValues(alpha: 0.12), accent.withValues(alpha: 0)],
      ).createShader(Rect.fromPoints(vanish, foot));
      canvas.drawLine(foot, Offset.lerp(foot, vanish, 0.55)!, line);
    }
    for (var k = 0; k < 7; k++) {
      final f = math.pow(0.72, k).toDouble();
      final y = horizon + (size.height + 20 - horizon) * (0.45 + 0.55 * f);
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()
          ..color = accent.withValues(alpha: 0.07 * f + 0.01)
          ..strokeWidth = 1,
      );
    }
    // sonar rings going out from the robot's feet
    for (var r = 0; r < 3; r++) {
      final p = (phase + r / 3) % 1;
      final w = size.width * (0.3 + 0.8 * p);
      canvas.drawOval(
        Rect.fromCenter(center: center, width: w, height: w * 0.22),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = accent.withValues(alpha: 0.45 * (1 - p)),
      );
    }
  }

  @override
  bool shouldRepaint(_Stage old) =>
      old.phase != phase || old.floor != floor || old.accent != accent;
}

enum _Step { done, busy, waiting, warn, failed }

/// Wi-Fi, robot, connection as three nodes on a line that fills as each is reached.
class _Stepper extends StatelessWidget {
  const _Stepper({required this.steps});

  final List<(_Step, String)> steps;

  static Color _color(_Step step) => switch (step) {
    _Step.done => Palette.ok,
    _Step.busy => Palette.auto,
    _Step.warn => Palette.caution,
    _Step.failed => Palette.stop,
    _Step.waiting => const Color(0xFF3A4A52),
  };

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final (i, (step, label)) in steps.indexed) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(1),
                  gradient: LinearGradient(colors: [_color(steps[i - 1].$1), _color(step)]),
                ),
              ),
            ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _node(step),
              const SizedBox(height: 6),
              Text(
                label,
                style: Txt.label.copyWith(
                  fontSize: 12.5,
                  color: step == _Step.waiting ? Palette.muted : Palette.text,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _node(_Step step) {
    final color = _color(step);
    final icon = switch (step) {
      _Step.done => Icons.check_rounded,
      _Step.warn => Icons.priority_high_rounded,
      _Step.failed => Icons.close_rounded,
      _ => null,
    };
    return SizedBox.square(
      dimension: 24,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: step == _Step.waiting ? Colors.transparent : color.withValues(alpha: 0.18),
              border: Border.all(color: color, width: 1.6),
            ),
          ),
          if (step == _Step.busy)
            const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2, color: Palette.auto),
            ),
          if (icon != null) Icon(icon, size: 14, color: color),
        ],
      ),
    );
  }
}

/// The one button: connect, or cancel with a light sweeping through it while connecting.
class _ConnectButton extends StatefulWidget {
  const _ConnectButton({required this.connecting, required this.label, required this.onPressed});

  final bool connecting;
  final String label;
  final VoidCallback onPressed;

  @override
  State<_ConnectButton> createState() => _ConnectButtonState();
}

class _ConnectButtonState extends State<_ConnectButton> with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didUpdateWidget(_ConnectButton old) {
    super.didUpdateWidget(old);
    _run();
  }

  @override
  void initState() {
    super.initState();
    _run();
  }

  void _run() {
    if (widget.connecting && !_sweep.isAnimating) _sweep.repeat();
    if (!widget.connecting && _sweep.isAnimating) _sweep.stop();
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connecting = widget.connecting;
    final ink = connecting ? Palette.text : const Color(0xFF221303);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(40),
        boxShadow: connecting
            ? const []
            : [
                BoxShadow(
                  color: Palette.remote.withValues(alpha: 0.45),
                  blurRadius: 22,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: Material(
        color: connecting ? const Color(0x14FFFFFF) : Palette.remote,
        shape: StadiumBorder(
          side: BorderSide(color: connecting ? Palette.edge : Colors.transparent),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onPressed,
          child: Stack(
            children: [
              if (connecting)
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _sweep,
                    builder: (context, _) => FractionallySizedBox(
                      alignment: Alignment(-1 + 2 * _sweep.value, 0),
                      widthFactor: 0.4,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0x004FD1C5), Color(0x404FD1C5), Color(0x004FD1C5)],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(26, 12, 22, 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (connecting) ...[
                      SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: ink),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Text(
                      widget.label,
                      style: Txt.label.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: ink,
                      ),
                    ),
                    if (!connecting) ...[
                      const SizedBox(width: 10),
                      Icon(Icons.arrow_forward_rounded, size: 20, color: ink),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
