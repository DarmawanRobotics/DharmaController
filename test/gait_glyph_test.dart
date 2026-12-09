import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/robots/robot_actions.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_controller.dart';
import 'package:flutter_teleop/screens/drive/robot_offer.dart';
import 'package:flutter_teleop/screens/drive/widgets/action_drawer.dart';
import 'package:flutter_teleop/screens/drive/widgets/gait_menu.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/gait_glyph.dart';
import 'package:flutter_teleop/widgets/tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/loop_robot.dart';

/// The robot commands that switch the gait or the speed gear, and the glyph each shows.
const _gaits = {
  'flat_gait': Gait.flat,
  'gait_walk': Gait.flat,
  'basic_gait': Gait.basic,
  'stairs_gait': Gait.stairs,
  'gait_stair': Gait.stairs,
  'stairs_regular_gait': Gait.regularStairs,
  'high_obstacle_gait': Gait.highObstacle,
  'gait_slope': Gait.slope,
  'gait_off_road': Gait.rough,
  'gait_silent': Gait.silent,
  'crawl_forward': Gait.crawl,
  'slow_speed': Gait.slow,
  'normal_speed': Gait.normal,
  'fast_speed': Gait.fast,
};

/// The alpha of every pixel of [gait]'s glyph painted [height] px tall in [color], row by row,
/// and the image's width.
Future<(List<int>, int)> _alphas(Gait gait, Color color, double height) async {
  final size = Size(height * GaitPainter.aspectRatio, height);
  final width = size.width.ceil();
  final recorder = ui.PictureRecorder();
  GaitPainter(gait, color).paint(Canvas(recorder), size);
  final image = await recorder.endRecording().toImage(width, height.ceil());
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return ([for (var i = 3; i < bytes.length; i += 4) bytes[i]], width);
}

/// A tile for [gait] as the action drawer lays it out, [height] tall.
Widget _tile(Gait gait, {double height = 54, bool enabled = true, bool busy = false}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: Tile(
          icon: Icons.stairs_rounded,
          glyph: gait.glyph,
          label: gait.name,
          width: 88,
          height: height,
          busy: busy,
          onPressed: enabled ? () {} : null,
        ),
      ),
    );

/// The S10's welcome: its driver's commands today, then [more].
Welcome _s10(List<String> more) => Welcome.fromJson({
  'robot': 's10',
  'commands': ['robot_command'],
  'robot_commands': [
    'stand_up',
    'sit_down',
    'emergency_stop',
    'control_right',
    'flat_gait',
    'stairs_gait',
    'dock',
    'undock',
    ...more,
  ],
});

/// What a driver may offer besides: the vendor's gaits, a gait the app does not know in either
/// form, and a command that is no gait.
const _more = [
  'basic_gait',
  'stairs_regular_gait',
  'high_obstacle_gait',
  'foo_gait',
  'gait_bar',
  'foo',
];

/// The gait menu of [c], as wide as on the drive screen.
Future<void> _menu(WidgetTester tester, DriveController c) => tester.pumpWidget(
  MaterialApp(
    theme: buildTheme(),
    home: Scaffold(
      body: SizedBox(width: 300, height: 600, child: GaitMenu(c: c)),
    ),
  ),
);

/// The gait whose glyph [tile] draws.
Gait _glyphIn(WidgetTester tester, Finder tile) =>
    tester.widget<GaitGlyph>(find.descendant(of: tile, matching: find.byType(GaitGlyph))).gait;

/// Answers like [CommandClient], but the driver refuses the robot commands in [refusals] with
/// their message.
class _Refusing extends CommandClient {
  _Refusing(this.refusals);

  final Map<String, String> refusals;

