import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../widgets/form_rows.dart';

/// How often interval mode takes a frame for the queue: 0.1 s to 5 min.
class IntervalSlider extends StatefulWidget {
  const IntervalSlider({
    super.key,
    required this.current,
    required this.enabled,
    required this.language,
    required this.onChanged,
  });

  /// Seconds between frames now.
  final double current;
  final bool enabled;
  final String language;

  /// Tells the robot the new interval, in seconds, once the slider is let go.
  final Future<void> Function(double seconds) onChanged;

  @override
  State<IntervalSlider> createState() => _IntervalSliderState();
}

class _IntervalSliderState extends State<IntervalSlider> {
  /// Seconds between interval frames the slider steps through.
  static const _intervals = [
    0.1,
    0.2,
    0.5,
    1.0,
    2.0,
    3.0,
    5.0,
    10.0,
    15.0,
    20.0,
    30.0,
    45.0,
    60.0,
    90.0,
    120.0,
    180.0,
    300.0,
  ];

  int? _draft; // index into _intervals while the slider is dragged

  String t(String key, [Map<String, Object> args = const {}]) => tr(widget.language, key, args);

  Future<void> _set(double seconds) async {
    await widget.onChanged(seconds);
    if (mounted) setState(() => _draft = null);
  }

  String _every(double seconds) {
    if (seconds >= 120 && seconds % 60 == 0) return t('every_min', {'n': seconds ~/ 60});
    return t('every_s', {'n': seconds < 1 ? seconds.toStringAsFixed(1) : '${seconds.round()}'});
  }

  /// The index of the offered interval closest to [seconds].
  static int _nearest(double seconds) {
    var best = 0;
    for (var i = 1; i < _intervals.length; i++) {
      if ((_intervals[i] - seconds).abs() < (_intervals[best] - seconds).abs()) best = i;
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.current;
    final enabled = widget.enabled;
    final index = _draft ?? _nearest(current);
    final seconds = _draft == null ? current : _intervals[index];
    return ChoiceRow(
      _every(seconds),
      Slider(
        key: const ValueKey('interval-slider'),
        value: index.toDouble(),
        max: (_intervals.length - 1).toDouble(),
        divisions: _intervals.length - 1,
        label: _every(_intervals[index]),
        onChanged: enabled ? (v) => setState(() => _draft = v.round()) : null,
        onChangeEnd: enabled ? (v) => _set(_intervals[v.round()]) : null,
      ),
      hint: t('pace_hint_queue'),
    );
  }
}
