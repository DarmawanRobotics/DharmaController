import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_teleop/protocol/v2/apci.dart';
import 'package:flutter_teleop/protocol/v2/asdu.dart';
import 'package:flutter_teleop/protocol/v2/channel.dart';
import 'package:flutter_teleop/protocol/v2/elements.dart';
import 'package:flutter_teleop/protocol/v2/noise.dart';
import 'package:flutter_teleop/protocol/v2/type_ids.dart';
import 'package:flutter_test/flutter_test.dart';

/// A robot on the loopback that speaks protocol v2 (docs/protocol-v2.md) and records what the
/// handheld says, as the v1 messages the same things would be.
class RobotV2 {
  RobotV2({required this.key, this.password = '', this.out, Map<String, Object?>? welcome})
    : welcome =
          welcome ??
          {
            'name': 'robot',
            'commands': ['estop', 'set_mode'],
          };

  final Uint8List key;
  final String password;

  /// What it says when it takes a session (estop and set_mode by default); a test may change it
  /// between sessions.
  Map<String, Object?> welcome;

  /// A robot in memory instead of on the loopback: what it sends goes here, what the handheld
  /// sends comes in through [take]. No socket then.
  final void Function(Uint8List datagram)? out;

  late final RawDatagramSocket socket;

  /// What was opened and understood: `{'t': 'joy', 'vx': …}`, `{'t': 'cmd', …}`, …
  final received = <Map<String, dynamic>>[];

  /// Every datagram as it came, and every sealed one that went out.
  final datagrams = <Uint8List>[];
  final sent = <Uint8List>[];

  /// The handshake requests that were made with the key (repeats of one count once).
  int handshakes = 0;

  /// The headers of all handshake requests, also those that were refused.
  final requests = <Apci>[];

  /// Refuses the session as driven by this handheld.
  String? busyWith;

  /// Does not answer handshakes (the handheld's requests get lost).
  bool deaf = false;

  /// Keeps its handshake answers until [release].
  bool hold = false;
  final _held = <Uint8List>[];

  SecureChannel? _channel;
  final _waiting = <int, (SecureChannel, Uint8List request, Uint8List answer)>{};
  InternetAddress? _peer;
  int _peerPort = 0;
  int _seq = 0;

