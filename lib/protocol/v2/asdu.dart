/// The unit of meaning of the teleop protocol v2 (docs/protocol-v2.md, section 5): a type, the
/// cause of transmission, the station it concerns and its information objects.
library;

import 'dart:typed_data';

import 'type_ids.dart';

/// "Whichever robot is at this address": what a handheld puts in the common address.
const anyStation = 0xFFFF;

/// One information object: which one of its kind, and its element.
class InfoObject {
  const InfoObject(this.address, this.element);

  final int address;
  final Uint8List element;
}

class Asdu {
  const Asdu({
    required this.type,
    required this.cause,
    this.negative = false,
    this.station = anyStation,
    required this.objects,
  });

  /// With one object at address 0, as every ASDU of today.
  Asdu.single(
    this.type,
    this.cause,
    Uint8List element, {
    this.negative = false,
    this.station = anyStation,
  }) : objects = [InfoObject(0, element)];

  /// Reads one ASDU. Null when the bytes are not exactly one (too few, some left over, no
  /// object) or its type or cause is not one of this version's.
  static Asdu? parse(Uint8List bytes) {
    if (bytes.length < _header) return null;
    final view = ByteData.sublistView(bytes);
    final type = TypeId.of(view.getUint8(0));
    final cause = Cause.of(view.getUint8(1) & _causeMask);
    final count = view.getUint8(4);
    if (type == null || cause == null || count == 0) return null;
    final objects = <InfoObject>[];
    var at = _header;
    for (var i = 0; i < count; i++) {
      if (at + 4 > bytes.length) return null;
      final address = view.getUint16(at, Endian.little);
      final length = view.getUint16(at + 2, Endian.little);
      at += 4;
      if (at + length > bytes.length) return null;
      objects.add(InfoObject(address, Uint8List.sublistView(bytes, at, at + length)));
      at += length;
    }
    if (at != bytes.length) return null;
    return Asdu(
      type: type,
      cause: cause,
      negative: view.getUint8(1) & _negative != 0,
      station: view.getUint16(2, Endian.little),
      objects: objects,
    );
  }

  static const _header = 5;
  static const _negative = 0x40;
  static const _causeMask = 0x3F;

  final TypeId type;
  final Cause cause;

  /// The P/N bit: refused, or failed.
  final bool negative;

  /// The common address: the robot's station, or [anyStation].
  final int station;
  final List<InfoObject> objects;

  /// The element of the first object.
  Uint8List get element => objects.first.element;

  Uint8List encode() {
    final out = BytesBuilder(copy: false);
    final head = ByteData(_header)
      ..setUint8(0, type.id)
      ..setUint8(1, cause.code | (negative ? _negative : 0))
      ..setUint16(2, station, Endian.little)
      ..setUint8(4, objects.length);
    out.add(head.buffer.asUint8List());
    for (final object in objects) {
      final lead = ByteData(4)
        ..setUint16(0, object.address, Endian.little)
        ..setUint16(2, object.element.length, Endian.little);
      out
        ..add(lead.buffer.asUint8List())
        ..add(object.element);
    }
    return out.takeBytes();
  }
}
