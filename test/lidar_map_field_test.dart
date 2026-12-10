import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/l10n/l10n.dart';
import 'package:flutter_teleop/l10n/layer_words.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/protocol/streams.dart';
import 'package:flutter_teleop/protocol/v2/elements.dart';
import 'package:flutter_teleop/protocol/v2/type_ids.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/drive/widgets/info_strip.dart';
import 'package:flutter_teleop/screens/settings/sections/display_section.dart';
import 'package:flutter_teleop/screens/settings/settings_screen.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/map/map_paint_cache.dart';
import 'package:flutter_teleop/widgets/map/map_painter.dart';
import 'package:flutter_teleop/widgets/touch_stick.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/loop_robot.dart';
import 'support/memory_link.dart';
import 'support/screens.dart';
import 'support/state_pusher.dart';

/// A robot that offers all three layers.
const _offering = <String, Object?>{
  'name': 'robot',
  'commands': ['estop', 'set_mode'],
  'layers': ['lidar', 'map', 'field'],
};

/// The stream keys of before: all an older bridge and a v1 session are asked for.
const _today = {'camera', 'lidar', 'video', 'camera_fps'};

/// The brief's field view: an obstacle ahead slows the robot.
const _view = <String, Object?>{
  't': 'field',
  'state': 'limited',
  'speed': 0.6,
  'heading': 0.0,
  'stop': 0.3,
  'limited': 1.22,
  'stop_zone': [
    [-0.4, -0.38],
    [0.7, -0.38],
    [0.7, 0.38],
    [-0.4, 0.38],
  ],
  'limited_zone': [
    [-0.4, -0.38],
    [1.62, -0.38],
    [1.62, 0.38],
    [-0.4, 0.38],
  ],
  'points': [
    [1.5, 0.1, 1],
    [3.0, 1.0, 0],
  ],
  'blind': <double>[],
  'sector': 0.0175,
};

/// The map's payload: int16 x, y, z in cm, little-endian.
Uint8List _cloud(List<(double, double, double)> points) {
  final data = ByteData(points.length * 6);
  for (var i = 0; i < points.length; i++) {
    final (x, y, z) = points[i];
    data
      ..setInt16(6 * i, (x * 100).round(), Endian.little)
      ..setInt16(6 * i + 2, (y * 100).round(), Endian.little)
      ..setInt16(6 * i + 4, (z * 100).round(), Endian.little);
  }
  return data.buffer.asUint8List();
}

/// The stream keys of each session open and stream selection the client sent, in order (v1's
/// selection carries the password too).
List<Set<String>> _asked(MemoryLink link) => [
  for (final sent in link.sent)
    if (sent.message['t'] == 'hello')
      (sent.message['streams'] as Map).keys.cast<String>().toSet()
    else if (sent.message['t'] == 'streams')
      sent.message.keys.where((key) => key != 't' && key != 'k').toSet(),
];

/// A sealed session (v2) without a robot: the test sends its states.
class _Sealed extends PushClient {
  @override
  int get protocol => 2;
}

/// What the robot says in every state of the drive screen's tests, apart from where it is.
const _state = <String, Object?>{
  'mode': 'remote',
  'nav': 'NAV_INACTIVE',
  'localization': 'start (identity)',
  'field': 'clear',
  'battery': {'pct': 78.0, 'v': 50.2},
  'health': {'ok': true, 'issues': [], 'cpu': 31.0, 'ram': 47.0},
};

