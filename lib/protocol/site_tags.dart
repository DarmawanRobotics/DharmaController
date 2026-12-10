import 'package:flutter/foundation.dart';

import 'json_fields.dart';

/// One AprilTag of the active site, as the state's `tags` says it (docs/briefs/tag-record.md):
/// declared by its name, marker id and size, and saved as a map pose once recorded. Every tag is
/// `tag36h11`; the app never asks for or sends a family. An entry of an older tags file holds a
/// pose only: id -1, family `""`, size 0 ([declared] false).
@immutable
class SiteTag {
  const SiteTag({
    required this.name,
    required this.id,
    required this.size,
    this.family = 'tag36h11',
    this.role = '',
    this.surveyed = false,
    this.x,
    this.y,
    this.yaw,
    this.frame = '',
  });

  /// Null unless [json] is a tag with a name, a whole id and a size (-1 and 0 for an entry
  /// without a declaration).
  static SiteTag? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name'];
    final id = json['id'];
    final size = asNum(json['size']);
    if (name is! String || name.isEmpty || size == null) return null;
    if (id is! num || !id.isFinite || id != id.roundToDouble()) return null;
    final surveyed = json['surveyed'] == true;
    return SiteTag(
      name: name,
      id: id.toInt(),
      size: size,
      family: asStr(json['family'], 'tag36h11'),
      role: asStr(json['role']),
      surveyed: surveyed,
      // the pose only with a saved one
      x: surveyed ? asNum(json['x']) : null,
      y: surveyed ? asNum(json['y']) : null,
      yaw: surveyed ? asNum(json['yaw']) : null,
      frame: asStr(json['frame']),
    );
  }

  final String name;

  /// The marker id, 0..586; -1 for an entry without a declaration.
  final int id;

  /// The edge of the black square, m; 0 for an entry without a declaration.
  final double size;
  final String family;

  /// `""`, or `"dock"` for the charger's tag (at most one per site).
  final String role;

  /// The tag has a saved map pose.
  final bool surveyed;

  /// Its saved pose: m in the map frame and the way the printed tag faces (rad); null unless
  /// [surveyed].
  final double? x;
  final double? y;
  final double? yaw;

  /// The robot's own key for it: never shown, never sent.
  final String frame;

  bool get dock => role == 'dock';

  /// Declared with a marker id and a size: an entry of an older file holds a pose only (id -1,
  /// size 0); recording it with the id of its frame declares it and keeps its pose.
  bool get declared => id >= 0 && size > 0;

  /// The marker id in [frame] (`tag36h11:7`: 7); null when the frame carries none (a frame written
  /// by hand, `tag_1`).
  int? get frameId => TagRules.frameIdOf(frame);

  /// Surveyed with a whole pose: drawn on the map.
  bool get placed => surveyed && x != null && y != null && yaw != null;

  @override
  bool operator ==(Object other) =>
      other is SiteTag &&
      other.name == name &&
      other.id == id &&
      other.size == size &&
      other.family == family &&
      other.role == role &&
      other.surveyed == surveyed &&
      other.x == x &&
      other.y == y &&
      other.yaw == yaw &&
      other.frame == frame;

  @override
  int get hashCode => Object.hash(name, id, size, family, role, surveyed, x, y, yaw, frame);
}

/// The state's `tags` as the site's tags: null when the key is absent (not known yet), or when it
/// carries the camera's rows of an older robot ([tagsFrom]); empty when the site has none. A
/// malformed entry is left out.
List<SiteTag>? siteTagsFrom(Object? value) {
  if (value is! List) return null;
  if (value.isNotEmpty && value.every((entry) => entry is List)) return null;
  return [for (final entry in value) ?SiteTag.fromJson(entry)];
}

/// Looks up interface text: a key and the values of its `{name}` places.
typedef TagWords = String Function(String key, [Map<String, Object> args]);

/// The robot's rules for a tag (the brief's), checked before anything is sent, and the answers
/// that are no plain success or refusal.
abstract final class TagRules {
  static const maxName = 48;
  static const maxId = 586;
  static const minCm = 1.0;
  static const maxCm = 200.0;

  /// How long the handheld waits for `record_tag`'s answer: the robot answers "running", waits up
  /// to 10 s for the tag to come into view and records it for 2 s; up to 90 s like `load_site`.
  static const recordWait = Duration(seconds: 90);

