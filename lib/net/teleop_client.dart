import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

import '../protocol/messages.dart';
import '../protocol/streams.dart';
import '../protocol/v2/key.dart';
import 'joy_stats.dart';
import 'link_timing.dart';
import 'steady_clock.dart';
import 'stop_press.dart';
import 'wire.dart';
import 'wire_v1.dart';
import 'wire_v2.dart';

export 'stop_press.dart' show StopPress, StopSource;

enum LinkStatus {
  /// Not connected and not trying.
  idle,

  /// Sending `hello` until the robot answers.
  connecting,

  /// Session up, telemetry arriving.
  connected,

  /// Was connected, telemetry stopped; reconnecting on its own.
  lost,

  /// The robot rejected the token, or the key of protocol v2.
  denied,

  /// Another handheld is driving.
  busy,

  /// No answer, or the address cannot be reached.
  unreachable,
}

class CommandResult {
  const CommandResult(this.ok, this.message, [this.data, this.fromRobot = false])
    : cancelled = false;

  /// Dropped here before the robot answered: a STOP pressed while an `estop_release` waits for
  /// its answer drops the release ([TeleopClient.estop]).
  const CommandResult.cancelled()
    : ok = false,
      message = 'cancelled by STOP',
      data = null,
      fromRobot = false,
      cancelled = true;

  final bool ok;
  final String message;
  final Object? data;

  /// The robot sent this answer; false for one made here (timeout, not connected, reset).
  final bool fromRobot;

  /// Dropped before the robot answered ([CommandResult.cancelled]): nothing to tell the operator,
  /// what dropped it says what happened.
  final bool cancelled;
}

/// Runs a command from the UI: tracks it as busy and reports the result (quiet: failures only).
/// [timeout]: how long to wait for the answer, for a command the robot answers late without
/// saying `pending` first (`record_tag`); null: the client's own.
typedef RunCommand = Future<CommandResult> Function(
  String name, {
  Map<String, Object?> args,
  String? label,
  bool quiet,
  Duration? timeout,
});

class _Pending {
  _Pending(this.id, this.name, this.args, this.started, [this.timeout]);

  final int id;
  final String name;
  final Map<String, Object?> args;

  /// How long it waits for its answer from the first send, answered `pending` or not; null: the
  /// client's own timeouts.
  final Duration? timeout;
  final completer = Completer<CommandResult>();
  final DateTime started;

  /// The first send, then each resend of the tick (the copies of a STOP leave it alone).
  DateTime lastSent = DateTime.fromMillisecondsSinceEpoch(0);

  /// The robot answered `ok: null`: it is running the command.
  bool accepted = false;

  /// The STOP press an `estop` goes for.
  StopPress? press;
}

/// UDP client of one robot: session, telemetry, commands, joystick and streams.
///
/// It speaks in the messages of wire.dart; a [Wire] puts them on the network: protocol v1, or
/// v2 (sealed, docs/protocol-v2.md) when [connect] is given a key.
class TeleopClient extends ChangeNotifier {
  /// [now]: the clock of every timing rule of the link; tests give a fake one. By default a
  /// [SteadyClock]: a step of the wall clock stalls no STOP resend, keepalive, ping or timeout.
  TeleopClient({this._now = _steadyNow});

  final DateTime Function() _now;

  /// The clock of every client that was given none, started at its first reading. A test swaps
  /// it for one on its own time, to drive a client through this default.
  @visibleForTesting
  static SteadyClock debugSteady = SteadyClock();
  static DateTime _steadyNow() => debugSteady.now();

  static const _helloConnecting = Duration(milliseconds: 300);
  static const _helloLost = Duration(seconds: 1);
  static const _connectTimeout = Duration(seconds: 6);
  static const _stateTimeout = Duration(milliseconds: 1500);

  /// No answer at all; once the robot answered `pending`, slow actions get [_runTimeout].
  static const _commandTimeout = Duration(seconds: 8);
  static const _runTimeout = Duration(seconds: 90);

  RawDatagramSocket? _socket;
  InternetAddress? _address;
  String _host = '';
  int _port = 9870;
  String _token = '';
  String _key = '';
  Wire? _wire;
  String handheldName = 'handheld';
  Timer? _timer;
  final _reassembler = Reassembler();
  final _pending = <int, _Pending>{};
  int _nextId = Random().nextInt(1 << 30) + 1;
  int _attempt = 0;
  Future<RawDatagramSocket>? _binding;

  DateTime _connectStarted = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastHello = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastPing = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastState = DateTime.fromMillisecondsSinceEpoch(0);
  int _lastSeq = 0;

  /// When the streams were last asked for (a hello or a stream selection), and when the last
  /// camera frame of this session came: the selection goes again while the camera frames it asks
  /// for stay away ([StreamsAgain]).
  DateTime _lastStreams = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _lastCameraFrame;

  LinkStatus status = LinkStatus.idle;

  /// Robot message for busy / unreachable; for denied over protocol v2 what was refused
  /// ([Refused.key], [Refused.password] or [Refused.version]).
  String statusDetail = '';
  Welcome? welcome;
  RobotState state = const RobotState();
  String get host => _host;

  /// The token of this session; the robot's WebRTC video takes it too.
  String get token => _token;

  /// The protocol version of this session: 2 (sealed) when it was started with a key, else 1.
  int get protocol => _wire?.version ?? 1;

  /// Round trip in ms (smoothed), null before the first pong.
  double? rttMs;

  /// Share of telemetry messages lost recently, 0..1.
  double loss = 0;

  /// Where the robot has been in this session (map frame), for the map.
  final trail = <Offset>[];

  final cameraFrame = ValueNotifier<Uint8List?>(null);
  final lidarPoints = ValueNotifier<Float32List?>(null);
  final routePoints = ValueNotifier<List<RoutePoint>>(const []);

