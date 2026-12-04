import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_teleop/net/wire.dart';
import 'package:flutter_teleop/net/wire_v1.dart';
import 'package:flutter_teleop/protocol/streams.dart';
import 'package:flutter_test/flutter_test.dart';

/// Protocol v1 on the network is what it always was: the robots of today must not notice that
/// the client now speaks through a wire.
void main() {
  late List<String> sent;
  late List<FromRobot> heard;
  late WireV1 wire;

  setUp(() {
    sent = [];
    heard = [];
    wire = WireV1(
      token: 'tok',
      transmit: (datagram) => sent.add(utf8.decode(datagram)),
      deliver: heard.add,
    );
  });

  void receive(String json) => wire.receive(utf8.encode(json));

  test('each message is the JSON of v1, with the token last', () {
    wire
      ..send(const Hello(name: 'pad', streams: {'camera': true, 'camera_fps': 8.0}))
      ..send(const Joy(0.5, 0, -1))
      ..send(const PtzSpeeds(1, 0, -0.5))
      ..send(const Ping(1796342400123))
      ..send(const StreamsWanted({'camera': false, 'lidar': true}))
      ..send(const Command(7, 'set_mode', {'mode': 'remote'}))
      ..send(const Bye());
    expect(sent, [
      '{"t":"hello","name":"pad","streams":{"camera":true,"camera_fps":8.0},"k":"tok"}',
      '{"t":"joy","vx":0.5,"vy":0.0,"wz":-1.0,"k":"tok"}',
      '{"t":"ptz","pan":1.0,"tilt":0.0,"zoom":-0.5,"k":"tok"}',
      '{"t":"ping","ts":1796342400123,"k":"tok"}',
      '{"t":"streams","camera":false,"lidar":true,"k":"tok"}',
      '{"t":"cmd","id":7,"name":"set_mode","args":{"mode":"remote"},"k":"tok"}',
      '{"t":"bye","k":"tok"}',
    ]);
    expect(wire.version, 1);
  });

  test('the robot\'s messages are read as before', () {
    receive('{"t":"welcome","name":"robot","commands":["estop"]}');
    receive('{"t":"state","seq":3,"mode":"remote"}');
    receive('{"t":"ack","id":7,"ok":null}');
    receive('{"t":"ack","id":7,"ok":true,"msg":"done","data":[1,2]}');
    receive('{"t":"ack","id":8,"ok":false,"msg":5}');
    receive('{"t":"pong","ts":12}');
    receive('{"t":"pong","ts":"12"}');
    receive('{"t":"busy","msg":"pad 2"}');
    receive('{"t":"busy"}');
    receive('{"t":"denied"}');
    receive('{"t":"bye"}');

    expect((heard[0] as Welcomed).fields['name'], 'robot');
    expect((heard[1] as StateReport).fields['seq'], 3);
    final running = heard[2] as CommandAnswer;
    expect((running.id, running.ok), (7, null));
    final done = heard[3] as CommandAnswer;
    expect((done.id, done.ok, done.message), (7, true, 'done'));
    expect(done.data, [1, 2]);
    final failed = heard[4] as CommandAnswer;
    expect((failed.id, failed.ok, failed.message), (8, false, ''));
    expect((heard[5] as Pong).time, 12);
    expect((heard[6] as Busy).who, 'pad 2');
    expect((heard[7] as Busy).who, '');
    expect((heard[8] as Refused).why, '');
    expect(heard[9], isA<Left>());
    expect(heard.length, 10, reason: 'a pong without a number says nothing');
  });

  test('a stream chunk comes through as a piece', () {
    final datagram = Uint8List.fromList([
      ...'PSH1'.codeUnits,
      streamLidar,
      9, 0, 0, 0, // frame
      1, 0, // index
      3, 0, // count
      0xAA, 0xBB,
    ]);
    wire.receive(datagram);
    final chunk = (heard.single as Piece).chunk;
    expect((chunk.stream, chunk.frame, chunk.index, chunk.count), (streamLidar, 9, 1, 3));
    expect(chunk.data, [0xAA, 0xBB]);
  });

  test('what is neither is ignored', () {
    wire.receive(Uint8List(0));
    receive('{"t":"welcome"');
    receive('[1,2]');
    receive('{"t":"something else"}');
    wire.receive(Uint8List.fromList('PSH2xxxxxxxxxxxxx'.codeUnits));
    wire.receive(Uint8List.fromList([0x68, 2, 0, 0, 1, 2, 3, 4, 0, 0, 0, 0, 0, 0, 0, 0, 9, 9]));
    expect(heard, isEmpty);
    expect(sent, isEmpty);
  });
}
