import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/protocol/streams.dart';
import 'package:flutter_teleop/protocol/v2/elements.dart';
import 'package:flutter_teleop/protocol/v2/type_ids.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/drive/widgets/figure.dart';
import 'package:flutter_teleop/screens/settings/settings_screen.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/map/map_paint_cache.dart';
import 'package:flutter_teleop/widgets/map/map_painter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_link.dart';
import 'support/screens.dart';
import 'support/site_robot.dart';
import 'support/tap_targets.dart';

// NeuPAN, the path controller that drives off the raw LiDAR points (docs/briefs/neupan.md): the
// welcome's and the state's controllers, the state's figures, set_controller behind a switch in
// the patrol settings, and its plan (v2 type 7) as a cyan line on the map.

/// A robot that offers NeuPAN and drives its routes with it.
const _welcome = <String, Object?>{
  'name': 'lynx-s10-01',
  'robot': 's10',
  'commands': ['estop', 'estop_release', 'set_mode', 'set_controller', 'nav_start', 'nav_stop'],
  'controllers': ['holonomic', 'neupan'],
  'controller': 'neupan',
};

/// Its state on a route, localized at (1, 2) heading along x, NeuPAN driving.
Map<String, Object?> _state({
  String nav = 'FOLLOWING',
  String controller = 'neupan',
  Map<String, Object?>? neupan = const {'solve_ms': 42.0, 'min_distance': 0.31, 'ok': true},
}) => {
  'mode': 'auto',
  'nav': nav,
  'field': 'clear',
  'localization': 'apriltag "base_map" (auto start)',
  'pose': [1.0, 2.0, 0.0],
  'controllers': ['holonomic', 'neupan'],
  'controller': controller,
  'neupan': ?neupan,
};

/// A plan bending around an obstacle at (2.5, 2): from just ahead of the robot, sideways to the
/// left of it and back onto the line behind it.
final _bend = [
  for (var i = 0; i <= 12; i++)
    (2.5 + 0.8 * math.cos(math.pi - math.pi * i / 12), 2.0 + 0.8 * math.sin(math.pi * i / 12)),
];

/// float32 x, y pairs, little-endian: a plan frame.
Uint8List _plan(List<(double, double)> poses) {
  final data = ByteData(poses.length * 8);
  for (var i = 0; i < poses.length; i++) {
    data
      ..setFloat32(8 * i, poses[i].$1, Endian.little)
      ..setFloat32(8 * i + 4, poses[i].$2, Endian.little);
  }
  return data.buffer.asUint8List();
}

/// The plan as the client keeps it: the same pairs in float32.
Float32List _pairs(List<(double, double)> poses) => Float32List.fromList([
  for (final (x, y) in poses) ...[x, y],
]);

