import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/wire.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/connect/connect_screen.dart';
import 'package:flutter_teleop/screens/connect/widgets/connect_button.dart';
import 'package:flutter_teleop/screens/connect/widgets/robot_details.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screens.dart';
import 'support/site_robot.dart';

/// The connect screen at [size] (physical pixels), in the app's own letters.
Future<SiteRobot> _open(WidgetTester tester, Size size) async {
  screenAt(tester, size);
  final robot = SiteRobot();
  addTearDown(robot.dispose);
  final services = await servicesFor(tester, robot);
  await showScreen(tester, ConnectScreen(services: services, autoConnect: false));
  return robot;
}

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));
  setUpAll(loadAppFonts);

  for (final MapEntry(key: name, value: size) in screenSizes.entries) {
    group('at $name', () {
      testWidgets('the longest refusal is whole, in three lines; the button stays put', (
        tester,
      ) async {
        final robot = await _open(tester, size);
        final message = find.byKey(const ValueKey('connect-message'));
        final before = tester.getRect(find.byType(ConnectButton));
        for (final why in [Refused.version, Refused.key, '']) {
          robot
            ..status = LinkStatus.denied
            ..statusDetail = why;
          robot.push();
          await tester.pump();
          final words = tester.renderObject<RenderParagraph>(
            find.descendant(of: message, matching: find.byType(RichText)),
          );
          expect(words.didExceedMaxLines, isFalse, reason: '$why: ${words.text.toPlainText()}');
          // in the same place, as high (its word is another: "Coba lagi")
          final button = tester.getRect(find.byType(ConnectButton));
          expect((button.topLeft, button.height), (before.topLeft, before.height), reason: why);
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('the connect button is a glove high, its words onRemote', (tester) async {
        await _open(tester, size);
        // its own height; on a Retroid the details as a whole may be drawn a little smaller
        expect(tester.getSize(find.byType(ConnectButton)).height, Hit.glove);
        final words = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.byType(ConnectButton), matching: find.text('Hubungkan')),
        );
        expect(words.text.style?.color, Palette.onRemote);
        // a short screen takes the compact details
        expect(tester.widget<RobotDetails>(find.byType(RobotDetails)).short, size.height < 1000);
      });
    });
  }
}
