import '../../protocol/messages.dart';

/// The scans the mapper refused, as the state counts them for the whole mapping: news only for a
/// while after the count rose ([warnFor]). The mapper refuses a scan whenever a map correction is
/// under way, so a count above zero alone says nothing is wrong now.
class RejectedScans {
  RejectedScans({this.warnFor = const Duration(seconds: 5)});

  /// How long a rise of the count is news.
  final Duration warnFor;

  String? _site;
  int? _count;
  DateTime? _rose;

  /// Takes the mapping the state says at [now] (null: none). The count a mapping has when it is
  /// first seen (a mapping started, the handheld connected while it ran) is not news.
  void see(MappingState? mapping, DateTime now) {
    final site = mapping?.site;
    final count = mapping?.rejected;
    if (site != _site) {
      _site = site;
      _count = count;
      _rose = null;
      return;
    }
    if (count == null) return;
    final was = _count;
    if (was != null && count > was) _rose = now;
    _count = count;
  }

  /// Forgets what it saw: the next count is not news (the link came back).
  void reset() {
    _site = null;
    _count = null;
    _rose = null;
  }

  /// The count rose less than [warnFor] before [now].
  bool recent(DateTime now) {
    final rose = _rose;
    return rose != null && now.difference(rose) < warnFor;
  }
}
