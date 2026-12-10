/// Still obstacles, fast pivots and wide detours on the S10 (docs/briefs/s10-static-pivot.md):
/// the new features of the `features` answer and the Fitur tab, the field view's `static` and
/// `why`, and the drive screen's pivot buttons.
library;

import 'dart:io';

import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/drive/field_why.dart';
import 'package:flutter_teleop/screens/settings/features_control.dart';
import 'package:flutter_teleop/screens/settings/sections/features_section.dart';
import 'package:flutter_teleop/screens/settings/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screens.dart';
import 'support/site_robot.dart';

/// The brief's answer, with the features of s10-features.md before it.
const _data = <String, Object?>{
  'make_room': {
    'available': true,
    'enabled': true,
    'pre_turn_distance': 0.10,
    'max_distance': 0.70,
  },
  'retreat': {'available': true, 'enabled': true, 'distance': 0.30, 'max_angle_deg': 60},
  'static_pass': {
    'available': true,
    'enabled': true,
    'margin': 0.03,
    'lateral_margin': 0.02,
    'slow_distance': 0.50,
    'slow_speed': 0.30,
  },
  'pivot': {'available': true, 'enabled': true, 'min_rate': 0.6},
  'detour': {'available': true, 'enabled': true, 'max_offset': 1.5},
};

const _state = <String, Object?>{
  'mode': 'remote',
  'nav': 'NAV_INACTIVE',
  'field': 'clear',
  'pose': [1.0, 2.0, 0.1],
  'battery': {'pct': 78.0, 'v': 50.2},
  'health': {'ok': true, 'issues': [], 'cpu': 31.0, 'ram': 47.0},
};

/// A sealed S10 that remembers every velocity the drive screen gave the client.
class _Robot extends SiteRobot {
  _Robot({this.v2 = true});

  final bool v2;

  final drives = <(double, double, double)>[];

  @override
  int get protocol => v2 ? 2 : 1;

  @override
  void drive(double vx, double vy, double wz) => drives.add((vx, vy, wz));
}

_Robot _robot({Map<String, Object?> data = _data, bool v2 = true}) {
  final robot = _Robot(v2: v2);
  addTearDown(robot.dispose);
  connect(robot, {
    ...s10Welcome(commands: stackCommands.toList()),
    'layers': ['lidar', 'map', 'field'],
  });
  robot.push(_state);
  robot.answers['features'] = SiteRobot.ok('features', data);
  return robot;
}

Finder _key(String key) => find.byKey(ValueKey(key), skipOffstage: false);

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key));
  await tester.pump();
  await tester.tap(_key(key));
  await tester.pump();
}

