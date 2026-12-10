/// Tags in view and localizing from a tag (docs/briefs/tag-record.md, Dharma #87): the session
/// keeps the last `tags`, `tags_seen` by name on the drive screen with "Lokalisasi tag", and the
/// tag localization mode, Manual or Auto, in the patrol settings.
library;

import 'dart:io';

import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/settings/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_link.dart';
import 'support/screens.dart';
import 'support/site_robot.dart';

const _lobby = <String, Object?>{
  'name': 'Pintu lobby',
  'frame': 'tag36h11:5',
  'id': 5,
  'family': 'tag36h11',
  'size': 0.162,
  'role': '',
  'surveyed': true,
  'x': 3.214,
  'y': -1.07,
  'yaw': 1.571,
};

const _welcome = <String, Object?>{
  'commands': ['estop', 'estop_release', 'set_mode', 'localize', 'tag_localization'],
};

const _noTag = 'no usable tag: none of [Pintu lobby] in view';

final _chip = find.byKey(const ValueKey('tags-seen'));
final _localize = find.byKey(const ValueKey('tags-seen-localize'));
final _mode = find.byKey(const ValueKey('tag-mode'));

/// [screen], new: none of the screen shown before it stays.
Future<void> _show(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(const SizedBox());
  await showScreen(tester, screen);
}

/// The drive screen of a robot that sees [seen], in [language] with the [controller] controls.
Future<SiteRobot> _drive(
  WidgetTester tester, {
  List<String> seen = const ['Pintu lobby'],
  Map<String, Object?> welcome = _welcome,
  String language = 'id',
  String controller = 'g12',
}) async {
  final robot = SiteRobot();
  addTearDown(robot.dispose);
  connect(robot, welcome);
  robot.push({
    'mode': 'auto',
    'localization': 'tag:tag36h11:5',
    'tags': const [_lobby],
    'tags_seen': seen,
  });
  final s = await servicesFor(
    tester,
    robot,
    prefs: {'language': language, 'controller': controller, 'main_view': 'map'},
  );
  await _show(tester, DriveScreen(services: s));
  return robot;
}

/// The patrol settings of a robot that keeps the tag localization mode [mode].
Future<SiteRobot> _settings(
  WidgetTester tester, {
  String mode = 'manual',
  String language = 'id',
  String controller = 'g12',
}) async {
  final robot = SiteRobot();
  addTearDown(robot.dispose);
  connect(robot, _welcome);
  robot.answers['tag_localization'] = SiteRobot.ok('', {'mode': mode});
  robot.push(const {'nav': 'NAV_INACTIVE'});
  final s = await servicesFor(
    tester,
    robot,
    prefs: {'language': language, 'controller': controller},
  );
  await _show(tester, SettingsScreen(services: s, onLeave: () {}));
  await tester.tap(find.byKey(const ValueKey('tab-patrol')));
  await tester.pumpAndSettle();
  return robot;
}

