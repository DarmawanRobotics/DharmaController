import 'json_fields.dart';

/// `state.tags`: rows of [id, x0, y0, x1, y1, x2, y2, x3, y3]; broken rows are skipped.
List<Tag> tagsFrom(Object? value) {
  if (value is! List) return const [];
  final out = <Tag>[];
  for (final row in value) {
    if (row is! List || row.length != 9) continue;
    final numbers = [for (final v in row) asNum(v)];
    if (numbers.contains(null)) continue;
    out.add(Tag(numbers.first!.round(), [for (final v in numbers.skip(1)) v!]));
  }
  return out;
}

/// An AprilTag in the camera image.
class Tag {
  const Tag(this.id, this.corners);

  final int id;

  /// x0, y0, ... x3, y3 as fractions of the image width and height.
  final List<double> corners;
}

/// `state.people`: the robot's person detection (person_detector_node).
class PeopleStatus {
  const PeopleStatus({
    required this.on,
    required this.state,
    this.count,
    this.latencyMs = 0,
    this.age,
    this.backend = '',
    this.error = '',
    this.boxes = const [],
  });

  /// Null unless the robot sent a people object.
  static PeopleStatus? fromJson(Object? json) {
    if (json is! Map) return null;
    return PeopleStatus(
      on: json['on'] == true,
      state: asStr(json['state'], 'offline'),
      count: asNum(json['count'])?.round(),
      latencyMs: asNum(json['ms'])?.round() ?? 0,
      age: asNum(json['age'])?.round(),
      backend: asStr(json['backend']),
      error: asStr(json['error']),
      boxes: _personBoxes(json['boxes']),
    );
  }

  static List<PersonBox> _personBoxes(Object? json) {
    if (json is! List) return const [];
    final boxes = <PersonBox>[];
    for (final row in json) {
      if (row is! List || row.length != 5) continue;
      final v = [for (final x in row) asNum(x)];
      if (v.contains(null)) continue;
      boxes.add(PersonBox(v[0]!, v[1]!, v[2]!, v[3]!, v[4]!));
    }
    return boxes;
  }

  final bool on;

  /// People in the last frame, as fractions of the image; empty when that frame is old.
  final List<PersonBox> boxes;

  /// loading, running, off, error, or offline (the robot stopped hearing from the detector).
  final String state;

  /// People in the last frame the robot looked at; null before the first.
  final int? count;
  final int latencyMs;

  /// Seconds since that frame; null when unknown.
  final int? age;

  /// What runs the model, e.g. onnxruntime-cpu.
  final String backend;
  final String error;
}

/// A detected person: corners as fractions of the camera image, and the detector's score.
class PersonBox {
  const PersonBox(this.x1, this.y1, this.x2, this.y2, this.score);

  final double x1, y1, x2, y2, score;
}