  /// The map (x, y, z per point in metres, map frame), all of it as its last whole frame brought
  /// it: a frame replaces the one before, an empty one clears it, and a frame that comes
  /// incomplete leaves the one before. Null while there is none, and while it is not wanted.
  final mapPoints = ValueNotifier<Float32List?>(null);

  /// The protective field's last view (robot frame), while it is fresh: null once
  /// [fieldViewFresh] passed without one, and while it is not wanted.
  final fieldView = ValueNotifier<FieldView?>(null);

  /// How long a field view shows: then the state's word counts again ([fieldWord]).
  static const fieldViewFresh = Duration(seconds: 2);

  /// NeuPAN's plan, x, y pairs in the map frame: the poses it drives next. Null while it plans
  /// nothing: an empty frame, none for [_planTimeout], or a robot whose welcome does not offer
  /// NeuPAN. Protocol v2 only.
  final planPoints = ValueNotifier<Float32List?>(null);

  /// The side cameras' last points (robot frame) while fresh: null once [fieldViewFresh] passed
  /// without a frame, and while the layer is not wanted. Protocol v2 only.
  final sideCameraView = ValueNotifier<SideCameraView?>(null);

  /// The side camera layer is wanted: off at the start of every session ([disconnect]).
  bool sideCameraEnabled = false;

  /// The last `body_height` and `side_camera` of this session: not every state carries them.
  double? _bodyHeight;
  SideCameraStatus? _sideCamera;

  /// How high the body stands (m): this state's, else the session's last; null in a v1 session
  /// and before a state said it.
  double? get bodyHeight => protocol == 2 ? state.bodyHeight ?? _bodyHeight : null;

  /// The side cameras' status: this state's, else the session's last; null in a v1 session.
  SideCameraStatus? get sideCamera => protocol == 2 ? state.sideCamera ?? _sideCamera : null;

  /// The features the robot offers (`"available": true`), as its last ok answer to `features` in
  /// this session said them; null before one, and in a v1 session.
  Map<String, Feature>? get features => protocol == 2 ? _features : null;
  Map<String, Feature>? _features;

  /// The robot offers the fast pivot and has it on: the drive screen shows its buttons.
  bool get pivotOn => features?[FeatureKeys.pivot]?.enabled ?? false;

  /// The robot answered `features` with [result] (the drive screen's read, the Fitur tab's): an
  /// ok answer's data is what it uses now.
  void keepFeatures(CommandResult result) {
    if (protocol != 2 || !result.ok || status != LinkStatus.connected) return;
    if (Features.fromJson(result.data) case final answer?) {
      _features = answer.features;
      notifyListeners();
    }
  }

  /// When the last plan frame came: a plan the robot stopped sending (its empty frame lost) goes.
  DateTime? _lastPlan;
  static const _planTimeout = Duration(seconds: 2);

  /// Points in the last lidar scan and scans per second (smoothed).
  int lidarCount = 0;
  double lidarHz = 0;
  DateTime? _lastScan;

  bool cameraEnabled = true;
  bool lidarEnabled = true;

  /// The map and the field view are wanted. They are asked for only from a robot that offers
  /// them ([layers]); a session wants neither until the handheld says so.
  bool mapEnabled = false;
  bool fieldEnabled = false;
  double cameraFps = 8;

  /// The camera the robot streams (the X30's `visible` or `thermal`); empty: its default.
  String cameraName = '';

  /// The WebRTC video plays (or is starting): the robot keeps sending the tags for it.
  bool videoEnabled = false;

  /// The layers the robot at [_layersOf] (`host:port`) offered in its last welcome of this app's
  /// run: the session open to it asks for them before its new welcome says so again.
  List<String>? _layersSeen;
  String _layersOf = '';

  /// The layer keys (`map`, `field`) the last session open or stream selection carried.
  Set<String> _layerKeysSent = const {};

  /// The layers the robot offers ([Layers]): its welcome's `layers`, and before the welcome of a
  /// new session the ones it offered last in this app's run. Null from a robot that names none
  /// (an older bridge: it is asked for exactly the streams it always was) and in a v1 session,
  /// which has no stream for the map or the field view.
  List<String>? get layers {
    if (protocol != 2) return null;
    final welcome = this.welcome;
    return welcome != null ? welcome.layers : _layersSeen;
  }

  /// The protective field's word now: the field view's while one came in the last 2 s (it says
  /// `blind` where the state says `stale` for older apps), else the state's.
  String? get fieldWord => fieldView.value?.state ?? state.field;

  double _vx = 0, _vy = 0, _wz = 0;

  /// The pan-tilt-zoom camera's speeds (-1..1), sent while not all zero, and once zero after.
  double _pan = 0, _tilt = 0, _zoom = 0;
  bool _ptzMoving = false;
  DateTime _lastJoy = DateTime.fromMillisecondsSinceEpoch(0);

  /// The joystick's cadence for the timing log, every 10 s.
  final _joyStats = JoyStats();

  /// The robot answered `set_mode remote` and has not sent its state since: the sticks drive at
  /// once instead of waiting for the state that says REMOTE.
  bool _remoteAnswered = false;

  /// The robot takes the joystick now: it says REMOTE, or it just answered `set_mode remote`;
  /// never while stopped or while the robot's own docking program has it.
  bool get _driving => (state.remote || _remoteAnswered) && !state.estop && !state.dockLocked;

  bool get isLive => status == LinkStatus.connected || status == LinkStatus.lost;

  /// Signal strength 0..3 from latency and loss, for the link indicator.
  int get signal {
    if (status != LinkStatus.connected) return 0;
    final rtt = rttMs ?? 999;
    var bars = rtt < 60 ? 3 : (rtt < 150 ? 2 : 1);
    if (loss > 0.2) bars = min(bars, 1);
    return bars;
  }