Set<String> _selected(WidgetTester tester) =>
    tester.widget<SegmentedButton<String>>(_mode).selected;

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));

  testWidgets('the session keeps the last tags through the states without them', (tester) async {
    final link = MemoryLink(tester);
    await link.up();
    expect(link.client.state.siteTags, isNull, reason: 'none said yet');

    link.state(
      more: const {
        'tags': [_lobby],
        'tags_seen': ['Pintu lobby'],
        'localization': 'tag:tag36h11:5',
      },
    );
    await link.heard();
    expect(link.client.state.siteTags!.single.name, 'Pintu lobby');
    expect(link.client.state.tagsSeen, ['Pintu lobby']);

    // a state without tags keeps them; tags_seen is said anew in each state
    link.state(more: const {'localization': 'tag:tag36h11:5'});
    await link.heard();
    expect(link.client.state.siteTags!.single.name, 'Pintu lobby');
    expect(link.client.state.tagsSeen, isEmpty);
    expect(link.client.state.localizationTagName, 'Pintu lobby');

    // an empty list replaces them
    link.state(more: const {'tags': []});
    await link.heard();
    expect(link.client.state.siteTags, isEmpty);
    link.state();
    await link.heard();
    expect(link.client.state.siteTags, isEmpty);
  });

  group('the drive screen', () {
    testWidgets('"Tag: <name>" while a tag is in view, never its id; none without tags_seen', (
      tester,
    ) async {
      final robot = await _drive(tester);
      expect(_chip, findsOneWidget);
      expect(find.text('Tag: Pintu lobby'), findsOneWidget);
      expect(find.textContaining('tag36h11'), findsNothing);
      // the localization source by the tag's name
      expect(find.text('Tag Pintu lobby'), findsOneWidget);

      robot.push(const {'tags_seen': null});
      await tester.pump();
      expect(_chip, findsNothing);
    });

    testWidgets('Lokalisasi tag sends localize without arguments; a refusal as the robot says it', (
      tester,
    ) async {
      final robot = await _drive(tester);
      final held = robot.hold('localize');
      await tester.tap(_localize);
      await tester.pump();
      expect(robot.last('localize'), isEmpty);
      expect(tester.widget<TextButton>(_localize).onPressed, isNull, reason: 'waiting');
      held.complete(SiteRobot.ok('localized from Pintu lobby'));
      await tester.pump();
      expect(find.text('localized from Pintu lobby'), findsOneWidget);
      await tester.pump(const Duration(seconds: 7));

      robot.answers['localize'] = SiteRobot.refused(_noTag);
      await tester.tap(_localize);
      await tester.pump();
      expect(find.textContaining(_noTag), findsOneWidget);
      await tester.pump(const Duration(seconds: 7));
    });

    testWidgets('no Lokalisasi tag from a robot that does not offer localize', (tester) async {
      await _drive(
        tester,
        welcome: const {
          'commands': ['estop', 'estop_release', 'set_mode'],
        },
      );
      expect(_chip, findsOneWidget);
      expect(_localize, findsNothing);
    });
  });

  group('the tag localization mode', () {
    testWidgets('read when the tab opens; Manual or Auto sent as the mode', (tester) async {
      final robot = await _settings(tester);
      expect(robot.last('tag_localization'), isEmpty);
      expect(_selected(tester), {'manual'});

      robot.answers['tag_localization'] = SiteRobot.ok('', {'mode': 'auto'});
      await tester.tap(find.text('Auto'));
      await tester.pumpAndSettle();
      expect(robot.last('tag_localization'), {'mode': 'auto'});
      expect(_selected(tester), {'auto'});

      robot.answers['tag_localization'] = SiteRobot.refused('a route is running: stop it first');
      await tester.tap(find.text('Manual'));
      await tester.pumpAndSettle();
      expect(robot.last('tag_localization'), {'mode': 'manual'});
      expect(find.textContaining('a route is running: stop it first'), findsOneWidget);
      expect(_selected(tester), {'auto'});
    });

    testWidgets('mixed: neither, with a note', (tester) async {
      await _settings(tester, mode: 'mixed');
      expect(_selected(tester), isEmpty);
      expect(find.textContaining('Campuran'), findsOneWidget);
    });

    testWidgets('none from a robot that does not offer it', (tester) async {
      final robot = SiteRobot();
      addTearDown(robot.dispose);
      connect(robot, const {
        'commands': ['estop', 'set_mode'],
      });
      robot.push(const {'nav': 'NAV_INACTIVE'});
      final s = await servicesFor(tester, robot);
      await _show(tester, SettingsScreen(services: s, onLeave: () {}));
      await tester.tap(find.byKey(const ValueKey('tab-patrol')));
      await tester.pumpAndSettle();
      expect(_mode, findsNothing);
      expect(robot.count('tag_localization'), 0);
    });
  });

  group('nothing overflows', () {
    setUpAll(loadAppFonts);

    for (final (name, size) in const [('753x423', Size(1506, 846)), ('667x375', Size(1334, 750))]) {
      for (final controller in const ['retroid', 'g12']) {
        testWidgets('at $name in id with the $controller controls: the chip and the mode', (
          tester,
        ) async {
          screenAt(tester, size);
          await _drive(
            tester,
            seen: const ['Pintu darurat lantai dua dekat lift barang', 'Pintu lobby'],
            controller: controller,
          );
          expect(_chip, findsOneWidget);
          expect(tester.takeException(), isNull);
          await _settings(tester, controller: controller);
          await tester.ensureVisible(_mode);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
