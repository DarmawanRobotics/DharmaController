import 'dart:math' as math;

import '../../l10n/l10n.dart';
import '../../protocol/messages.dart';

const _monthsId = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];
const _monthsEn = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// What a route is called: its own name, else the name its file was given, else the day it was
/// recorded, else its file.
String routeTitle(RouteInfo route, String language) {
  if (route.name.isNotEmpty) return route.name;
  // renamed: the robot still says when the file was made, but the name is what tells it apart
  if (!route.recordedName) return route.baseName;
  final at = route.recorded;
  if (at == null) return route.baseName;
  return _day(at, language);
}

/// A day as the lists say it: `9 Des 2026`.
String formatDay(DateTime at, String language) => _day(at, language);

/// [routes] sorted in place newest first (by when each was recorded; by file, the later name
/// first, while that is not known), and returned. When each was recorded is read once a route,
/// not twice a comparison.
List<RouteInfo> newestFirst(List<RouteInfo> routes) {
  final keyed = [for (final route in routes) (route: route, at: route.recorded)];
  keyed.sort((a, b) {
    final ta = a.at, tb = b.at;
    if (ta == null || tb == null) return b.route.file.compareTo(a.route.file);
    return tb.compareTo(ta);
  });
  for (var i = 0; i < keyed.length; i++) {
    routes[i] = keyed[i].route;
  }
  return routes;
}

String _day(DateTime at, String language, {bool year = true}) {
  final months = language == 'id' ? _monthsId : _monthsEn;
  return year
      ? '${at.day} ${months[at.month - 1]} ${at.year}'
      : '${at.day} ${months[at.month - 1]}';
}

/// The line under it: when it was recorded (the time, and the day without its year too when the
/// title is a name: the row is narrow), its length and its stop points (empty while none of them
/// is known: the title names it). Said once a route and language: a route is a new object each
/// time the robot lists it, so a list built again (a tap, the robot's state) measures no route
/// again.
String routeSubtitle(RouteInfo route, String language) {
  final kept = _subtitles[route];
  if (kept != null && kept.language == language) return kept.text;
  final text = _subtitle(route, language);
  _subtitles[route] = (language: language, text: text);
  return text;
}

final _subtitles = Expando<({String language, String text})>('routeSubtitle');

String _subtitle(RouteInfo route, String language) {
  final at = route.recorded;
  final clock = at == null
      ? ''
      : '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
  final time = at == null || route.name.isEmpty && route.recordedName
      ? clock
      : '${_day(at, language, year: false)} $clock';
  if (route.points == null) return time;
  return [
    if (time.isNotEmpty) time,
    formatDistance(route.length),
    tr(language, 'route_stops', {'n': route.stops}),
  ].join('  ·  ');
}

/// How long the patrol takes: walking at [speed] (m/s), then waiting at the stop points. Null
/// while the route's points are not known.
String? routeDuration(RouteInfo route, double speed) {
  if (route.points == null) return null;
  final seconds = route.length / math.max(0.1, speed) + route.dwell;
  return formatDuration(seconds);
}