  /// Starts a session with the robot at host:port (IP address or name).
  ///
  /// [key]: the key of protocol v2 as text (64 hex digits). With one the session is sealed and
  /// never falls back to v1; a text that is no key is refused here. Empty: protocol v1.
  ///
  /// Connecting to another robot than the one of the last STOP press ends that press's banner
  /// ([unconfirmedStop]); the same robot again keeps it.
  Future<void> connect({
    required String host,
    required int port,
    required String token,
    String key = '',
  }) async {
    disconnect();
    _pressesFor('$host:$port');
    // what another robot offered says nothing of this one
    if (_layersOf != '$host:$port') _layersSeen = null;
    final attempt = ++_attempt;
    _host = host;
    _port = port;
    _token = token;
    _key = key;
    final wire = _wireFor(token, key);
    if (wire == null) {
      _setStatus(LinkStatus.denied, detail: Refused.key);
      return;
    }
    _wire = wire;
    _setStatus(LinkStatus.connecting);
    try {
      final address = await _resolve(host);
      // a robot in memory (tests) needs no socket
      final socket = debugTransmit == null ? await (_binding ??= _bind()) : null;
      if (attempt != _attempt || status != LinkStatus.connecting) return; // superseded
      _address = address;
      _socket = socket;
    } on SocketException catch (error) {
      if (attempt == _attempt) _setStatus(LinkStatus.unreachable, detail: error.message);
      return;
    }
    _connectStarted = _now();
    _lastHello = DateTime.fromMillisecondsSinceEpoch(0);
    _timer?.cancel();
    _timer = Timer.periodic(Due.tick, _onTick);
  }

