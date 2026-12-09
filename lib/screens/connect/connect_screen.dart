import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../net/robot_finder.dart';
import '../../net/teleop_client.dart';
import '../../protocol/messages.dart';
import '../../robots/robots.dart';
import '../../theme/theme.dart';
import '../../widgets/build_probe.dart';
import '../../widgets/pin_pad.dart';
import '../../widgets/select.dart';
import '../drive/drive_controller.dart';
import '../drive/drive_screen.dart';
import '../settings/settings_screen.dart';
import 'widgets/connect_backdrop.dart';
import 'widgets/connect_footer.dart';
import 'widgets/connect_header.dart';
import 'widgets/robot_details.dart';
import 'widgets/robot_picture.dart';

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

  /// What the page shows of the link: its status and the robot's words with it. Not the robot's
  /// every state: under the drive screen this page is still built, ten times a second it was.
  late final Selected<(LinkStatus, String)> _link;

  @override
  void initState() {
    super.initState();
    _link = Selected(s.client, () => (s.client.status, s.client.statusDetail));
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
    _link.dispose();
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
    // no JPEG frames in the hello: the robot's welcome says whether WebRTC carries the camera, and
    // the streams are asked for then (_onClient); the map's layers as this robot's map shows them
    final (lidar, map, field) = DriveController.layerWishes(s);
    final client = s.client
      ..handheldName = settings.handheldName
      ..setStreams(camera: false, lidar: lidar, map: map, field: field, fps: settings.cameraFps);
    setState(() {
      _auto = true;
      _target = host;
    });
    client.connect(
      host: host,
      port: settings.port,
      token: settings.token,
      key: settings.key, // as typed: a text that is no key is refused, never taken as "no key"
    );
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
        // the streams for this robot's welcome at once (a robot without WebRTC: its JPEG frames),
        // not after the drive screen's first frame
        DriveController.syncStreamsOf(s);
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
        listenable: Listenable.merge([s.discovery, _link, s.settings]),
        builder: (context, _) => _page(),
      ),
    );
  }

  /// The page: the robot, its details and how far the link is.
  Widget _page() {
    BuildProbe.hit('connect.page');
    return Stack(
      children: [
        // a soft light on the robot, and a faint grid fading out around it
        const Positioned.fill(child: CustomPaint(painter: ConnectBackdrop())),
        SafeArea(
          child: Padding(
            // the footer's version is a finger high itself
            padding: const EdgeInsets.fromLTRB(28, 14, 28, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConnectHeader(services: s, local: _local),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        flex: 11,
                        child: RobotPicture(
                          life: _life,
                          robot: _robot,
                          searching: s.client.status == LinkStatus.connecting || _target != null,
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        flex: 11,
                        // a short screen takes the compact details; smaller still only where
                        // even they do not fit
                        child: LayoutBuilder(
                          builder: (context, box) => FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: SizedBox(
                              width: box.maxWidth,
                              child: _details(short: box.maxHeight < 360),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                ConnectFooter(services: s, onVersionTap: _onVersionTap),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _details({required bool short}) {
    final (host, beacon) = _whereIs(_robot);
    return RobotDetails(
      short: short,
      services: s,
      robot: _robot,
      host: host,
      beacon: beacon,
      local: _local,
      connecting: _target != null,
      auto: _auto,
      onConnect: _connect,
      onCancel: _cancel,
    );
  }
}
