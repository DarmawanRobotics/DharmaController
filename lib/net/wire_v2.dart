import 'dart:math';
import 'dart:typed_data';

import '../protocol/v2/apci.dart';
import '../protocol/v2/asdu.dart';
import '../protocol/v2/channel.dart';
import '../protocol/v2/elements.dart';
import '../protocol/v2/noise.dart';
import '../protocol/v2/type_ids.dart';
import 'wire.dart';

/// A handshake under way: the request that is repeated until the robot answers, then the
/// channel the session is opened over.
class _Attempt {
  _Attempt(Uint8List key, this.session) {
    final head = Apci.unnumbered(UFunction.startAct, session).encode();
    _initiator = Initiator(key: key, apci: head);
    request = Uint8List.fromList([...head, ..._initiator.message]);
  }

  final int session;
  final started = DateTime.now();
  late final Initiator _initiator;

  /// The `STARTDT act`, the same bytes each time it is repeated.
  late final Uint8List request;

  /// The channel of the robot's answer; null until it answered.
  SecureChannel? channel;

  SessionKeys? finish(Uint8List answer) => _initiator.finish(answer);
}

/// Teleop protocol v2 (docs/protocol-v2.md), the handheld's side: a Noise handshake keyed with
/// the 32-byte [key], then every message as a sealed APDU. The [password] (v1's token) goes in
/// the session open, sealed like the rest.
///
/// A [Hello] runs the handshake first and repeats what is still unanswered. While an older
/// session may still work (the robot's telemetry stopped, the client asks again), it stays
/// usable until the robot has taken the new one: an emergency stop still goes out over it.
class WireV2 extends Wire {
  WireV2({
    required this._key,
    required this.password,
    required super.transmit,
    required super.deliver,
    Random? random,
  }) : _random = random ?? Random.secure();

  /// After this long without an answer a handshake starts over with new keys.
  static const _patience = Duration(seconds: 2);

  final Uint8List _key;
  final String password;
  final Random _random;

  /// The session the robot took, and when it was last heard over it.
  SecureChannel? _channel;
  DateTime _heard = DateTime.fromMillisecondsSinceEpoch(0);

  _Attempt? _attempt;
  Hello? _hello;

  @override
  int get version => 2;

  @override
  void send(ToRobot message) {
    switch (message) {
      case Hello():
        _hello = message;
        var attempt = _attempt;
        if (attempt == null || DateTime.now().difference(attempt.started) > _patience) {
          attempt = _attempt = _Attempt(_key, _random.nextInt(1 << 32));
        }
        final channel = attempt.channel;
        transmit(channel == null ? attempt.request : channel.seal(_open(message)));
      case Joy(:final vx, :final vy, :final wz):
        _say(TypeId.joystick, encodeTriple(vx, vy, wz));
      case PtzSpeeds(:final pan, :final tilt, :final zoom):
        _say(TypeId.panTiltZoom, encodeTriple(pan, tilt, zoom));
      case Ping(:final time):
        _say(TypeId.test, encodeTime(time));
      case StreamsWanted(:final streams):
        _say(TypeId.streamSelection, encodeJson(streams));
      case Command(:final id, :final name, :final args):
        _say(TypeId.namedCommand, encodeJson({'id': id, 'name': name, 'args': args}));
      case Bye():
        final channel = _channel;
        if (channel != null) transmit(channel.sealStop());
        _channel = null;
        _attempt = null;
    }
  }

  Asdu _open(Hello hello) => Asdu.single(
    TypeId.sessionOpen,
    Cause.activation,
    encodeJson({'name': hello.name, 'k': password, 'streams': hello.streams}),
  );

  /// Over the session the robot took; nothing goes out before there is one.
  void _say(TypeId type, Uint8List element) {
    final channel = _channel;
    if (channel != null) transmit(channel.seal(Asdu.single(type, Cause.activation, element)));
  }

