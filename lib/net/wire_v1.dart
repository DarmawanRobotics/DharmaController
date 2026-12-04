import 'dart:convert';
import 'dart:typed_data';

import '../protocol/streams.dart';
import 'wire.dart';

/// Teleop protocol v1: every message is JSON in the clear with the token in its `k`, a stream
/// comes as `PSH1` chunks. What the robots of today speak.
class WireV1 extends Wire {
  WireV1({required this.token, required super.transmit, required super.deliver});

  final String token;

  @override
  int get version => 1;

  @override
  void send(ToRobot message) {
    final json = switch (message) {
      Hello(:final name, :final streams) => {'t': 'hello', 'name': name, 'streams': streams},
      Joy(:final vx, :final vy, :final wz) => {'t': 'joy', 'vx': vx, 'vy': vy, 'wz': wz},
      PtzSpeeds(:final pan, :final tilt, :final zoom) => {
        't': 'ptz',
        'pan': pan,
        'tilt': tilt,
        'zoom': zoom,
      },
      Ping(:final time) => {'t': 'ping', 'ts': time},
      StreamsWanted(:final streams) => {'t': 'streams', ...streams},
      Command(:final id, :final name, :final args) => {
        't': 'cmd',
        'id': id,
        'name': name,
        'args': args,
      },
      Bye() => <String, Object?>{'t': 'bye'},
    };
    json['k'] = token;
    transmit(utf8.encode(jsonEncode(json)));
  }

  @override
  void receive(Uint8List datagram) {
    if (datagram.isEmpty) return;
    if (datagram[0] != 0x7B) {
      final chunk = StreamChunk.parse(datagram);
      if (chunk != null) deliver(Piece(chunk));
      return;
    }
    Object? message;
    try {
      message = jsonDecode(utf8.decode(datagram));
    } on FormatException {
      return;
    }
    if (message is! Map<String, dynamic>) return;
    switch (message['t']) {
      case 'welcome':
        deliver(Welcomed(message));
      case 'state':
        deliver(StateReport(message));
      case 'ack':
        final ok = message['ok'];
        final text = message['msg'];
        deliver(
          CommandAnswer(
            message['id'],
            ok: ok == null ? null : ok == true,
            message: text is String ? text : '',
            data: message['data'],
          ),
        );
      case 'pong':
        final time = message['ts'];
        if (time is int) deliver(Pong(time));
      case 'busy':
        final who = message['msg'];
        deliver(Busy(who is String ? who : ''));
      case 'denied':
        deliver(const Refused());
      case 'bye':
        deliver(const Left());
    }
  }
}
