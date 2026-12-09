import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../app/services.dart';
import '../../net/teleop_client.dart';
import '../../protocol/messages.dart';

/// The protective field's size from the drive screen (`field_size`, docs/protocol-v2.md): what
/// the robot uses now, the sizes read when the panel opened, the operator's changes and the
/// command under way. What the robot says is the truth: the field view's `settings`, or the
/// answer's data until settings come; never what was sent.
class FieldSizeControl extends ChangeNotifier {
  FieldSizeControl(this.s);

  final Services s;

  TeleopClient get client => s.client;

  /// Metre sizes below this are amber: the robot's own legs are filtered up to 0.05 m beside the
  /// body.
  static const lowBelow = 0.05;

  /// Two sizes this close are the same.
  static const _same = 1e-6;

  /// The panel is open.
  bool open = false;

  /// The sizes the robot uses now; null until it said them.
  FieldSize? inUse;

  /// The sizes read when the panel opened: Reset sends them.
  FieldSize? read;

  /// The operator's changes not sent yet, by name, in the robot's units (m, rad).
  final Map<String, double> _edits = {};

  /// A `field_size` waits for the robot's answer.
  bool waiting = false;

  /// Why the robot refused the last `field_size`, word for word; null when it did not.
  String? refusal;

  /// Counts the commands sent: the answer to one sent before the panel closed changes nothing.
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

  /// [value] as the panel shows it: metres to two decimals, degrees to one (none when whole).
  static String format(String name, double value) {
    if (!inDegrees(name)) return '${value.toStringAsFixed(2)} m';
    final degrees = (_shown(name, value) * 10).round() / 10;
    return degrees == degrees.roundToDouble()
        ? '${degrees.round()}°'
        : '${degrees.toStringAsFixed(1)}°';
  }

  /// A metre size below [lowBelow]: amber.
  static bool low(String name, double value) => !inDegrees(name) && value < lowBelow - _same;

  /// [value] of [name] one step up or down (1 cm, 1 degree) from what the panel shows of it, onto
  /// whole steps, within the robot's range.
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

  /// What Reset sends: the sizes read when the panel opened that differ from what is in use.
  Map<String, double> get resets {
    final read = this.read, now = inUse;
    if (read == null || now == null) return const {};
    return {
      for (final name in FieldSize.names)
        if ((read[name] - now[name]).abs() >= _same) name: read[name],
    };
  }

  bool get canStep => inUse != null && !waiting;
  bool get canApply => !waiting && changes.isNotEmpty;
  bool get canReset => !waiting && resets.isNotEmpty;

  /// Opens the panel: a field view already here says what was read, and `field_size {}` asks the
  /// robot for its sizes.
  void show() {
    if (open) return;
    open = true;
    _edits.clear();
    refusal = null;
    read = inUse = client.fieldView.value?.settings;
    client.fieldView.addListener(_follow);
    _send(const {});
  }

  void close() {
    if (!open) return;
    open = false;
    _asked++;
    waiting = false;
    refusal = null;
    _edits.clear();
    client.fieldView.removeListener(_follow);
    notifyListeners();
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
    if (canApply) _send(changes);
  }

  /// Reset: the sizes read when the panel opened go to the robot again.
  void reset() {
    if (canReset) _send(resets);
  }

  /// A field view's `settings` are what the robot uses now (a view without them changes nothing).
  void _follow() {
    final settings = client.fieldView.value?.settings;
    if (settings == null) return;
    inUse = settings;
    read ??= settings;
    notifyListeners();
  }

  /// Sends `field_size` with [args] (none: only read them). Its answer's data are the sizes until
  /// the field view says them; a refusal shows as the robot said it. The changes go after an
  /// answer: the panel shows what the robot says, not what was sent.
  Future<void> _send(Map<String, Object?> args) async {
    final ask = ++_asked;
    waiting = true;
    refusal = null;
    notifyListeners();
    final result = await client.command('field_size', args);
    if (ask != _asked) return;
    waiting = false;
    if (result.ok) {
      // the answer does not say which margin is in use: the view does
      final data = FieldSize.fromJson(result.data)?.withInRemote(inUse?.inRemote);
      if (data != null) {
        inUse = data;
        if (args.isEmpty) read ??= data;
      }
    } else if (!result.cancelled) {
      refusal = result.message.isEmpty ? s.t('failed') : result.message;
    }
    if (args.isNotEmpty) _edits.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    client.fieldView.removeListener(_follow);
    super.dispose();
  }
}
