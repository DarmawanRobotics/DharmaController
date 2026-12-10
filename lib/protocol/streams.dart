/// Binary streams of the teleop protocol: camera JPEG, lidar points and the loaded route; over
/// protocol v2 also the map, the protective field's view and NeuPAN's plan.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'messages.dart';

const streamCamera = 1;
const streamLidar = 2;
const streamRoute = 3;

/// The streams only protocol v2 carries (docs/protocol-v2.md, types 5, 6 and 7): the map of the
/// registered clouds (`M_LM_NA_1`), the protective field's view (`M_FV_NA_1`) and NeuPAN's plan
/// (`M_NP_NA_1`). v1 has no stream id for them; their numbers here (0x100 and the v2 type) lie
/// beyond its stream byte, so no v1 chunk is ever taken for one.
const streamMap = 0x100 + 5;
const streamField = 0x100 + 6;
const streamPlan = 0x100 + 7;

/// The side cameras' points (`M_SC_NA_1`, type 8, proposed): v2 only, as the three above.
const streamSideCamera = 0x100 + 8;

/// `PSH1` magic, u8 stream, u32 frame, u16 chunk index, u16 chunk count (little-endian).
const headerSize = 13;
const _magic = [0x50, 0x53, 0x48, 0x31];

class StreamFrame {
  const StreamFrame(this.stream, this.frame, this.payload);

  final int stream;
  final int frame;
  final Uint8List payload;
}

/// One piece of a frame: which stream and frame, its place among the frame's pieces, its bytes.
class StreamChunk {
  const StreamChunk(this.stream, this.frame, this.index, this.count, this.data);

  /// Reads a v1 stream datagram; null when it is not one.
  static StreamChunk? parse(Uint8List datagram) {
    if (datagram.length < headerSize) return null;
    for (var i = 0; i < _magic.length; i++) {
      if (datagram[i] != _magic[i]) return null;
    }
    final header = ByteData.sublistView(datagram, 0, headerSize);
    return StreamChunk(
      header.getUint8(4),
      header.getUint32(5, Endian.little),
      header.getUint16(9, Endian.little),
      header.getUint16(11, Endian.little),
      Uint8List.sublistView(datagram, headerSize),
    );
  }

  final int stream;
  final int frame;
  final int index;
  final int count;
  final Uint8List data;
}

class _Partial {
  _Partial(this.frame, int count) : chunks = List<Uint8List?>.filled(count, null);

  final int frame;
  final List<Uint8List?> chunks;
  int received = 0;
}

/// Rebuilds chunked payloads per stream; an incomplete frame is dropped once a newer one starts.
class Reassembler {
  final _frames = <int, _Partial>{};

  /// Forgets unfinished frames (a new session starts its frame counters at 0 again).
  void reset() => _frames.clear();

  /// Adds one datagram; returns the payload once its frame is complete.
  StreamFrame? push(Uint8List datagram) {
    final chunk = StreamChunk.parse(datagram);
    return chunk == null ? null : add(chunk);
  }

  /// Adds one piece; returns the payload once its frame is complete.
  StreamFrame? add(StreamChunk chunk) {
    final StreamChunk(:stream, :frame, :index, :count) = chunk;
    if (count == 0 || index >= count) return null;

    var partial = _frames[stream];
    if (partial == null || partial.frame != frame) {
      if (partial != null && _isOlder(frame, partial.frame)) return null;
      partial = _Partial(frame, count);
      _frames[stream] = partial;
    }
    if (partial.chunks.length != count) return null;
    if (partial.chunks[index] == null) {
      partial.chunks[index] = chunk.data;
      partial.received++;
    }
    if (partial.received < count) return null;

    _frames.remove(stream);
    final builder = BytesBuilder(copy: false);
    for (final chunk in partial.chunks) {
      builder.add(chunk!);
    }
    return StreamFrame(stream, frame, builder.takeBytes());
  }

  /// True when [frame] is before [current] (u32 counters, wrap-around safe).
  static bool _isOlder(int frame, int current) {
    final distance = (current - frame) & 0xFFFFFFFF;
    return distance != 0 && distance < 0x80000000;
  }
}

/// Lidar payload: int16 x, y, z in centimetres per point, robot frame (base_link). The map's
/// payload is the same in the map frame.
Float32List decodePoints(Uint8List payload) {
  final count = payload.length ~/ 6;
  final out = Float32List(count * 3);
  if (payload.offsetInBytes.isEven && Endian.host == Endian.little) {
    // a straight view of the int16s (the payload is a fresh, aligned buffer): no per-value reads
    final values = Int16List.view(payload.buffer, payload.offsetInBytes, count * 3);
    for (var i = 0; i < values.length; i++) {
      out[i] = values[i] * 0.01;
    }
    return out;
  }
  final view = ByteData.sublistView(payload);
  for (var i = 0; i < count * 3; i++) {
    out[i] = view.getInt16(i * 2, Endian.little) / 100.0;
  }
  return out;
}

/// NeuPAN's plan payload: float32 x, y pairs in metres, little-endian, map frame: the poses it
/// drives next, nearest first. Empty for an empty frame (no plan); null for a frame that is not
/// whole pairs of finite numbers, which is no plan to draw.
Float32List? decodePlan(Uint8List payload) {
  if (payload.length % 8 != 0) return null;
  final view = ByteData.sublistView(payload);
  final out = Float32List(payload.length ~/ 4);
  for (var i = 0; i < out.length; i++) {
    final value = view.getFloat32(i * 4, Endian.little);
    if (!value.isFinite) return null;
    out[i] = value;
  }
  return out;
}

/// Route payload: JSON {"t": "route", "points": [[x, y, dwell_sec], ...]} in the map frame.
List<RoutePoint> decodeRoute(Uint8List payload) {
  try {
    final json = jsonDecode(utf8.decode(payload));
    final points = json is Map ? json['points'] : null;
    if (points is! List) return const [];
    final route = <RoutePoint>[];
    for (final p in points) {
      if (p is List && p.length >= 2 && p[0] is num && p[1] is num) {
        final dwell = p.length > 2 && p[2] is num ? (p[2] as num).toDouble() : 0.0;
        route.add(RoutePoint((p[0] as num).toDouble(), (p[1] as num).toDouble(), dwell));
      }
    }
    return route;
  } on FormatException {
    return const [];
  }
}

/// Field view payload: one JSON object `{"t": "field", "state": ..., ...}` in the robot frame
/// ([FieldView]), come at [at]; null when it is none.
FieldView? decodeField(Uint8List payload, {required DateTime at}) {
  try {
    return FieldView.fromJson(jsonDecode(utf8.decode(payload)), at: at);
  } on FormatException {
    return null;
  }
}

/// Side camera payload: one JSON object `{"layer": "side_camera", "points": ..., "near": ...}` in
/// the robot frame ([SideCameraView]), come at [at]; null when it is none.
SideCameraView? decodeSideCamera(Uint8List payload, {required DateTime at}) {
  try {
    return SideCameraView.fromJson(jsonDecode(utf8.decode(payload)), at: at);
  } on FormatException {
    return null;
  }
}
