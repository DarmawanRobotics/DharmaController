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

/// What a route is called: its own name, else the day it was recorded, else its file.
String routeTitle(RouteInfo route, String language) {
  if (route.name.isNotEmpty) return route.name;
  final at = route.recorded;
  if (at == null) return route.baseName;
  final months = language == 'id' ? _monthsId : _monthsEn;
  return '${at.day} ${months[at.month - 1]} ${at.year}';
}

/// The line under it: the time it was recorded, its length and its stop points (empty while
/// none of them is known: the title already names it).
String routeSubtitle(RouteInfo route, String language) {
  final at = route.recorded;
  final time = at == null
      ? ''
      : '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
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