  Future<void> start() async {
    socket = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      for (var d = socket.receive(); d != null; d = socket.receive()) {
        _peer = d.address;
        _peerPort = d.port;
        datagrams.add(d.data);
        _onDatagram(d.data);
      }
    });
  }

  void _send(Uint8List datagram) {
    final memory = out;
    memory != null ? memory(datagram) : socket.send(datagram, _peer!, _peerPort);
  }

  /// In memory: one datagram of the handheld. Returns what it said, when it was understood.
  Map<String, dynamic>? take(Uint8List data) {
    datagrams.add(data);
    return _onDatagram(data);
  }

  /// Sends raw bytes: a recorded datagram again, or one that was changed.
  void sendRaw(Uint8List datagram) => _send(datagram);

  void release() {
    hold = false;
    _held
      ..forEach(_send)
      ..clear();
  }

  /// What the handheld said in [data], when it was understood.
  Map<String, dynamic>? _onDatagram(Uint8List data) {
    final apci = Apci.parse(data);
    if (apci == null) return null;
    if (apci.isFunction(UFunction.startAct)) {
      requests.add(apci);
      if (!deaf) _handshake(apci, data);
      return null;
    }
    final live = _channel;
    final channel = live != null && live.session == apci.session
        ? live
        : _waiting[apci.session]?.$1;
    final body = channel?.open(apci, data);
    if (channel == null || body == null) return null;
    if (apci.isFunction(UFunction.stopAct)) {
      final bye = <String, dynamic>{'t': 'bye'};
      received.add(bye);
      if (identical(channel, _channel)) _channel = null;
      return bye;
    }
    final asdu = Asdu.parse(body);
    if (asdu == null || asdu.cause != Cause.activation) return null;
    final message = _read(asdu);
    if (message == null) return null;
    if (asdu.type == TypeId.sessionOpen) {
      received.add(message);
      _open(channel, message);
    } else if (identical(channel, _channel)) {
      received.add(message);
      if (asdu.type == TypeId.test) {
        say(TypeId.test, Cause.confirmation, asdu.element);
      }
    } else {
      return null;
    }
    return message;
  }

  void _handshake(Apci apci, Uint8List data) {
    final known = _waiting[apci.session];
    if (known != null && _same(known.$2, data)) {
      _send(known.$3);
      return;
    }
    final response = respond(
      key: key,
      apci: Uint8List.sublistView(data, 0, apciSize),
      message: Uint8List.sublistView(data, apciSize),
    );
    if (response == null) {
      _send(
        Uint8List.fromList([
          ...Apci.unnumbered(UFunction.startRej, apci.session).encode(),
          RejectReason.key,
        ]),
      );
      return;
    }
    handshakes++;
    final answer = Uint8List.fromList([
      ...Apci.unnumbered(UFunction.startCon, apci.session).encode(),
      ...response.message,
    ]);
    _waiting[apci.session] = (
      SecureChannel(session: apci.session, keys: response.keys),
      data,
      answer,
    );
    hold ? _held.add(answer) : _send(answer);
  }

  void _open(SecureChannel channel, Map<String, dynamic> hello) {
    void answer(Map<String, Object?> fields, {bool negative = false}) => _send(
      channel.seal(
        Asdu.single(
          TypeId.sessionOpen,
          Cause.confirmation,
          encodeJson(fields),
          negative: negative,
          station: 1,
        ),
      ),
    );

    final busy = busyWith;
    if (hello['k'] != password) {
      answer({'reason': 'denied'}, negative: true);
    } else if (busy != null) {
      answer({'reason': 'busy', 'msg': busy}, negative: true);
    } else {
      _channel = channel;
      answer(welcome);
    }
    _waiting.remove(channel.session);
  }

  static Map<String, dynamic>? _read(Asdu asdu) {
    Map<String, dynamic>? speeds(String t, List<String> names) {
      final values = decodeTriple(asdu.element);
      if (values == null) return null;
      return {'t': t, names[0]: values.$1, names[1]: values.$2, names[2]: values.$3};
    }

    Map<String, dynamic>? json(String t) {
      final fields = decodeJson(asdu.element);
      return fields == null ? null : {...fields, 't': t};
    }

    return switch (asdu.type) {
      TypeId.joystick => speeds('joy', const ['vx', 'vy', 'wz']),
      TypeId.panTiltZoom => speeds('ptz', const ['pan', 'tilt', 'zoom']),
      TypeId.namedCommand => json('cmd'),
      TypeId.streamSelection => json('streams'),
      TypeId.sessionOpen => json('hello'),
      TypeId.test => {'t': 'ping', 'ts': decodeTime(asdu.element)},
      _ => null,
    };
  }

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Seals one ASDU for the handheld that drives; returns the datagram that went out.
  Uint8List say(TypeId type, Cause cause, Uint8List element, {bool negative = false}) {
    final channel = _channel;
    if (channel == null) fail('the robot has no session');
    final datagram = channel.seal(
      Asdu.single(type, cause, element, negative: negative, station: 1),
    );
    sent.add(datagram);
    _send(datagram);
    return datagram;
  }

  /// Seals a state without sending it.
  Uint8List sealState(int seq) => _channel!.seal(
    Asdu.single(
      TypeId.robotState,
      Cause.periodic,
      encodeJson({'seq': seq, 'mode': 'remote', 'estop': false}),
      station: 1,
    ),
  );

  /// A state; [more]: any other fields (`field`, `layers`, ...).
  void state({bool estop = false, int? seq, Map<String, Object?> more = const {}}) => say(
    TypeId.robotState,
    Cause.periodic,
    encodeJson({'seq': seq ?? ++_seq, 'mode': 'remote', 'estop': estop, ...more}),
  );

  /// Answers the command [id]: [ok] null says it is running, else how it ended.
  void answer(Object? id, {required bool? ok, String message = '', Object? data}) => say(
    TypeId.namedCommand,
    ok == null ? Cause.confirmation : Cause.termination,
    encodeJson({'id': id, if (ok != null) 'msg': message, 'data': ?data}),
    negative: ok == false,
  );

  /// Sends a camera frame, a lidar scan, the route, the map or a field view in segments; the
  /// segments in [lose] are lost on the way.
  void frame(TypeId type, int number, Uint8List payload, {Set<int> lose = const {}}) {
    final count = (payload.length / segmentSize).ceil().clamp(1, 0xFFFF);
    for (var i = 0; i < count; i++) {
      if (lose.contains(i)) continue;
      final from = i * segmentSize;
      final to = (from + segmentSize).clamp(0, payload.length);
      say(
        type,
        Cause.periodic,
        encodeSegment(number, i, count, Uint8List.sublistView(payload, from, to)),
      );
    }
  }

  /// Ends the session.
  void stop() {
    _send(_channel!.sealStop());
    _channel = null;
  }

  Iterable<Map<String, dynamic>> of(String type) => received.where((m) => m['t'] == type);
}

Future<void> until(bool Function() done, {String what = 'it'}) async {
  final end = DateTime.now().add(const Duration(seconds: 5));
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('timed out waiting for $what');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