  @override
  void receive(Uint8List datagram) {
    final apci = Apci.parse(datagram);
    if (apci == null || apci.version != protocolVersion) return;
    final attempt = _attempt;
    final waiting = attempt != null && attempt.session == apci.session;

    if (apci.isFunction(UFunction.startCon)) {
      if (waiting && attempt.channel == null) _answered(attempt, datagram);
      return;
    }
    if (apci.isFunction(UFunction.startRej)) {
      // not sealed: taken only for the handshake this handheld is waiting on, and only to stop
      if (waiting && attempt.channel == null && datagram.length == apciSize + 1) {
        _attempt = null;
        deliver(
          Refused(datagram[apciSize] == RejectReason.version ? Refused.version : Refused.key),
        );
      }
      return;
    }

    final current = _channel;
    if (current != null && current.session == apci.session) {
      final body = current.open(apci, datagram);
      if (body == null) return;
      _heard = DateTime.now();
      if (apci.isFunction(UFunction.stopAct)) {
        _channel = null;
        deliver(const Left());
      } else if (apci.isInformation) {
        _fromSession(body);
      }
      return;
    }
    final opening = waiting ? attempt.channel : null;
    if (opening != null && apci.isInformation) {
      final body = opening.open(apci, datagram);
      if (body != null) _fromOpening(opening, body);
    }
  }

  /// The robot answered the handshake: the session is opened over the new channel.
  void _answered(_Attempt attempt, Uint8List datagram) {
    final keys = attempt.finish(Uint8List.sublistView(datagram, apciSize));
    final hello = _hello;
    if (keys == null || hello == null) return;
    if (_channel != null && _heard.isAfter(attempt.started)) {
      _attempt = null; // the session it would replace was heard meanwhile: it is alive
      return;
    }
    final channel = attempt.channel = SecureChannel(session: attempt.session, keys: keys);
    transmit(channel.seal(_open(hello)));
  }

  /// The robot's answer to the session open: it takes the session, or says why not.
  void _fromOpening(SecureChannel channel, Uint8List body) {
    final asdu = Asdu.parse(body);
    if (asdu == null || asdu.type != TypeId.sessionOpen || asdu.cause != Cause.confirmation) {
      return;
    }
    final fields = decodeJson(asdu.element);
    if (fields == null) return;
    _attempt = null;
    if (asdu.negative) {
      final who = fields['msg'];
      deliver(
        fields['reason'] == 'busy'
            ? Busy(who is String ? who : '')
            : const Refused(Refused.password),
      );
      return;
    }
    _channel = channel;
    _heard = DateTime.now();
    deliver(Welcomed(fields));
  }

  void _fromSession(Uint8List body) {
    final asdu = Asdu.parse(body);
    if (asdu == null) return;
    switch (asdu.type) {
      case TypeId.robotState:
        final fields = decodeJson(asdu.element);
        if (fields != null) deliver(StateReport(fields));
      case TypeId.cameraFrame ||
          TypeId.lidarScan ||
          TypeId.routePoints ||
          TypeId.lidarMap ||
          TypeId.fieldView ||
          TypeId.neupanPlan ||
          TypeId.sideCamera:
        final chunk = decodeSegment(asdu.type, asdu.element);
        if (chunk != null) deliver(Piece(chunk));
      case TypeId.namedCommand:
        final fields = decodeJson(asdu.element);
        if (fields == null) return;
        if (asdu.cause != Cause.confirmation && asdu.cause != Cause.termination) return;
        final text = fields['msg'];
        final running = asdu.cause == Cause.confirmation && !asdu.negative;
        deliver(
          CommandAnswer(
            fields['id'],
            ok: running ? null : !asdu.negative,
            message: text is String ? text : '',
            data: fields['data'],
          ),
        );
      case TypeId.test:
        final time = decodeTime(asdu.element);
        if (time != null && asdu.cause == Cause.confirmation) deliver(Pong(time));
      case TypeId.sessionOpen:
        // the welcome again, for a session open that was repeated
        final fields = decodeJson(asdu.element);
        if (fields != null && asdu.cause == Cause.confirmation && !asdu.negative) {
          deliver(Welcomed(fields));
        }
      case TypeId.joystick || TypeId.panTiltZoom || TypeId.streamSelection:
        break; // the handheld's own types: a robot does not send them
    }
  }
}
