import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../app/services.dart';
import '../../net/teleop_client.dart';
import '../../protocol/messages.dart';

/// The protective field's size in the settings (`field_size`, docs/protocol-v2.md): what the
/// robot uses now, the operator's changes, the command under way and what its answer said
/// (refused, not saved, reset to the profile). What the robot says is the truth: the answer's
/// data, or the field view's `settings` when they come; never what was sent. [read] asks for the
/// sizes; [dispose] lets a late answer go.
class FieldSizeControl extends ChangeNotifier {
  FieldSizeControl(this.s);

  final Services s;

  TeleopClient get client => s.client;

  /// Metre sizes below this are amber: the robot's own legs are filtered up to 0.05 m beside the
  /// body.
  static const lowBelow = 0.05;

  /// Two sizes this close are the same.
  static const _same = 1e-6;

  /// The sizes the robot uses now; null until it said them.
  FieldSize? inUse;

  /// The operator's changes not sent yet, by name, in the robot's units (m, rad).
  final Map<String, double> _edits = {};

  /// A `field_size` waits for the robot's answer.
  bool waiting = false;

  /// Why the robot refused the last `field_size`, word for word; null when it did not.
  String? refusal;

  /// The robot's message when the last answer's data said `saved: false` (the sizes apply now but
  /// are lost at the next restart), word for word; null when they were saved or it did not say.
  String? unsaved;

  /// The robot's message after a Reset to the profile went through (the saved sizes are gone; the
  /// profile's apply after Dharma restarts), word for word; null otherwise.
  String? resetNote;

  /// Counts the commands sent: the answer to one sent before the tab closed changes nothing.
  int _asked = 0;

  /// The largest size the robot takes for [name] (the smallest is 0): m, and rad for the turn.
  static double maxOf(String name) => switch (name) {
    'margin' || 'remote_margin' => 2,
    _ => 1,
  };

  /// [name] is shown in degrees (the turn's margin); the others are metres.
  static bool inDegrees(String name) => name == 'yaw_margin';

  /// [value] of [name] in the units shown: centimetres, or degrees.
  static double _shown(String name, double value) =>
      inDegrees(name) ? value * 180 / math.pi : value * 100;

  /// [shown] units of [name] in the robot's: metres, or radians.
  static double _fromShown(String name, num shown) =>
      inDegrees(name) ? shown * math.pi / 180 : shown / 100;

  /// [value] as the settings show it: metres to two decimals, degrees to one (none when whole).
  static String format(String name, double value) {
    if (!inDegrees(name)) return '${value.toStringAsFixed(2)} m';
    final degrees = (_shown(name, value) * 10).round() / 10;
    return degrees == degrees.roundToDouble()
        ? '${degrees.round()}°'
        : '${degrees.toStringAsFixed(1)}°';
  }

  /// A metre size below [lowBelow]: amber.
  static bool low(String name, double value) => !inDegrees(name) && value < lowBelow - _same;

  /// [value] of [name] one step up or down (1 cm, 1 degree) from what the settings show of it,
  /// onto whole steps, within the robot's range.
  static double stepped(String name, double value, {required bool up}) {
    final shown = inDegrees(name)
        ? (_shown(name, value) * 10).round() / 10
        : _shown(name, value).roundToDouble();
    final next = up ? (shown + _same).floor() + 1 : (shown - _same).ceil() - 1;
    return _fromShown(name, next).clamp(0.0, maxOf(name));
  }

  /// The change of [name] that waits to be sent, while it differs from what is in use now.
  double? edited(String name) {
    final edit = _edits[name], now = inUse?[name];
    return edit != null && now != null && (edit - now).abs() >= _same ? edit : null;
  }

  /// The value of [name] the steppers start from: the change, else what is in use.
  double? current(String name) => edited(name) ?? inUse?[name];

  /// What Terapkan sends: the changed sizes only.
  Map<String, double> get changes => {for (final name in FieldSize.names) name: ?edited(name)};

  /// What Reset to the profile sends, alone: the robot removes its saved sizes.
  static const resetArgs = {'reset': true};

  bool get canStep => inUse != null && !waiting;
  bool get canApply => !waiting && changes.isNotEmpty;

  /// Reset to the profile does not depend on the sizes: on whenever the tab shows and the robot is
  /// not asked; a robot that cannot says why.
  bool get canReset => !waiting;

  /// The tab opened: a field view already here says what is in use, and `field_size {}` asks the
  /// robot for its sizes.
  void read() {
    inUse = client.fieldView.value?.settings;
    client.fieldView.addListener(_follow);
    unawaited(_send(const {}));
  }

  /// One step of [name] up or down. A step that reaches or passes the size in use lands on it:
  /// no change is left.
  void step(String name, {required bool up}) {
    final now = inUse?[name];
    if (now == null || waiting) return;
    final from = current(name)!;
    final next = stepped(name, from, up: up);
    final back = up ? from < now && next >= now - _same : from > now && next <= now + _same;
    if (back || (next - now).abs() < _same) {
      _edits.remove(name);
    } else {
      _edits[name] = next;
    }
    notifyListeners();
  }

  /// Terapkan: the changed sizes go to the robot.
  void apply() {
    if (canApply) unawaited(_send(changes));
  }

  /// Reset to the profile (asked first by the tab): `field_size {"reset": true}`. The sizes in use
  /// stay until Dharma restarts.
  void resetToProfile() {
    if (canReset) unawaited(_send(resetArgs));
  }

  /// A field view's `settings` are what the robot uses now (a view without them changes nothing).
  void _follow() {
    final settings = client.fieldView.value?.settings;
    if (settings == null) return;
    inUse = settings;
    notifyListeners();
  }

  /// Sends `field_size` with [args] (none: only read them). Its answer's data are the sizes until
  /// the field view says them; `saved: false` in them, or a reset that went through, shows with
  /// the robot's message; a refusal shows as the robot said it. The changes go after an answer:
  /// the settings show what the robot says, not what was sent.
  Future<void> _send(Map<String, Object?> args) async {
    final ask = ++_asked;
    waiting = true;
    refusal = unsaved = resetNote = null;
    notifyListeners();
    final result = await client.command('field_size', args);
    if (ask != _asked) return;
    waiting = false;
    if (result.ok) {
      // the answer does not say which margin is in use: the view does
      final data = FieldSize.fromJson(result.data)?.withInRemote(inUse?.inRemote);
      if (data != null) inUse = data;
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
    client.fieldView.removeListener(_follow);
    super.dispose();
  }
}
