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
import 'package:flutter_teleop/screens/drive/robot_offer.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/gait_glyph.dart';
import 'package:flutter_teleop/widgets/tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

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

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));

  test('the gait and speed gear commands show their glyphs, and keep an icon besides', () {
    final generic = robotAction('no_such_action').icon;
    for (final MapEntry(key: name, value: gait) in _gaits.entries) {
      expect(robotAction(name).gait, gait, reason: name);
      // the icon stays where there is no room for a glyph, and tells a known command
      expect(robotAction(name).icon, isNot(generic), reason: name);
    }
    expect(_gaits.values.toSet(), Gait.values.toSet(), reason: 'a glyph no command shows');
    for (final name in ['stand_up', 'height_crawl', 'move_mode', 'no_such_action']) {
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
    expect(glyph.color, Palette.muted.withValues(alpha: 0.45));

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
}