/// The map's painter on the screen now.
MapPainter _painter(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((paint) => paint.painter)
    .whereType<MapPainter>()
    .single;

/// The switch of the path controller, in the patrol settings.
final _switch = find.byKey(const ValueKey('path-controller'));
SegmentedButton<String> _segments(WidgetTester tester) =>
    tester.widget<SegmentedButton<String>>(_switch);

/// The robot of a v2 link in memory sends [state], numbered after the ones before.
int _seq = 100;
void _say(MemoryLink link, Map<String, Object?> state) =>
    link.robotV2!.say(TypeId.robotState, Cause.periodic, encodeJson({'seq': ++_seq, ...state}));

/// The two handhelds, in logical pixels: a Retroid Pocket and a Skydroid G12.
const _handhelds = {'667x375': Size(667, 375), '753x423': Size(753, 423)};

void _screenAt(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// [screen], new: none of the screen shown before it stays (a screen of the same kind in the
/// same place would keep its state, and with it the services it was first shown with).
Future<void> _show(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(const SizedBox());
  await showScreen(tester, screen);
}

/// Whether [paint] is in [color] (a paint keeps its colour in 32-bit floats: compared as ARGB).
bool _is(Paint paint, Color color) => paint.color.toARGB32() == color.toARGB32();

/// Everything a canvas is asked to draw, in order: the name of the call and its paint.
class _Canvas implements Canvas {
  final calls = <(Symbol, List<Object?>)>[];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls.add((invocation.memberName, invocation.positionalArguments));
    return null;
  }

  /// The paths drawn, each with its paint, in order.
  List<(Path, Paint)> get paths => [
    for (final (name, args) in calls)
      if (name == #drawPath) (args[0]! as Path, args[1]! as Paint),
  ];
}

MapPainter _mapPainter({
  Float32List? plan,
  Pose? pose = const Pose(1, 2, 0),
  bool compact = false,
}) => MapPainter(
  scans: const [],
  scanCount: 0,
  colorMode: 'height',
  route: const [RoutePoint(0, 2, 0), RoutePoint(6, 2, 0)],
  trail: const [],
  trailLength: 0,
  marks: const [],
  markCount: 0,
  pose: pose,
  center: const Offset(1, 2),
  scale: 40,
  rotation: 0,
  modeColor: Palette.auto,
  compact: compact,
  area: Offset.zero & const Size(667, 375),
  cache: MapPaintCache(),
  plan: plan,
);

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));

  group('the robot says', () {
    test('the welcome offers the path controllers and names the one driving', () {
      final welcome = Welcome.fromJson(_welcome);
      expect(welcome.controllers, ['holonomic', 'neupan']);
      expect(welcome.controller, 'neupan');
      // set_controller is the stack's, never a robot action
      expect(welcome.robotCommands, isNot(contains('set_controller')));

      // an older bridge: no choice, nothing of NeuPAN
      final older = Welcome.fromJson(const {
        'commands': ['estop'],
      });
      expect(older.controllers, isEmpty);
      expect(older.controller, '');
      expect(PathControllers.of(older, const RobotState()).neupan, isFalse);
    });

    test('the state: the controllers, the one driving, NeuPAN\'s figures', () {
      final state = RobotState.fromJson(_state());
      expect(state.controllers, ['holonomic', 'neupan']);
      expect(state.controller, 'neupan');
      expect(state.neupan!.solveMs, 42);
      expect(state.neupan!.minDistance, 0.31);
      expect(state.neupan!.ok, isTrue);
      expect(state.neupan!.slow, isFalse);

      final none = RobotState.fromJson(const {'mode': 'auto'});
      expect((none.controllers, none.controller, none.neupan), (null, null, null));

      // nothing in range, a slow optimisation, the solver failed
      final holding = RobotState.fromJson(
        _state(neupan: const {'solve_ms': 140.5, 'min_distance': null, 'ok': false}),
      ).neupan!;
      expect((holding.minDistance, holding.ok, holding.slow), (null, false, true));
      expect(NeupanStatus.fromJson(const {'solve_ms': 100})!.slow, isFalse, reason: 'above 100');
      expect(NeupanStatus.fromJson(const {'solve_ms': 101})!.slow, isTrue);
      expect(NeupanStatus.fromJson(const {})!.ok, isTrue, reason: 'only a false holds');
      expect(NeupanStatus.fromJson('neupan'), isNull);
    });

    test('the welcome offers, the state narrows and says which one drives', () {
      final welcome = Welcome.fromJson(_welcome);
      var controllers = PathControllers.of(welcome, const RobotState());
      expect(
        (controllers.neupan, controllers.switchable, controllers.active),
        (true, true, 'neupan'),
      );

      controllers = PathControllers.of(
        welcome,
        RobotState.fromJson(_state(controller: 'holonomic')),
      );
      expect(controllers.active, 'holonomic');

      // NeuPAN is no longer listed: neither the switch nor anything of NeuPAN
      controllers = PathControllers.of(
        welcome,
        RobotState.fromJson(const {
          'controllers': ['holonomic'],
        }),
      );
      expect((controllers.neupan, controllers.switchable), (false, false));

      // the state alone offers nothing: only the welcome does
      controllers = PathControllers.of(
        Welcome.fromJson(const {'commands': []}),
        RobotState.fromJson(_state()),
      );
      expect(controllers.neupan, isFalse);

      // NeuPAN alone: shown, but no switch
      controllers = PathControllers.of(
        Welcome.fromJson(const {
          'controllers': ['neupan'],
        }),
        const RobotState(),
      );
      expect((controllers.neupan, controllers.switchable), (true, false));
    });

    test('a plan is float32 x, y pairs; an empty frame is none; a broken frame no plan', () {
      expect(decodePlan(_plan(_bend)), _pairs(_bend));
      expect(decodePlan(Uint8List(0)), isEmpty);
      expect(decodePlan(Uint8List(12)), isNull, reason: 'half a pair');
      final nan = _plan([(1, 2), (double.nan, 3)]);
      expect(decodePlan(nan), isNull);
      final infinite = _plan([(double.infinity, 2)]);
      expect(decodePlan(infinite), isNull);
    });

    test('type 7 is the plan: a stream of v2 only, which no v1 chunk can name', () {
      expect(TypeId.of(7), TypeId.neupanPlan);
      expect(TypeId.neupanPlan.label, 'M_NP_NA_1');
      final element = encodeSegment(3, 0, 1, _plan(_bend));
      final chunk = decodeSegment(TypeId.neupanPlan, element)!;
      expect((chunk.stream, chunk.frame, chunk.index, chunk.count), (streamPlan, 3, 0, 1));
      // a v1 chunk names its stream in one byte
      expect(streamPlan, greaterThan(0xFF));
      final header = ByteData(headerSize)..setUint8(4, 7);
      final v1 = header.buffer.asUint8List()..setAll(0, 'PSH1'.codeUnits);
      expect(StreamChunk.parse(v1)!.stream, isNot(streamPlan));
    });
  });

  group('the plan over the link', () {
    /// A sealed session with a robot that offers NeuPAN, in REMOTE.
    Future<MemoryLink> neupanLink(
      WidgetTester tester, {
      Map<String, Object?> welcome = _welcome,
    }) async {
      final link = MemoryLink(tester, v2: true, welcome: welcome);
      await link.up();
      expect(link.client.welcome!.controllers, welcome['controllers'] ?? isEmpty);
      return link;
    }

    testWidgets('comes whole, is replaced by the next frame and cleared by an empty one', (
      tester,
    ) async {
      final link = await neupanLink(tester);
      final robot = link.robotV2!;
      final client = link.client;

      // a plan in two segments: usable only whole
      final long = [for (var i = 0; i < 200; i++) (1.0 + i * 0.01, 2.0)];
      final bytes = _plan(long);
      expect(bytes.length, greaterThan(segmentSize));
      robot.say(
        TypeId.neupanPlan,
        Cause.periodic,
        encodeSegment(1, 0, 2, Uint8List.sublistView(bytes, 0, segmentSize)),
      );
      await link.heard();
      expect(client.planPoints.value, isNull, reason: 'half a frame');
      robot.say(
        TypeId.neupanPlan,
        Cause.periodic,
        encodeSegment(1, 1, 2, Uint8List.sublistView(bytes, segmentSize)),
      );
      await link.heard();
      expect(client.planPoints.value, _pairs(long));

      robot.frame(TypeId.neupanPlan, 2, _plan(_bend));
      await link.heard();
      expect(client.planPoints.value, _pairs(_bend));

      // a frame that is no plan changes nothing
      robot.frame(TypeId.neupanPlan, 3, Uint8List(12));
      await link.heard();
      expect(client.planPoints.value, _pairs(_bend));

      // the route ended, or NeuPAN holds: an empty frame
      robot.frame(TypeId.neupanPlan, 4, Uint8List(0));
      await link.heard();
      expect(client.planPoints.value, isNull);

      // leaving forgets it
      robot.frame(TypeId.neupanPlan, 5, _plan(_bend));
      await link.heard();
      expect(client.planPoints.value, isNotNull);
      client.disconnect();
      expect(client.planPoints.value, isNull);
    });

    testWidgets('a plan no longer sent goes after 2 s (its empty frame may be lost)', (
      tester,
    ) async {
      final link = await neupanLink(tester);
      final start = link.now;
      link.robotV2!.frame(TypeId.neupanPlan, 1, _plan(_bend));
      await link.heard();
      // the state goes on, the plan does not
      for (var t = 100; t <= 1900; t += 100) {
        await link.at(start + Duration(milliseconds: t));
        _say(link, _state());
      }
      await link.at(start + const Duration(milliseconds: 1980));
      expect(link.client.planPoints.value, isNotNull, reason: 'within 2 s');
      _say(link, _state());
      await link.at(start + const Duration(milliseconds: 2100));
      expect(link.client.planPoints.value, isNull);
      expect(link.client.status, LinkStatus.connected);
    });

    testWidgets('none from a robot whose welcome does not offer NeuPAN', (tester) async {
      final link = await neupanLink(
        tester,
        welcome: const {
          'name': 'robot',
          'commands': ['estop', 'set_mode'],
        },
      );
      link.robotV2!.frame(TypeId.neupanPlan, 1, _plan(_bend));
      await link.heard();
      expect(link.client.planPoints.value, isNull);
    });

    testWidgets('v1 has no plan, and the handheld asks for nothing new', (tester) async {
      final link = MemoryLink(tester);
      await link.up();
      // the streams it asks for are today's
      final hello = link.sent.firstWhere((s) => s.message['t'] == 'hello').message;
      expect((hello['streams'] as Map).keys.toSet(), {'camera', 'lidar', 'video', 'camera_fps'});
      // a v1 robot that offers NeuPAN, and a chunk with the type's number as its stream byte
      link.client.debugReceive(utf8.encode(jsonEncode({'t': 'welcome', ..._welcome})));
      await link.heard();
      expect(PathControllers.of(link.client.welcome, link.client.state).neupan, isTrue);
      final payload = _plan(_bend);
      final header = ByteData(headerSize)
        ..setUint8(4, 7)
        ..setUint32(5, 1, Endian.little)
        ..setUint16(9, 0, Endian.little)
        ..setUint16(11, 1, Endian.little);
      final chunk = header.buffer.asUint8List()..setAll(0, 'PSH1'.codeUnits);
      link.client.debugReceive(Uint8List.fromList([...chunk, ...payload]));
      await link.heard();
      expect(link.client.planPoints.value, isNull);
    });
  });

  group('the map', () {
    test('draws the plan from the robot ahead, over the route and under the robot', () {
      final canvas = _Canvas();
      _mapPainter(plan: _pairs(_bend)).paint(canvas, const Size(667, 375));
      final paths = canvas.paths;
      final plan = paths.indexWhere((p) => _is(p.$2, MapPainter.planColor));
      expect(plan, isNot(-1), reason: 'no cyan line');
      final line = paths[plan];
      expect(line.$2.style, PaintingStyle.stroke);
      expect(line.$2.strokeWidth, 3);
      // its dark edge right under it, the same path
      expect(identical(paths[plan - 1].$1, line.$1), isTrue);
      expect(paths[plan - 1].$2.strokeWidth, 5);
      // from the robot (the middle of the view) to the plan's last pose, 2.3 m on and 0 m left
      final metrics = line.$1.computeMetrics().single;
      final from = metrics.getTangentForOffset(0)!.position;
      final to = metrics.getTangentForOffset(metrics.length)!.position;
      expect(from, const Offset(333.5, 187.5));
      expect(to.dx, closeTo(333.5 + 2.3 * 40, 0.01));
      expect(to.dy, closeTo(187.5, 0.01));
      // the route is drawn before it, the robot's body after it
      final route = paths.indexWhere((p) => _is(p.$2, Palette.auto.withValues(alpha: 0.85)));
      final robot = paths.lastIndexWhere((p) => _is(p.$2, Palette.auto));
      expect(route, lessThan(plan - 1));
      expect(robot, greaterThan(plan));

      // thinner on the small map
      final small = _Canvas();
      _mapPainter(plan: _pairs(_bend), compact: true).paint(small, const Size(667, 375));
      expect(small.paths.firstWhere((p) => _is(p.$2, MapPainter.planColor)).$2.strokeWidth, 2);
    });

    test('draws no plan without one, nor without a pose to place it', () {
      for (final painter in [_mapPainter(), _mapPainter(plan: _pairs(_bend), pose: null)]) {
        final canvas = _Canvas();
        painter.paint(canvas, const Size(667, 375));
        expect(canvas.paths.where((p) => _is(p.$2, MapPainter.planColor)), isEmpty);
      }
      // a new plan paints again
      final plan = _pairs(_bend);
      expect(_mapPainter(plan: plan).shouldRepaint(_mapPainter(plan: plan)), isFalse);
      expect(_mapPainter(plan: _pairs(_bend)).shouldRepaint(_mapPainter(plan: plan)), isTrue);
      expect(_mapPainter().shouldRepaint(_mapPainter(plan: plan)), isTrue);
    });
  });

  // The brief's test without the robot: a welcome with both controllers and NeuPAN driving, its
  // figures, a plan bending around a point; the switch is off during a route; the empty frame
  // clears the line.
  testWidgets('the brief\'s test without the robot', (tester) async {
    _screenAt(tester, _handhelds['753x423']!);
    final link = MemoryLink(tester, v2: true, welcome: _welcome);
    final robot = link.robotV2!;
    await link.up(mode: 'auto');
    _say(link, _state());
    final s = await servicesFor(tester, link.client, prefs: {'language': 'en', 'main_view': 'map'});
    await _show(tester, DriveScreen(services: s));

    // NeuPAN's figures, small, in the line along the bottom
    expect(find.text('NeuPAN 42 ms · obstacle 0.31 m'), findsOneWidget);

    // the plan, without a state after it: the map follows the plan stream itself
    robot.frame(TypeId.neupanPlan, 1, _plan(_bend));
    await link.heard();
    expect(_painter(tester).plan, _pairs(_bend));

    // the route ends: the empty frame clears the line
    robot.frame(TypeId.neupanPlan, 2, Uint8List(0));
    await link.heard();
    expect(_painter(tester).plan, isNull);

    // the switch in the patrol settings: off while the route runs
    _say(link, _state());
    await _show(tester, SettingsScreen(services: s, onLeave: () {}));
    await tester.tap(find.byKey(const ValueKey('tab-patrol')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(_segments(tester).selected, {'neupan'});
    expect(_segments(tester).onSelectionChanged, isNull);
    expect(find.text('A route is running: stop it to change the controller.'), findsOneWidget);
    await tester.tap(find.text('Standard'));
    await tester.pump();
    expect(link.sent.where((s) => s.message['name'] == 'set_controller'), isEmpty);

    // the route ended: Standard asked for, the robot's refusal shown as it said it
    _say(link, _state(nav: 'GOAL_REACHED'));
    await link.heard();
    expect(_segments(tester).onSelectionChanged, isNotNull);
    await tester.tap(find.text('Standard'));
    await tester.pump();
    final asked = link.sent.lastWhere((s) => s.message['name'] == 'set_controller').message;
    expect(asked['args'], {'name': 'holonomic'});
    expect(_segments(tester).selected, {'holonomic'}, reason: 'shown as asked meanwhile');
    expect(find.text('Asking the robot…'), findsOneWidget);
    link.answer(asked['id'] as int, ok: false, message: 'a dock patrol is running');
    await link.heard();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('a dock patrol is running'), findsOneWidget);
    expect(_segments(tester).selected, {'neupan'});
  });

  group('the figures on the drive screen', () {
    /// The drive screen of a robot whose welcome is [welcome], with [state].
    Future<void> drive(
      WidgetTester tester,
      Map<String, Object?> state, {
      Map<String, Object?> welcome = _welcome,
      String language = 'en',
    }) async {
      final robot = SiteRobot();
      addTearDown(robot.dispose);
      connect(robot, welcome);
      robot.push(state);
      final s = await servicesFor(tester, robot, prefs: {'language': language});
      await _show(tester, DriveScreen(services: s));
    }

    Figure figure(WidgetTester tester) =>
        tester.widget<Figure>(find.byKey(const ValueKey('neupan')));

    testWidgets('its time and the nearest obstacle; amber above 100 ms', (tester) async {
      await drive(tester, _state());
      expect(figure(tester).text, 'NeuPAN 42 ms · obstacle 0.31 m');
      expect(figure(tester).color, Palette.text);

      await drive(
        tester,
        _state(neupan: const {'solve_ms': 140.0, 'min_distance': null, 'ok': true}),
      );
      expect(figure(tester).text, 'NeuPAN 140 ms');
      expect(figure(tester).color, Palette.caution);
    });

    testWidgets('NeuPAN: holding, when the solver failed', (tester) async {
      await drive(
        tester,
        _state(neupan: const {'solve_ms': 12.0, 'min_distance': 0.2, 'ok': false}),
      );
      expect(figure(tester).text, 'NeuPAN: holding');
      expect(figure(tester).color, Palette.caution);

      await drive(tester, _state(neupan: const {'solve_ms': 12.0, 'ok': false}), language: 'id');
      expect(figure(tester).text, 'NeuPAN: robot ditahan');
    });

    testWidgets('nothing from a robot whose welcome does not offer NeuPAN', (tester) async {
      await drive(tester, _state(), welcome: s10Welcome());
      expect(find.byKey(const ValueKey('neupan')), findsNothing);
    });
  });

  group('the switch in the patrol settings', () {
    /// The patrol settings of [robot] (connected with [welcome], sending [state]).
    Future<SiteRobot> patrol(
      WidgetTester tester, {
      Map<String, Object?> welcome = _welcome,
      Map<String, Object?>? state,
      String language = 'en',
    }) async {
      final robot = SiteRobot();
      addTearDown(robot.dispose);
      connect(robot, welcome);
      robot.push(state ?? _state(nav: 'NAV_INACTIVE'));
      final s = await servicesFor(tester, robot, prefs: {'language': language});
      await _show(tester, SettingsScreen(services: s, onLeave: () {}));
      await tester.tap(find.byKey(const ValueKey('tab-patrol')));
      await tester.pumpAndSettle();
      return robot;
    }

    testWidgets('only when the robot offers both', (tester) async {
      await patrol(tester);
      expect(_switch, findsOneWidget);
      expect(find.text('Controller'), findsOneWidget);

      // an older bridge: the page as it was
      await patrol(tester, welcome: s10Welcome(), state: const {'nav': 'NAV_INACTIVE'});
      expect(_switch, findsNothing);
      // NeuPAN alone, or the standard one alone: nothing to switch
      for (final offered in [
        ['neupan'],
        ['holonomic'],
      ]) {
        await patrol(tester, welcome: {..._welcome, 'controllers': offered});
        expect(_switch, findsNothing, reason: '$offered');
      }
    });

    testWidgets('sends set_controller; the robot\'s state then says it', (tester) async {
      final robot = await patrol(
        tester,
        state: _state(nav: 'NAV_INACTIVE', controller: 'holonomic'),
      );
      expect(_segments(tester).selected, {'holonomic'});
      final answer = robot.hold('set_controller');
      await tester.tap(find.text('NeuPAN'));
      await tester.pump();
      expect(robot.last('set_controller'), {'name': 'neupan'});
      // waiting: shown as asked, the switch off until the answer
      expect(_segments(tester).selected, {'neupan'});
      expect(_segments(tester).onSelectionChanged, isNull);
      expect(find.text('Asking the robot…'), findsOneWidget);

      answer.complete(SiteRobot.ok('controller neupan'));
      await tester.pump();
      // answered before the state says so: still shown as asked, not back and forth
      expect(_segments(tester).selected, {'neupan'});
      robot.push(_state(nav: 'NAV_INACTIVE'));
      await tester.pump();
      expect(_segments(tester).selected, {'neupan'});
      // from here the state alone says: another handheld switched back
      robot.push(_state(nav: 'NAV_INACTIVE', controller: 'holonomic'));
      await tester.pump();
      expect(_segments(tester).selected, {'holonomic'});
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a refusal shows as the robot said it', (tester) async {
      final robot = await patrol(
        tester,
        state: _state(nav: 'NAV_INACTIVE', controller: 'holonomic'),
      );
      robot.answers['set_controller'] = SiteRobot.refused('NeuPAN is not installed on the robot');
      await tester.tap(find.text('NeuPAN'));
      await tester.pumpAndSettle();
      expect(find.text('NeuPAN is not installed on the robot'), findsOneWidget);
      expect(_segments(tester).selected, {'holonomic'});

      // the busy rule's own words stay the robot's too
      robot.answers['set_controller'] = SiteRobot.refused('a route is running: stop it first');
      await tester.tap(find.text('NeuPAN'));
      await tester.pumpAndSettle();
      expect(find.text('a route is running: stop it first'), findsOneWidget);
    });

    testWidgets('off while a route runs, also paused', (tester) async {
      for (final nav in ['JOINING', 'FOLLOWING', 'DWELLING', 'PAUSED', 'BLOCKED']) {
        final robot = await patrol(tester, state: _state(nav: nav));
        expect(_segments(tester).onSelectionChanged, isNull, reason: nav);
        await tester.tap(find.text('Standard'));
        await tester.pump();
        expect(robot.names, isNot(contains('set_controller')), reason: nav);
      }
      for (final nav in ['NAV_INACTIVE', 'GOAL_REACHED', 'FAILED', 'NO_PATH', 'OFF_PATH']) {
        await patrol(tester, state: _state(nav: nav));
        expect(_segments(tester).onSelectionChanged, isNotNull, reason: nav);
      }
    });

    testWidgets('off through a whole patrol from the dock, on again at its end', (tester) async {
      for (final phase in ['undocking', 'starting', 'returning', 'docking']) {
        final robot = await patrol(
          tester,
          state: {
            ..._state(nav: 'NAV_INACTIVE'),
            'dock_patrol': {'phase': phase},
          },
        );
        expect(_segments(tester).onSelectionChanged, isNull, reason: phase);
        expect(find.text('A route is running: stop it to change the controller.'), findsOneWidget);
        await tester.tap(find.text('Standard'));
        await tester.pump();
        expect(robot.names, isNot(contains('set_controller')), reason: phase);
      }
      for (final phase in ['docked', 'failed', 'cancelled']) {
        await patrol(
          tester,
          state: {
            ..._state(nav: 'NAV_INACTIVE'),
            'dock_patrol': {'phase': phase},
          },
        );
        expect(_segments(tester).onSelectionChanged, isNotNull, reason: phase);
      }
    });
  });

  group('nothing overflows', () {
    setUpAll(loadAppFonts);

    for (final MapEntry(key: name, value: size) in _handhelds.entries) {
      for (final language in ['en', 'id']) {
        testWidgets('at $name in $language: the drive screen and the patrol settings', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          _screenAt(tester, size);
          final robot = SiteRobot();
          addTearDown(robot.dispose);
          connect(robot, _welcome);
          robot.push({
            ..._state(neupan: const {'solve_ms': 142.0, 'min_distance': 0.31, 'ok': true}),
            'battery': {'pct': 78.0, 'v': 50.2},
            'health': {'ok': true, 'issues': [], 'cpu': 31.0, 'gpu': 44.0, 'ram': 47.0},
            'trip': {'m': 1234.0, 's': 600.0, 'v': 0.42, 'avg': 0.38, 'max': 0.61},
          });
          robot.planPoints.value = _pairs(_bend);
          final prefs = {'language': language, 'controller': size.width < 700 ? 'retroid' : 'g12'};
          for (final view in ['map', 'camera']) {
            final s = await servicesFor(tester, robot, prefs: {...prefs, 'main_view': view});
            await _show(tester, DriveScreen(services: s));
            expect(find.byKey(const ValueKey('neupan')), findsOneWidget);
            expect(tester.takeException(), isNull, reason: view);
          }
          robot.push(_state(neupan: const {'solve_ms': 12.0, 'ok': false}));
          await tester.pump();
          expect(tester.takeException(), isNull, reason: 'holding');

          // the switch while the route runs (its reason under it), then free and asking
          final s = await servicesFor(tester, robot, prefs: prefs);
          await _show(tester, SettingsScreen(services: s, onLeave: () {}));
          await tester.tap(find.byKey(const ValueKey('tab-patrol')));
          await tester.pumpAndSettle();
          expect(_switch, findsOneWidget);
          await expectLater(tester, meetsGuideline(const TapTargets()));
          expect(tester.takeException(), isNull);
          robot.push(_state(nav: 'NAV_INACTIVE'));
          robot.hold('set_controller');
          await tester.pump();
          await tester.tap(find.text(s.t('path_controller_standard')));
          await tester.pump();
          expect(find.text(s.t('path_controller_asking')), findsOneWidget);
          await expectLater(tester, meetsGuideline(const TapTargets()));
          expect(tester.takeException(), isNull);
          semantics.dispose();
        });
      }
    }
  });
}
