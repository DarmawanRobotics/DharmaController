/// The protective field's size from the app (docs/briefs/field-size.md): the field view's
/// `settings`, the command `field_size` and its answer's data, and the settings' Field tab that
/// reads, changes and resets the sizes.
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/l10n/l10n.dart';
import 'package:flutter_teleop/l10n/strings_en.dart';
import 'package:flutter_teleop/l10n/strings_id.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/protocol/streams.dart';
import 'package:flutter_teleop/protocol/v2/elements.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/settings/field_size_control.dart';
import 'package:flutter_teleop/screens/settings/settings_screen.dart';
import 'package:flutter_teleop/screens/settings/widgets/settings_page.dart';
import 'package:flutter_teleop/screens/settings/widgets/tab_tile.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_link.dart';
import 'support/screens.dart';
import 'support/site_robot.dart';
import 'support/tap_targets.dart';

/// The S10's sizes now (the brief's table), as the answer's data says them.
const _sizes = <String, Object?>{
  'margin': 0.07,
  'remote_margin': 0.05,
  'lateral_margin': 0.06,
  'yaw_margin': 0.15,
};

/// What the robot says in every state here.
const _state = <String, Object?>{
  'mode': 'remote',
  'nav': 'NAV_INACTIVE',
  'localization': 'start (identity)',
  'field': 'clear',
  'pose': [1.0, 2.0, 0.1],
  'battery': {'pct': 78.0, 'v': 50.2},
  'health': {'ok': true, 'issues': [], 'cpu': 31.0, 'ram': 47.0},
  'trip': {'m': 1234.0, 's': 600.0, 'v': 0.42, 'avg': 0.38, 'max': 0.61},
};

/// A robot in a sealed session (v2), without a network: the test answers its commands.
class _Robot extends SiteRobot {
  @override
  int get protocol => 2;
}

/// A clear field view whose `settings` are [settings].
FieldView _view(Map<String, Object?> settings) =>
    FieldView.fromJson({'t': 'field', 'state': 'clear', 'settings': settings}, at: DateTime.now())!;

/// An S10 that offers [layers] (null: an older bridge) and the stack's commands, `field_size`
/// among them unless [offer] is false, in a sealed session unless [sealed] is false; it answers
/// `field_size` with its sizes.
SiteRobot _robot({
  List<String>? layers = const ['lidar', 'map', 'field'],
  bool offer = true,
  bool sealed = true,
}) {
  final robot = sealed ? _Robot() : SiteRobot();
  addTearDown(robot.dispose);
  connect(robot, {
    ...s10Welcome(
      commands: [
        // not the features: the Fitur tab has tests of its own (features_test.dart)
        for (final command in stackCommands)
          if ((offer || command != 'field_size') && command != 'features') command,
      ],
    ),
    'layers': ?layers,
  });
  robot.push(_state);
  robot.answers['field_size'] = SiteRobot.ok('protective field size set', _sizes);
  return robot;
}

/// The settings opened while driving [robot] (a new one by default) at [size] (physical pixels,
/// two to a dp; a G12 by default) in English unless [prefs] say, the Field tab open unless [open]
/// is false.
Future<(Services, SiteRobot)> _settings(
  WidgetTester tester, {
  SiteRobot? robot,
  Size size = const Size(1506, 846),
  Map<String, Object> prefs = const {},
  bool open = true,
}) async {
  screenAt(tester, size);
  robot ??= _robot();
  final s = await servicesFor(tester, robot, prefs: {'language': 'en', ...prefs});
  // a screen of before goes: the new one starts with its own state
  await tester.pumpWidget(const SizedBox.shrink());
  await showScreen(tester, SettingsScreen(services: s, onLeave: () {}));
  if (open) await _openTab(tester, 'field');
  return (s, robot);
}

/// Opens the settings' tab [id] and lets the robot's answer come.
Future<void> _openTab(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(ValueKey('tab-$id')));
  await tester.pumpAndSettle();
}

final _tab = find.byKey(const ValueKey('tab-field'));

/// [key], also where the card's list has it out of view.
Finder _key(String key) => find.byKey(ValueKey(key), skipOffstage: false);

/// The words of the text [key], and their colour.
String? _text(WidgetTester tester, String key) => tester.widget<Text>(_key(key)).data;
Color? _color(WidgetTester tester, String key) => tester.widget<Text>(_key(key)).style?.color;

/// The button [key] can be pressed.
bool _enabled(WidgetTester tester, String key) {
  final widget = tester.widget(_key(key));
  return switch (widget) {
    ButtonStyleButton(:final onPressed) => onPressed != null,
    _ => throw StateError('$key is no button'),
  };
}