  /// A frame of a tag family and a marker id (`tag36h11:9`), the robot's key of a tag.
  static final _frame = RegExp(r'^tag[A-Za-z0-9]*:(\d+)$');

  /// The marker id in [frame] when it is a `tag36h11` frame (`tag36h11:7`: 7), else null.
  static int? frameIdOf(String frame) {
    if (!frame.startsWith('tag36h11:')) return null;
    final id = _frame.firstMatch(frame)?.group(1);
    return id == null ? null : int.tryParse(id);
  }

  /// Why [name] cannot be a tag's name in a site with [others] (the other tags), or null. [id]:
  /// the marker id the name goes with, when known: a tag may be named after its own frame (an
  /// entry of an older file), never after another's.
  static String? nameError(String name, Iterable<SiteTag> others, TagWords t, {int? id}) {
    final length = name.runes.length;
    if (length < 1 ||
        length > maxName ||
        name.contains('\n') ||
        name.contains('\r') ||
        name.trim() != name) {
      return t('tag_name_invalid');
    }
    // a name like a frame (`tag36h11:9`) would be taken for that tag's frame
    if (_frame.hasMatch(name) && (id == null || frameIdOf(name) != id)) {
      return t('tag_name_frame_like');
    }
    if (others.any((tag) => tag.name == name)) return t('tag_name_taken');
    final owner = others.where((tag) => tag.frame == name).firstOrNull;
    if (owner != null) return t('tag_name_frame', {'name': owner.name});
    return null;
  }

  /// [text] as a marker id, or null when it is no whole number.
  static int? parseId(String text) => int.tryParse(text.trim());

  /// Why [id] cannot be a tag's id beside [others], or null.
  static String? idError(int? id, Iterable<SiteTag> others, TagWords t) {
    if (id == null || id < 0 || id > maxId) return t('tag_id_invalid');
    final owner = others.where((tag) => tag.id == id).firstOrNull;
    return owner == null ? null : t('tag_id_taken', {'name': owner.name});
  }

  /// [text] in cm (a comma for the decimal point too), or null.
  static double? parseCm(String text) {
    final value = double.tryParse(text.trim().replaceAll(',', '.'));
    return value != null && value.isFinite ? value : null;
  }

  /// Why [cm] cannot be a tag's size, or null.
  static String? sizeError(double? cm, TagWords t) =>
      cm == null || cm < minCm || cm > maxCm ? t('tag_size_invalid') : null;

  /// Why the tag cannot be the charger's ([dock]) beside [others]: one per site.
  static String? dockError(bool dock, Iterable<SiteTag> others, TagWords t) {
    if (!dock) return null;
    final owner = others.where((tag) => tag.dock).firstOrNull;
    return owner == null ? null : t('tag_dock_taken', {'name': owner.name});
  }

  /// [cm] as the robot takes a size, m (to 0.1 mm: no float noise such as 0.16199999).
  static double metres(double cm) => (cm * 100).round() / 10000;

  /// A size in m as the handheld shows it, cm with at most one decimal: `16.2`, `10`.
  static String cm(double metres) {
    final text = (metres * 100).toStringAsFixed(1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  /// `record_tag`'s answer: the tag is in the list but not recorded this time (not in view, ...):
  /// declared but not recorded, or for a tag surveyed before, its previous pose kept.
  static bool keptNotRecorded(String message) =>
      message.contains(' declared but not recorded: ') ||
      message.contains(' not recorded again, its previous pose stays: ');

  /// `record_tag`'s answer: the robot is localized from this very tag, which it cannot record
  /// until it is localized again without it (the dock, another tag, a pose estimate).
  static bool localizedFromIt(String message) =>
      keptNotRecorded(message) && message.contains(': the robot is localized from this tag');

  /// `record_tag`'s refusal for a name that is already declared otherwise (another id or size, or
  /// a pose without declaration): `"replace": true` declares it anew, without its old pose.
  static bool replaceOffered(String message) => message.endsWith(': replace declares it anew');

  /// `edit_tag`'s answer: a new id or size cleared the saved pose.
  static bool notSurveyedAnyMore(String message) =>
      message.contains(' changed, not surveyed any more');
}
