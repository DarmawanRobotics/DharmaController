/// The protective field's size from the app (docs/briefs/field-size.md): the field view's
/// `settings`, the command `field_size` and its answer's data, and the panel beside the map that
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
import 'package:flutter_teleop/screens/drive/field_size_control.dart';
import 'package:flutter_teleop/screens/drive/widgets/info_strip.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/map/map_painter.dart';
import 'package:flutter_teleop/widgets/touch_stick.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_link.dart';
import 'support/screens.dart';
import 'support/site_robot.dart';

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

/// The drive screen at [size] (physical pixels, two to a dp) in English with the map as the big
/// view (unless [prefs] say), connected to an S10 that offers [layers] (null: an older bridge)
/// and the stack's commands, `field_size` among them unless [offer] is false; in a sealed
/// session unless [sealed] is false. `field_size` answers with the S10's sizes.
Future<(Services, SiteRobot)> _drive(
  WidgetTester tester, {
  List<String>? layers = const ['lidar', 'map', 'field'],
  bool offer = true,
  bool sealed = true,
  Size size = const Size(1920, 1200),
  Map<String, Object> prefs = const {},
}) async {
  screenAt(tester, size);
  final robot = sealed ? _Robot() : SiteRobot();
  addTearDown(robot.dispose);
  connect(robot, {
    ...s10Welcome(
      commands: [
        for (final command in stackCommands)
          if (offer || command != 'field_size') command,
      ],
    ),
    'layers': ?layers,
  });
  robot.push(_state);
  robot.answers['field_size'] = SiteRobot.ok('protective field size set', _sizes);
  final s = await servicesFor(
    tester,
    robot,
    prefs: {'language': 'en', 'main_view': 'map', ...prefs},
  );
  // a screen of before goes: the new one starts with its own controller
  await tester.pumpWidget(const SizedBox.shrink());
  await showScreen(tester, DriveScreen(services: s));
  return (s, robot);
}

final _open = find.byKey(const ValueKey('field-size-open'));
final _panel = find.byKey(const ValueKey('field-size-panel'));

/// [key], also where the panel's list has it out of view.
Finder _key(String key) => find.byKey(ValueKey(key), skipOffstage: false);

/// The words of the text [key], and their colour.
String? _text(WidgetTester tester, String key) => tester.widget<Text>(_key(key)).data;
Color? _color(WidgetTester tester, String key) => tester.widget<Text>(_key(key)).style?.color;

/// The button [key] can be pressed.
bool _enabled(WidgetTester tester, String key) {
  final widget = tester.widget(_key(key));
  return switch (widget) {
    ButtonStyleButton(:final onPressed) => onPressed != null,
    IconButton(:final onPressed) => onPressed != null,
    InkWell(:final onTap) => onTap != null,
    _ => throw StateError('$key is no button'),
  };
}

/// Taps [key] (scrolled into the panel's view first) and lets the answer come.
Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key));
  await tester.tap(_key(key));
  await tester.pump();
}

/// Opens the panel and lets the robot's answer to the read come.
Future<void> _openPanel(WidgetTester tester) async {
  await tester.tap(_open);
  await tester.pump();
  expect(_panel, findsOneWidget);
}