  Future<RawDatagramSocket> _bind() async {
    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _growReceiveBuffer(socket);
      _markVoice(socket);
      socket.listen(_onSocketEvent, onError: (Object _) {});
      return socket;
    } on SocketException {
      _binding = null; // try again on the next connect
      rethrow;
    }
  }

  /// Room for a whole camera frame, which arrives as one burst of datagrams (the default buffer
  /// overflows and one lost datagram loses the frame).
  static void _growReceiveBuffer(RawDatagramSocket socket) {
    final int soRcvbuf;
    if (Platform.isAndroid || Platform.isLinux) {
      soRcvbuf = 8; // SO_RCVBUF on Linux and Android
    } else if (Platform.isMacOS || Platform.isIOS) {
      soRcvbuf = 0x1002; // SO_RCVBUF on Darwin
    } else {
      return;
    }
    try {
      socket.setRawOption(RawSocketOption.fromInt(RawSocketOption.levelSocket, soRcvbuf, 2 << 20));
    } on Exception {
      // keep the system default
    }
  }

  /// DSCP EF (0xB8 in the TOS byte): Wi-Fi puts the datagrams in its voice queue (WMM), ahead of
  /// the video and of everything else on the air.
  static void _markVoice(RawDatagramSocket socket) {
    final int ipTos;
    if (Platform.isAndroid || Platform.isLinux) {
      ipTos = 1; // IP_TOS on Linux and Android
    } else if (Platform.isMacOS || Platform.isIOS) {
      ipTos = 3; // IP_TOS on Darwin
    } else {
      return;
    }
    try {
      socket.setRawOption(RawSocketOption.fromInt(RawSocketOption.levelIPv4, ipTos, 0xB8));
    } on Exception {
      // best effort: the datagrams go out unmarked
    }
  }

  /// The wire of a session: v1 without a key, v2 with one; null when [key] is no key.
  Wire? _wireFor(String token, String key) {
    if (key.trim().isEmpty) return WireV1(token: token, transmit: _transmit, deliver: _onMessage);
    final bytes = parseTeleopKey(key);
    if (bytes == null) return null;
    return WireV2(key: bytes, password: token, transmit: _transmit, deliver: _onMessage);
  }

  /// Retries the last robot after denied / busy / unreachable.
  Future<void> retry() => connect(host: _host, port: _port, token: _token, key: _key);

  /// Leaves the session; the robot zeroes the remote velocity at once.
  void disconnect() {
    if (isLive) {
      _sendJoy(_now(), zero: true);
      _send(const Bye());
    }
    _joyStats.reset();
    _wire = null;
    _attempt++;
    _timer?.cancel();
    _timer = null;
    _cancelStopCopies();
    _cancelTrailingJoy();
    _failPending('disconnected');
    _estopWanted = false;
    _zeroUntilRest = false;
    _remoteAnswered = false;
    _reassembler.reset();
    _vx = _vy = _wz = 0;
    _pan = _tilt = _zoom = 0;
    _ptzMoving = false;
    welcome = null;
    state = const RobotState();
    rttMs = null;
    loss = 0;
    trail.clear();
    cameraFrame.value = null;
    lidarPoints.value = null;
    lidarCount = 0;
    lidarHz = 0;
    _lastScan = null;
    _lastCameraFrame = null;
    routePoints.value = const [];
    mapPoints.value = null;
    fieldView.value = null;
    planPoints.value = null;
    _lastPlan = null;
    sideCameraView.value = null;
    sideCameraEnabled = false;
    _bodyHeight = null;
    _sideCamera = null;
    _features = null;
    _address = null; // late datagrams of this robot are ignored from now on
    _setStatus(LinkStatus.idle);
  }

  @override
  void dispose() {
    disconnect();
    // they outlive a session: the banner stays across reconnects, a press settles 2 s after it
    _bannerTimer?.cancel();
    for (final timer in _settling.values) {
      timer.cancel();
    }
    _socket?.close();
    cameraFrame.dispose();
    lidarPoints.dispose();
    routePoints.dispose();
    mapPoints.dispose();
    fieldView.dispose();
    planPoints.dispose();
    sideCameraView.dispose();
    super.dispose();
  }

  /// STOP was pressed and the robot has not yet reported the stop.
  bool _estopWanted = false;
  static const _reset = 'connection reset';

  /// After a STOP (wanted or held by the robot) the sticks send zero until they rest once.
  bool _zeroUntilRest = false;

  /// Joystick velocity in m/s and rad/s; sent when it changes, from the caller's own event, and
  /// every 20 ms anyway while the robot is in REMOTE mode.
  ///
  /// A change goes at once when the last joystick went 10 ms ago or more, else when the 10 ms end,
  /// with the sticks of then ([JoyLimit]); zero goes at once.
  ///
  /// While a STOP is wanted or held, and after it until the sticks rest once, only zero is kept:
  /// a stick still pushed when the stop is released does not drive the robot. The same while the
  /// robot's own docking program has it ([RobotState.dockLocked]) and after that.
  void drive(double vx, double vy, double wz) {
    if (_estopWanted || state.estop || state.dockLocked) {
      _zeroUntilRest = true;
    } else if (vx == 0 && vy == 0 && wz == 0) {
      _zeroUntilRest = false;
    }
    if (_zeroUntilRest) vx = vy = wz = 0;
    final changed = vx != _vx || vy != _vy || wz != _wz;
    _vx = vx;
    _vy = vy;
    _wz = wz;
    if (!changed || status != LinkStatus.connected || !_driving) return;
    final now = _now();
    final wait = JoyLimit.wait(now, _lastJoy, zero: vx == 0 && vy == 0 && wz == 0);
    if (wait == Duration.zero) {
      _sendJoy(now);
    } else {
      _trailingJoy ??= Timer(JoyLimit.forTimer(wait), _sendTrailingJoy);
    }
  }

  /// The change that waits for the 10 ms since the last joystick to end ([JoyLimit]).
  Timer? _trailingJoy;

  /// The sticks as they are when the 10 ms end; nothing when the link or the driving ended
  /// meanwhile (a STOP in between has sent zero already). A timer that fired before the end, by
  /// this client's clock, waits for the rest of it.
  void _sendTrailingJoy() {
    _trailingJoy = null;
    if (status != LinkStatus.connected || !_driving) return;
    final now = _now();
    final wait = JoyLimit.wait(now, _lastJoy, zero: false);
    if (wait == Duration.zero) {
      _sendJoy(now);
    } else {
      _trailingJoy = Timer(JoyLimit.forTimer(wait), _sendTrailingJoy);
    }
  }

  void _cancelTrailingJoy() {
    _trailingJoy?.cancel();
    _trailingJoy = null;
  }

  /// Every joystick goes out here: a change, the trailing change, the keepalive, the one after
  /// `set_mode remote`, the zeros of a STOP and of leaving. The keepalive and the 10 ms limit
  /// count from it, and it ends a change that waits: this one is newer. [zero]: zero, whatever
  /// the sticks say.
  void _sendJoy(DateTime now, {bool zero = false}) {
    _cancelTrailingJoy();
    _lastJoy = now;
    _send(zero ? const Joy(0, 0, 0) : Joy(_vx, _vy, _wz));
    _joyStats.add(now);
  }

  /// Tests: when the last joystick went.
  @visibleForTesting
  DateTime get debugLastJoy => _lastJoy;

  /// Moves the pan-tilt-zoom camera: each -1..1 (right, up, in); zeros stop it.
  void ptz(double pan, double tilt, double zoom) {
    _pan = pan;
    _tilt = tilt;
    _zoom = zoom;
    if (status != LinkStatus.connected) return;
    _sendPtz();
  }

  void _sendPtz() {
    _ptzMoving = _pan != 0 || _tilt != 0 || _zoom != 0;
    _send(PtzSpeeds(_pan, _tilt, _zoom));
  }

  /// Runs a named command and completes with the robot's acknowledgement. [timeout]: how long
  /// to wait for it from the first send, whether the robot said `pending` or not; null: 8 s
  /// without an answer, 90 s once the robot runs it.
  Future<CommandResult> command(
    String name, [
    Map<String, Object?> args = const {},
    Duration? timeout,
  ]) => _start(name, args, timeout: timeout)?.completer.future ?? Future.value(_notConnected);

  static const _notConnected = CommandResult(false, 'not connected');

  /// Sends a command and keeps it until the robot answers; null when the link cannot take it.
  /// [whileLost]: also while the robot's telemetry is missing (it may still hear us).
  _Pending? _start(
    String name,
    Map<String, Object?> args, {
    bool whileLost = false,
    Duration? timeout,
  }) {
    if (status != LinkStatus.connected && !(whileLost && status == LinkStatus.lost)) return null;
    final pending = _Pending(_nextId++, name, args, _now(), timeout);
    _pending[pending.id] = pending;
    _sendCommand(pending);
    return pending;
  }

  Future<CommandResult> setMode(String mode) => command('set_mode', {'mode': mode});

  /// The STOP presses of this app run.
  int _presses = 0;

  /// The last STOP press. Leaving the session keeps it: its banner stays across link losses and
  /// reconnects. Connecting to another robot drops it ([_pressesFor]).
  StopPress? _lastPress;

  /// The copies of the last STOP, at +5 and +10 ms ([StopBurst]).
  final _stopCopies = <Timer>[];

  /// 300 ms after the last press: the banner when the robot has not confirmed it.
  Timer? _bannerTimer;

  /// The last STOP press while the robot has not confirmed it: from 300 ms after it, or at once
  /// when nothing could be sent at the press. The drive screen says to use the robot's own stop.
  /// It stays across link losses and reconnects, until the robot confirms the press (late too) or
  /// a state shows the e-stop, the operator's `estop_release` is answered ok, or a new press
  /// replaces it. Only a release asked after the press ends it: a press drops the release that
  /// still waits for its answer. Connecting to another robot ends it too: that robot neither
  /// heard the press nor can confirm it.
  StopPress? get unconfirmedStop {
    final press = _lastPress;
    return press != null && press.bannerUp ? press : null;
  }

  /// Latches the software e-stop on the robot (only zero velocity reaches it); [source]: what
  /// pressed STOP, for the timing log.
  ///
  /// The stop goes out from the caller's own event, before anything else: a zero joystick and the
  /// `estop` command at once, both again at +5 and +10 ms while the robot has not answered, then
  /// the command on every tick until the robot says it runs it ([StopBurst]).
  ///
  /// It goes out also while the link reads lost (the robot may hear the handheld when the handheld
  /// does not hear the robot), is asked again when the link comes back (a new session or the
  /// telemetry again) or when it timed out while connected, and until the robot reports the stop
  /// (or refuses it) the sticks send nothing but zero.
  ///
  /// An `estop_release` that still waits for the robot's answer is dropped: this STOP wins
  /// ([CommandResult.cancelled]).
  Future<CommandResult> estop({StopSource source = StopSource.screen}) {
    final toSend = Stopwatch()..start(); // the handler called this first
    final now = _now();
    final replaced = _lastPress?.bannerUp ?? false;
    final press = _lastPress = StopPress(number: ++_presses, source: source, link: status, at: now);
    final pending = _stopNow(press, toSend);
    // after the send: a release the operator asked before this press goes no more, and the press
    // notes the robot it was for
    _dropReleases();
    press.robot = '$_host:$_port';
    // after the send: the first timing line, the 2 s until the press settles, and every press the
    // banner if the robot has not confirmed it in 300 ms (at once when nothing could be sent)
    debugPrint(press.pressLine);
    _settling[press] = Timer(StopPress.settleWithin, () => _settle(press));
    press.bannered = press.showsBanner(now);
    _bannerTimer?.cancel();
    _bannerTimer = Timer(StopPress.confirmWithin, () => _checkBanner(press));
    if (press.bannered || replaced) notifyListeners();
    return _stopBurst(pending);
  }

  /// The STOP asked again for the last press: a new session, the telemetry back, a timeout.
  Future<CommandResult> _stopAgain() => _stopBurst(_stopNow(_lastPress));

  /// The first sends of a STOP for [press]: the sticks to zero, a zero joystick and the `estop`
  /// command; null when the link cannot take it. At the press ([toSend] runs from its handler) the
  /// press learns whether the command reached the socket, and how long that took.
  _Pending? _stopNow(StopPress? press, [Stopwatch? toSend]) {
    _estopWanted = true;
    _remoteAnswered = false;
    drive(0, 0, 0);
    if (isLive) _sendJoy(_now(), zero: true);
    _cancelStopCopies(); // a newer STOP: the copies of the one before stop
    final datagrams = _datagrams;
    final pending = _start('estop', const {}, whileLost: true);
    final sent = _datagrams > datagrams;
    if (press == null) return pending;
    if (toSend != null) {
      press.sent = sent;
      if (sent) press.toSendUs = toSend.elapsedMicroseconds;
    }
    if (pending != null) {
      pending.press = press;
      press.id ??= pending.id;
    }
    return pending;
  }

  /// The copies of the STOP [pending] ([StopBurst]); completes with the robot's answer.
  Future<CommandResult> _stopBurst(_Pending? pending) {
    if (pending == null) return Future.value(_notConnected);
    for (final after in StopBurst.copies) {
      _stopCopies.add(Timer(after, () => _copyStop(pending)));
    }
    return pending.completer.future.then((result) {
      // only an answer of the robot settles it; a timeout or a reset waits for the link
      if (result.fromRobot) _estopWanted = false;
      return result;
    });
  }

  /// 300 ms after [press]: the banner when the robot has not confirmed it. Judged at the timer's
  /// own time, the press plus 300 ms: the timer fired, so they are over, whatever a clock that
  /// was set back meanwhile says. Nothing asks again later.
  void _checkBanner(StopPress press) {
    final due = press.at.add(StopPress.confirmWithin);
    if (!identical(press, _lastPress) || press.bannered || !press.showsBanner(due)) return;
    press.bannered = true;
    notifyListeners();
  }

  /// Drops each `estop_release` the robot has not answered: a STOP pressed after the operator
  /// asked for it wins. It is not sent again (a late copy would free the robot from this STOP),
  /// and an answer that still comes finds nothing. Its caller gets [CommandResult.cancelled].
  void _dropReleases() {
    final releases = _pending.values.where((pending) => pending.name == 'estop_release').toList();
    for (final release in releases) {
      _pending.remove(release.id);
      release.completer.complete(const CommandResult.cancelled());
    }
  }

  /// The operator's `estop_release`, asked at [asked], was answered ok: the banner ends. Only the
  /// presses made before it was asked count as released: a release never ends a STOP pressed
  /// after it (that STOP drops the release, [_dropReleases]).
  void _released(DateTime now, DateTime asked) {
    _markPresses((press) {
      if (press.at.isBefore(asked)) press.markReleased(now);
    });
    notifyListeners();
  }

  /// The presses whose second timing line has not gone out yet, each with its 2 s timer.
  final _settling = <StopPress, Timer>{};

  /// [mark] on the last press (its banner) and on each press not settled yet; each that is
  /// confirmed or released now settles.
  void _markPresses(void Function(StopPress press) mark) {
    final last = _lastPress;
    if (last != null) mark(last);
    for (final press in _settling.keys.toList()) {
      if (!identical(press, last)) mark(press);
      if (!press.open) _settle(press);
    }
  }

  /// Connecting to [robot] (`host:port`): the presses made for another robot end here. The last
  /// one's banner goes (this robot neither heard it nor can confirm it, and the banner's release
  /// would go to a robot nobody stopped), and each press not settled yet settles now, so this
  /// robot's state or release marks none of them. Reconnecting to the same robot (retry, resume)
  /// keeps them.
  void _pressesFor(String robot) {
    final last = _lastPress;
    if (last == null || last.robot == robot) return;
    _bannerTimer?.cancel();
    _bannerTimer = null;
    _lastPress = null;
    for (final press in _settling.keys.toList()) {
      if (press.robot != robot) _settle(press);
    }
  }

  /// [press] settled: confirmed, released, or 2 s after it. Its second timing line goes out once.
  void _settle(StopPress press) {
    final timer = _settling.remove(press);
    if (timer == null) return;
    timer.cancel();
    debugPrint(press.settleLine);
  }

  /// A copy of the STOP [pending]: a zero joystick, then the same command in a new datagram. It
  /// does not move [_Pending.lastSent], so the tick's resends keep counting from the first send.
  void _copyStop(_Pending pending) {
    final answered = pending.accepted || !identical(_pending[pending.id], pending);
    if (!StopBurst.copy(answered: answered, live: isLive)) return;
    _sendJoy(_now(), zero: true);
    _send(Command(pending.id, pending.name, pending.args));
  }

  void _cancelStopCopies() {
    for (final copy in _stopCopies) {
      copy.cancel();
    }
    _stopCopies.clear();
  }

  bool get _estopPending => _pending.values.any((pending) => pending.name == 'estop');

  /// Forgets where the robot has been (a new route recording starts); shown on the next state.
  void clearTrail() => trail.clear();

  /// Turns the JPEG camera, the lidar, the WebRTC video flag, the map and the field view on or
  /// off; sets the camera rate. The map and the field view go to a robot that offers them only.
  void setStreams({
    bool? camera,
    bool? lidar,
    bool? video,
    double? fps,
    String? cameraName,
    bool? map,
    bool? field,
    bool? sideCamera,
  }) {
    cameraEnabled = camera ?? cameraEnabled;
    lidarEnabled = lidar ?? lidarEnabled;
    videoEnabled = video ?? videoEnabled;
    cameraFps = fps ?? cameraFps;
    mapEnabled = map ?? mapEnabled;
    fieldEnabled = field ?? fieldEnabled;
    sideCameraEnabled = sideCamera ?? sideCameraEnabled;
    this.cameraName = cameraName ?? this.cameraName;
    if (!cameraEnabled) cameraFrame.value = null;
    if (!lidarEnabled) lidarPoints.value = null;
    if (!mapEnabled) mapPoints.value = null;
    if (!fieldEnabled) fieldView.value = null;
    if (!sideCameraEnabled) sideCameraView.value = null;
    if (isLive) _sendStreams(_now());
    notifyListeners();
  }

  // ---------------------------------------------------------------- internals

  /// What the session open and the stream selection ask for. `map` and `field` only where the
  /// robot offers them: an older bridge, and a v1 session, get exactly the keys of before.
  Map<String, Object?> _streams() {
    final layers = this.layers ?? const <String>[];
    return {
      'camera': cameraEnabled,
      'lidar': lidarEnabled,
      'video': videoEnabled,
      'camera_fps': cameraFps,
      if (cameraName.isNotEmpty) 'camera_name': cameraName, // the X30's visible or thermal
      if (layers.contains(Layers.map)) 'map': mapEnabled,
      if (layers.contains(Layers.field)) 'field': fieldEnabled,
      if (layers.contains(Layers.sideCamera)) 'side_camera': sideCameraEnabled,
    };
  }

  /// The layer keys [streams] carries.
  static Set<String> _layerKeys(Map<String, Object?> streams) => {
    for (final key in const [Layers.map, Layers.field, Layers.sideCamera])
      if (streams.containsKey(key)) key,
  };

  /// [_streams], noted as the last asked for.
  Map<String, Object?> _ask() {
    final streams = _streams();
    _layerKeysSent = _layerKeys(streams);
    return streams;
  }

  Future<InternetAddress> _resolve(String host) async {
    final ip = InternetAddress.tryParse(host);
    if (ip != null) return ip;
    final found = await InternetAddress.lookup(host);
    if (found.isEmpty) throw SocketException('cannot resolve $host');
    return found.firstWhere((a) => a.type == InternetAddressType.IPv4, orElse: () => found.first);
  }

  void _setStatus(LinkStatus value, {String detail = ''}) {
    status = value;
    statusDetail = detail;
    notifyListeners();
  }

  void _send(ToRobot message) {
    if (_address == null) return; // no session yet, or it was left
    _wire?.send(message);
  }

  /// Tests: each datagram goes here instead of to a socket, and connecting binds none, so a robot
  /// in memory can take them; it answers through [debugReceive].
  @visibleForTesting
  void Function(Uint8List datagram)? debugTransmit;

  /// Tests: a datagram of the robot, as if the socket had received it.
  @visibleForTesting
  void debugReceive(Uint8List datagram) => _onDatagram(datagram);

  /// The datagrams the socket took: a STOP knows from it whether anything went at the press.
  int _datagrams = 0;

  /// One datagram of the wire, to the robot.
  void _transmit(Uint8List datagram) {
    final address = _address;
    if (address == null) return;
    final memory = debugTransmit;
    if (memory != null) {
      memory(datagram);
      _datagrams++;
      return;
    }
    final socket = _socket;
    if (socket == null) return;
    try {
      if (socket.send(datagram, address, _port) > 0) _datagrams++;
    } on SocketException {
      // Wi-Fi gone: the link check reports it, the next tick tries again.
    }
  }

  void _sendHello() {
    _lastHello = _lastStreams = _now(); // the hello asks for the streams too
    _send(Hello(name: handheldName, streams: _ask()));
  }

  /// The stream selection (48), never confirmed: [StreamsAgain] sends it again when needed.
  void _sendStreams(DateTime now) {
    _lastStreams = now;
    _send(StreamsWanted(_ask()));
  }

  void _sendCommand(_Pending pending) {
    pending.lastSent = _now();
    _send(Command(pending.id, pending.name, pending.args));
  }

  void _failPending(String reason) {
    for (final pending in _pending.values) {
      pending.completer.complete(CommandResult(false, reason));
    }
    _pending.clear();
  }

  void _onTick(Timer timer) {
    final now = _now();
    _expireFieldView(now);
    _expirePlan(now);
    // the timing log: no joystick gap spans a pause on purpose; the 10 s summary
    if (status != LinkStatus.connected || !_driving) _joyStats.rest();
    final joys = _joyStats.summary(now);
    if (joys != null) debugPrint(joys);
    switch (status) {
      case LinkStatus.connecting:
        if (now.difference(_lastHello) >= _helloConnecting) _sendHello();
        if (now.difference(_connectStarted) > _connectTimeout) {
          _timer?.cancel();
          _timer = null;
          _setStatus(LinkStatus.unreachable, detail: _host);
        }
      case LinkStatus.lost:
        if (now.difference(_lastHello) >= _helloLost) _sendHello();
        _resendCommands(now);
      case LinkStatus.connected:
        if (now.difference(_lastState) > _stateTimeout) {
          _setStatus(LinkStatus.lost);
          return;
        }
        if (now.difference(_lastPing) >= const Duration(seconds: 1)) {
          _lastPing = now;
          // the test message carries this handheld's clock, a time of day: the wall clock's (the
          // pong's round trip reads it too)
          _send(Ping(DateTime.now().millisecondsSinceEpoch));
        }
        // every tick while driving (half a tick early is on time)
        if (_driving && Due.joy(now, _lastJoy)) _sendJoy(now);
        if (_ptzMoving) _sendPtz(); // held: keep it going, the robot stops it when this ends
        _resendCommands(now);
        // the camera frames asked for stay away: the selection that asked may have been lost
        if (StreamsAgain.due(
          now,
          camera: cameraEnabled,
          lastAsk: _lastStreams,
          lastFrame: _lastCameraFrame,
        )) {
          _sendStreams(now);
        }
        // a STOP that timed out unanswered: ask again (each try lasts the command timeout)
        if (_estopWanted && !_estopPending) unawaited(_stopAgain());
      case LinkStatus.idle:
      case LinkStatus.denied:
      case LinkStatus.busy:
      case LinkStatus.unreachable:
        break;
    }
  }

  /// Repeats what the robot has not answered; an unanswered STOP every tick (20 ms) and first,
  /// never behind another command.
  void _resendCommands(DateTime now) {
    final pendings = _pending.values.toList()
      ..sort((a, b) => (b.name == 'estop' ? 1 : 0) - (a.name == 'estop' ? 1 : 0));
    for (final pending in pendings) {
      final limit = pending.timeout ?? (pending.accepted ? _runTimeout : _commandTimeout);
      if (now.difference(pending.started) > limit) {
        _pending.remove(pending.id);
        pending.completer.complete(const CommandResult(false, 'timeout'));
        continue;
      }
      final estop = pending.name == 'estop';
      if (Due.command(now, pending.lastSent, estop: estop, running: pending.accepted)) {
        _sendCommand(pending);
      }
    }
  }

  void _onSocketEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final socket = _socket;
    if (socket == null) return;
    while (true) {
      final Datagram? datagram;
      try {
        datagram = socket.receive();
      } on SocketException {
        break;
      }
      if (datagram == null) break;
      if (datagram.address.address != _address?.address || datagram.port != _port) continue;
      _onDatagram(datagram.data);
    }
  }

  void _onDatagram(Uint8List data) {
    if (data.isEmpty || !(isLive || status == LinkStatus.connecting)) return;
    _wire?.receive(data);
  }

  void _onMessage(FromRobot message) {
    final now = _now();
    switch (message) {
      case Welcomed(:final fields):
        final welcome = this.welcome = Welcome.fromJson(fields);
        _layersSeen = welcome.layers;
        _layersOf = '$_host:$_port';
        _lastState = now;
        if (status != LinkStatus.connected) {
          // A new session: the robot forgot the old command ids and restarts its frame counters.
          _failPending(_reset);
          _reassembler.reset();
          _lastSeq = 0;
          _lastCameraFrame = null;
          _bodyHeight = null;
          _sideCamera = null;
          _features = null;
          _setStatus(LinkStatus.connected);
          // pressed while the link was down: ask again
          if (_estopWanted) unawaited(_stopAgain());
        } else {
          notifyListeners();
        }
        // the welcome offers a layer the session open did not ask for (its first session in this
        // app's run), or no more one it did: the selection says what is wanted of them now
        if (isLive && !setEquals(_layerKeys(_streams()), _layerKeysSent)) _sendStreams(now);
      case StateReport(:final fields):
        if (!isLive) return;
        final next = RobotState.fromJson(fields);
        _trackLoss(next.seq);
        _trackTrail(next.pose);
        state = next;
        _bodyHeight = next.bodyHeight ?? _bodyHeight;
        _sideCamera = next.sideCamera ?? _sideCamera;
        _remoteAnswered = false; // the state says which mode the robot is in from now on
        if (next.estop) {
          _estopWanted = false; // the robot holds the stop itself now
          _zeroUntilRest = true; // and the tick resends no speed kept from before it
          _vx = _vy = _wz = 0;
          _markPresses((press) => press.markStopState(now)); // it confirms the presses
        }
        if (next.dockLocked) {
          // the robot's own docking program has it: nothing kept from before goes out after it
          _zeroUntilRest = true;
          _vx = _vy = _wz = 0;
        }
        _lastState = now;
        if (status == LinkStatus.lost) {
          _setStatus(LinkStatus.connected);
          // pressed while the link was down and not settled: ask again
          if (_estopWanted && !_estopPending) unawaited(_stopAgain());
        } else {
          notifyListeners();
        }
      case CommandAnswer(:final id, :final ok, message: final text, :final data):
        final pending = _pending[id];
        if (pending == null) return;
        final press = pending.press;
        if (ok == null) {
          pending.accepted = true;
          press?.markRunning(now); // asked the mux to stop: not a confirmation
          return;
        }
        _pending.remove(pending.id);
        if (press != null) {
          if (ok) {
            press.markEngaged(now);
            _settle(press);
          } else {
            press.refusal = text; // the banner says why
          }
          if (press.bannered) notifyListeners();
        }
        if (ok && pending.name == 'estop_release') _released(now, pending.started);
        if (ok && pending.name == 'set_mode' && pending.args['mode'] == 'remote') {
          // the robot takes the sticks now: send them at once, not with the next state
          _remoteAnswered = true;
          if (status == LinkStatus.connected && !state.estop && !_zeroUntilRest) _sendJoy(now);
        }
        pending.completer.complete(CommandResult(ok, text, data, true));
      case Pong(:final time):
        // on the wall clock, as the ping it echoes
        final rtt = (DateTime.now().millisecondsSinceEpoch - time).toDouble();
        rttMs = rttMs == null ? rtt : rttMs! * 0.7 + rtt * 0.3;
      case Busy(:final who):
        if (status == LinkStatus.connecting || status == LinkStatus.lost) {
          _timer?.cancel();
          _timer = null;
          _failPending('busy');
          _setStatus(LinkStatus.busy, detail: who);
        }
      case Refused(:final why):
        _timer?.cancel();
        _timer = null;
        _failPending('denied');
        _setStatus(LinkStatus.denied, detail: why);
      case Left():
        if (status == LinkStatus.connected) _setStatus(LinkStatus.lost);
      case Piece(:final chunk):
        final frame = _reassembler.add(chunk);
        if (frame != null && isLive) _onFrame(frame);
    }
  }

  void _trackTrail(Pose? pose) {
    if (pose == null) return;
    final here = Offset(pose.x, pose.y);
    if (trail.isNotEmpty && (trail.last - here).distance < 0.1) return;
    trail.add(here);
    if (trail.length > 3000) trail.removeRange(0, 1000);
  }

  void _trackLoss(int seq) {
    if (_lastSeq > 0 && seq > _lastSeq) {
      final missed = min(seq - _lastSeq - 1, 50);
      loss = loss * 0.9 + (missed / (missed + 1)) * 0.1;
    }
    _lastSeq = seq;
  }

  /// The field view says nothing any more once [fieldViewFresh] passed without a new one.
  void _expireFieldView(DateTime now) {
    final view = fieldView.value;
    if (view != null && now.difference(view.at) > fieldViewFresh) fieldView.value = null;
    final side = sideCameraView.value;
    if (side != null && now.difference(side.at) > fieldViewFresh) sideCameraView.value = null;
  }

  void _onFrame(StreamFrame frame) {
    switch (frame.stream) {
      case streamCamera:
        _lastCameraFrame = _now();
        if (cameraEnabled) cameraFrame.value = frame.payload;
      case streamLidar:
        if (lidarEnabled) {
          final points = decodePoints(frame.payload);
          final now = _now();
          final last = _lastScan;
          if (last != null) {
            final gap = now.difference(last).inMicroseconds / 1e6;
            if (gap > 0) lidarHz = lidarHz == 0 ? 1 / gap : lidarHz * 0.8 + 0.2 / gap;
          }
          _lastScan = now;
          lidarCount = points.length ~/ 3;
          lidarPoints.value = points;
        }
      case streamRoute:
        routePoints.value = decodeRoute(frame.payload);
      case streamMap:
        // the whole map each frame: it replaces the one before, an empty one clears it
        if (mapEnabled) {
          mapPoints.value = frame.payload.isEmpty ? null : decodePoints(frame.payload);
        }
      case streamField:
        if (fieldEnabled) {
          final view = decodeField(frame.payload, at: _now());
          if (view != null) fieldView.value = view;
        }
      case streamPlan:
        _onPlan(frame.payload);
      case streamSideCamera:
        if (sideCameraEnabled && (layers?.contains(Layers.sideCamera) ?? false)) {
          final view = decodeSideCamera(frame.payload, at: _now());
          if (view != null) sideCameraView.value = view.points.isEmpty ? null : view;
        }
    }
  }

  /// A frame of NeuPAN's plan replaces the one shown; an empty frame clears it. A frame that is no
  /// plan (not whole x, y pairs), or one from a robot whose welcome does not offer NeuPAN, changes
  /// nothing.
  void _onPlan(Uint8List payload) {
    if (!PathControllers.of(welcome, state).neupan) return;
    final plan = decodePlan(payload);
    if (plan == null) return;
    _lastPlan = _now();
    planPoints.value = plan.isEmpty ? null : plan;
  }

  /// No plan frame for [_planTimeout]: the plan shown goes (the robot's empty frame may be lost).
  void _expirePlan(DateTime now) {
    final last = _lastPlan;
    if (planPoints.value == null || last == null || now.difference(last) <= _planTimeout) return;
    planPoints.value = null;
  }
}
