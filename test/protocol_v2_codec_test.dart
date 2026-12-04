import 'dart:typed_data';

import 'package:flutter_teleop/protocol/streams.dart';
import 'package:flutter_teleop/protocol/v2/apci.dart';
import 'package:flutter_teleop/protocol/v2/asdu.dart';
import 'package:flutter_teleop/protocol/v2/elements.dart';
import 'package:flutter_teleop/protocol/v2/type_ids.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/hex.dart';

void main() {
  group('APCI', () {
    test('is 16 bytes: start, version, format, control, session, counter', () {
      final bytes = const Apci.information(0x1A2B3C4D, 0x0102030405).encode();
      expect(hex(bytes), '680200004d3c2b1a0504030201000000');
      final back = Apci.parse(bytes)!;
      expect(back.version, protocolVersion);
      expect(back.isInformation, isTrue);
      expect(back.session, 0x1A2B3C4D);
      expect(back.counter, 0x0102030405);
    });

    test('an unnumbered one names its function', () {
      final bytes = const Apci.unnumbered(UFunction.startAct, 7).encode();
      expect(hex(bytes), '68020307070000000000000000000000');
      final back = Apci.parse(bytes)!;
      expect(back.isInformation, isFalse);
      expect(back.isFunction(UFunction.startAct), isTrue);
      expect(back.isFunction(UFunction.stopAct), isFalse);
    });

    test('what is not an APDU is not read', () {
      final good = const Apci.information(1, 2).encode();
      expect(Apci.parse(Uint8List(0)), isNull);
      expect(Apci.parse(Uint8List.sublistView(good, 0, 15)), isNull, reason: 'too short');
      expect(Apci.parse(Uint8List.fromList(good)..[0] = 0x7B), isNull, reason: 'a v1 message');
      expect(
        Apci.parse(Uint8List.fromList(good)..[15] = 0x80),
        isNull,
        reason: 'counter past 2^63',
      );
      // another version is read, so that it can be refused
      expect(Apci.parse(Uint8List.fromList(good)..[1] = 3)!.version, 3);
    });
  });

  group('ASDU', () {
    test('goes to bytes and back', () {
      final asdu = Asdu(
        type: TypeId.namedCommand,
        cause: Cause.termination,
        negative: true,
        station: 1,
        objects: [InfoObject(0, unhex('0102')), InfoObject(513, Uint8List(0))],
      );
      final bytes = asdu.encode();
      expect(
        hex(bytes),
        '2f4a010002'
        '000002000102'
        '01020000',
      );
      final back = Asdu.parse(bytes)!;
      expect(back.type, TypeId.namedCommand);
      expect(back.cause, Cause.termination);
      expect(back.negative, isTrue);
      expect(back.station, 1);
      expect(back.objects.map((o) => o.address), [0, 513]);
      expect(hex(back.element), '0102');
      expect(back.objects[1].element, isEmpty);
    });

    test('a handheld addresses whichever robot is there', () {
      final asdu = Asdu.single(TypeId.joystick, Cause.activation, encodeTriple(0.5, 0, -1));
      expect(asdu.station, anyStation);
      expect(asdu.negative, isFalse);
      expect(Asdu.parse(asdu.encode())!.station, 0xFFFF);
    });

    test('bytes that are not exactly one ASDU are not read', () {
      final good = Asdu.single(TypeId.test, Cause.activation, encodeTime(5)).encode();
      expect(Asdu.parse(good), isNotNull);
      for (var length = 0; length < good.length; length++) {
        expect(Asdu.parse(Uint8List.sublistView(good, 0, length)), isNull, reason: '$length bytes');
      }
      expect(Asdu.parse(Uint8List.fromList([...good, 0])), isNull, reason: 'a byte left over');
      expect(Asdu.parse(Uint8List.fromList(good)..[0] = 200), isNull, reason: 'unknown type');
      expect(Asdu.parse(Uint8List.fromList(good)..[1] = 2), isNull, reason: 'unknown cause');
      expect(Asdu.parse(Uint8List.fromList(good)..[4] = 0), isNull, reason: 'no object');
      expect(Asdu.parse(Uint8List.fromList(good)..[4] = 2), isNull, reason: 'an object missing');
      expect(Asdu.parse(Uint8List.fromList(good)..[7] = 200), isNull, reason: 'element too long');
    });

    test('every type and cause has its own number', () {
      expect(TypeId.values.map((t) => t.id).toSet().length, TypeId.values.length);
      expect(TypeId.values.map((t) => t.label).toSet().length, TypeId.values.length);
      for (final type in TypeId.values) {
        expect(TypeId.of(type.id), type);
        expect(type.label, matches(type.id < 45 ? r'^M_[A-Z]{2}_NA_1$' : r'^C_[A-Z]{2}_NA_1$'));
      }
      for (final cause in Cause.values) {
        expect(Cause.of(cause.code), cause);
        expect(cause.code, lessThan(0x40));
      }
    });
  });

  group('elements', () {
    test('three speeds are three float32', () {
      final element = encodeTriple(0.5, -0.25, 1);
      expect(
        hex(element),
        '0000003f'
        '000080be'
        '0000803f',
      );
      expect(decodeTriple(element), (0.5, -0.25, 1.0));
      expect(decodeTriple(Uint8List(11)), isNull);
      expect(decodeTriple(Uint8List(13)), isNull);
    });

    test('a time is a uint64 of milliseconds', () {
      expect(hex(encodeTime(1796342400123)), '7bc4593ea2010000');
      expect(decodeTime(encodeTime(1796342400123)), 1796342400123);
      expect(decodeTime(Uint8List(7)), isNull);
    });

    test('JSON is an object or nothing', () {
      expect(decodeJson(encodeJson({'id': 3, 'name': 'estop'})), {'id': 3, 'name': 'estop'});
      expect(decodeJson(Uint8List.fromList('[1]'.codeUnits)), isNull);
      expect(decodeJson(Uint8List.fromList('{"a":'.codeUnits)), isNull);
      expect(decodeJson(Uint8List.fromList([0xFF, 0xFE])), isNull);
    });

    test('a segment says which piece of which frame it is', () {
      final element = encodeSegment(9, 2, 3, unhex('aabb'));
      expect(
        hex(element),
        '09000000'
        '0200'
        '0300'
        'aabb',
      );
      final chunk = decodeSegment(TypeId.lidarScan, element)!;
      expect((chunk.stream, chunk.frame, chunk.index, chunk.count), (streamLidar, 9, 2, 3));
      expect(hex(chunk.data), 'aabb');
      expect(decodeSegment(TypeId.cameraFrame, element)!.stream, streamCamera);
      expect(decodeSegment(TypeId.routePoints, element)!.stream, streamRoute);
      expect(decodeSegment(TypeId.robotState, element), isNull, reason: 'not a stream');
      expect(decodeSegment(TypeId.cameraFrame, Uint8List(7)), isNull);
    });

    test('segments make the frame again', () {
      final picture = Uint8List.fromList(List.generate(2560, (i) => i & 0xFF));
      final reassembler = Reassembler();
      StreamFrame? frame;
      for (final index in [2, 0, 1]) {
        final from = index * segmentSize;
        final to = from + segmentSize < picture.length ? from + segmentSize : picture.length;
        final element = encodeSegment(4, index, 3, Uint8List.sublistView(picture, from, to));
        frame = reassembler.add(decodeSegment(TypeId.cameraFrame, element)!);
      }
      expect(frame!.stream, streamCamera);
      expect(frame.payload, picture);
    });
  });
}