/// The drive screen at [size] (physical pixels, two to a dp) with the map as the big view,
/// connected to an S10 that offers [layers] (null: an older bridge) in a sealed session (else
/// v1), whose states the test sends.
Future<(Services, PushClient)> _drive(
  WidgetTester tester, {
  List<String>? layers = const ['lidar', 'map', 'field'],
  bool sealed = true,
  Map<String, Object?> state = _state,
  Size size = const Size(1506, 846),
  Map<String, Object> prefs = const {},
}) async {
  screenAt(tester, size);
  final client = sealed ? _Sealed() : PushClient();
  addTearDown(client.dispose);
  connect(client, {...s10Welcome(), 'layers': ?layers});
  push(client, state, 1);
  final services = await servicesFor(tester, client, prefs: {'main_view': 'map', ...prefs});
  // a screen of before goes: the new one starts with its own controller
  await tester.pumpWidget(const SizedBox.shrink());
  await showScreen(tester, DriveScreen(services: services));
  return (services, client);
}

/// Where [element] is on the screen.
Rect _rectOf(Element element) {
  final box = element.renderObject! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Settings > Display for [s], scrolled to the row of [layer] when given.
Future<void> _display(WidgetTester tester, Services s, [String? layer]) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await showScreen(tester, SettingsScreen(services: s, onLeave: () {}));
  await tester.tap(find.byKey(const ValueKey('tab-display')));
  await tester.pump(const Duration(milliseconds: 500));
  if (layer != null) {
    await tester.scrollUntilVisible(
      _toggle(layer),
      80,
      scrollable: find.descendant(
        of: find.byType(DisplaySection),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
  }
}

/// Switches [layer] by its row in Settings > Display, as the driver does, and comes back to the
/// drive screen.
Future<void> _switch(WidgetTester tester, Services s, String layer) async {
  await _display(tester, s, layer);
  await tester.tap(_toggle(layer));
  await tester.pump();
  await tester.pumpWidget(const SizedBox.shrink());
  await showScreen(tester, DriveScreen(services: s));
}

/// The row of [layer] in Settings > Display says it is on.
bool _toggled(WidgetTester tester, String layer) => tester
    .widget<SwitchListTile>(
      find.descendant(of: _toggle(layer), matching: find.byType(SwitchListTile)),
    )
    .value;

/// The painter of the map on the screen.
MapPainter _mapPainter(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((paint) => paint.painter)
    .whereType<MapPainter>()
    .first;

Finder _toggle(String layer) => find.byKey(ValueKey('layer-$layer'));

MapPainter _painter(MapPaintCache cache, {Float32List? cloud, FieldView? field, Pose? pose}) =>
    MapPainter(
      scans: const [],
      scanCount: 0,
      colorMode: 'height',
      route: const [],
      trail: const [],
      trailLength: 0,
      marks: const [],
      markCount: 0,
      pose: pose,
      center: const Offset(1, 2),
      scale: 24,
      rotation: 0.2,
      modeColor: Palette.remote,
      compact: false,
      area: Offset.zero & const Size(667, 375),
      cache: cache,
      cloud: cloud,
      field: field,
    );

void _paint(MapPainter painter) {
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), const Size(667, 375));
  recorder.endRecording().dispose();
}

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));
  setUpAll(loadAppFonts);

  group('the wire', () {
    test('the map and the field view are types 5 and 6, streams of their own beyond v1\'s', () {
      expect(TypeId.of(5), TypeId.lidarMap);
      expect(TypeId.lidarMap.label, 'M_LM_NA_1');
      expect(TypeId.of(6), TypeId.fieldView);
      expect(TypeId.fieldView.label, 'M_FV_NA_1');
      expect(streamOf(TypeId.lidarMap), streamMap);
      expect(streamOf(TypeId.fieldView), streamField);
      // v1's stream byte cannot carry them
      expect(streamMap, greaterThan(0xFF));
      expect(streamField, greaterThan(0xFF));
    });

    test('the welcome\'s layers: none from an older bridge, else those it lists', () {
      expect(Welcome.fromJson({'name': 'robot'}).layers, isNull);
      expect(Welcome.fromJson({'layers': <String>[]}).layers, isEmpty);
      expect(
        Welcome.fromJson({
          'layers': ['lidar', 'field'],
        }).layers,
        ['lidar', 'field'],
      );
    });

    test('the state\'s layers: each one\'s state, the map\'s points, voxel and why it waits', () {
      final state = RobotState.fromJson({
        'layers': {
          'lidar': {'state': 'ok'},
          'map': {
            'state': 'waiting',
            'points': 0,
            'voxel': 0.25,
            'reason': 'no map -> odom yet: waiting for the localization',
          },
          'field': {'state': 'unavailable'},
          'odd': 'not an object',
        },
      });
      expect(state.layers.keys, ['lidar', 'map', 'field']);
      expect(state.layers['lidar']!.pending, isFalse);
      final map = state.layers['map']!;
      expect((map.state, map.points, map.voxel), ('waiting', 0, 0.25));
      expect(map.reason, 'no map -> odom yet: waiting for the localization');
      expect(map.pending, isTrue);
      expect(state.layers['field']!.pending, isTrue);
      expect(RobotState.fromJson({}).layers, isEmpty);
    });

    test('the field view: the brief\'s example, and what is no field view', () {
      final at = DateTime.utc(2026, 12, 9, 10);
      final view = decodeField(encodeJson(_view), at: at)!;
      expect(view.state, 'limited');
      expect(view.at, at);
      expect((view.speed, view.heading, view.stop, view.limited), (0.6, 0.0, 0.3, 1.22));
      expect(view.stopZone, [(-0.4, -0.38), (0.7, -0.38), (0.7, 0.38), (-0.4, 0.38)]);
      expect(view.limitedZone[1], (1.62, -0.38));
      expect([for (final p in view.points) (p.x, p.y, p.level)], [(1.5, 0.1, 1), (3.0, 1.0, 0)]);
      expect(view.blind, isEmpty);
      expect(view.sector, 0.0175);
      // no heading while it stands
      expect(FieldView.fromJson({..._view, 'heading': null}, at: at)!.heading, isNull);
      // a state it does not know, another payload, broken bytes: none
      expect(FieldView.fromJson({..._view, 'state': 'maybe'}, at: at), isNull);
      expect(FieldView.fromJson({..._view, 't': 'route'}, at: at), isNull);
      expect(decodeField(Uint8List.fromList([0x7B, 0xFF]), at: at), isNull);
    });

    test('why a layer waits, in the driver\'s words', () {
      String id(String reason) =>
          layerReasonText((key, [args = const {}]) => tr('id', key, args), reason);
      expect(id('no map -> odom yet: waiting for the localization'), 'belum terlokalisasi');
      expect(id('not localized'), 'belum terlokalisasi');
      expect(id('no registered cloud yet'), 'belum ada cloud dari FAST-LIO');
      expect(id('no registered cloud: odometry method external'), 'odometri bukan FAST-LIO');
      expect(id('TF base_link -> lidar_link missing'), 'transformasi (TF) belum ada');
      expect(id('odometry restarted, map cleared'), 'odometri dimulai ulang');
      expect(id('something new'), 'something new');
    });
  });

  group('the client', () {
    testWidgets('the first session asks for the layers once the welcome offers them, the next '
        'one in its open; another robot not before its welcome', (tester) async {
      final link = MemoryLink(tester, v2: true, welcome: _offering);
      link.client.setStreams(camera: false, map: true, field: false);
      await link.up();
      // the open knew nothing of the layers yet; the selection right after the welcome does
      final open = link.sent.singleWhere((s) => s.message['t'] == 'hello');
      final selection = link.sent.singleWhere((s) => s.message['t'] == 'streams');
      expect(_asked(link), [
        _today,
        {..._today, 'map', 'field'},
      ]);
      expect(selection.message, allOf(containsPair('map', true), containsPair('field', false)));
      expect(selection.at - open.at, lessThan(const Duration(milliseconds: 20)));

      // the next session to the same robot asks for them in its open, and needs no selection
      link
        ..client.disconnect()
        ..sent.clear();
      await link.up();
      expect(_asked(link), [
        {..._today, 'map', 'field'},
      ]);
      expect(link.sent.single.message['streams'], containsPair('map', true));

      // another robot: what this one offered says nothing of it
      link
        ..client.disconnect()
        ..sent.clear();
      await link.up(host: '127.0.0.2');
      expect(_asked(link).first, _today);
    });

    testWidgets('an older bridge is asked for exactly the streams of before', (tester) async {
      final link = MemoryLink(tester, v2: true); // its welcome names no layers
      link.client.setStreams(camera: false, map: true, field: true);
      await link.up();
      expect(link.client.layers, isNull);
      link.client.setStreams(lidar: false);
      expect(_asked(link), [_today, _today]);
    });

    testWidgets('a v1 session is asked for exactly the streams of before, layers or not', (
      tester,
    ) async {
      final link = MemoryLink(
        tester,
        welcome: {
          'commands': ['estop', 'estop_release', 'set_mode'],
          'layers': ['lidar', 'map', 'field'],
        },
      );
      link.client.setStreams(camera: false, map: true, field: true);
      await link.up();
      expect(link.client.welcome!.layers, ['lidar', 'map', 'field']);
      expect(link.client.layers, isNull);
      link.client.setStreams(lidar: false);
      expect(_asked(link), [_today, _today]);
    });

    testWidgets('the map: each frame replaces the one before, an empty one clears it, one that '
        'comes incomplete leaves it', (tester) async {
      final link = MemoryLink(tester, v2: true, welcome: _offering);
      link.client.setStreams(camera: false, map: true, field: true);
      await link.up();
      final map = link.client.mapPoints;

      link.frame(TypeId.lidarMap, 1, _cloud([(1, 2, 0.5), (-3, 0.25, 1.2)]));
      await link.heard();
      expect(map.value, [
        for (final v in [1, 2, 0.5, -3, 0.25, 1.2]) closeTo(v, 1e-6),
      ]);

      // 2000 points: 12 000 bytes in ten segments; the fifth lost, the map before stays
      final big = _cloud([for (var i = 0; i < 2000; i++) (i * 0.01, -i * 0.01, 0.1)]);
      link.frame(TypeId.lidarMap, 2, big, lose: {4});
      await link.heard();
      expect(map.value, hasLength(6));
      link.frame(TypeId.lidarMap, 3, big);
      await link.heard();
      expect(map.value, hasLength(6000));
      expect(map.value![5997], closeTo(19.99, 1e-4));

      // re-anchored: the new map replaces it, nothing blends
      link.frame(TypeId.lidarMap, 4, _cloud([(5, 5, 0)]));
      await link.heard();
      expect(map.value, [closeTo(5, 1e-6), closeTo(5, 1e-6), 0]);

      // empty: none
      link.frame(TypeId.lidarMap, 5, Uint8List(0));
      await link.heard();
      expect(map.value, isNull);

      // not wanted: none kept, none taken
      link.frame(TypeId.lidarMap, 6, _cloud([(1, 1, 0)]));
      await link.heard();
      expect(map.value, isNotNull);
      link.client.setStreams(map: false);
      expect(map.value, isNull);
      link.frame(TypeId.lidarMap, 7, _cloud([(1, 1, 0)]));
      await link.heard();
      expect(map.value, isNull);
    });

    testWidgets('the field view: its word over the state\'s while it is fresh, gone 2 s after '
        'the last one', (tester) async {
      final link = MemoryLink(tester, v2: true, welcome: _offering);
      link.client.setStreams(camera: false, map: true, field: true);
      await link.up();
      final client = link.client;

      // a state every 100 ms keeps the link up; it says stale, as for older apps
      Future<void> until(Duration time) async {
        while (link.now < time) {
          link.state(more: const {'field': 'stale'});
          final next = link.now + const Duration(milliseconds: 100);
          await link.at(next < time ? next : time);
        }
      }

      await until(const Duration(seconds: 1));
      expect(client.fieldWord, 'stale');
      link.frame(
        TypeId.fieldView,
        1,
        encodeJson({
          ..._view,
          'state': 'blind',
          'blind': [3.1, -3.1],
        }),
      );
      await link.heard();
      final view = client.fieldView.value!;
      expect(view.state, 'blind');
      expect(view.blind, [3.1, -3.1]);
      expect(client.fieldWord, 'blind');

      // 2 s after it came: still; 20 ms later (the next tick): gone, the state's word again
      await until(const Duration(seconds: 3));
      expect(client.fieldView.value, same(view));
      await until(const Duration(milliseconds: 3040));
      expect(client.fieldView.value, isNull);
      expect(client.fieldWord, 'stale');

      // not wanted: none kept, none taken; not JSON: none
      link.frame(TypeId.fieldView, 2, encodeJson(_view));
      await link.heard();
      expect(client.fieldWord, 'limited');
      client.setStreams(field: false);
      expect(client.fieldView.value, isNull);
      link.frame(TypeId.fieldView, 3, encodeJson(_view));
      await link.heard();
      expect(client.fieldView.value, isNull);
      client.setStreams(field: true);
      link.frame(TypeId.fieldView, 4, Uint8List.fromList([1, 2, 3]));
      await link.heard();
      expect(client.fieldView.value, isNull);
    });
  });

  group('the painter', () {
    test('blind sectors next to each other make one wedge, also across the back', () {
      const s = 0.0175;
      expect(MapPainter.blindArcs(const [], s), isEmpty);
      final ahead = MapPainter.blindArcs(const [0, s, 2 * s], s);
      expect(ahead, hasLength(1));
      expect(ahead.single.$1, closeTo(-s / 2, 1e-9));
      expect(ahead.single.$2, closeTo(2.5 * s, 1e-9));
      expect(MapPainter.blindArcs(const [0, 1], s), hasLength(2));
      // pi and -pi are neighbours
      final back = MapPainter.blindArcs([math.pi - s / 2, -math.pi + s / 2], s);
      expect(back, hasLength(1));
      expect(back.single.$2 - back.single.$1, closeTo(2 * s, 1e-9));
      // no sector size: a degree each
      final one = MapPainter.blindArcs(const [1], 0);
      expect(one.single.$2 - one.single.$1, closeTo(math.pi / 180, 1e-12));
    });

    test('the map is sorted by height once per map; the field is drawn localized or not', () {
      final cache = MapPaintCache();
      addTearDown(cache.dispose);
      final cloud = Float32List.fromList([0, 0, 0, 1, 1, 0.5, 2, 2, 1, 3, 3, 1]);
      final view = FieldView.fromJson({
        ..._view,
        'state': 'stop',
        'points': [
          [0.5, 0, 2],
          [1, 0, 1],
          [2, 0, 0],
        ],
        'blind': [0, 0.0175, 3.1],
      }, at: DateTime.utc(2026, 12, 9))!;
      _paint(_painter(cache, cloud: cloud, field: view, pose: const Pose(1, 2, 0.3)));
      _paint(_painter(cache, cloud: cloud, field: view, pose: const Pose(1.2, 2, 0.4)));
      expect(cache.cloudBuilds, 1);
      expect([for (final shade in cache.cloud(cloud, 3)) shade.length ~/ 2], [1, 1, 2]);

      // not localized: the field around the robot, no map
      _paint(_painter(cache, cloud: cloud, field: view));
      // every state of the field draws
      for (final state in FieldView.states) {
        final other = FieldView.fromJson({..._view, 'state': state}, at: view.at)!;
        _paint(_painter(cache, field: other, pose: const Pose(1, 2, 0.3)));
      }

      // a new map, a new view: painted again
      final before = _painter(cache, cloud: cloud, field: view, pose: const Pose(1, 2, 0.3));
      expect(
        _painter(
          cache,
          cloud: Float32List.fromList(cloud),
          field: view,
          pose: const Pose(1, 2, 0.3),
        ).shouldRepaint(before),
        isTrue,
      );
      expect(
        _painter(
          cache,
          cloud: cloud,
          field: FieldView.fromJson(_view, at: view.at),
          pose: const Pose(1, 2, 0.3),
        ).shouldRepaint(before),
        isTrue,
      );
      // an empty map is drawn as none
      _paint(_painter(cache, cloud: Float32List(0), pose: const Pose(1, 2, 0.3)));
      expect(cache.cloudBuilds, 1);
    });
  });

  group('the drive screen', () {
    testWidgets('no layer toggles on the drive screen; Settings rows for those the robot offers, '
        'in their order; none from an older bridge nor in a v1 session', (tester) async {
      final (s, _) = await _drive(tester);
      for (final layer in [...Layers.all, Layers.sideCamera]) {
        expect(_toggle(layer), findsNothing, reason: layer);
      }
      expect(find.byKey(const ValueKey('layer-toggles')), findsNothing);
      await _display(tester, s, 'field');
      final y = [for (final layer in Layers.all) tester.getCenter(_toggle(layer)).dy];
      expect(y, [...y]..sort());
      expect(find.text('Peta'), findsWidgets);
      expect(find.text('LAPISAN PETA'), findsOneWidget);
      // the LiDAR row stands for the lidar switch
      expect(find.text('Titik lidar di peta'), findsNothing);

      // odometry without FAST-LIO: no map offered, no Peta
      final (odometry, _) = await _drive(tester, layers: ['lidar', 'field']);
      await _display(tester, odometry);
      expect(_toggle('map'), findsNothing);
      expect(_toggle('lidar'), findsOneWidget);
      expect(_toggle('field'), findsOneWidget);

      // an older bridge: the live scan as today, no rows, the lidar switch
      final (olderServices, older) = await _drive(tester, layers: null);
      // (the map and the field view are wished for, but the robot is not asked: the client)
      expect((older.lidarEnabled, older.layers), (true, null));
      await _display(tester, olderServices);
      expect(find.text('LAPISAN PETA'), findsNothing);
      expect(_toggle('lidar'), findsNothing);
      expect(find.text('Titik lidar di peta'), findsOneWidget);

      // v1: no stream for them, no rows
      final (v1Services, v1) = await _drive(tester, sealed: false);
      expect((v1.lidarEnabled, v1.layers), (true, null));
      await _display(tester, v1Services);
      expect(find.text('LAPISAN PETA'), findsNothing);

      // the lidar points switched off in the settings: the LiDAR row off, no scan
      final (darkServices, dark) = await _drive(tester, prefs: {'map': false});
      expect(dark.lidarEnabled, isFalse);
      await _display(tester, darkServices, 'lidar');
      expect(_toggled(tester, 'lidar'), isFalse);
      expect(_toggled(tester, 'map'), isTrue);
      // switched on there: the scan is asked for again
      await _switch(tester, darkServices, 'lidar');
      expect(darkServices.settings.lidar, isTrue);
      expect(dark.lidarEnabled, isTrue);
    });

    testWidgets('a Settings row switches a layer of this robot\'s map; the robot hears of it', (
      tester,
    ) async {
      final (s, client) = await _drive(tester);
      expect((client.lidarEnabled, client.mapEnabled, client.fieldEnabled), (true, true, true));
      await _display(tester, s, 'map');
      expect(_toggled(tester, 'map'), isTrue);
      await _switch(tester, s, 'map');
      expect(client.mapEnabled, isFalse);
      expect(s.settings.layerOn(s.settings.robot.id, 'map'), isFalse);
      expect(s.settings.layerOn('another robot', 'map'), isTrue);
      await _display(tester, s, 'map');
      expect(_toggled(tester, 'map'), isFalse);
      await _switch(tester, s, 'lidar');
      await _switch(tester, s, 'field');
      expect((client.lidarEnabled, client.mapEnabled, client.fieldEnabled), (false, false, false));
      // the lidar switch of all robots stays on: only this robot's layer is off
      expect(s.settings.lidar, isTrue);
      await _switch(tester, s, 'map');
      expect(client.mapEnabled, isTrue);
    });

    testWidgets('a page over the map switches the layers off until it closes; a dialog does '
        'not', (tester) async {
      final client = _Sealed();
      connect(client, {...s10Welcome(), 'layers': _offering['layers']});
      final c = await controllerFor(tester, client);
      c.syncStreams();
      (bool, bool, bool) wishes() => (client.lidarEnabled, client.mapEnabled, client.fieldEnabled);
      expect(wishes(), (true, true, true));

      final page = Completer<void>();
      final covered = c.cover(() => page.future, page: true);
      expect(wishes(), (false, false, false));
      page.complete();
      await covered;
      expect(wishes(), (true, true, true));

      final dialog = Completer<void>();
      final shown = c.cover(() => dialog.future);
      expect(wishes(), (true, true, true));
      dialog.complete();
      await shown;
    });

    testWidgets('an older bridge\'s live scan stays on under a page, as today', (tester) async {
      final client = _Sealed();
      connect(client, s10Welcome());
      final c = await controllerFor(tester, client);
      c.syncStreams();
      final page = Completer<void>();
      final covered = c.cover(() => page.future, page: true);
      expect(client.lidarEnabled, isTrue);
      page.complete();
      await covered;
    });

    testWidgets('the note: a layer switched on that waits or is unavailable, in words', (
      tester,
    ) async {
      final (s, client) = await _drive(tester);
      expect(find.byKey(const ValueKey('layer-note')), findsNothing);
      push(
        client,
        {
          ..._state,
          'layers': {
            'lidar': {'state': 'ok'},
            'map': {
              'state': 'waiting',
              'points': 0,
              'voxel': 0.25,
              'reason': 'no map -> odom yet: ...',
            },
            'field': {'state': 'ok'},
          },
        },
        1,
        from: 1,
      );
      await tester.pump();
      expect(find.text('Peta belum tersedia: belum terlokalisasi'), findsOneWidget);

      push(
        client,
        {
          ..._state,
          'layers': {
            'field': {'state': 'unavailable'},
          },
        },
        1,
        from: 2,
      );
      await tester.pump();
      expect(find.text('Field tidak tersedia'), findsOneWidget);

      // switched off: no note of it
      await _switch(tester, s, 'field');
      expect(find.byKey(const ValueKey('layer-note')), findsNothing);
    });

    testWidgets('the field\'s banner: the view\'s word over the state\'s; "Charging" and no '
        'zones while the charging program runs', (tester) async {
      final (s, client) = await _drive(tester);
      expect(find.byKey(const ValueKey('field')), findsNothing);

      push(client, {..._state, 'field': 'stop'}, 1, from: 1);
      await tester.pump();
      expect(find.text('Berhenti: halangan di zona stop'), findsOneWidget);
      // the field's banner says why the robot holds back
      expect(find.byKey(const ValueKey('hold-back-blocked')), findsNothing);

      // the state says stale for older apps, a view of now says blind
      push(client, {..._state, 'field': 'stale'}, 1, from: 2);
      await tester.pump();
      expect(find.text('Tidak ada data safety scan: robot berhenti'), findsOneWidget);
      client.fieldView.value = FieldView.fromJson({
        ..._view,
        'state': 'blind',
        'blind': [0.0],
      }, at: DateTime.now());
      await tester.pump();
      expect(find.text('Sensor tidak melihat sebagian arah'), findsOneWidget);
      expect(find.text('Paling cepat 0,15 m/s ke arah itu'), findsOneWidget);
      expect(_mapPainter(tester).field, same(client.fieldView.value));

      client.fieldView.value = FieldView.fromJson(_view, at: DateTime.now());
      await tester.pump();
      expect(find.text('Melambat: ada halangan di depan'), findsOneWidget);

      // the charging program: its field is off, the view may still show zones
      push(
        client,
        {
          ..._state,
          'field': 'off',
          'docking': {'state': 'program'},
        },
        1,
        from: 3,
      );
      client.fieldView.value = null;
      await tester.pump();
      client.fieldView.value = FieldView.fromJson(_view, at: DateTime.now());
      await tester.pump();
      expect(find.text('Melambat: ada halangan di depan'), findsNothing);
      expect(find.text('Mengisi daya'), findsOneWidget);
      expect(_mapPainter(tester).field, isNull);

      // switched off: no banner, no field on the map
      push(client, {..._state, 'field': 'stop'}, 1, from: 4);
      await tester.pump();
      await _switch(tester, s, 'field');
      expect(find.text('Berhenti: halangan di zona stop'), findsNothing);
      expect(find.byKey(const ValueKey('hold-back-blocked')), findsOneWidget);
    });

    testWidgets('an older bridge: no field banner, the hold-back chip as today', (tester) async {
      final (_, client) = await _drive(tester, layers: null);
      push(client, {..._state, 'field': 'stop'}, 1, from: 1);
      await tester.pump();
      expect(find.byKey(const ValueKey('field')), findsNothing);
      expect(find.byKey(const ValueKey('hold-back-blocked')), findsOneWidget);
    });

    testWidgets('the map gets the cloud and the field view, and is painted again when they come', (
      tester,
    ) async {
      final (_, client) = await _drive(tester);
      expect(_mapPainter(tester).cloud, isNull);
      final cloud = Float32List.fromList([1, 2, 0, 3, 4, 1]);
      client.mapPoints.value = cloud;
      await tester.pump();
      expect(_mapPainter(tester).cloud, same(cloud));
      final view = FieldView.fromJson(_view, at: DateTime.now());
      client.fieldView.value = view;
      await tester.pump();
      expect(_mapPainter(tester).field, same(view));
    });

    for (final (name, size) in const [('753x423', Size(1506, 846)), ('667x375', Size(1334, 750))]) {
      for (final language in const ['en', 'id']) {
        for (final controller in const ['phone', 'retroid', 'g12']) {
          testWidgets('at $name in $language with the $controller controls: no toggles, the '
              'note, a banner and the Settings rows fit', (tester) async {
            final (s, _) = await _drive(
              tester,
              size: size,
              prefs: {'language': language, 'controller': controller},
              state: {
                ..._state,
                'field': 'limited',
                'layers': {
                  'map': {'state': 'unavailable', 'reason': 'no registered cloud: method external'},
                },
              },
            );
            expect(tester.takeException(), isNull);
            final screen = Offset.zero & (size / 2);
            expect(find.byKey(const ValueKey('layer-toggles')), findsNothing);
            for (final layer in Layers.all) {
              expect(_toggle(layer), findsNothing);
            }
            final note = tester.getRect(find.byKey(const ValueKey('layer-note')));
            expect(screen.intersect(note), note);
            // clear of the touch sticks and of the line along the bottom
            final others = [
              ...find.byType(TouchStick).evaluate(),
              ...find.byType(InfoStrip).evaluate(),
            ].map(_rectOf);
            for (final other in others) {
              expect(other.overlaps(note), isFalse, reason: '$other');
            }

            // the rows in Settings > Display
            await _display(tester, s, 'field');
            expect(tester.takeException(), isNull);
            for (final layer in Layers.all) {
              final rect = tester.getRect(_toggle(layer));
              expect(rect.height, greaterThanOrEqualTo(40), reason: layer);
            }
          });
        }
      }
    }
  });
}
