import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_teleop/protocol/streams.dart';
import 'package:flutter_teleop/protocol/v2/apci.dart';
import 'package:flutter_teleop/protocol/v2/asdu.dart';
import 'package:flutter_teleop/protocol/v2/channel.dart';
import 'package:flutter_teleop/protocol/v2/elements.dart';
import 'package:flutter_teleop/protocol/v2/noise.dart';
import 'package:flutter_teleop/protocol/v2/type_ids.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/hex.dart';

/// One whole session with fixed keys, made by the Python implementation
/// (tool/dummy_robot/protocol_v2_vectors.py): the Dart one must make the same bytes and open
/// them, or the app and the robot do not speak the same protocol.
void main() {
  final vectors =
      jsonDecode(File('test/vectors/protocol_v2.json').readAsStringSync()) as Map<String, dynamic>;
  final key = unhex(vectors['key'] as String);
  final session = vectors['session'] as int;
  final startAct = unhex(vectors['startdt_act'] as String);
  final startCon = unhex(vectors['startdt_con'] as String);
  final handheldEphemeral = unhex(vectors['handheld_ephemeral'] as String);
  final robotEphemeral = unhex(vectors['robot_ephemeral'] as String);

  Uint8List head(Uint8List datagram) => Uint8List.sublistView(datagram, 0, apciSize);
  Uint8List body(Uint8List datagram) => Uint8List.sublistView(datagram, apciSize);

  List<Map<String, dynamic>> entries(String name) =>
      (vectors[name] as List).cast<Map<String, dynamic>>();

  Initiator initiator() => Initiator(
    key: key,
    apci: Apci.unnumbered(UFunction.startAct, session).encode(),
    ephemeral: handheldEphemeral,
  );

  SessionKeys handheldKeys() => initiator().finish(body(startCon))!;

  test('it is the Noise protocol the vectors name', () {
    expect(vectors['noise'], noiseName);
  });

  test('the handheld makes the same request', () {
    final apci = Apci.unnumbered(UFunction.startAct, session);
    expect(hex(apci.encode()), hex(head(startAct)));
    expect(hex(initiator().message), hex(body(startAct)));
  });

  test('the robot makes the same answer and the same keys', () {
    final response = respond(
      key: key,
      apci: head(startAct),
      message: body(startAct),
      ephemeral: robotEphemeral,
    )!;
    expect(hex(Apci.unnumbered(UFunction.startCon, session).encode()), hex(head(startCon)));
    expect(hex(response.message), hex(body(startCon)));
    expect(hex(response.keys.receive), vectors['key_to_robot']);
    expect(hex(response.keys.send), vectors['key_to_handheld']);
  });

  test('the handheld reads the answer into the same keys', () {
    final keys = handheldKeys();
    expect(hex(keys.send), vectors['key_to_robot']);
    expect(hex(keys.receive), vectors['key_to_handheld']);
  });

  test('another key, session or a changed byte: no handshake', () {
    final other = Uint8List.fromList(key)..[0] ^= 1;
    expect(respond(key: other, apci: head(startAct), message: body(startAct)), isNull);
    final otherSession = Apci.unnumbered(UFunction.startAct, session + 1).encode();
    expect(respond(key: key, apci: otherSession, message: body(startAct)), isNull);
    for (var i = 0; i < handshakeSize; i++) {
      final changed = Uint8List.fromList(body(startAct))..[i] ^= 1;
      expect(
        respond(key: key, apci: head(startAct), message: changed),
        isNull,
        reason: 'byte $i',
      );
    }
    expect(respond(key: key, apci: head(startAct), message: Uint8List(handshakeSize - 1)), isNull);

    final handheld = initiator();
    for (var i = 0; i < handshakeSize; i++) {
      final changed = Uint8List.fromList(body(startCon))..[i] ^= 1;
      expect(handheld.finish(changed), isNull, reason: 'byte $i');
    }
    // the right answer still gets through after the wrong ones
    expect(handheld.finish(body(startCon)), isNotNull);
    expect(Initiator(key: other, apci: head(startAct)).finish(body(startCon)), isNull);
  });

  test('the handheld seals what the Python handheld sealed, byte for byte', () {
    final channel = SecureChannel(session: session, keys: handheldKeys());
    for (final entry in entries('from_handheld')) {
      final asdu = Asdu.parse(unhex(entry['asdu'] as String))!;
      expect(hex(asdu.encode()), entry['asdu'], reason: entry['name'] as String);
      expect(hex(channel.seal(asdu)), entry['datagram'], reason: entry['name'] as String);
    }
    expect(hex(channel.sealStop()), (vectors['stopdt_act'] as Map)['datagram']);
  });

  test('what the handheld says reads as it was meant', () {
    final byName = {for (final entry in entries('from_handheld')) entry['name']: entry};
    Asdu asdu(String name) => Asdu.parse(unhex(byName[name]!['asdu'] as String))!;

    final open = asdu('C_SO_NA_1 act');
    expect((open.type, open.cause, open.negative), (TypeId.sessionOpen, Cause.activation, false));
    expect(open.station, anyStation);
    expect(decodeJson(open.element), byName['C_SO_NA_1 act']!['json']);

    final joy = asdu('C_JS_NA_1 act');
    expect(joy.type, TypeId.joystick);
    expect(decodeTriple(joy.element), (0.5, -0.25, 1.0));
    expect(hex(encodeTriple(0.5, -0.25, 1)), hex(joy.element));

    final ptz = asdu('C_PT_NA_1 act');
    expect(ptz.type, TypeId.panTiltZoom);
    expect(decodeTriple(ptz.element), (-1.0, 0.5, 0.0));

    final ping = asdu('C_TS_NA_1 act');
    expect(ping.type, TypeId.test);
    expect(decodeTime(ping.element), byName['C_TS_NA_1 act']!['time']);
    expect(hex(encodeTime(decodeTime(ping.element)!)), hex(ping.element));

    final command = asdu('C_NC_NA_1 act');
    expect(command.type, TypeId.namedCommand);
    expect(decodeJson(command.element), byName['C_NC_NA_1 act']!['json']);
  });

  test('the handheld opens what the Python robot sealed', () {
    final channel = SecureChannel(session: session, keys: handheldKeys());
    final reassembler = Reassembler();
    StreamFrame? picture;
    final seen = <String, Asdu>{};
    for (final entry in entries('from_robot')) {
      final datagram = unhex(entry['datagram'] as String);
      final apci = Apci.parse(datagram)!;
      expect(apci.counter, entry['counter']);
      final opened = channel.open(apci, datagram);
      expect(opened, isNotNull, reason: entry['name'] as String);
      expect(hex(opened!), entry['asdu']);
      final asdu = Asdu.parse(opened)!;
      seen[entry['name'] as String] = asdu;
      expect(channel.open(apci, datagram), isNull, reason: 'the same datagram again');
      if (asdu.type == TypeId.cameraFrame) {
        final chunk = decodeSegment(asdu.type, asdu.element)!;
        expect(
          (chunk.frame, chunk.index, chunk.count),
          (entry['frame'], entry['index'], entry['count']),
        );
        picture = reassembler.add(chunk) ?? picture;
      }
    }
    expect(hex(picture!.payload), vectors['picture']);

    final welcome = seen['C_SO_NA_1 actcon']!;
    expect(
      (welcome.type, welcome.cause, welcome.negative),
      (TypeId.sessionOpen, Cause.confirmation, false),
    );
    expect(decodeJson(welcome.element)!['name'], 'Dummy');
    final busy = seen['C_SO_NA_1 actcon negative']!;
    expect(busy.negative, isTrue);
    expect(decodeJson(busy.element), {'reason': 'busy', 'msg': 'pad 2'});
    expect(seen['M_RS_NA_1 periodic']!.cause, Cause.periodic);
    expect(decodeJson(seen['M_RS_NA_1 periodic']!.element)!['seq'], 7);
    expect(decodeTime(seen['C_TS_NA_1 actcon']!.element), 1796342400123);
    expect(seen['C_NC_NA_1 actcon']!.cause, Cause.confirmation);
    expect(decodeJson(seen['C_NC_NA_1 actcon']!.element), {'id': 41});
    final done = seen['C_NC_NA_1 actterm']!;
    expect((done.cause, done.negative), (Cause.termination, false));
    expect(decodeJson(done.element)!['data'], {'mode': 'remote'});
    final failed = seen['C_NC_NA_1 actterm negative']!;
    expect((failed.cause, failed.negative), (Cause.termination, true));
    expect(decodeJson(failed.element)!['msg'], 'unknown command');
  });

  test('a changed, foreign or misdirected datagram does not open', () {
    final first = unhex(entries('from_robot').first['datagram'] as String);
    final apci = Apci.parse(first)!;
    SecureChannel channel() => SecureChannel(session: session, keys: handheldKeys());

    for (var i = 0; i < first.length; i++) {
      final changed = Uint8List.fromList(first)..[i] ^= 1;
      final head = Apci.parse(changed);
      if (head == null) continue; // the start byte: not an APDU at all
      expect(channel().open(head, changed), isNull, reason: 'byte $i changed');
    }
    expect(channel().open(apci, first), isNotNull);
    // the handheld's own datagram, sent back at it
    final own = unhex(entries('from_handheld').first['datagram'] as String);
    expect(channel().open(Apci.parse(own)!, own), isNull);
    // another session's channel with the same keys
    final other = SecureChannel(session: session + 1, keys: handheldKeys());
    expect(other.open(apci, first), isNull);
  });

  test('the robot opens the end of the session, once', () {
    final keys = handheldKeys();
    final robot = SecureChannel(
      session: session,
      keys: SessionKeys(send: keys.receive, receive: keys.send),
    );
    final stop = unhex((vectors['stopdt_act'] as Map)['datagram'] as String);
    final apci = Apci.parse(stop)!;
    expect(apci.isFunction(UFunction.stopAct), isTrue);
    expect(apci.counter, (vectors['stopdt_act'] as Map)['counter']);
    expect(robot.open(apci, stop), isEmpty);
    expect(robot.open(apci, stop), isNull);
  });

  test('a refusal is the request\'s session number and one reason byte', () {
    final reject = unhex(vectors['startdt_rej'] as String);
    final apci = Apci.parse(reject)!;
    expect(apci.isFunction(UFunction.startRej), isTrue);
    expect(apci.session, session);
    expect(body(reject), [RejectReason.key]);
  });
}