FieldView _view(Map<String, Object?> json) =>
    FieldView.fromJson({'t': 'field', 'state': 'limited', ...json}, at: DateTime.now())!;

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));
  setUpAll(loadAppFonts);

  group('the features answer', () {
    test('the brief\'s shape: every number, integers too', () {
      final features = Features.fromJson({
        ..._data,
        'pivot': {'available': true, 'enabled': true, 'min_rate': 1},
        'detour': {'available': true, 'enabled': false, 'max_offset': 2},
      })!.features;
      final pass = features[FeatureKeys.staticPass]!;
      expect(pass.enabled, isTrue);
      expect(pass.numbers, {
        'margin': 0.03,
        'lateral_margin': 0.02,
        'slow_distance': 0.50,
        'slow_speed': 0.30,
      });
      expect(features[FeatureKeys.pivot]!.numbers, {'min_rate': 1.0});
      expect(features[FeatureKeys.detour]!.enabled, isFalse);
      expect(features[FeatureKeys.detour]!.numbers, {'max_offset': 2.0});
    });

    test('a feature missing or unavailable is left out', () {
      final features = Features.fromJson({
        'static_pass': {'available': false, 'enabled': true, 'margin': 0.03},
        'pivot': {'available': true, 'enabled': true, 'min_rate': 0.6},
      })!.features;
      expect(features.keys, [FeatureKeys.pivot]);
    });

    test('the tab\'s units: cm, m/s, rad/s with °/s, m; steps within the ranges', () {
      expect(FeaturesControl.format('margin', 0.03), '3 cm');
      expect(FeaturesControl.format('slow_distance', 0.5), '50 cm');
      expect(FeaturesControl.format('slow_speed', 0.3), '0.30 m/s');
      expect(FeaturesControl.format('min_rate', 0.6), '0.6 rad/s · 34°/s');
      expect(FeaturesControl.format('max_offset', 1.5), '1.5 m');
      expect(FeaturesControl.stepped('static_pass.margin', 0.10, up: true), 0.10);
      expect(FeaturesControl.stepped('static_pass.slow_speed', 0.30, up: true), 0.35);
      expect(FeaturesControl.stepped('pivot.min_rate', 0.3, up: false), 0.3);
      expect(FeaturesControl.stepped('pivot.min_rate', 0.6, up: true), 0.7);
      expect(FeaturesControl.stepped('detour.max_offset', 3.0, up: true), 3.0);
    });
  });

  group('the field view', () {
    test('static: kept only when as long as the points, and all booleans', () {
      final points = [
        [0.62, -0.31, 1],
        [0.40, 0.33, 2],
      ];
      final view = _view({
        'points': points,
        'static': [true, false],
      });
      expect([for (final p in view.points) p.still], [true, false]);
      expect(view.hasStatic, isTrue);
      for (final wrong in [
        [true],
        [true, false, true],
        [true, 1],
        'yes',
      ]) {
        final ignored = _view({'points': points, 'static': wrong});
        expect([for (final p in ignored.points) p.still], [null, null], reason: '$wrong');
        expect(ignored.hasStatic, isFalse);
      }
      // a broken point keeps the others in step with their entries
      final broken = _view({
        'points': [
          [0.62, -0.31, 1],
          'broken',
          [0.40, 0.33, 2],
        ],
        'static': [false, true, true],
      });
      expect([for (final p in broken.points) p.still], [false, true]);
      expect(_view({'points': points}).hasStatic, isFalse);
    });

    test('why: only with stop or limited, never empty', () {
      const why = 'turn: needs 0.65 m, has 0.55 m front-right';
      expect(_view({'state': 'limited', 'why': why}).why, why);
      expect(_view({'state': 'stop', 'why': why}).why, why);
      for (final state in ['clear', 'blind', 'stale', 'off']) {
        expect(_view({'state': state, 'why': why}).why, isNull, reason: state);
      }
      expect(_view({'why': '  '}).why, isNull);
      expect(_view({'why': 3}).why, isNull);
    });

    testWidgets('why changes at most once a second, the latest going when it ends', (tester) async {
      var now = DateTime(2026, 12, 10, 9);
      final why = FieldWhy(now: () => now);
      addTearDown(why.dispose);
      why.see('a');
      expect(why.shown, 'a');
      now = now.add(const Duration(milliseconds: 300));
      why.see('b');
      why.see('c');
      expect(why.shown, 'a');
      await tester.pump(const Duration(milliseconds: 600));
      expect(why.shown, 'a');
      now = now.add(const Duration(milliseconds: 700));
      await tester.pump(const Duration(milliseconds: 100));
      expect(why.shown, 'c');
      // back to what shows: nothing waits
      now = now.add(const Duration(milliseconds: 100));
      why.see('d');
      why.see('c');
      await tester.pump(const Duration(seconds: 2));
      expect(why.shown, 'c');
      now = now.add(const Duration(seconds: 2));
      why.see(null);
      expect(why.shown, isNull);
    });
  });

  group('the Fitur tab', () {
    Future<_Robot> settings(WidgetTester tester, {Map<String, Object?> data = _data}) async {
      screenAt(tester, const Size(1506, 846));
      final robot = _robot(data: data);
      final s = await servicesFor(tester, robot, prefs: {'language': 'id'});
      await tester.pumpWidget(const SizedBox.shrink());
      await showScreen(tester, SettingsScreen(services: s, onLeave: () {}));
      await tester.tap(find.byKey(const ValueKey('tab-features')));
      await tester.pumpAndSettle();
      return robot;
    }

    testWidgets('the new rows after the old ones, their notes and units; Terapkan sends only '
        'the changed keys', (tester) async {
      final robot = await settings(tester);
      Future<void> see(String key) => tester.scrollUntilVisible(
        find.byKey(ValueKey(key)),
        80,
        scrollable: find.descendant(
          of: find.byType(FeaturesSection),
          matching: find.byType(Scrollable),
        ),
      );
      await see('features-static_pass');
      expect(
        tester.getTopLeft(_key('features-static_pass')).dy,
        greaterThan(tester.getTopLeft(_key('features-retreat')).dy),
      );
      expect(find.text('Lewati benda diam (mepet)'), findsOneWidget);
      await see('features-static_pass.slow_speed');
      expect(tester.widget<Text>(_key('features-static_pass.slow_speed-now')).data, '0.30 m/s');
      await see('features-static_pass-note');
      expect(find.text('Benda bergerak (orang) tetap memakai ukuran field penuh'), findsOneWidget);
      await see('features-pivot.min_rate');
      expect(tester.widget<Text>(_key('features-pivot.min_rate-now')).data, '0.6 rad/s · 34°/s');
      await see('features-pivot-note');
      expect(
        find.text('Putar pelan membuat S10 jalan melingkar; putar cepat tetap di tempat'),
        findsOneWidget,
      );
      await see('features-detour.max_offset');
      expect(find.text('Belok jauh dari rute (AUTO)'), findsOneWidget);
      expect(tester.widget<Text>(_key('features-detour.max_offset-now')).data, '1.5 m');

      await _tap(tester, 'features-static_pass.margin-up');
      await _tap(tester, 'features-pivot.min_rate-up');
      await tester.ensureVisible(_key('features-detour'));
      await tester.pump();
      await tester.tap(find.descendant(of: _key('features-detour'), matching: find.byType(Switch)));
      await tester.pump();
      await _tap(tester, 'features-apply');
      expect(robot.last('features'), {
        'static_pass': {'margin': 0.04},
        'pivot': {'min_rate': 0.7},
        'detour': {'enabled': false},
      });
    });

    testWidgets('only the features the robot offers: none of the new rows from an older bridge', (
      tester,
    ) async {
      await settings(
        tester,
        data: {
          'make_room': _data['make_room'],
          'pivot': {'available': false},
        },
      );
      expect(_key('features-make_room'), findsOneWidget);
      for (final feature in ['static_pass', 'pivot', 'detour']) {
        expect(_key('features-$feature'), findsNothing, reason: feature);
      }
    });
  });

  group('the drive screen', () {
    Future<(Services, _Robot)> drive(
      WidgetTester tester, {
      Map<String, Object?> data = _data,
      String controller = 'g12',
      bool v2 = true,
      Size size = const Size(1506, 846),
    }) async {
      screenAt(tester, size);
      final robot = _robot(data: data, v2: v2);
      final s = await servicesFor(
        tester,
        robot,
        prefs: {'language': 'id', 'main_view': 'map', 'controller': controller},
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await showScreen(tester, DriveScreen(services: s));
      await tester.pump();
      return (s, robot);
    }

    Future<TestGesture> hold(WidgetTester tester, String button) async {
      final gesture = await tester.startGesture(tester.getCenter(_key('pivot-$button')));
      await tester.pump(const Duration(milliseconds: 60));
      return gesture;
    }

    testWidgets('the buttons: only while pivot is offered and on, never in v1', (tester) async {
      var (_, robot) = await drive(tester);
      expect(robot.count('features'), 1, reason: 'read once at the start');
      expect(_key('pivot-left'), findsOneWidget);
      expect(_key('pivot-right'), findsOneWidget);
      expect(tester.getSize(_key('pivot-left')), const Size.square(56));

      for (final data in [
        {
          ..._data,
          'pivot': {'available': true, 'enabled': false, 'min_rate': 0.6},
        },
        {
          ..._data,
          'pivot': {'available': false},
        },
        {'make_room': _data['make_room']},
      ]) {
        (_, robot) = await drive(tester, data: data);
        expect(_key('pivot-left'), findsNothing, reason: '$data');
      }
      (_, robot) = await drive(tester, v2: false);
      expect(robot.count('features'), 0);
      expect(_key('pivot-left'), findsNothing);
    });

    for (final (name, size) in const [('753x423', Size(1506, 846)), ('667x375', Size(1334, 750))]) {
      for (final controller in const ['phone', 'retroid', 'g12']) {
        testWidgets('the buttons fit at $name with the $controller controls', (tester) async {
          await drive(tester, size: size, controller: controller);
          expect(tester.takeException(), isNull);
          final screen = Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
          for (final button in ['left', 'right']) {
            final rect = tester.getRect(_key('pivot-$button'));
            expect(screen.contains(rect.topLeft) && screen.contains(rect.bottomRight), isTrue);
            expect(rect.top, greaterThan(52), reason: 'below the status bar');
          }
        });
      }
    }

    testWidgets('held: the full turn rate in every gear; released: zero at once', (tester) async {
      final (s, robot) = await drive(tester);
      for (final gear in [1, 2, 3]) {
        await s.settings.update(gear: gear);
        await tester.pump();
        var gesture = await hold(tester, 'left');
        // the S10's limits[2] is 1.5 rad/s; counter-clockwise is +z
        expect(robot.drives.last, (0.0, 0.0, 1.5), reason: 'gear $gear');
        await gesture.up();
        expect(robot.drives.last, (0.0, 0.0, 0.0));
        await tester.pump(const Duration(milliseconds: 60));
        expect(robot.drives.last, (0.0, 0.0, 0.0), reason: 'nothing latched');

        gesture = await hold(tester, 'right');
        expect(robot.drives.last, (0.0, 0.0, -1.5), reason: 'gear $gear');
        await gesture.up();
        expect(robot.drives.last, (0.0, 0.0, 0.0));
        await tester.pump(const Duration(milliseconds: 60));
      }
    });

    testWidgets('the buttons and the sticks never drive together', (tester) async {
      final (s, robot) = await drive(tester, controller: 'phone');
      // a stick moved: the buttons are off
      s.sticks.touch(right: const Offset(0.5, 0));
      await tester.pump(const Duration(milliseconds: 40));
      final stick = robot.drives.last;
      expect(stick.$3, isNot(0.0));
      var gesture = await hold(tester, 'left');
      expect(robot.drives.last, stick);
      await gesture.up();
      s.sticks.touch(right: Offset.zero);
      await tester.pump(const Duration(milliseconds: 40));
      expect(robot.drives.last, (0.0, 0.0, 0.0));

      // a button held: the sticks are out
      gesture = await hold(tester, 'left');
      s.sticks.touch(left: const Offset(0, 1));
      await tester.pump(const Duration(milliseconds: 60));
      expect(robot.drives.last, (0.0, 0.0, 1.5));
      // released with the stick still pushed: zero, until the stick rests once
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 60));
      expect(robot.drives.last, (0.0, 0.0, 0.0));
      s.sticks.touch(left: Offset.zero);
      await tester.pump(const Duration(milliseconds: 40));
      s.sticks.touch(left: const Offset(0, 1));
      await tester.pump(const Duration(milliseconds: 40));
      expect(robot.drives.last.$1, greaterThan(0));
      s.sticks.touch(left: Offset.zero);
      await tester.pump(const Duration(milliseconds: 40));
    });

    testWidgets('the field: the legend only with a static as long as the points; why under the '
        'state, only with stop or limited', (tester) async {
      final (_, robot) = await drive(tester);
      const why = 'turn: needs 0.65 m, has 0.55 m front-right';
      final points = [
        [0.62, -0.31, 1],
        [0.40, 0.33, 2],
      ];
      robot.fieldView.value = _view({
        'points': points,
        'static': [true, false],
        'why': why,
      });
      await tester.pump();
      expect(find.byKey(const ValueKey('field-legend')), findsOneWidget);
      expect(find.text('diam'), findsOneWidget);
      expect(find.text('bergerak'), findsOneWidget);
      expect(find.text('Melambat: ada halangan di depan'), findsOneWidget);
      expect(find.text(why), findsOneWidget);

      robot.fieldView.value = _view({
        'points': points,
        'static': [true],
        'why': why,
      });
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('field-legend')), findsNothing);

      robot.fieldView.value = _view({
        'state': 'blind',
        'blind': [0.0],
        'why': why,
      });
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Sensor tidak melihat sebagian arah'), findsOneWidget);
      expect(find.text(why), findsNothing);
    });
  });
}
