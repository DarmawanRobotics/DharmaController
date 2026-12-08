import 'package:material_ui/material_ui.dart';

/// What the map keeps from one paint to the next, held by the map's State: the trail as a path in
/// map metres, drawn through the view's transform (a new pose, a pan or a zoom only changes the
/// transform; a new point only adds a line), and the laid-out labels.
class MapPaintCache {
  /// The labels kept, the last used: the rings, the scale bar and a route's stops fit many times.
  static const labels = 64;

  Path? _trail;
  List<Offset>? _trailOf;
  int _trailLength = 0;
  Offset _trailFirst = Offset.zero;
  Offset _trailLast = Offset.zero;

  final _labels = <(String, TextStyle), TextPainter>{};

  /// How many times the trail's path was built from its first point, and labels were laid out.
  @visibleForTesting
  int trailBuilds = 0;
  @visibleForTesting
  int labelLayouts = 0;

  /// [points] as one path in map metres. The trail grows in place: the same list, longer and still
  /// the same where the path ends, only adds its new points; any other change (cleared, its
  /// oldest points dropped) builds the path again.
  Path trail(List<Offset> points) {
    final n = points.length;
    final path = _trail;
    if (path != null &&
        identical(points, _trailOf) &&
        _trailLength > 0 &&
        n >= _trailLength &&
        points.first == _trailFirst &&
        points[_trailLength - 1] == _trailLast) {
      for (var i = _trailLength; i < n; i++) {
        path.lineTo(points[i].dx, points[i].dy);
      }
      _keep(points);
      return path;
    }
    trailBuilds++;
    final built = Path();
    if (n > 0) {
      built.moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i < n; i++) {
        built.lineTo(points[i].dx, points[i].dy);
      }
    }
    _trail = built;
    _keep(points);
    return built;
  }

  void _keep(List<Offset> points) {
    _trailOf = points;
    _trailLength = points.length;
    _trailFirst = points.isEmpty ? Offset.zero : points.first;
    _trailLast = points.isEmpty ? Offset.zero : points.last;
  }

  /// [text] in [style], laid out once and kept while it is among the last [labels] used.
  TextPainter label(String text, TextStyle style) {
    final key = (text, style);
    final kept = _labels.remove(key);
    if (kept != null) {
      _labels[key] = kept; // the last used is last; the first is dropped
      return kept;
    }
    labelLayouts++;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    _labels[key] = painter;
    if (_labels.length > labels) _labels.remove(_labels.keys.first)!.dispose();
    return painter;
  }

  void dispose() {
    for (final painter in _labels.values) {
      painter.dispose();
    }
    _labels.clear();
    _trail = null;
    _trailOf = null;
  }
}