  @override
  Future<CommandResult> command(
    String name, [
    Map<String, Object?> args = const {},
    Duration? timeout,
  ]) {
    final refusal = refusals[name == 'robot_command' ? args['name'] : name];
    if (refusal == null) return super.command(name, args);
    asked.add((name, args));
    return Future.value(CommandResult(false, refusal, null, true));
  }
}

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));

  test('the gait and speed gear commands show their glyphs, and keep an icon besides', () {
    final generic = robotAction('no_such_action').icon;
    for (final MapEntry(key: name, value: gait) in _gaits.entries) {
      expect(robotAction(name).gait, gait, reason: name);
      // the icon stays where there is no room for a glyph, and tells a known command
      expect(robotAction(name).icon, isNot(generic), reason: name);
    }
    // the generic one is for the gaits the app does not know
    expect({..._gaits.values, Gait.other}, Gait.values.toSet(), reason: 'a glyph no command shows');
    for (final name in ['stand_up', 'height_crawl', 'move_mode', 'no_such_action']) {
      expect(robotAction(name).gait, isNull, reason: name);
    }
  });

  test('an unknown command named like a gait is a gait, labelled by its name', () {
    final generic = robotAction('no_such_action').icon;
    for (final (name, label) in [
      ('foo_gait', 'Foo gait'),
      ('gait_bar', 'Gait bar'),
      ('agile_stairs_gait', 'Agile stairs gait'),
    ]) {
      final action = robotAction(name);
      expect(
        (action.gait, action.icon, action.confirm),
        (Gait.other, generic, false),
        reason: name,
      );
      expect((action.label('id'), action.label('en')), (label, label), reason: name);
    }
    // only by the drivers' rule: the name ends in _gait or starts with gait_
    for (final name in ['foo', 'gait', 'regait', 'foogait', 'foo_gaits', 'gaits_bar']) {
      expect(robotAction(name).gait, isNull, reason: name);
    }
  });

  testWidgets('every glyph paints at 16 and 64 px, 1.4 times as wide as tall', (tester) async {
    for (final height in [16.0, 19.0, 64.0]) {
      for (final color in [darkPalette.text, darkPalette.muted.withValues(alpha: 0.45)]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Wrap(
              children: [
                for (final gait in Gait.values)
                  GaitGlyph(gait, key: ValueKey(gait), color: color, height: height),
              ],
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        for (final gait in Gait.values) {
          expect(tester.getSize(find.byKey(ValueKey(gait))), Size(height * 1.4, height));
        }
      }
    }
  });

  testWidgets('a glyph keeps inside its box, and a see-through one is evenly so', (tester) async {
    await tester.runAsync(() async {
      for (final gait in Gait.values) {
        final (small, _) = await _alphas(gait, const Color(0xFFFFFFFF), 16);
        expect(small.reduce(math.max), 255, reason: gait.name);
        // at 64 px the pixels along its edges are clear: nothing is cut off
        final (solid, width) = await _alphas(gait, const Color(0xFFFFFFFF), 64);
        final rows = solid.length ~/ width;
        final edge = [
          for (var x = 0; x < width; x++) ...[solid[x], solid[(rows - 1) * width + x]],
          for (var y = 0; y < rows; y++) ...[solid[y * width], solid[y * width + width - 1]],
        ];
        expect(edge.every((a) => a == 0), isTrue, reason: gait.name);
        // the leg on the body, the stroke over the fill: no darker seams where parts overlap
        final (faint, _) = await _alphas(gait, const Color(0x73FFFFFF), 64);
        expect(faint.reduce(math.max), inInclusiveRange(0x71, 0x74), reason: gait.name);
      }
    });
  });

  testWidgets('each gait has a glyph of its own; the regular stairs are the stairs with an R', (
    tester,
  ) async {
    await tester.runAsync(() async {
      const white = Color(0xFFFFFFFF);
      final glyphs = [for (final gait in Gait.values) (await _alphas(gait, white, 64)).$1];
      // any two differ in more than a stroke's end: whole strokes, a sign, a mark
      for (var a = 0; a < glyphs.length; a++) {
        for (var b = a + 1; b < glyphs.length; b++) {
          var differ = 0;
          for (var i = 0; i < glyphs[a].length; i++) {
            if ((glyphs[a][i] - glyphs[b][i]).abs() > 128) differ++;
          }
          final pair = '${Gait.values[a].name} and ${Gait.values[b].name}';
          expect(differ, greaterThan(100), reason: pair);
        }
      }
      // the R only adds ink to the stairs, and only in the top right corner, over the top step
      final (stairs, width) = await _alphas(Gait.stairs, white, 64);
      final (regular, _) = await _alphas(Gait.regularStairs, white, 64);
      final added = [
        for (var i = 0; i < stairs.length; i++)
          if (regular[i] != stairs[i]) i,
      ];
      expect(added.length, greaterThan(100));
      expect(added.every((i) => regular[i] > stairs[i]), isTrue);
      expect(added.every((i) => i % width > width * 0.7 && i ~/ width < 64 * 0.45), isTrue);
    });
  });

  testWidgets('a tile draws the glyph in its icon\'s place and colours', (tester) async {
    await tester.pumpWidget(_tile(Gait.stairs));
    expect(find.byIcon(Icons.stairs_rounded), findsNothing);
    var glyph = tester.widget<GaitGlyph>(find.byType(GaitGlyph));
    expect((glyph.gait, glyph.color, glyph.height), (Gait.stairs, Palette.text, 19.0));

    // a short tile on the rail: the glyph as tall as its icon would be, wider than it
    await tester.pumpWidget(_tile(Gait.flat, height: 34));
    expect(tester.getSize(find.byType(GaitGlyph)), const Size(16 * 1.4, 16));

    await tester.pumpWidget(_tile(Gait.flat, enabled: false));
    glyph = tester.widget<GaitGlyph>(find.byType(GaitGlyph));
    expect(glyph.color, Palette.muted.withValues(alpha: 0.7));

    await tester.pumpWidget(_tile(Gait.flat, busy: true));
    expect(find.byType(GaitGlyph), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('the S10 offers its gaits with their glyphs, also when its profile relabels one', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final settings = (await tester.runAsync(AppSettings.load))!;
    final client = TeleopClient()
      ..welcome = Welcome.fromJson({
        'name': 'lynx-s10-01',
        'robot': 's10',
        'commands': ['robot_command'],
        'robot_commands': ['stand_up', 'sit_down', 'control_right', 'flat_gait', 'stairs_gait'],
      });
    addTearDown(client.dispose);
    final offer = RobotOffer(
      Services(
        settings: settings,
        client: client,
        discovery: Discovery(),
        gamepad: GamepadInput(),
        video: WebRtcVideo(),
      ),
    );
    // the gaits have a menu of their own: in it, in order, and nowhere among the actions
    expect(offer.gaits.map((a) => (a.name, a.gait)), [
      ('flat_gait', Gait.flat),
      ('stairs_gait', Gait.stairs),
    ]);
    expect(offer.basicActions.where((a) => a.gait != null), isEmpty);
    expect([
      for (final (_, actions) in offer.moreActions) ...actions.where((a) => a.gait != null),
    ], isEmpty);

    final relabelled = offer.actionOf(const ActionRef('stairs_gait', labelEn: 'Stairs, slow'));
    expect((relabelled.label('en'), relabelled.gait), ('Stairs, slow', Gait.stairs));
  });

  testWidgets('with today\'s welcome the gait menu is today\'s: flat and stairs, two to a row', (
    tester,
  ) async {
    final client = CommandClient()..status = LinkStatus.connected;
    final c = await controllerFor(tester, client);
    client.welcome = _s10(const []);
    expect(c.offer.gaits.map((a) => a.name), ['flat_gait', 'stairs_gait']);
    await _menu(tester, c);
    expect(find.byType(Tile), findsNWidgets(2));
    for (final (name, label, gait) in [
      ('flat_gait', 'Gait datar', Gait.flat),
      ('stairs_gait', 'Gait tangga', Gait.stairs),
    ]) {
      final tile = find.byKey(ValueKey('gait-$name'));
      expect((tester.widget<Tile>(tile).label, tester.widget<Tile>(tile).width), (label, 134.0));
      expect(_glyphIn(tester, tile), gait);
    }
  });

  testWidgets('the robot\'s other gaits join the menu, by their labels or their names; foo not', (
    tester,
  ) async {
    final client = CommandClient()..status = LinkStatus.connected;
    final c = await controllerFor(tester, client);
    client.welcome = _s10(_more);
    final offer = c.offer;
    // the profile's gaits first, then the robot's own in its order
    expect(
      [for (final a in offer.gaits) (a.name, a.label('id'), a.label('en'), a.gait)],
      [
        ('flat_gait', 'Gait datar', 'Flat gait', Gait.flat),
        ('stairs_gait', 'Gait tangga', 'Stairs gait', Gait.stairs),
        ('basic_gait', 'Gait dasar', 'Basic gait', Gait.basic),
        ('stairs_regular_gait', 'Gait tangga reguler', 'Regular stairs gait', Gait.regularStairs),
        ('high_obstacle_gait', 'Gait rintangan tinggi', 'High obstacle gait', Gait.highObstacle),
        ('foo_gait', 'Foo gait', 'Foo gait', Gait.other),
        ('gait_bar', 'Gait bar', 'Gait bar', Gait.other),
      ],
    );
    // none of them on the rail or behind More; foo, no gait, stays with the other actions
    expect(offer.railActions.map((a) => a.name), ['stand_up', 'sit_down', 'control_right']);
    expect(
      {for (final (id, actions) in offer.moreActions) id: actions.map((a) => a.name).toList()},
      {
        'system': ['emergency_stop'],
        'charge': ['dock', 'undock'],
        'other': ['foo'],
      },
    );

    // the menu: a tile for each, with its label and its glyph
    await _menu(tester, c);
    expect(find.byType(Tile), findsNWidgets(7));
    for (final action in offer.gaits) {
      final tile = find.byKey(ValueKey('gait-${action.name}'));
      expect(tester.widget<Tile>(tile).label, action.label('id'), reason: action.name);
      expect(_glyphIn(tester, tile), action.gait, reason: action.name);
    }

    // the drawer: foo, and no gait
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SizedBox(width: 300, height: 700, child: ActionDrawer(c: c)),
        ),
      ),
    );
    expect(find.byWidgetPredicate((w) => w is Tile && w.label == 'Foo'), findsOneWidget);
    expect(find.byType(GaitGlyph), findsNothing);
  });

  testWidgets(
    'a gait goes out like every robot command, an unknown one too; a refusal as it comes',
    (tester) async {
      final client = _Refusing({
        'gait_bar': 'gait refused: the robot is moving',
        'basic_gait': 'regular gait refused under computer control',
      })..status = LinkStatus.connected;
      final c = await controllerFor(tester, client);
      client.welcome = _s10(_more);
      await _menu(tester, c);
      await tester.tap(find.byKey(const ValueKey('gait-foo_gait')));
      await tester.pump();
      expect(client.asked.last.$1, 'robot_command');
      expect(client.asked.last.$2, {'name': 'foo_gait'});
      // lit in the menu, and the rail's Gait shows it
      expect(c.lastGait, 'foo_gait');

      for (final (name, label) in [('gait_bar', 'Gait bar'), ('basic_gait', 'Gait dasar')]) {
        await c.runAction(robotAction(name));
        expect(client.asked.last.$2, {'name': name});
        expect(c.toast?.text, '$label: ${client.refusals[name]}');
      }
      expect(c.lastGait, 'foo_gait');

      // a robot without robot_command: the bare name
      client.welcome = Welcome.fromJson({
        'robot': 's10',
        'robot_commands': ['flat_gait', 'gait_bar'],
      });
      await c.runAction(robotAction('gait_bar'));
      expect(client.asked.last.$1, 'gait_bar');
      expect(client.asked.last.$2, const <String, Object?>{});
      expect(c.toast?.text, 'Gait bar: gait refused: the robot is moving');
    },
  );
}
