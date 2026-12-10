/// The S10's safety features from the app (docs/briefs/s10-features.md): the `features` answer,
/// the settings' Fitur tab, the state's body height and side cameras, the side camera layer and
/// the drive screen's chip.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/protocol/streams.dart';
import 'package:flutter_teleop/protocol/v2/elements.dart';
import 'package:flutter_teleop/protocol/v2/type_ids.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/settings/sections/display_section.dart';
import 'package:flutter_teleop/screens/settings/features_control.dart';
import 'package:flutter_teleop/screens/settings/settings_screen.dart';
import 'package:flutter_teleop/widgets/map/map_painter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_link.dart';
import 'support/screens.dart';
import 'support/site_robot.dart';

/// The brief's answer.
const _data = <String, Object?>{
  'make_room': {
    'available': true,
    'enabled': true,
    'pre_turn_distance': 0.10,
    'max_distance': 0.70,
  },
  'retreat': _retreat,
  'side_camera': {'available': true, 'enabled': true, 'mode': 'shadow'},
};

const _retreat = {'available': true, 'enabled': true, 'distance': 0.30, 'max_angle_deg': 60};

/// The answer of a bridge with `retreat.after_sec` (Dharma feat/live-floor-height).
final _withAfter = <String, Object?>{
  ..._data,
  'retreat': {..._retreat, 'after_sec': 2.0},
};

const _state = <String, Object?>{
  'mode': 'remote',
  'nav': 'NAV_INACTIVE',
  'field': 'clear',
  'pose': [1.0, 2.0, 0.1],
  'battery': {'pct': 78.0, 'v': 50.2},
  'health': {'ok': true, 'issues': [], 'cpu': 31.0, 'ram': 47.0},
  'body_height': 0.385,
  'side_camera': {
    'state': 'ok',
    'fps': [3.0, 3.0],
    'obstacles': 4,
    'mode': 'shadow',
  },
};

class _Robot extends SiteRobot {
  @override
  int get protocol => 2;
}

SiteRobot _robot({
  bool offer = true,
  bool sealed = true,
  List<String> layers = const ['lidar', 'map', 'field', 'side_camera'],
  Map<String, Object?> state = _state,
  Map<String, Object?> data = _data,
}) {
  final robot = sealed ? _Robot() : SiteRobot();
  addTearDown(robot.dispose);
  connect(robot, {
    ...s10Welcome(
      commands: [
        for (final command in stackCommands)
          if (offer || command != 'features') command,
      ],
    ),
    'layers': layers,
  });
  robot.push(state);
  robot.answers['features'] = SiteRobot.ok('features', data);
  return robot;
}

Future<(Services, SiteRobot)> _settings(
  WidgetTester tester, {
  SiteRobot? robot,
  Size size = const Size(1506, 846),
  Map<String, Object> prefs = const {'language': 'id'},
  bool open = true,
}) async {
  screenAt(tester, size);
  robot ??= _robot();
  final s = await servicesFor(tester, robot, prefs: prefs);
  await tester.pumpWidget(const SizedBox.shrink());
  await showScreen(tester, SettingsScreen(services: s, onLeave: () {}));
  if (open) {
    await tester.tap(find.byKey(const ValueKey('tab-features')));
    await tester.pumpAndSettle();
  }
  return (s, robot);
}

Finder _key(String key) => find.byKey(ValueKey(key), skipOffstage: false);

/// Settings > Display with [robot] connected, scrolled to the row of [layer].
Future<Services> _display(
  WidgetTester tester,
  SiteRobot robot,
  String layer, {
  Map<String, Object> prefs = const {'language': 'id', 'controller': 'g12'},
}) async {
  final s = await servicesFor(tester, robot, prefs: prefs);
  await tester.pumpWidget(const SizedBox.shrink());
  await showScreen(tester, SettingsScreen(services: s, onLeave: () {}));
  await tester.tap(find.byKey(const ValueKey('tab-display')));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.scrollUntilVisible(
    find.byKey(ValueKey('layer-$layer')),
    80,
    scrollable: find.descendant(of: find.byType(DisplaySection), matching: find.byType(Scrollable)),
  );
  await tester.pump(const Duration(milliseconds: 500));
  return s;
}

/// The row of [layer] in Settings > Display says it is on.
bool _switchOf(WidgetTester tester, String layer) => tester
    .widget<SwitchListTile>(
      find.descendant(
        of: find.byKey(ValueKey('layer-$layer')),
        matching: find.byType(SwitchListTile),
      ),
    )
    .value;

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key));
  await tester.pump();
  await tester.tap(_key(key));
  await tester.pump();
}

