/// The elements of the information objects (docs/protocol-v2.md, sections 5 and 6): what the
/// bytes of an object mean, by the type of its ASDU.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../streams.dart';
import 'type_ids.dart';

/// The most bytes of a stream in one APDU, as in v1.
const segmentSize = 1200;

/// Three float32: the sticks (vx, vy, wz) or the pan-tilt-zoom speeds.
Uint8List encodeTriple(double a, double b, double c) {
  final view = ByteData(12)
    ..setFloat32(0, a, Endian.little)
    ..setFloat32(4, b, Endian.little)
    ..setFloat32(8, c, Endian.little);
  return view.buffer.asUint8List();
}

(double, double, double)? decodeTriple(Uint8List element) {
  if (element.length != 12) return null;
  final view = ByteData.sublistView(element);
  return (
    view.getFloat32(0, Endian.little),
    view.getFloat32(4, Endian.little),
    view.getFloat32(8, Endian.little),
  );
}

/// A clock reading in milliseconds, uint64.
Uint8List encodeTime(int milliseconds) {
  final view = ByteData(8)..setUint64(0, milliseconds, Endian.little);
  return view.buffer.asUint8List();
}

int? decodeTime(Uint8List element) {
  if (element.length != 8) return null;
  return ByteData.sublistView(element).getUint64(0, Endian.little);
}

/// A JSON object in UTF-8, with the field names of v1.
Uint8List encodeJson(Map<String, Object?> value) => utf8.encode(jsonEncode(value));

Map<String, dynamic>? decodeJson(Uint8List element) {
  try {
    final value = jsonDecode(utf8.decode(element));
    return value is Map<String, dynamic> ? value : null;
  } on FormatException {
    return null;
  }
}

/// The stream a segment type carries: v1's stream for the camera, the lidar and the route, and
/// for the map, the field view and NeuPAN's plan, which v1 does not carry, ids of their own
/// beyond its stream byte; null for a type that is not a stream.
int? streamOf(TypeId type) => switch (type) {
  TypeId.cameraFrame => streamCamera,
  TypeId.lidarScan => streamLidar,
  TypeId.routePoints => streamRoute,
  TypeId.lidarMap => streamMap,
  TypeId.fieldView => streamField,
  TypeId.neupanPlan => streamPlan,
  TypeId.sideCamera => streamSideCamera,
  _ => null,
};

/// A piece of a frame: frame number (uint32), index and count (uint16), then its bytes.
Uint8List encodeSegment(int frame, int index, int count, Uint8List data) {
  final out = Uint8List(8 + data.length)..setAll(8, data);
  ByteData.sublistView(out)
    ..setUint32(0, frame, Endian.little)
    ..setUint16(4, index, Endian.little)
    ..setUint16(6, count, Endian.little);
  return out;
}

/// The piece in a segment [element] of a stream [type]; null when it is not one.
StreamChunk? decodeSegment(TypeId type, Uint8List element) {
  final stream = streamOf(type);
  if (stream == null || element.length < 8) return null;
  final view = ByteData.sublistView(element);
  return StreamChunk(
    stream,
    view.getUint32(0, Endian.little),
    view.getUint16(4, Endian.little),
    view.getUint16(6, Endian.little),
    Uint8List.sublistView(element, 8),
  );
}
