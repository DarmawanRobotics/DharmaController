import 'package:flutter/foundation.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/screens/routes/route_words.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2000 routes as a robot that kept a year of them lists them: recorded under the dummy's and
/// Dharma's names, renamed, and old files known only by when they were made.
List<RouteInfo> _routes() => [
  for (var i = 0; i < 2000; i++)
    switch (i % 4) {
      0 => RouteInfo(
        file:
            '2026-${(i % 12 + 1).toString().padLeft(2, '0')}-${(i % 28 + 1).toString().padLeft(2, '0')}'
            '/${(i % 24).toString().padLeft(2, '0')}${(i % 60).toString().padLeft(2, '0')}12_path.csv',
        points: [RoutePoint(0, 0, 0), RoutePoint(i % 7 + 1.0, 0, 10)],
      ),
      1 => RouteInfo(
        file:
            '2025-${(i % 12 + 1).toString().padLeft(2, '0')}-${(i % 27 + 1).toString().padLeft(2, '0')}'
            '_${(i % 24).toString().padLeft(2, '0')}-${(i % 60).toString().padLeft(2, '0')}-30.csv',
      ),
      2 => RouteInfo(
        file: 'lobby_loop_$i.csv',
        created: DateTime(2026, i % 12 + 1, i % 28 + 1, 8),
        points: [RoutePoint(0, 0, 0), RoutePoint(3, 4, 0)],
      ),
      _ => RouteInfo(file: 'old_$i.csv'),
    },
];

/// The order the list had before: when each was recorded read twice per comparison.
List<RouteInfo> _reference(List<RouteInfo> routes) => routes
  ..sort((a, b) {
    final ta = a.recorded, tb = b.recorded;
    if (ta == null || tb == null) return b.file.compareTo(a.file);
    return tb.compareTo(ta);
  });

void main() {
  test('the names read from route files are as before', () {
    const dummy = RouteInfo(file: '2026-10-15/093012_path.csv');
    expect(dummy.recorded, DateTime(2026, 10, 15, 9, 30, 12));
    expect(dummy.stem, '093012_path');
    expect(dummy.baseName, '093012');
    expect(dummy.recordedName, isTrue);
    const dharma = RouteInfo(file: '2026-10-15_09-30-12-1.csv');
    expect(dharma.recorded, DateTime(2026, 10, 15, 9, 30, 12));
    expect(dharma.stem, '2026-10-15_09-30-12-1');
    expect(dharma.recordedName, isTrue);
    final named = RouteInfo(file: 'mall_a/lobby.csv', created: DateTime(2026, 3, 4));
    expect(named.recorded, DateTime(2026, 3, 4));
    expect(named.baseName, 'lobby');
    expect(named.recordedName, isFalse);
  });

  test('a subtitle is said once a route and language', () {
    final route = RouteInfo(
      file: '2026-10-15/093012_path.csv',
      points: const [RoutePoint(0, 0, 0), RoutePoint(3, 4, 10), RoutePoint(3, 0, 5)],
    );
    final id = routeSubtitle(route, 'id');
    expect(id, '09:30  ·  9.0 m  ·  2 titik stop');
    expect(identical(routeSubtitle(route, 'id'), id), isTrue);
    expect(routeSubtitle(route, 'en'), '09:30  ·  9.0 m  ·  2 stops');
    // the robot lists it again: a new route, said anew
    final again = route.withPoints(const [RoutePoint(0, 0, 0), RoutePoint(0, 2, 0)]);
    expect(routeSubtitle(again, 'id'), '09:30  ·  2.0 m  ·  0 titik stop');
  });

  test('sorting 2000 routes newest first (a benchmark: prints, asserts no time)', () {
    newestFirst(_routes()); // warm up
    final routes = _routes();
    final watch = Stopwatch()..start();
    final sorted = newestFirst(routes);
    watch.stop();
    final expected = _reference(_routes());
    expect([for (final r in sorted) r.file], [for (final r in expected) r.file]);

    // the list as it is built: a title and a line under it per route, then built again (a tap)
    double build() {
      final watch = Stopwatch()..start();
      for (final route in sorted) {
        routeTitle(route, 'id');
        routeSubtitle(route, 'id');
      }
      return watch.elapsedMicroseconds / 1000;
    }

    final first = build();
    final again = build();
    debugPrint(
      'perf: 2000 routes sorted in ${(watch.elapsedMicroseconds / 1000).toStringAsFixed(1)} ms; '
      'their titles and subtitles in ${first.toStringAsFixed(1)} ms, '
      'again in ${again.toStringAsFixed(1)} ms',
    );
  });
}
