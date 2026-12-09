/// Why a layer of the map waits or is unavailable (the robot state's `layers.<name>.reason`, one
/// line in English) in the handheld's own words, where it knows the reason.
library;

import 'refusal_words.dart' show Words;

/// The reasons the handheld knows, by how they start or what they name, and their keys. The
/// robot adds details after a colon (`no map -> odom yet: ...`).
final _reasons = <(RegExp, String)>[
  (RegExp(r'^(no map\s*->\s*odom|not localized)', caseSensitive: false), 'layer_why_not_localized'),
  (RegExp(r'^no registered cloud yet', caseSensitive: false), 'layer_why_no_cloud'),
  (RegExp(r'^no registered cloud', caseSensitive: false), 'layer_why_not_lio'),
  (RegExp(r'odometry restarted', caseSensitive: false), 'layer_why_restarted'),
  (RegExp(r'\bTF\b'), 'layer_why_tf'),
];

/// [reason] in the words of [t] when it is one the handheld knows; else as the robot said it.
String layerReasonText(Words t, String reason) {
  for (final (pattern, key) in _reasons) {
    if (pattern.hasMatch(reason)) return t(key);
  }
  return reason;
}
