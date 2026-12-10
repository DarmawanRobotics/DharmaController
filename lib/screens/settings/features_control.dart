import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../app/services.dart';
import '../../net/teleop_client.dart';
import '../../protocol/messages.dart';

/// The S10's safety features in the settings (`features`, docs/protocol-v2.md): what the robot
/// uses now, the operator's changes, the command under way and what its answer said. Modelled on
/// the field size: the robot's answer is the truth, never what was sent.
class FeaturesControl extends ChangeNotifier {
  FeaturesControl(this.s);

  final Services s;

  TeleopClient get client => s.client;

  /// The range and the step of each number, in the robot's units (m, degrees, s, m/s, rad/s).
  static const ranges = <String, (double, double, double)>{
    'make_room.pre_turn_distance': (0.0, 0.30, 0.01),
    'make_room.max_distance': (0.20, 1.00, 0.05),
    'retreat.distance': (0.10, 0.50, 0.05),
    'retreat.max_angle_deg': (0.0, 75.0, 5.0),
    'retreat.after_sec': (0.5, 5.0, 0.5),
    'static_pass.margin': (0.0, 0.10, 0.01),
    'static_pass.lateral_margin': (0.0, 0.10, 0.01),
    'static_pass.slow_distance': (0.20, 1.00, 0.05),
    'static_pass.slow_speed': (0.10, 0.50, 0.05),
    'pivot.min_rate': (0.3, 1.0, 0.1),
    'detour.max_offset': (0.5, 3.0, 0.1),
  };

  static const _same = 1e-6;

  /// The features the robot offers and uses now; null until it said them.
  Map<String, Feature>? inUse;

  /// The changes not sent yet, by `feature.key` (`enabled` a bool, the others numbers).
  final Map<String, Object> _edits = {};

  bool waiting = false;
  String? refusal;
  String? unsaved;
  String? resetNote;
  int _asked = 0;

  /// [key] (`max_angle_deg`) is shown in degrees; the others in cm.
  static bool inDegrees(String key) => key.endsWith('_deg');

  /// [value] of [key] as the tab shows it: `10 cm`, `60°`, `2.0 s`, `0.30 m/s`,
  /// `0.6 rad/s · 34°/s`, `1.5 m`.
  static String format(String key, double value) => switch (key) {
    _ when inDegrees(key) => '${value.round()}°',
    'after_sec' => '${value.toStringAsFixed(1)} s',
    'slow_speed' => '${value.toStringAsFixed(2)} m/s',
    'min_rate' => '${value.toStringAsFixed(1)} rad/s · ${(value * 180 / math.pi).round()}°/s',
    'max_offset' => '${value.toStringAsFixed(1)} m',
    _ => '${(value * 100).round()} cm',
  };

  /// [value] one step up or down, onto whole steps, within the range of [path].
  static double stepped(String path, double value, {required bool up}) {
    final (low, high, step) = ranges[path]!;
    final steps = value / step;
    final next = up ? (steps + _same).floor() + 1 : (steps - _same).ceil() - 1;
    // rounded to the step's decimals: 0.15, not 0.15000000000000002
    return (((next * step) * 1000).round() / 1000).clamp(low, high);
  }

  Object? _now(String feature, String key) {
    final now = inUse?[feature];
    return key == 'enabled' ? now?.enabled : now?.numbers[key];
  }

  /// The change of [feature].[key] waiting to go, while it differs from what is in use.
  Object? edited(String feature, String key) {
    final edit = _edits['$feature.$key'], now = _now(feature, key);
    if (edit == null || now == null) return null;
    if (edit is double && now is double) return (edit - now).abs() >= _same ? edit : null;
    return edit != now ? edit : null;
  }

  /// The value the tab shows and steps from: the change, else what is in use.
  Object? current(String feature, String key) => edited(feature, key) ?? _now(feature, key);

  /// The switch of [feature] as shown now: its steppers are grey while it is off.
  bool on(String feature) => current(feature, 'enabled') == true;

  /// What Terapkan sends: per feature, only the changed keys.
  Map<String, Map<String, Object>> get changes {
    final out = <String, Map<String, Object>>{};
    for (final feature in FeatureKeys.all) {
      for (final key in ['enabled', ...FeatureKeys.numbers[feature]!]) {
        final edit = edited(feature, key);
        if (edit != null) (out[feature] ??= {})[key] = edit;
      }
    }
    return out;
  }

  static const resetArgs = {'reset': true};

  bool get canEdit => inUse != null && !waiting;
  bool get canApply => !waiting && changes.isNotEmpty;
  bool get canReset => !waiting;

  /// The tab opened: `features {}` reads them.
  void read() => unawaited(_send(const {}));

  void setEnabled(String feature, bool value) {
    if (!canEdit) return;
    _edits['$feature.enabled'] = value;
    notifyListeners();
  }

  void step(String feature, String key, {required bool up}) {
    final from = current(feature, key);
    if (!canEdit || from is! double) return;
    _edits['$feature.$key'] = stepped('$feature.$key', from, up: up);
    notifyListeners();
  }

  void apply() {
    if (canApply) unawaited(_send(changes));
  }

  void resetToProfile() {
    if (canReset) unawaited(_send(resetArgs));
  }

  Future<void> _send(Map<String, Object?> args) async {
    final ask = ++_asked;
    waiting = true;
    refusal = unsaved = resetNote = null;
    notifyListeners();
    final result = await client.command('features', args);
    client.keepFeatures(result); // the drive screen's pivot buttons follow
    if (ask != _asked) return;
    waiting = false;
    if (result.ok) {
      final data = Features.fromJson(result.data);
      if (data != null) inUse = data.features;
      if (args.containsKey('reset')) {
        resetNote = result.message;
      } else if (data?.saved == false) {
        unsaved = result.message;
      }
    } else if (!result.cancelled) {
      refusal = result.message.isEmpty ? s.t('failed') : result.message;
    }
    if (args.isNotEmpty) _edits.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _asked++;
    super.dispose();
  }
}