bool _enabled(WidgetTester tester, String key) =>
    (tester.widget(_key(key)) as ButtonStyleButton).onPressed != null;

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));
  setUpAll(loadAppFonts);

  test('every answer shape: the brief\'s, a feature missing or unavailable, saved', () {
    final all = Features.fromJson({..._data, 'saved': true})!;
    expect(all.features.keys, ['make_room', 'retreat', 'side_camera']);
    expect(all.features['make_room']!.numbers, {'pre_turn_distance': 0.10, 'max_distance': 0.70});
    expect(all.features['retreat']!.numbers['max_angle_deg'], 60);
    expect(
      (all.features['side_camera']!.enabled, all.features['side_camera']!.mode),
      (true, 'shadow'),
    );
    expect(all.saved, isTrue);
    final some = Features.fromJson({
      ..._data,
      'side_camera': {'available': false},
      'saved': false,
    })!;
    expect(some.features.keys, ['make_room', 'retreat']);
    expect(some.saved, isFalse);
    expect(Features.fromJson({'retreat': _data['retreat']})!.features.keys, ['retreat']);
    expect(Features.fromJson('nope'), isNull);

    final state = RobotState.fromJson(_state);
    expect(state.bodyHeight, 0.385);
    expect(state.sideCamera!.state, 'ok');
    expect(state.sideCamera!.fps, [3.0, 3.0]);
    expect(RobotState.fromJson({}).sideCamera, isNull);

    final view = SideCameraView.fromJson({
      'layer': 'side_camera',
      'points': [
        [0.62, -0.71],
        [0.64, -0.73],
      ],
      'near': [false, true],
    }, at: DateTime.utc(2026))!;
    expect(
      [for (final p in view.points) (p.x, p.y, p.near)],
      [(0.62, -0.71, false), (0.64, -0.73, true)],
    );
    expect(SideCameraView.fromJson({'layer': 'field'}, at: DateTime.utc(2026)), isNull);
    expect(TypeId.of(8), TypeId.sideCamera);
    expect(streamOf(TypeId.sideCamera), streamSideCamera);
  });

  testWidgets('the client keeps body_height and side_camera for the session; the layer only '
      'when listed and wanted', (tester) async {
    final link = MemoryLink(
      tester,
      v2: true,
      welcome: {
        'commands': ['estop', 'set_mode', 'features'],
        'layers': ['lidar', 'side_camera'],
      },
    );
    await link.up();
    final client = link.client;
    link.state(more: const {'body_height': 0.28});
    await link.heard();
    link.state();
    await link.heard();
    expect(client.bodyHeight, 0.28);
    final frame = encodeJson({
      'layer': 'side_camera',
      'points': [
        [0.6, -0.7],
      ],
      'near': [true],
    });
    // off by default: nothing taken
    link.frame(TypeId.sideCamera, 1, frame);
    await link.heard();
    expect(client.sideCameraView.value, isNull);
    client.setStreams(sideCamera: true);
    expect(link.sent.last.message, containsPair('side_camera', true));
    link.frame(TypeId.sideCamera, 2, frame);
    await link.heard();
    expect(client.sideCameraView.value!.points.single.near, isTrue);
    link.frame(TypeId.sideCamera, 3, Uint8List(0));
    await link.heard();
    client.disconnect();
    expect((client.bodyHeight, client.sideCameraEnabled), (null, false));
  });

  group('the Fitur tab', () {
    testWidgets('the gate: features offered in a v2 session; none without it or in v1', (
      tester,
    ) async {
      await _settings(tester, open: false);
      expect(find.byKey(const ValueKey('tab-features')), findsOneWidget);
      for (final (offer, sealed) in [(false, true), (true, false)]) {
        final robot = _robot(offer: offer, sealed: sealed);
        await _settings(tester, robot: robot, open: false);
        expect(find.byKey(const ValueKey('tab-features')), findsNothing);
        expect(robot.count('features'), 0);
      }
      // a feature missing or unavailable: no row
      final robot = _robot();
      robot.answers['features'] = SiteRobot.ok('features', {
        'retreat': _data['retreat'],
        'side_camera': {'available': false},
      });
      await _settings(tester, robot: robot);
      expect(_key('features-retreat'), findsOneWidget);
      expect(_key('features-make_room'), findsNothing);
      expect(_key('features-side_camera'), findsNothing);
    });

    testWidgets('read on opening; the state line, the height in cm; Terapkan sends only the '
        'changed keys; steppers grey while the switch is off', (tester) async {
      final (_, robot) = await _settings(tester);
      expect(robot.last('features'), isEmpty);
      expect(tester.widget<Text>(_key('features-body-height-value')).data, '38.5 cm');
      expect(
        tester.widget<Text>(_key('features-side-camera-status')).data,
        'Status: OK · 3.0 / 3.0 fps · 4 halangan',
      );
      expect(
        find.text('Mode: Shadow — hanya merekam, tidak mengerem', skipOffstage: false),
        findsOneWidget,
      );
      expect(_enabled(tester, 'features-apply'), isFalse);
      await _tap(tester, 'features-make_room.pre_turn_distance-up');
      await _tap(tester, 'features-make_room.pre_turn_distance-up');
      await _tap(tester, 'features-retreat.max_angle_deg-down');
      // the side camera off
      await tester.ensureVisible(_key('features-side_camera'));
      await tester.tap(_key('features-side_camera'));
      await tester.pump();
      await _tap(tester, 'features-apply');
      expect(robot.last('features'), {
        'make_room': {'pre_turn_distance': 0.12},
        'retreat': {'max_angle_deg': 55.0},
        'side_camera': {'enabled': false},
      });

      // make_room switched off: its steppers grey, not hidden
      await tester.pumpAndSettle();
      await tester.ensureVisible(_key('features-make_room'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: _key('features-make_room'), matching: find.byType(Switch)),
      );
      await tester.pump();
      expect(_enabled(tester, 'features-make_room.max_distance-up'), isFalse);
      expect(_enabled(tester, 'features-retreat.distance-up'), isTrue);
    });

    testWidgets('saved false warns; a refusal in the robot\'s words; reset asks, then sends '
        '{"reset": true} alone', (tester) async {
      final (_, robot) = await _settings(tester);
      robot.answers['features'] = SiteRobot.ok('set, not saved: read-only', {
        ..._data,
        'saved': false,
      });
      await _tap(tester, 'features-retreat.distance-up');
      await _tap(tester, 'features-apply');
      expect(find.text('Berlaku sekarang, TIDAK tersimpan'), findsOneWidget);

      const why = 'not while the robot drives: stop first';
      robot.answers['features'] = SiteRobot.refused(why);
      await _tap(tester, 'features-retreat.distance-up');
      await _tap(tester, 'features-apply');
      expect(find.text(why), findsOneWidget);

      robot.answers['features'] = SiteRobot.ok('saved values removed', _data);
      final before = robot.count('features');
      await _tap(tester, 'features-reset');
      await tester.pumpAndSettle();
      expect(robot.count('features'), before, reason: 'asks first');
      await tester.tap(find.byKey(const ValueKey('features-reset-confirm')));
      await tester.pumpAndSettle();
      expect(robot.last('features'), {'reset': true});
    });

    testWidgets('retreat.after_sec: in s, 0.5-5.0 in 0.5 s steps; an older bridge without it '
        'shows a dash; a refusal of the key as the bridge wrote it', (tester) async {
      expect(
        Features.fromJson({
          'retreat': {..._retreat, 'after_sec': 2},
        })!.features['retreat']!.numbers['after_sec'],
        2.0,
      );
      expect(FeaturesControl.format('after_sec', 2.0), '2.0 s');
      expect(FeaturesControl.stepped('retreat.after_sec', 2.0, up: true), 2.5);
      expect(FeaturesControl.stepped('retreat.after_sec', 0.5, up: false), 0.5);
      expect(FeaturesControl.stepped('retreat.after_sec', 5.0, up: true), 5.0);

      final (_, robot) = await _settings(tester, robot: _robot(data: _withAfter));
      expect(find.text('Diam dulu sebelum mundur', skipOffstage: false), findsOneWidget);
      expect(tester.widget<Text>(_key('features-retreat.after_sec-now')).data, '2.0 s');
      await _tap(tester, 'features-retreat.after_sec-up');
      await _tap(tester, 'features-apply');
      expect(robot.last('features'), {
        'retreat': {'after_sec': 2.5},
      });

      const why = "features: unknown key 'retreat.after_sec'";
      robot.answers['features'] = SiteRobot.refused(why);
      await _tap(tester, 'features-retreat.after_sec-down');
      await _tap(tester, 'features-apply');
      expect(find.text(why), findsOneWidget);
    });

    testWidgets('retreat.after_sec from an older bridge: a dash, no steps', (tester) async {
      await _settings(tester);
      expect(tester.widget<Text>(_key('features-retreat.after_sec-now')).data, '–');
      expect(_enabled(tester, 'features-retreat.after_sec-up'), isFalse);
      expect(_enabled(tester, 'features-retreat.distance-up'), isTrue);
    });
  });

  group('the drive screen', () {
    Future<SiteRobot> drive(
      WidgetTester tester, {
      Size size = const Size(1506, 846),
      String controller = 'g12',
      String state = 'ok',
      List<String> layers = const ['lidar', 'map', 'field', 'side_camera'],
    }) async {
      screenAt(tester, size);
      final robot = _robot(
        layers: layers,
        state: {
          ..._state,
          'side_camera': {'state': state},
        },
      );
      final s = await servicesFor(
        tester,
        robot,
        prefs: {'language': 'id', 'main_view': 'map', 'controller': controller},
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await showScreen(tester, DriveScreen(services: s));
      return robot;
    }

    MapPainter painter(WidgetTester tester) => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<MapPainter>()
        .first;

    testWidgets('the layer: a Settings row only when listed, off by default, drawn only when on', (
      tester,
    ) async {
      final robot = await drive(tester);
      // no toggle on the drive screen: the row is in Settings > Display
      expect(find.byKey(const ValueKey('layer-side_camera')), findsNothing);
      expect(robot.sideCameraEnabled, isFalse);
      robot.sideCameraView.value = SideCameraView.fromJson({
        'points': [
          [0.6, -0.7],
        ],
      }, at: DateTime.now());
      await tester.pump();
      final s = await _display(tester, robot, 'side_camera');
      expect(_switchOf(tester, 'side_camera'), isFalse);
      await tester.tap(find.byKey(const ValueKey('layer-side_camera')));
      await tester.pump();
      expect(robot.sideCameraEnabled, isTrue);
      expect(_switchOf(tester, 'side_camera'), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await showScreen(tester, DriveScreen(services: s));
      robot.sideCameraView.value = SideCameraView.fromJson({
        'points': [
          [0.6, -0.7],
        ],
      }, at: DateTime.now());
      await tester.pump();
      expect(painter(tester).sideCamera, isNotNull);

      final unlisted = await drive(tester, layers: const ['lidar', 'map', 'field']);
      expect(painter(tester).sideCamera, isNull);
      await _display(tester, unlisted, 'field');
      expect(find.byKey(const ValueKey('layer-side_camera')), findsNothing);
      expect(find.byKey(const ValueKey('layer-field')), findsOneWidget);
    });

    testWidgets('the chip: only degraded and down', (tester) async {
      for (final (state, shown) in [
        ('degraded', true),
        ('down', true),
        ('ok', false),
        ('off', false),
        ('learning', false),
      ]) {
        await drive(tester, state: state);
        expect(
          find.byKey(const ValueKey('side-camera-chip')),
          shown ? findsOneWidget : findsNothing,
          reason: state,
        );
      }
      expect(find.text('Kamera samping: tidak ada gambar'), findsNothing);
      await drive(tester, state: 'down');
      expect(find.text('Kamera samping: tidak ada gambar'), findsOneWidget);
    });
  });

  group('nothing overflows', () {
    for (final (name, size) in const [('753x423', Size(1506, 846)), ('667x375', Size(1334, 750))]) {
      for (final controller in const ['retroid', 'g12']) {
        testWidgets('at $name in id with the $controller controls', (tester) async {
          await _settings(tester, size: size, prefs: {'language': 'id', 'controller': controller});
          expect(tester.takeException(), isNull);
          final robot = _robot(
            state: {
              ..._state,
              'side_camera': {
                'state': 'degraded',
                'fps': [3.0, 0.4],
              },
            },
          );
          screenAt(tester, size);
          final s = await servicesFor(
            tester,
            robot,
            prefs: {'language': 'id', 'main_view': 'map', 'controller': controller},
          );
          await tester.pumpWidget(const SizedBox.shrink());
          await showScreen(tester, DriveScreen(services: s));
          expect(find.byKey(const ValueKey('side-camera-chip')), findsOneWidget);
          expect(tester.takeException(), isNull);
          // no layer toggles on the drive screen
          for (final layer in [...Layers.all, Layers.sideCamera]) {
            expect(find.byKey(ValueKey('layer-$layer')), findsNothing, reason: layer);
          }
          // their rows in Settings > Display
          await _display(
            tester,
            robot,
            Layers.sideCamera,
            prefs: {'language': 'id', 'controller': controller},
          );
          expect(tester.takeException(), isNull);
          for (final layer in [...Layers.all, Layers.sideCamera]) {
            final row = find.byKey(ValueKey('layer-$layer'));
            if (row.evaluate().isEmpty) continue; // scrolled out of the list
            expect(tester.getRect(row).height, greaterThanOrEqualTo(40), reason: layer);
          }
        });
      }
    }
  });
}
