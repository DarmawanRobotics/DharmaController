import 'dart:io';

import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/drive/widgets/figure.dart';
import 'package:flutter_teleop/screens/drive/widgets/path_shift_chip.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/build_probe.dart';
import 'package:flutter_teleop/widgets/map/map_paint_cache.dart';
import 'package:flutter_teleop/widgets/map/map_painter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screens.dart';
import 'support/site_robot.dart';

// Path shift (docs/briefs/path-shift.md): the standard controller slides the robot beside its
// route to pass an obstacle. The state's `path_shift`, its chip on the drive screen, the dashed
// lane on the map, and NeuPAN's `lane` next to its figures. + is left of the route's way.

/// A robot that offers NeuPAN beside the standard controller.
const _welcome = <String, Object?>{
  'name': 'lynx-s10-01',
  'robot': 's10',
  'commands': ['estop', 'estop_release', 'set_mode', 'set_controller', 'nav_start', 'nav_stop'],
  'controllers': ['holonomic', 'neupan'],
  'controller': 'holonomic',
};

/// The brief's cases.
const _inactive = {'active': false, 'offset': 0.0, 'target': 0.0, 'limit': 0.0};
const _sliding = {'active': true, 'offset': -0.2, 'target': -0.6, 'limit': 0.8};
const _settled = {'active': true, 'offset': -0.6, 'target': -0.6, 'limit': 0.8};

/// The robot on a route, localized at (1, 2) heading along x, with [shift] (none when null).
Map<String, Object?> _state({
  Map<String, Object?>? shift,
  String controller = 'holonomic',
  Map<String, Object?>? neupan,
  List<double> pose = const [1.0, 2.0, 0.0],
}) => {
  'mode': 'auto',
  'nav': 'FOLLOWING',
  'field': 'clear',
  'localization': 'apriltag "base_map" (auto start)',
  'pose': pose,
  'controllers': ['holonomic', 'neupan'],
  'controller': controller,
  'path_shift': shift,
  'neupan': neupan,
};

const _route = [RoutePoint(0, 2, 0), RoutePoint(6, 2, 0)];

MapPainter _mapPainter({PathShift? shift, Pose? pose = const Pose(1, 2, 0)}) => MapPainter(
  scans: const [],
  scanCount: 0,
  colorMode: 'height',
  route: _route,
  trail: const [],
  trailLength: 0,
  marks: const [],
  markCount: 0,
  pose: pose,
  center: const Offset(1, 2),
  scale: 40,
  rotation: 0,
  modeColor: Palette.auto,
  compact: false,
  area: Offset.zero & const Size(667, 375),
  cache: MapPaintCache(),
  pathShift: shift,
);

/// Whether [paint] is in [color] (a paint keeps its colour in 32-bit floats: compared as ARGB).
bool _is(Paint paint, Color color) => paint.color.toARGB32() == color.toARGB32();

/// Everything a canvas is asked to draw: the paths, each with its paint, in order.
class _Canvas implements Canvas {
  final paths = <(Path, Paint)>[];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #drawPath) {
      paths.add((
        invocation.positionalArguments[0] as Path,
        invocation.positionalArguments[1] as Paint,
      ));
    }
    return null;
  }
}