/// The painter of the map on the screen.
MapPainter _mapPainter(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((paint) => paint.painter)
    .whereType<MapPainter>()
    .first;

/// Where [element] is on the screen.
Rect _rectOf(Element element) {
  final box = element.renderObject! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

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
      expect((data.lateralMargin, data.inRemote), (0.06, null));
      expect(data.withInRemote(true).inRemote, isTrue);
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

  group('the drive screen', () {
    setUpAll(loadAppFonts);

    testWidgets('the control beside the Field toggle: only when the robot takes field_size and '
        'offers the Field layer', (tester) async {
      await _drive(tester);
      expect(_open, findsOneWidget);
      final field = tester.getRect(find.byKey(const ValueKey('layer-field')));
      final control = tester.getRect(_open);
      expect(control.left, greaterThan(field.right));
      expect((control.top, control.height), (field.top, field.height));

      // no field_size, no Field layer, an older bridge, a v1 session: nothing changes
      for (final (offer, layers, sealed) in [
        (false, const ['lidar', 'map', 'field'], true),
        (true, const ['lidar', 'map'], true),
        (true, null, true),
        (true, const ['lidar', 'map', 'field'], false),
      ]) {
        await _drive(tester, offer: offer, layers: layers, sealed: sealed);
        expect(_open, findsNothing, reason: '$offer $layers $sealed');
        expect(_panel, findsNothing);
      }
    });

    testWidgets('opening it reads the sizes with field_size {}; no page, so the field stream '
        'stays on, switched on if it was off', (tester) async {
      final (s, robot) = await _drive(tester);
      await tester.tap(find.byKey(const ValueKey('layer-field')));
      await tester.pump();
      expect(robot.fieldEnabled, isFalse);

      await _openPanel(tester);
      expect(robot.count('field_size'), 1);
      expect(robot.last('field_size'), isEmpty);
      expect(_text(tester, 'field-size-margin-now'), '0.07 m');
      expect(_text(tester, 'field-size-remote_margin-now'), '0.05 m');
      expect(_text(tester, 'field-size-lateral_margin-now'), '0.06 m');
      expect(_text(tester, 'field-size-yaw_margin-now'), '8.6°');
      expect(find.text('Applies until the app is closed'), findsOneWidget);
      expect(s.settings.layerOn(s.settings.robot.id, 'field'), isTrue);
      expect((robot.lidarEnabled, robot.mapEnabled, robot.fieldEnabled), (true, true, true));
      await tester.pump(const Duration(seconds: 3));
      expect((robot.lidarEnabled, robot.mapEnabled, robot.fieldEnabled), (true, true, true));
      // the map gets the field view, whose zones show the change
      final view = _view(_sizes);
      robot.fieldView.value = view;
      await tester.pump();
      expect(_mapPainter(tester).field, same(view));
      // nothing went but the read
      expect(robot.count('field_size'), 1);
    });

    testWidgets('Terapkan sends the changed sizes only, the turn in radians; the panel then shows '
        'what the robot says, never what was sent', (tester) async {
      final (_, robot) = await _drive(tester);
      await _openPanel(tester);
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
      // the answer's data until the view says them
      expect(_text(tester, 'field-size-lateral_margin-now'), '0.04 m');
      expect(_text(tester, 'field-size-yaw_margin-now'), '9°');
      expect(_key('field-size-lateral_margin-edit'), findsNothing);
      expect(_enabled(tester, 'field-size-apply'), isFalse);

      // the robot uses 0.06 after all: 0.06 it is
      robot.fieldView.value = _view({..._sizes, 'yaw_margin': 9 * math.pi / 180});
      await tester.pump();
      expect(_text(tester, 'field-size-lateral_margin-now'), '0.06 m');

      // an answer without data: the sizes in use stay, the change goes
      robot.answers['field_size'] = SiteRobot.ok('protective field size set');
      await _tap(tester, 'field-size-margin-up');
      expect(_text(tester, 'field-size-margin-edit'), '0.08 m');
      await _tap(tester, 'field-size-apply');
      expect(robot.last('field_size'), {'margin': 0.08});
      expect(_text(tester, 'field-size-margin-now'), '0.07 m');
      expect(_key('field-size-margin-edit'), findsNothing);
    });

    testWidgets('a step back onto the size in use leaves no change', (tester) async {
      await _drive(tester);
      await _openPanel(tester);
      await _tap(tester, 'field-size-yaw_margin-up');
      expect(_text(tester, 'field-size-yaw_margin-edit'), '9°');
      await _tap(tester, 'field-size-yaw_margin-down');
      expect(_key('field-size-yaw_margin-edit'), findsNothing);
      expect(_enabled(tester, 'field-size-apply'), isFalse);
      // at the range's end the step is off
      await _tap(tester, 'field-size-remote_margin-down');
      for (var i = 0; i < 4; i++) {
        await _tap(tester, 'field-size-remote_margin-down');
      }
      expect(_text(tester, 'field-size-remote_margin-edit'), '0.00 m');
      expect(_enabled(tester, 'field-size-remote_margin-down'), isFalse);
      expect(_enabled(tester, 'field-size-remote_margin-up'), isTrue);
    });

    testWidgets('Reset sends the sizes read when the panel opened that differ from those in use; '
        'a field view there first is what was read', (tester) async {
      final (_, robot) = await _drive(tester);
      await _openPanel(tester);
      expect(_enabled(tester, 'field-size-reset'), isFalse, reason: 'nothing differs');
      // another handheld, or a change from here: the view says what is in use now
      robot.fieldView.value = _view({..._sizes, 'lateral_margin': 0.03, 'yaw_margin': 0.3});
      await tester.pump();
      expect(_enabled(tester, 'field-size-reset'), isTrue);
      await _tap(tester, 'field-size-reset');
      expect(robot.last('field_size'), {'lateral_margin': 0.06, 'yaw_margin': 0.15});

      // closed and opened again with a view here: the view is what was read, not the answer
      await _tap(tester, 'field-size-close');
      robot.fieldView.value = _view({..._sizes, 'margin': 0.1});
      await tester.pump();
      await _openPanel(tester);
      expect(_text(tester, 'field-size-margin-now'), '0.07 m', reason: 'the answer came after');
      await _tap(tester, 'field-size-reset');
      expect(robot.last('field_size'), {'margin': 0.1});
    });

    testWidgets('a refusal shows word for word; Terapkan and the steps are off while the robot is '
        'asked', (tester) async {
      final (_, robot) = await _drive(tester);
      await _openPanel(tester);
      await _tap(tester, 'field-size-margin-up');
      final held = robot.hold('field_size');
      await _tap(tester, 'field-size-apply');
      expect(robot.last('field_size'), {'margin': 0.08});
      expect(find.text('Asking the robot…'), findsOneWidget);
      for (final key in [
        'field-size-apply',
        'field-size-reset',
        'field-size-margin-up',
        'field-size-lateral_margin-down',
      ]) {
        expect(_enabled(tester, key), isFalse, reason: key);
      }
      // a refusal the app has words of its own for still reads as the robot said it
      const why = 'a dock patrol is running: nav_stop ends it';
      held.complete(SiteRobot.refused(why));
      await tester.pump();
      expect(find.text(why), findsOneWidget);
      expect(find.byKey(const ValueKey('field-size-refused')), findsOneWidget);
      expect(_text(tester, 'field-size-margin-now'), '0.07 m');
      expect(_key('field-size-margin-edit'), findsNothing);

      // out of range, the robot's words again; a command that goes clears it
      robot.answers['field_size'] = SiteRobot.refused('margin 2.5 out of range [0, 2]');
      await _tap(tester, 'field-size-margin-up');
      await _tap(tester, 'field-size-apply');
      expect(find.text('margin 2.5 out of range [0, 2]'), findsOneWidget);
      robot.answers['field_size'] = SiteRobot.ok('protective field size set', _sizes);
      await _tap(tester, 'field-size-margin-up');
      await _tap(tester, 'field-size-apply');
      expect(find.byKey(const ValueKey('field-size-refused')), findsNothing);
    });

    testWidgets('metre sizes below 0.05 m are amber, in use and changed; in_remote marks the '
        'margin in use', (tester) async {
      final (_, robot) = await _drive(tester);
      await _openPanel(tester);
      expect(find.byKey(const ValueKey('field-size-low')), findsNothing);
      expect(_key('field-size-margin-in-use'), findsNothing, reason: 'the answer does not say');
      expect(_color(tester, 'field-size-remote_margin-now'), Palette.text, reason: '0.05');

      robot.fieldView.value = _view({
        'margin': 0.05,
        'remote_margin': 0.049,
        'lateral_margin': 0.0,
        'yaw_margin': 0.01,
        'in_remote': true,
      });
      await tester.pump();
      expect(_color(tester, 'field-size-margin-now'), Palette.text);
      expect(_color(tester, 'field-size-remote_margin-now'), Palette.caution);
      expect(_color(tester, 'field-size-lateral_margin-now'), Palette.caution);
      expect(_color(tester, 'field-size-yaw_margin-now'), Palette.text);
      expect(find.byKey(const ValueKey('field-size-low')), findsOneWidget);
      expect(_key('field-size-remote_margin-in-use'), findsOneWidget);
      expect(_key('field-size-margin-in-use'), findsNothing);

      // a change below 0.05 is amber too, one above it is not
      await _tap(tester, 'field-size-margin-down');
      expect(_text(tester, 'field-size-margin-edit'), '0.04 m');
      expect(_color(tester, 'field-size-margin-edit'), Palette.caution);
      await _tap(tester, 'field-size-lateral_margin-up');
      await _tap(tester, 'field-size-lateral_margin-up');
      await _tap(tester, 'field-size-lateral_margin-up');
      await _tap(tester, 'field-size-lateral_margin-up');
      await _tap(tester, 'field-size-lateral_margin-up');
      expect(_text(tester, 'field-size-lateral_margin-edit'), '0.05 m');
      expect(_color(tester, 'field-size-lateral_margin-edit'), Palette.auto);

      // in AUTO: the margin of AUTO
      robot.fieldView.value = _view({..._sizes, 'in_remote': false});
      await tester.pump();
      expect(_key('field-size-margin-in-use'), findsOneWidget);
      expect(_key('field-size-remote_margin-in-use'), findsNothing);
    });

    testWidgets('it closes with its button and with Back; Back then leaves as before', (
      tester,
    ) async {
      await _drive(tester);
      await _openPanel(tester);
      await _tap(tester, 'field-size-close');
      expect(_panel, findsNothing);

      await _openPanel(tester);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(_panel, findsNothing);
      expect(find.byKey(const ValueKey('drive-confirm')), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byKey(const ValueKey('drive-confirm')), findsOneWidget);
    });

    testWidgets('while it is open the map is the big view, its robot clear of the panel; the '
        'camera comes back after', (tester) async {
      final (s, _) = await _drive(tester, prefs: {'main_view': 'camera'});
      expect(_mapPainter(tester).compact, isTrue);
      await _openPanel(tester);
      final painter = _mapPainter(tester);
      expect(painter.compact, isFalse);
      expect(painter.area.left, greaterThan(tester.getRect(_panel).right));
      expect(s.settings.mainView, 'camera', reason: 'the setting stays');
      await _tap(tester, 'field-size-close');
      expect(_mapPainter(tester).compact, isTrue);
    });

    testWidgets('a drawer opening closes it', (tester) async {
      await _drive(tester);
      await _openPanel(tester);
      await tester.tap(find.byKey(const ValueKey('rail-gaits')));
      await tester.pump();
      expect(_panel, findsNothing);
    });

    for (final (name, size) in const [('753x423', Size(1506, 846)), ('667x375', Size(1334, 750))]) {
      for (final language in const ['en', 'id']) {
        for (final controller in const ['phone', 'retroid', 'g12']) {
          testWidgets('at $name in $language with the $controller controls: the control and the '
              'panel fit, clear of the sticks', (tester) async {
            final (_, robot) = await _drive(
              tester,
              size: size,
              prefs: {'language': language, 'controller': controller},
            );
            expect(tester.takeException(), isNull);
            final screen = Offset.zero & (size / 2);
            final control = tester.getRect(_open);
            expect(screen.intersect(control), control);
            expect(control.width, greaterThanOrEqualTo(40));
            expect(control.height, greaterThanOrEqualTo(40));
            List<Rect> others() => [
              ...find.byType(TouchStick).evaluate(),
              ...find.byType(InfoStrip).evaluate(),
            ].map(_rectOf).toList();
            for (final other in others()) {
              expect(other.overlaps(control), isFalse, reason: '$other');
            }

            await _openPanel(tester);
            robot.fieldView.value = _view({..._sizes, 'lateral_margin': 0.04, 'in_remote': true});
            await tester.pump();
            await _tap(tester, 'field-size-yaw_margin-up');
            expect(tester.takeException(), isNull);
            final panel = tester.getRect(_panel);
            expect(screen.intersect(panel), panel);
            for (final stick in find.byType(TouchStick).evaluate().map(_rectOf)) {
              expect(stick.overlaps(panel), isFalse, reason: '$stick');
            }
            // the steps a glove wide, Terapkan and Reset a finger high
            for (final name in FieldSize.names) {
              for (final way in ['up', 'down']) {
                final step = tester.getRect(_key('field-size-$name-$way'));
                expect(step.width, greaterThanOrEqualTo(Hit.glove), reason: '$name $way');
                expect(step.height, greaterThanOrEqualTo(Hit.glove), reason: '$name $way');
              }
            }
            for (final key in ['field-size-apply', 'field-size-reset', 'field-size-close']) {
              expect(tester.getRect(_key(key)).height, greaterThanOrEqualTo(Hit.min), reason: key);
            }
            // the map's robot beside it
            expect(_mapPainter(tester).area.left, greaterThan(panel.right));
            expect(
              find.text(tr(language, 'field_size_session')),
              findsOneWidget,
              reason: 'the session note',
            );

            await _tap(tester, 'field-size-close');
            expect(tester.takeException(), isNull);
          });
        }
      }
    }
  });

  test('its words in both languages, the brief\'s in Indonesian', () {
    bool ours(String key) => key.startsWith('field_size');
    final en = stringsEn.keys.where(ours).toSet();
    expect(en, hasLength(12));
    expect(stringsId.keys.where(ours).toSet(), en);
    expect(tr('id', 'field_size_apply'), 'Terapkan');
    expect(tr('id', 'field_size_reset'), 'Reset');
    expect(tr('id', 'field_size_session'), 'Berlaku sampai aplikasi ditutup');
    expect(tr('en', 'field_size_session'), 'Applies until the app is closed');
  });

  testWidgets('a held answer after the panel closed changes nothing', (tester) async {
    final (_, robot) = await _drive(tester);
    final held = robot.hold('field_size');
    await tester.tap(_open);
    await tester.pump();
    await _tap(tester, 'field-size-close');
    held.complete(SiteRobot.refused('late'));
    await tester.pump();
    await _openPanel(tester);
    expect(find.text('late'), findsNothing);
  });
}