/// Taps [key] (scrolled into the card's view first, laid out there) and lets the answer come.
Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key));
  await tester.pump();
  await tester.tap(_key(key));
  await tester.pump();
}

/// Where [finder] is on the screen.
Rect _rect(WidgetTester tester, Finder finder) => tester.getRect(finder);

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));

  group('the robot says', () {
    test('the field view\'s settings: the sizes in use and which margin; none when absent or not '
        'whole', () {
      final at = DateTime.utc(2026, 12, 9);
      final view = FieldView.fromJson({
        't': 'field',
        'state': 'clear',
        'settings': {..._sizes, 'in_remote': true},
      }, at: at)!;
      final settings = view.settings!;
      expect(
        (settings.margin, settings.remoteMargin, settings.lateralMargin, settings.yawMargin),
        (0.07, 0.05, 0.06, 0.15),
      );
      expect(settings.inRemote, isTrue);
      expect([for (final name in FieldSize.names) settings[name]], [0.07, 0.05, 0.06, 0.15]);
      // over the wire, as the stream brings it
      final decoded = decodeField(
        encodeJson({
          't': 'field',
          'state': 'limited',
          'settings': {..._sizes, 'in_remote': false},
        }),
        at: at,
      )!;
      expect(decoded.settings!.inRemote, isFalse);

      // an older robot: none; not an object, a size missing or no number: none, the view stays
      FieldView? withSettings(Object? settings) =>
          FieldView.fromJson({'t': 'field', 'state': 'clear', 'settings': settings}, at: at);
      expect(FieldView.fromJson({'t': 'field', 'state': 'clear'}, at: at)!.settings, isNull);
      expect(withSettings('small')!.settings, isNull);
      expect(withSettings({..._sizes}..remove('yaw_margin'))!.settings, isNull);
      expect(withSettings({..._sizes, 'margin': '0.07'})!.settings, isNull);
      expect(withSettings({..._sizes, 'lateral_margin': null})!.settings, isNull);
      // which margin is in use, unsaid: the sizes alone
      final unsaid = withSettings({..._sizes, 'in_remote': 'yes'})!.settings!;
      expect((unsaid.margin, unsaid.inRemote), (0.07, null));

      // the answer's data: the four sizes, no in_remote
      final data = FieldSize.fromJson(_sizes)!;
      expect((data.lateralMargin, data.inRemote, data.saved), (0.06, null, null));
      expect(data.withInRemote(true).inRemote, isTrue);
      // saved or not, when it says; anything else is unsaid
      expect(FieldSize.fromJson({..._sizes, 'saved': true})!.saved, isTrue);
      final unsaved = FieldSize.fromJson({..._sizes, 'saved': false})!;
      expect((unsaved.saved, unsaved.withInRemote(true).saved), (false, false));
      expect(FieldSize.fromJson({..._sizes, 'saved': 'no'})!.saved, isNull);
    });

    test('field_size is the stack\'s, never a robot action', () {
      expect(stackCommands, contains('field_size'));
      final welcome = Welcome.fromJson({
        'commands': ['stand_up', 'field_size'],
      });
      expect(welcome.robotCommands, ['stand_up']);
      expect(welcome.has('field_size'), isTrue);
    });

    for (final v2 in [false, true]) {
      testWidgets('the answer\'s data reaches the caller (v${v2 ? 2 : 1})', (tester) async {
        final link = MemoryLink(
          tester,
          v2: v2,
          welcome: {
            'commands': ['estop', 'estop_release', 'set_mode', 'field_size'],
            'layers': ['lidar', 'field'],
          },
        );
        await link.up();
        final answered = link.client.command('field_size', {'lateral_margin': 0.04});
        final sent = link.sent.lastWhere((s) => s.message['t'] == 'cmd').message;
        expect(sent['name'], 'field_size');
        expect(sent['args'], {'lateral_margin': 0.04});
        link.answer(
          sent['id'] as int,
          ok: true,
          message: 'protective field size set',
          data: {..._sizes, 'lateral_margin': 0.04},
        );
        await link.heard();
        final result = await answered;
        expect((result.ok, result.message), (true, 'protective field size set'));
        expect(result.data, {..._sizes, 'lateral_margin': 0.04});
        expect(FieldSize.fromJson(result.data)!.lateralMargin, 0.04);
      });
    }
  });

  group('the steppers', () {
    test('1 cm and 1 degree from what is shown, onto whole steps, within the range', () {
      double step(String name, double value, {bool up = true}) =>
          FieldSizeControl.stepped(name, value, up: up);
      expect(step('margin', 0.07), 0.08);
      expect(step('margin', 0.07, up: false), 0.06);
      expect(step('lateral_margin', 0.06, up: false), 0.05);
      expect(step('remote_margin', 0.0, up: false), 0.0);
      expect(step('margin', 2.0), 2.0);
      expect(step('lateral_margin', 1.0), 1.0);
      expect(step('lateral_margin', 0.99), 1.0);
      // the turn in degrees, sent in radians: 0.15 rad is 8.6 degrees
      expect(step('yaw_margin', 0.15), closeTo(9 * math.pi / 180, 1e-12));
      expect(step('yaw_margin', 0.15, up: false), closeTo(8 * math.pi / 180, 1e-12));
      expect(step('yaw_margin', 9 * math.pi / 180), closeTo(10 * math.pi / 180, 1e-12));
      expect(step('yaw_margin', 1.0), 1.0);
      expect(step('yaw_margin', 0.0, up: false), 0.0);

      expect(FieldSizeControl.format('margin', 0.07), '0.07 m');
      expect(FieldSizeControl.format('lateral_margin', 1), '1.00 m');
      expect(FieldSizeControl.format('yaw_margin', 0.15), '8.6°');
      expect(FieldSizeControl.format('yaw_margin', 9 * math.pi / 180), '9°');

      // amber: metres below 0.05, never the turn
      expect(FieldSizeControl.low('lateral_margin', 0.04), isTrue);
      expect(FieldSizeControl.low('margin', 0.049), isTrue);
      expect(FieldSizeControl.low('remote_margin', 0.05), isFalse);
      expect(FieldSizeControl.low('yaw_margin', 0.01), isFalse);
    });
  });

  group('the settings\' Field tab', () {
    setUpAll(loadAppFonts);

    testWidgets('only when the robot takes field_size and offers the Field layer: after Patroli, '
        'as the other tabs', (tester) async {
      await _settings(tester, open: false);
      expect(_tab, findsOneWidget);
      final tile = tester.widget<TabTile>(_tab);
      expect((tile.label, tile.icon), ('Field', Icons.shield_rounded));
      final tabs = find.byType(TabTile).evaluate().map((e) => (e.widget.key! as ValueKey).value);
      expect(tabs, [
        'tab-control',
        'tab-display',
        'tab-patrol',
        'tab-field',
        'tab-system',
        'tab-about',
      ]);
      expect(
        _rect(tester, _tab).height,
        _rect(tester, find.byKey(const ValueKey('tab-patrol'))).height,
      );

      // no field_size, no Field layer, an older bridge, a v1 session: no tab, nothing asked
      for (final (offer, layers, sealed) in [
        (false, const ['lidar', 'map', 'field'], true),
        (true, const ['lidar', 'map'], true),
        (true, null, true),
        (true, const ['lidar', 'map', 'field'], false),
      ]) {
        final robot = _robot(offer: offer, layers: layers, sealed: sealed);
        await _settings(tester, robot: robot, open: false);
        expect(_tab, findsNothing, reason: '$offer $layers $sealed');
        expect(find.byType(TabTile), findsNWidgets(5));
        expect(robot.count('field_size'), 0);
      }

      // the robot no longer offers it while the tab shows: the first tab takes its place
      final (_, robot) = await _settings(tester);
      expect(find.text('Protective field size'), findsOneWidget);
      robot.offer(['set_mode']);
      robot.push();
      await tester.pumpAndSettle();
      expect(_tab, findsNothing);
      expect(find.text('Protective field size'), findsNothing);
      expect(
        find.descendant(of: find.byType(SettingsPage), matching: find.text('Control')),
        findsOneWidget,
      );
    });

    testWidgets('opening it reads the sizes with field_size {}, once; the note under the title', (
      tester,
    ) async {
      final (_, robot) = await _settings(tester);
      expect(robot.count('field_size'), 1);
      expect(robot.last('field_size'), isEmpty);
      expect(_text(tester, 'field-size-margin-now'), '0.07 m');
      expect(_text(tester, 'field-size-remote_margin-now'), '0.05 m');
      expect(_text(tester, 'field-size-lateral_margin-now'), '0.06 m');
      expect(_text(tester, 'field-size-yaw_margin-now'), '8.6°');
      final title = _rect(tester, find.text('Protective field size'));
      final note = _rect(tester, find.text('Saved on the robot'));
      expect(note.top, greaterThan(title.bottom));
      expect(note.bottom, lessThan(_rect(tester, _key('field-size-margin')).top));
      // the buttons at the card's end, a dialog's answers: Reset, then Terapkan
      final reset = _rect(tester, _key('field-size-reset'));
      final apply = _rect(tester, _key('field-size-apply'));
      expect(reset.top, greaterThan(_rect(tester, _key('field-size-yaw_margin')).bottom));
      expect(apply.left, greaterThan(reset.right));
      expect(find.text('Apply'), findsOneWidget);
      expect(find.text('Reset to profile'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(robot.count('field_size'), 1, reason: 'nothing but the read');

      // the tab opened again reads again
      await _openTab(tester, 'display');
      await _openTab(tester, 'field');
      expect(robot.count('field_size'), 2);
      expect(robot.last('field_size'), isEmpty);
    });

    testWidgets('Terapkan sends the changed sizes only, the turn in radians; off while nothing '
        'changed', (tester) async {
      final (_, robot) = await _settings(tester);
      expect(_enabled(tester, 'field-size-apply'), isFalse, reason: 'nothing changed');
      await _tap(tester, 'field-size-lateral_margin-down');
      await _tap(tester, 'field-size-lateral_margin-down');
      await _tap(tester, 'field-size-yaw_margin-up');
      // the size in use and the change
      expect(_text(tester, 'field-size-lateral_margin-now'), '0.06 m');
      expect(_text(tester, 'field-size-lateral_margin-edit'), '0.04 m');
      expect(_text(tester, 'field-size-yaw_margin-edit'), '9°');
      expect(_key('field-size-margin-edit'), findsNothing);
      expect(_enabled(tester, 'field-size-apply'), isTrue);
      expect(robot.count('field_size'), 1, reason: 'a step sends nothing');

      robot.answers['field_size'] = SiteRobot.ok('protective field size set', {
        ..._sizes,
        'lateral_margin': 0.04,
        'yaw_margin': 9 * math.pi / 180,
      });
      await _tap(tester, 'field-size-apply');
      final sent = robot.last('field_size')!;
      expect(sent.keys, unorderedEquals(['lateral_margin', 'yaw_margin']));
      expect(sent['lateral_margin'], 0.04);
      expect(sent['yaw_margin'], closeTo(9 * math.pi / 180, 1e-12));
      expect(_text(tester, 'field-size-lateral_margin-now'), '0.04 m');
      expect(_text(tester, 'field-size-yaw_margin-now'), '9°');
      expect(_key('field-size-lateral_margin-edit'), findsNothing);
      expect(_enabled(tester, 'field-size-apply'), isFalse);
    });

    testWidgets('a step back onto the size in use leaves no change; the steps stop at the range\'s '
        'ends', (tester) async {
      final (_, robot) = await _settings(tester);
      await _tap(tester, 'field-size-yaw_margin-up');
      expect(_text(tester, 'field-size-yaw_margin-edit'), '9°');
      await _tap(tester, 'field-size-yaw_margin-down');
      expect(_key('field-size-yaw_margin-edit'), findsNothing);
      expect(_enabled(tester, 'field-size-apply'), isFalse);
      // down to 0: the step down is off there
      for (var i = 0; i < 5; i++) {
        await _tap(tester, 'field-size-remote_margin-down');
      }
      expect(_text(tester, 'field-size-remote_margin-edit'), '0.00 m');
      expect(_enabled(tester, 'field-size-remote_margin-down'), isFalse);
      expect(_enabled(tester, 'field-size-remote_margin-up'), isTrue);
      // at the top of the range the step up is off
      robot.fieldView.value = _view({..._sizes, 'margin': 2.0, 'lateral_margin': 1.0});
      await tester.pump();
      expect(_enabled(tester, 'field-size-margin-up'), isFalse);
      expect(_enabled(tester, 'field-size-lateral_margin-up'), isFalse);
      expect(_enabled(tester, 'field-size-margin-down'), isTrue);
    });

    testWidgets('saved false: the sizes apply with a warning and the robot\'s message; saved true '
        'or unsaid: none', (tester) async {
      final (_, robot) = await _settings(tester);
      expect(_key('field-size-unsaved'), findsNothing);
      const why = 'protective field size set, not saved: tuning file is read-only';
      robot.answers['field_size'] = SiteRobot.ok(why, {
        ..._sizes,
        'lateral_margin': 0.05,
        'saved': false,
      });
      await _tap(tester, 'field-size-lateral_margin-down');
      await _tap(tester, 'field-size-apply');
      expect(robot.last('field_size'), {'lateral_margin': 0.05});
      expect(_key('field-size-unsaved'), findsOneWidget);
      expect(find.text('Applies now, NOT saved'), findsOneWidget);
      expect(_text(tester, 'field-size-unsaved-message'), why);
      // the sizes still come from the data
      expect(_text(tester, 'field-size-lateral_margin-now'), '0.05 m');
      expect(_key('field-size-refused'), findsNothing);
      // above the buttons, under the sizes
      expect(
        _rect(tester, _key('field-size-unsaved')).top,
        greaterThanOrEqualTo(_rect(tester, _key('field-size-yaw_margin')).bottom),
      );
      expect(
        _rect(tester, _key('field-size-unsaved')).bottom,
        lessThan(_rect(tester, _key('field-size-apply')).top),
      );

      // saved: the warning goes
      robot.answers['field_size'] = SiteRobot.ok('protective field size set and saved', {
        ..._sizes,
        'saved': true,
      });
      await _tap(tester, 'field-size-lateral_margin-up');
      await _tap(tester, 'field-size-apply');
      expect(_key('field-size-unsaved'), findsNothing);
      expect(_text(tester, 'field-size-lateral_margin-now'), '0.06 m');

      // unsaid (an older robot): none either
      robot.answers['field_size'] = SiteRobot.ok(why, {..._sizes, 'saved': false});
      await _tap(tester, 'field-size-margin-up');
      await _tap(tester, 'field-size-apply');
      expect(_key('field-size-unsaved'), findsOneWidget);
      robot.answers['field_size'] = SiteRobot.ok('protective field size set', _sizes);
      await _tap(tester, 'field-size-margin-up');
      await _tap(tester, 'field-size-apply');
      expect(_key('field-size-unsaved'), findsNothing);
    });

    testWidgets('Reset to profile asks first: cancel sends nothing, confirm sends {"reset": true} '
        'alone; the answer says the profile is back after a restart, the sizes stay', (
      tester,
    ) async {
      final (_, robot) = await _settings(tester);
      // not tied to what was read: on from the start, nothing differs
      expect(_enabled(tester, 'field-size-reset'), isTrue);
      await _tap(tester, 'field-size-reset');
      await tester.pumpAndSettle();
      expect(find.text('Reset to the robot profile?'), findsOneWidget);
      expect(find.byKey(const ValueKey('field-size-reset-confirm')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('confirm-cancel')));
      await tester.pumpAndSettle();
      expect(find.text('Reset to the robot profile?'), findsNothing);
      expect(robot.count('field_size'), 1, reason: 'cancelled: only the read');

      // a change waiting goes with the reset, the sizes in use stay until Dharma restarts
      await _tap(tester, 'field-size-margin-up');
      const done = "saved sizes removed: the robot profile's apply after Dharma restarts";
      robot.answers['field_size'] = SiteRobot.ok(done, _sizes);
      await _tap(tester, 'field-size-reset');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('field-size-reset-confirm')));
      await tester.pumpAndSettle();
      expect(robot.count('field_size'), 2);
      expect(robot.last('field_size'), {'reset': true});
      expect(_key('field-size-reset-note'), findsOneWidget);
      expect(find.text('Back to the robot profile after Dharma restarts'), findsOneWidget);
      expect(_text(tester, 'field-size-reset-note-message'), done);
      expect(_text(tester, 'field-size-margin-now'), '0.07 m');
      expect(_key('field-size-margin-edit'), findsNothing);
      expect(_enabled(tester, 'field-size-reset'), isTrue, reason: 'again, if asked');

      // an answer without data: the sizes in use stay as they were
      robot.answers['field_size'] = SiteRobot.ok(done);
      await _tap(tester, 'field-size-reset');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('field-size-reset-confirm')));
      await tester.pumpAndSettle();
      expect(_text(tester, 'field-size-lateral_margin-now'), '0.06 m');
      expect(_key('field-size-reset-note'), findsOneWidget);

      // a change applied after it: the note goes
      await _tap(tester, 'field-size-margin-up');
      robot.answers['field_size'] = SiteRobot.ok('protective field size set and saved', {
        ..._sizes,
        'margin': 0.08,
        'saved': true,
      });
      await _tap(tester, 'field-size-apply');
      expect(_key('field-size-reset-note'), findsNothing);
    });

    testWidgets('a refused Reset to profile shows word for word, no note', (tester) async {
      final (_, robot) = await _settings(tester);
      const why = 'cannot remove the saved sizes: permission denied';
      robot.answers['field_size'] = SiteRobot.refused(why);
      await _tap(tester, 'field-size-reset');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('field-size-reset-confirm')));
      await tester.pumpAndSettle();
      expect(robot.last('field_size'), {'reset': true});
      expect(find.text(why), findsOneWidget);
      expect(_key('field-size-refused'), findsOneWidget);
      expect(_key('field-size-reset-note'), findsNothing);
      expect(_text(tester, 'field-size-margin-now'), '0.07 m');
    });

    testWidgets('a refusal shows word for word; the buttons and the steps are off while the robot '
        'is asked', (tester) async {
      final (_, robot) = await _settings(tester);
      await _tap(tester, 'field-size-margin-up');
      final held = robot.hold('field_size');
      await _tap(tester, 'field-size-apply');
      expect(robot.last('field_size'), {'margin': 0.08});
      // the hint the path controller's switch shows while it asks
      expect(find.text('Asking the robot…'), findsOneWidget);
      expect(tr('en', 'field_size_asking'), tr('en', 'path_controller_asking'));
      expect(tr('id', 'field_size_asking'), tr('id', 'path_controller_asking'));
      for (final key in [
        'field-size-apply',
        'field-size-reset',
        'field-size-margin-up',
        'field-size-lateral_margin-down',
      ]) {
        expect(_enabled(tester, key), isFalse, reason: key);
      }
      // a refusal the app has words of its own for still reads as the robot said it, beside the
      // buttons where the hint was
      const why = 'a dock patrol is running: nav_stop ends it';
      held.complete(SiteRobot.refused(why));
      await tester.pump();
      expect(find.text(why), findsOneWidget);
      expect(_key('field-size-refused'), findsOneWidget);
      expect(find.text('Asking the robot…'), findsNothing);
      expect(_text(tester, 'field-size-margin-now'), '0.07 m');
      expect(_key('field-size-margin-edit'), findsNothing);

      // out of range, the robot's words again; a command that goes clears them
      robot.answers['field_size'] = SiteRobot.refused('margin 2.5 out of range [0, 2]');
      await _tap(tester, 'field-size-margin-up');
      await _tap(tester, 'field-size-apply');
      expect(find.text('margin 2.5 out of range [0, 2]'), findsOneWidget);
      expect(find.text(why), findsNothing);
      robot.answers['field_size'] = SiteRobot.ok('protective field size set', _sizes);
      await _tap(tester, 'field-size-margin-up');
      await _tap(tester, 'field-size-apply');
      expect(_key('field-size-refused'), findsNothing);

      // the read refused: no sizes, no steps, the robot's words
      robot.answers['field_size'] = SiteRobot.refused('the field is not running');
      await _settings(tester, robot: robot);
      expect(find.text('the field is not running'), findsOneWidget);
      expect(_text(tester, 'field-size-margin-now'), '–');
      expect(_enabled(tester, 'field-size-margin-up'), isFalse);
      expect(_enabled(tester, 'field-size-reset'), isTrue, reason: 'not tied to the sizes');
    });

    testWidgets('it shows what the robot says, never what was sent: the answer\'s data, then the '
        'field view\'s settings', (tester) async {
      final (_, robot) = await _settings(tester);
      // the robot kept 0.07: 0.07 it is
      await _tap(tester, 'field-size-margin-up');
      await _tap(tester, 'field-size-apply');
      expect(robot.last('field_size'), {'margin': 0.08});
      expect(_text(tester, 'field-size-margin-now'), '0.07 m');
      expect(_key('field-size-margin-edit'), findsNothing);

      // an answer without data: the sizes in use stay, the change goes
      robot.answers['field_size'] = SiteRobot.ok('protective field size set');
      await _tap(tester, 'field-size-lateral_margin-up');
      await _tap(tester, 'field-size-apply');
      expect(robot.last('field_size'), {'lateral_margin': 0.07});
      expect(_text(tester, 'field-size-lateral_margin-now'), '0.06 m');
      expect(_key('field-size-lateral_margin-edit'), findsNothing);

      // the field view says what is in use: also a change from elsewhere
      robot.fieldView.value = _view({..._sizes, 'margin': 0.1, 'yaw_margin': 0.2});
      await tester.pump();
      expect(_text(tester, 'field-size-margin-now'), '0.10 m');
      expect(_text(tester, 'field-size-yaw_margin-now'), '11.5°');
    });

    testWidgets('metre sizes below 0.05 m are amber, in use and changed, with the hint', (
      tester,
    ) async {
      final (_, robot) = await _settings(tester);
      expect(_key('field-size-low'), findsNothing);
      expect(_color(tester, 'field-size-remote_margin-now'), Palette.text, reason: '0.05');

      robot.fieldView.value = _view({
        'margin': 0.05,
        'remote_margin': 0.049,
        'lateral_margin': 0.0,
        'yaw_margin': 0.01,
      });
      await tester.pump();
      expect(_color(tester, 'field-size-margin-now'), Palette.text);
      expect(_color(tester, 'field-size-remote_margin-now'), Palette.caution);
      expect(_color(tester, 'field-size-lateral_margin-now'), Palette.caution);
      expect(_color(tester, 'field-size-yaw_margin-now'), Palette.text);
      expect(_key('field-size-low'), findsOneWidget);
      expect(
        _text(tester, 'field-size-low'),
        "Amber: under 0.05 m, where the scan ignores the robot's own legs beside the body.",
      );

      // a change below 0.05 is amber too, one at 0.05 is not
      await _tap(tester, 'field-size-margin-down');
      expect(_text(tester, 'field-size-margin-edit'), '0.04 m');
      expect(_color(tester, 'field-size-margin-edit'), Palette.caution);
      for (var i = 0; i < 5; i++) {
        await _tap(tester, 'field-size-lateral_margin-up');
      }
      expect(_text(tester, 'field-size-lateral_margin-edit'), '0.05 m');
      expect(_color(tester, 'field-size-lateral_margin-edit'), Palette.auto);
    });

    testWidgets('the front gap in use: in_remote when the field view says it, else the robot\'s '
        'mode', (tester) async {
      final (_, robot) = await _settings(tester);
      // REMOTE (the state), and the answer does not say
      expect(_key('field-size-remote_margin-in-use'), findsOneWidget);
      expect(_key('field-size-margin-in-use'), findsNothing);
      expect(find.text('IN USE'), findsOneWidget);
      robot.push({'mode': 'auto'});
      await tester.pump();
      expect(_key('field-size-margin-in-use'), findsOneWidget);
      expect(_key('field-size-remote_margin-in-use'), findsNothing);

      // the view says REMOTE: it counts over the state, also after an answer
      robot.fieldView.value = _view({..._sizes, 'in_remote': true});
      await tester.pump();
      expect(_key('field-size-remote_margin-in-use'), findsOneWidget);
      expect(_key('field-size-margin-in-use'), findsNothing);
      await _tap(tester, 'field-size-margin-up');
      await _tap(tester, 'field-size-apply');
      expect(_key('field-size-remote_margin-in-use'), findsOneWidget);
      robot.fieldView.value = _view({..._sizes, 'in_remote': false});
      await tester.pump();
      expect(_key('field-size-margin-in-use'), findsOneWidget);
      expect(_key('field-size-remote_margin-in-use'), findsNothing);
    });

    testWidgets('an answer after the tab closed changes nothing', (tester) async {
      final robot = _robot();
      final held = robot.hold('field_size');
      await _settings(tester, robot: robot);
      await _openTab(tester, 'display');
      held.complete(SiteRobot.refused('late'));
      await tester.pumpAndSettle();
      expect(find.text('late'), findsNothing);
      expect(tester.takeException(), isNull);
      await _openTab(tester, 'field');
      expect(_text(tester, 'field-size-margin-now'), '0.07 m');
    });
  });

  group('the drive screen', () {
    setUpAll(loadAppFonts);

    testWidgets('no control of the field\'s size and no panel any more', (tester) async {
      screenAt(tester, const Size(1506, 846));
      final robot = _robot();
      final s = await servicesFor(tester, robot, prefs: {'language': 'en', 'main_view': 'camera'});
      await showScreen(tester, DriveScreen(services: s));
      expect(find.byKey(const ValueKey('layer-field')), findsOneWidget);
      for (final key in ['field-size-open', 'field-size-panel']) {
        expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
      }
      expect(find.byIcon(Icons.tune_rounded), findsNothing);
      expect(robot.count('field_size'), 0);
      // the toggles as wide as the small view above them
      final field = _rect(tester, find.byKey(const ValueKey('layer-field')));
      final first = _rect(tester, find.byKey(const ValueKey('layer-map')));
      expect(field.right - first.left, lessThanOrEqualTo((1506 / 2 * 0.27).clamp(168.0, 250.0)));
      // Back asks to leave, as it always did
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byKey(const ValueKey('drive-confirm')), findsOneWidget);
    });
  });

  group('nothing overflows', () {
    setUpAll(loadAppFonts);

    for (final (name, size) in const [('753x423', Size(1506, 846)), ('667x375', Size(1334, 750))]) {
      for (final language in const ['en', 'id']) {
        for (final controller in const ['phone', 'retroid', 'g12']) {
          testWidgets('at $name in $language with the $controller controls: the settings with the '
              'Field tab open', (tester) async {
            final semantics = tester.ensureSemantics();
            final (s, robot) = await _settings(
              tester,
              size: size,
              prefs: {'language': language, 'controller': controller},
            );
            expect(tester.takeException(), isNull);
            expect(find.text(s.t('field_size')), findsOneWidget);
            expect(find.text(s.t('field_size_saved')), findsOneWidget);
            final screen = Offset.zero & (size / 2);
            // every tab a finger high at least, leaving the robot in view
            for (final tile in find.byType(TabTile).evaluate()) {
              expect(
                tester.getSize(find.byWidget(tile.widget)).height,
                greaterThanOrEqualTo(Hit.min),
              );
            }
            final leave = _rect(tester, find.byKey(const ValueKey('settings-leave')));
            expect(screen.intersect(leave), leave);

            // the longest it gets: amber with its hint, changes, the robot asked
            robot.fieldView.value = _view({..._sizes, 'lateral_margin': 0.04, 'in_remote': true});
            await tester.pump();
            await _tap(tester, 'field-size-yaw_margin-up');
            await _tap(tester, 'field-size-lateral_margin-down');
            expect(_key('field-size-low'), findsOneWidget);
            expect(tester.takeException(), isNull);
            // the steps a glove's square, Reset and Terapkan a glove high
            for (final name in FieldSize.names) {
              for (final way in ['up', 'down']) {
                final step = _rect(tester, _key('field-size-$name-$way'));
                expect(step.width, greaterThanOrEqualTo(Hit.glove), reason: '$name $way');
                expect(step.height, greaterThanOrEqualTo(Hit.glove), reason: '$name $way');
              }
            }
            for (final key in ['field-size-apply', 'field-size-reset']) {
              expect(_rect(tester, _key(key)).height, greaterThanOrEqualTo(Hit.glove), reason: key);
            }
            await expectLater(tester, meetsGuideline(const TapTargets()));

            // applied but not saved: the warning with the robot's message
            robot.answers['field_size'] = SiteRobot.ok(
              'protective field size set, not saved: [Errno 30] Read-only file system: '
              "'/home/dharma/.dharma/tuning.yaml'",
              {..._sizes, 'lateral_margin': 0.04, 'saved': false},
            );
            await _tap(tester, 'field-size-apply');
            expect(_key('field-size-unsaved'), findsOneWidget);
            expect(tester.takeException(), isNull);
            await expectLater(tester, meetsGuideline(const TapTargets()));

            // Reset to profile: the question, then the note after a restart
            robot.answers['field_size'] = SiteRobot.ok(
              "saved sizes removed: the robot profile's apply after Dharma restarts",
              _sizes,
            );
            await _tap(tester, 'field-size-reset');
            await tester.pumpAndSettle();
            expect(find.text(s.t('field_size_reset_title')), findsOneWidget);
            expect(tester.takeException(), isNull);
            await expectLater(tester, meetsGuideline(const TapTargets()));
            await tester.tap(find.byKey(const ValueKey('field-size-reset-confirm')));
            await tester.pumpAndSettle();
            expect(_key('field-size-reset-note'), findsOneWidget);
            expect(tester.takeException(), isNull);
            await expectLater(tester, meetsGuideline(const TapTargets()));

            // the robot asked, then its refusal beside the buttons
            await _tap(tester, 'field-size-yaw_margin-up');
            final held = robot.hold('field_size');
            await _tap(tester, 'field-size-apply');
            expect(find.text(s.t('field_size_asking')), findsOneWidget);
            expect(tester.takeException(), isNull);
            held.complete(SiteRobot.refused('a dock patrol is running: nav_stop ends it'));
            await tester.pump();
            expect(_key('field-size-refused'), findsOneWidget);
            expect(tester.takeException(), isNull);
            await expectLater(tester, meetsGuideline(const TapTargets()));
            semantics.dispose();
          });
        }
      }
    }
  });

  test('its words in both languages, the brief\'s in Indonesian', () {
    bool ours(String key) => key.startsWith('field_size') || key == 'section_field';
    final en = stringsEn.keys.where(ours).toSet();
    expect(en, hasLength(16));
    expect(stringsId.keys.where(ours).toSet(), en);
    expect(tr('id', 'field_size'), 'Ukuran field pengaman');
    expect(tr('en', 'field_size'), 'Protective field size');
    expect(tr('id', 'section_field'), 'Field');
    expect(tr('id', 'field_size_apply'), 'Terapkan');
    expect(tr('id', 'field_size_reset'), 'Reset ke profil');
    expect(tr('en', 'field_size_reset'), 'Reset to profile');
    expect(tr('id', 'field_size_saved'), 'Tersimpan di robot');
    expect(tr('en', 'field_size_saved'), 'Saved on the robot');
    expect(tr('id', 'field_size_unsaved'), 'Berlaku sekarang, TIDAK tersimpan');
    expect(tr('en', 'field_size_unsaved'), 'Applies now, NOT saved');
    expect(tr('id', 'field_size_reset_note'), 'Kembali ke profil robot setelah Dharma restart');
    expect(tr('en', 'field_size_reset_note'), 'Back to the robot profile after Dharma restarts');
  });
}