/// The map's painter on the screen now.
MapPainter _painter(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((paint) => paint.painter)
    .whereType<MapPainter>()
    .single;

final _chip = find.byKey(const ValueKey('path-shift'));
final _lane = find.byKey(const ValueKey('neupan-lane'));

/// [screen], new: none of the screen shown before it stays.
Future<void> _show(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(const SizedBox());
  await showScreen(tester, screen);
}

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));

  group('the robot says', () {
    test('path_shift: absent or malformed is none; a number it cannot give is null', () {
      expect(RobotState.fromJson(const {'mode': 'auto'}).pathShift, isNull);
      expect(RobotState.fromJson(const {'path_shift': 'yes'}).pathShift, isNull);
      expect(RobotState.fromJson(const {'path_shift': null}).pathShift, isNull);

      final sliding = RobotState.fromJson({'path_shift': _sliding}).pathShift!;
      expect(
        (sliding.active, sliding.offset, sliding.target, sliding.limit),
        (true, -0.2, -0.6, 0.8),
      );
      expect((sliding.shown, sliding.sliding), (true, true));

      final settled = PathShift.fromJson(_settled)!;
      expect((settled.shown, settled.sliding), (true, false));

      expect(PathShift.fromJson(_inactive)!.shown, isFalse);
      // passing, but between passes: on the route
      expect(PathShift.fromJson({..._settled, 'offset': 0.0})!.shown, isFalse);

      final unknown = PathShift.fromJson(const {
        'active': true,
        'offset': null,
        'target': 0.6,
        'limit': null,
      })!;
      expect((unknown.offset, unknown.limit, unknown.shown), (null, null, true));
      // only the robot's true is active
      expect(PathShift.fromJson(const {'active': 1, 'offset': 0.4})!.active, isFalse);
    });

    test('neupan.lane: a number or null', () {
      expect(NeupanStatus.fromJson(const {'lane': -0.5})!.lane, -0.5);
      expect(NeupanStatus.fromJson(const {'lane': null})!.lane, isNull);
      expect(NeupanStatus.fromJson(const {'solve_ms': 42.0})!.lane, isNull);
    });
  });

  group('the drive screen', () {
    Future<SiteRobot> drive(
      WidgetTester tester,
      Map<String, Object?> state, {
      String language = 'en',
    }) async {
      final robot = SiteRobot();
      addTearDown(robot.dispose);
      connect(robot, _welcome);
      robot.push(state);
      final s = await servicesFor(tester, robot, prefs: {'language': language, 'main_view': 'map'});
      await _show(tester, DriveScreen(services: s));
      return robot;
    }

    PathShiftChip chip(WidgetTester tester) => tester.widget<PathShiftChip>(_chip);

    testWidgets('nothing when absent or inactive', (tester) async {
      await drive(tester, _state());
      expect(_chip, findsNothing);
      expect(_painter(tester).pathShift, isNull);

      await drive(tester, _state(shift: _inactive));
      expect(_chip, findsNothing);
      expect(_painter(tester).pathShift!.shown, isFalse);
    });

    testWidgets('sliding: amber, right; settled: plain', (tester) async {
      final robot = await drive(tester, _state(shift: _sliding), language: 'id');
      expect(chip(tester).text, 'Geser 0.20 m kanan');
      expect(chip(tester).color, Palette.caution);
      expect(_painter(tester).pathShift, PathShift.fromJson(_sliding));

      robot.push(const {'path_shift': _settled});
      await tester.pump();
      expect(chip(tester).text, 'Geser 0.60 m kanan');
      expect(chip(tester).color, Palette.text);

      // to the left, in English
      await drive(tester, _state(shift: {..._settled, 'offset': 0.45, 'target': 0.45}));
      expect(chip(tester).text, 'Shift 0.45 m left');
      await drive(tester, _state(shift: _settled));
      expect(chip(tester).text, 'Shift 0.60 m right');
    });

    testWidgets('offset 0 shows nothing; a number it cannot give shows "-"', (tester) async {
      final robot = await drive(tester, _state(shift: {..._settled, 'offset': 0.0}));
      expect(_chip, findsNothing);

      robot.push(const {
        'path_shift': {'active': true, 'offset': null, 'target': -0.6, 'limit': null},
      });
      await tester.pump();
      expect(chip(tester).text, 'Shift - m');
      expect(chip(tester).color, Palette.caution, reason: 'a target it is not known to be at');

      // gone again when the key goes
      robot.push(const {'path_shift': null});
      await tester.pump();
      expect(_chip, findsNothing);
    });

    testWidgets('NeuPAN\'s lane next to its figures: + is left', (tester) async {
      const neupan = {'solve_ms': 42.0, 'min_distance': 0.31, 'ok': true, 'lane': 0.5};
      await drive(tester, _state(controller: 'neupan', neupan: neupan));
      expect(tester.widget<Figure>(_lane).text, 'NeuPAN 0.50 m left');
      await drive(
        tester,
        _state(controller: 'neupan', neupan: neupan),
        language: 'id',
      );
      expect(tester.widget<Figure>(_lane).text, 'NeuPAN 0.50 m kiri');
      expect(_chip, findsNothing);

      // none on the route, nor from a robot that does not say
      await drive(tester, _state(controller: 'neupan', neupan: {...neupan, 'lane': 0.0}));
      expect(_lane, findsNothing);
      await drive(tester, _state(controller: 'neupan', neupan: {...neupan, 'lane': null}));
      expect(_lane, findsNothing);
      expect(find.byKey(const ValueKey('neupan')), findsOneWidget);
    });

    testWidgets('a pose-only state does not build the chip again', (tester) async {
      final robot = await drive(tester, _state(shift: _sliding));
      expect(_chip, findsOneWidget);
      BuildProbe.reset();
      for (var i = 1; i <= 20; i++) {
        robot.push({
          'pose': [1.0 + i * 0.01, 2.0, 0.0],
        });
        await tester.pump();
      }
      expect(BuildProbe.count('drive.shift'), 0);
      expect(BuildProbe.count('drive.map'), greaterThan(0), reason: 'the states did come');

      // path shift changing builds it once
      robot.push(const {'path_shift': _settled});
      await tester.pump();
      expect(BuildProbe.count('drive.shift'), 1);
      expect(chip(tester).color, Palette.text);
    });
  });

  group('the map', () {
    test('the dashed lane beside the route ahead of the robot: + left, - right', () {
      // the route runs along +x: left is +y
      final ahead = MapPainter.routeAhead(_route, const Pose(1, 2, 0));
      expect(ahead.first, const Offset(1, 2));
      expect(ahead.last, const Offset(6, 2), reason: 'the rest of the route, under 5 m');
      final right = MapPainter.parallel(ahead, -0.6);
      final left = MapPainter.parallel(ahead, 0.45);
      for (final p in right) {
        expect(p.dy, closeTo(1.4, 1e-9));
      }
      for (final p in left) {
        expect(p.dy, closeTo(2.45, 1e-9));
      }
      // a route along -y: its left is +x
      final down = MapPainter.parallel(const [Offset(0, 0), Offset(0, -3)], 0.5);
      expect(down.first, const Offset(0.5, 0));
      // a corner: both legs stay as far
      final corner = MapPainter.parallel(const [Offset(0, 0), Offset(2, 0), Offset(2, 2)], 0.5);
      expect(corner[1].dx, closeTo(1.5, 1e-9));
      expect(corner[1].dy, closeTo(0.5, 1e-9));
      // from the robot on: only 5 m of a long route
      final long = MapPainter.routeAhead(const [
        RoutePoint(0, 0, 0),
        RoutePoint(20, 0, 0),
      ], const Pose(3, 0.2, 0));
      expect(long, const [Offset(3, 0), Offset(8, 0)]);
    });

    test('drawn on the screen right of the robot, with the band, under the route', () {
      final canvas = _Canvas();
      _mapPainter(shift: PathShift.fromJson(_sliding)).paint(canvas, const Size(667, 375));
      final paths = canvas.paths;
      final band = paths.indexWhere((p) => _is(p.$2, MapPainter.shiftBandColor));
      final lane = paths.indexWhere((p) => _is(p.$2, MapPainter.shiftColor));
      final route = paths.indexWhere((p) => _is(p.$2, Palette.auto.withValues(alpha: 0.85)));
      expect(band, isNot(-1), reason: 'no band');
      expect(lane, isNot(-1), reason: 'no lane');
      expect(band, lessThan(lane));
      expect(lane, lessThan(route), reason: 'drawn under the route');
      // the band out to the limit on both sides
      expect(paths[band].$2.strokeWidth, closeTo(2 * 0.8 * 40, 1e-9));
      // dashed: several pieces, 0.2 m right of the route (below it on screen, y down)
      final metrics = paths[lane].$1.computeMetrics().toList();
      expect(metrics.length, greaterThan(5));
      final start = metrics.first.getTangentForOffset(0)!.position;
      expect(start.dx, closeTo(333.5, 0.01), reason: 'from the robot');
      expect(start.dy, closeTo(187.5 + 0.2 * 40, 0.01));
      // the robot's colour, fainter than the route
      expect(MapPainter.shiftColor.a, lessThan(0.85));
    });

    test('nothing drawn when absent, inactive or on the route; equal ones do not repaint', () {
      for (final shift in [
        null,
        PathShift.fromJson(_inactive),
        PathShift.fromJson({..._settled, 'offset': 0.0}),
      ]) {
        final canvas = _Canvas();
        _mapPainter(shift: shift).paint(canvas, const Size(667, 375));
        expect(
          canvas.paths.where(
            (p) => _is(p.$2, MapPainter.shiftColor) || _is(p.$2, MapPainter.shiftBandColor),
          ),
          isEmpty,
        );
      }
      final settled = PathShift.fromJson(_settled);
      expect(
        _mapPainter(shift: settled).shouldRepaint(_mapPainter(shift: PathShift.fromJson(_settled))),
        isFalse,
      );
      expect(_mapPainter(shift: settled).shouldRepaint(_mapPainter()), isTrue);
      expect(
        _mapPainter(shift: settled).shouldRepaint(_mapPainter(shift: PathShift.fromJson(_sliding))),
        isTrue,
      );
    });
  });

  group('nothing overflows', () {
    setUpAll(loadAppFonts);

    const handhelds = {'753x423': Size(753, 423), '667x375': Size(667, 375)};
    for (final MapEntry(key: name, value: size) in handhelds.entries) {
      for (final language in const ['en', 'id']) {
        for (final controller in const ['phone', 'retroid', 'g12']) {
          testWidgets('at $name in $language with the $controller controls: the chip and '
              'NeuPAN\'s lane', (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            final robot = SiteRobot();
            addTearDown(robot.dispose);
            connect(robot, _welcome);
            robot.push({
              ..._state(
                shift: {..._sliding, 'offset': -1.25},
                neupan: const {'solve_ms': 142.0, 'min_distance': 0.31, 'ok': true, 'lane': -1.5},
                controller: 'neupan',
              ),
              'battery': {'pct': 78.0, 'v': 50.2},
              'health': {'ok': true, 'issues': [], 'cpu': 31.0, 'gpu': 44.0, 'ram': 47.0},
              'trip': {'m': 1234.0, 's': 600.0, 'v': 0.42, 'avg': 0.38, 'max': 0.61},
            });
            robot.routePoints.value = _route;
            for (final view in ['map', 'camera']) {
              final s = await servicesFor(
                tester,
                robot,
                prefs: {'language': language, 'controller': controller, 'main_view': view},
              );
              await _show(tester, DriveScreen(services: s));
              expect(_chip, findsOneWidget, reason: view);
              expect(_lane, findsOneWidget, reason: view);
              expect(tester.takeException(), isNull, reason: view);
            }
          });
        }
      }
    }
  });
}
