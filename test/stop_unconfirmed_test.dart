import 'package:flutter_teleop/input/skydroid_input.dart';
import 'package:flutter_teleop/net/link_timing.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/screens/drive/drive_controller.dart';
import 'package:flutter_teleop/screens/drive/drive_screen.dart';
import 'package:flutter_teleop/screens/drive/widgets/hold_button.dart';
import 'package:flutter_teleop/screens/drive/widgets/notices.dart';
import 'package:flutter_teleop/screens/drive/widgets/stop_banner.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/glass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/loop_robot.dart' show controllerFor;
import 'support/memory_link.dart';

Duration ms(int n) => Duration(milliseconds: n);

final banner = find.byKey(const ValueKey('stop-unconfirmed'));
final release = find.descendant(of: banner, matching: find.byType(HoldButton));
const unconfirmed = "STOP NOT CONFIRMED - use the robot's hardware stop";
const refused = 'e-stop not confirmed by control/status';

/// The drive screen's notices over a link in memory, and their controller. The robot answers only
/// what the test makes it answer: everything else is dropped.
Future<(MemoryLink, DriveController)> notices(WidgetTester tester, {bool warnings = true}) async {
  final link = MemoryLink(tester, dispose: false); // the controller's test disposes the client
  final c = await controllerFor(tester, link.client);
  await tester.runAsync(
    () => c.s.settings.update(language: 'en', showWarnings: warnings ? null : false),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: ListenableBuilder(
          listenable: Listenable.merge([c, link.client, c.s.settings]),
          builder: (context, _) => Notices(c: c, mapMain: true),
        ),
      ),
    ),
  );
  return (link, c);
}

/// The id of the last STOP the client sent.
int lastStop(MemoryLink link) => link.stops.last.message['id'] as int;

void main() {
  test(
    'the banner rule: 300 ms after the press, at once when nothing went, not once confirmed',
    () {
      final at = DateTime.utc(2026, 12, 9, 10);
      StopPress press({bool sent = true}) =>
          StopPress(number: 1, source: StopSource.screen, link: LinkStatus.connected, at: at)
            ..sent = sent;

      expect(press().showsBanner(at), isFalse);
      expect(press().showsBanner(at.add(ms(289))), isFalse);
      expect(press().showsBanner(at.add(ms(290))), isTrue, reason: 'half a tick early is on time');
      expect(press().showsBanner(at.add(ms(300))), isTrue);
      expect(press(sent: false).showsBanner(at), isTrue, reason: 'nothing went at the press');

      final later = at.add(ms(300));
      final running = press()..markRunning(at.add(ms(40)));
      expect(running.showsBanner(later), isTrue, reason: 'running is not a confirmation');
      expect((press()..markEngaged(at.add(ms(60)))).showsBanner(later), isFalse);
      expect((press()..markStopState(at.add(ms(60)))).showsBanner(later), isFalse);
      expect((press()..markReleased(at.add(ms(60)))).showsBanner(later), isFalse);
      expect((press()..refusal = refused).showsBanner(later), isTrue);

      // a late confirmation ends a banner that shows
      final late = press()..bannered = press().showsBanner(later);
      expect(late.bannerUp, isTrue);
      late.markEngaged(at.add(ms(1500)));
      expect(late.bannerUp, isFalse);
    },
  );

  testWidgets('STOP not confirmed: the banner at 300 ms, with the warnings off too', (
    tester,
  ) async {
    final (link, c) = await notices(tester, warnings: false);
    expect(c.s.settings.showWarnings, isFalse);
    await link.up();
    final press = link.now;
    c.estop(StopSource.screen);
    await link.at(press + ms(299));
    expect(banner, findsNothing);
    await link.at(press + ms(300));
    expect(banner, findsOneWidget);
    expect(find.text(unconfirmed), findsOneWidget);
    // the link is live and the state shows no e-stop: hold to release
    expect(release, findsOneWidget);

    await tester.runAsync(() => c.s.settings.update(language: 'id'));
    await tester.pump();
    expect(find.text('STOP BELUM TERKONFIRMASI - pakai stop darurat di robot'), findsOneWidget);
  });

  testWidgets('the banner at 300 ms also when the client\'s clock was set back meanwhile', (
    tester,
  ) async {
    final (link, c) = await notices(tester);
    await link.up();
    final press = link.now;
    c.estop(StopSource.screen);
    await link.at(press + ms(100));
    link.wallStep = const Duration(seconds: -1); // network time sets the wall clock back
    await link.at(press + ms(300));
    expect(banner, findsOneWidget);
    await link.at(press + ms(2000));
    expect(
      link.timing.last,
      '[timing] estop press=1 running_ms=- engaged_ms=- state_ms=- e2_ms=- banner=1 released=0',
    );
  });

  testWidgets('nothing could go at the press: the banner at once; a late confirmation clears it', (
    tester,
  ) async {
    final (link, c) = await notices(tester);
    await link.connect(); // the session is not open yet: the STOP cannot go
    c.estop(StopSource.key);
    await tester.pump();
    expect(banner, findsOneWidget);
    expect(release, findsNothing, reason: 'no live link');

    // the session opens: the STOP goes now, and the robot says it is engaged
    await link.at(Due.tick);
    expect(link.client.status, LinkStatus.connected);
    link.answer(lastStop(link), ok: true, message: 'e-stop engaged');
    await link.heard();
    expect(banner, findsNothing);
  });

  testWidgets('"running" does not clear the banner; the positive termination does', (tester) async {
    final (link, c) = await notices(tester);
    await link.up();
    final press = link.now;
    c.estop(StopSource.screen);
    final id = lastStop(link);
    await link.at(press + ms(100));
    link.answer(id, ok: null); // the bridge asked the mux to stop
    await link.at(press + ms(400));
    expect(banner, findsOneWidget);
    link.answer(id, ok: true, message: 'e-stop engaged');
    await link.heard();
    expect(banner, findsNothing);
  });

  testWidgets('a state with the e-stop clears the banner: the e-stop banner takes over', (
    tester,
  ) async {
    final (link, c) = await notices(tester);
    await link.up();
    final press = link.now;
    c.estop(StopSource.gamepad);
    await link.at(press + ms(300));
    expect(banner, findsOneWidget);
    link.state(estop: true);
    await link.heard();
    expect(banner, findsNothing);
    expect(find.byKey(const ValueKey('estop')), findsOneWidget);
  });

  testWidgets('a negative termination shows the robot\'s words; a release answered ok clears it', (
    tester,
  ) async {
    final (link, c) = await notices(tester);
    await link.up();
    final press = link.now;
    c.estop(StopSource.screen);
    await link.at(press + ms(300));
    link.answer(lastStop(link), ok: false, message: refused);
    await link.heard();
    expect(banner, findsOneWidget);
    expect(find.text(refused), findsOneWidget);

    // hold to release: the mux was not latched, the robot says so and ends its hold
    link.state();
    final gesture = await tester.startGesture(tester.getCenter(release));
    await tester.pump();
    await tester.pump(ms(1000));
    await gesture.up();
    final releases = [
      for (final sent in link.sent)
        if (sent.message['name'] == 'estop_release') sent.message['id'] as int,
    ];
    expect(releases, isNotEmpty);
    expect(banner, findsOneWidget, reason: 'not answered yet');
    link.answer(releases.first, ok: true, message: 'e-stop was not engaged');
    await link.heard();
    expect(banner, findsNothing);
  });

  testWidgets('a STOP drops the release asked before it: never sent again, its late answer ends '
      'nothing, no toast about it', (tester) async {
    final (link, c) = await notices(tester);
    await link.up();
    var press = link.now;
    c.estop(StopSource.screen);
    await link.at(press + ms(300));
    link.answer(lastStop(link), ok: false, message: refused);
    link.state();
    await link.heard();
    expect(release, findsOneWidget);

    // the operator holds release, and the network loses it
    link.lose = (message) => message['name'] == 'estop_release';
    final gesture = await tester.startGesture(tester.getCenter(release));
    await tester.pump();
    await tester.pump(ms(1000));
    await gesture.up();
    final asked = link.sent.lastWhere((sent) => sent.message['name'] == 'estop_release');
    expect(c.busy, contains('estop_release'));

    // STOP again, before the release went again
    link.state();
    await link.at(link.now + ms(100));
    press = link.now;
    c.estop(StopSource.key);
    await tester.pump();
    expect(c.busy, isNot(contains('estop_release')));
    expect(c.toast?.text, c.s.t('estop_sent'), reason: 'the dropped release says nothing');

    await link.at(press + ms(300));
    expect(banner, findsOneWidget);
    final releasesAfter = [
      for (final sent in link.sent)
        if (sent.message['name'] == 'estop_release' && sent.at > press) sent.at,
    ];
    expect(releasesAfter, isEmpty, reason: 'it would free the robot from the new STOP');

    // the robot heard the release after all and answers it late: it was asked before the press
    link.answer(asked.message['id'] as int, ok: true, message: 'e-stop was not engaged');
    await link.heard();
    expect(banner, findsOneWidget);
    expect(link.client.unconfirmedStop?.number, 2);
    await link.at(press + ms(2000));
    expect(
      link.timing.last,
      '[timing] estop press=2 running_ms=- engaged_ms=- state_ms=- e2_ms=- banner=1 released=0',
    );
  });

  testWidgets('another robot: the press made for the one before neither shows nor waits there', (
    tester,
  ) async {
    final (link, c) = await notices(tester);
    await link.up();
    final press = link.now;
    c.estop(StopSource.screen);
    await link.at(press + ms(300));
    expect(banner, findsOneWidget);
    final pressed = link.client.unconfirmedStop!;

    // the operator leaves, and connects to another robot
    link.client.disconnect();
    await tester.pump();
    expect(banner, findsOneWidget, reason: 'no other robot yet');
    await link.up(host: '127.0.0.2');
    expect(banner, findsNothing);
    expect(release, findsNothing);
    // the press settles at once: its second timing line
    expect(
      link.timing.last,
      '[timing] estop press=1 running_ms=- engaged_ms=- state_ms=- e2_ms=- banner=1 released=0',
    );

    // the other robot's e-stop says nothing about the press made for the first one
    link.state(estop: true);
    await link.heard();
    expect(pressed.stopState, isNull);
    expect(link.timing.where((line) => line.contains('running_ms=')), hasLength(1));
  });

  testWidgets('the banner stays across a link loss and a reconnect; a new press replaces it', (
    tester,
  ) async {
    final (link, c) = await notices(tester);
    await link.up();
    var press = link.now;
    c.estop(StopSource.screen);
    await link.at(press + ms(300));
    link.answer(lastStop(link), ok: false, message: refused);
    await link.heard();
    expect(banner, findsOneWidget);

    // the robot is heard no more: the link is lost, and still live
    link.answersLost = true;
    await link.at(press + ms(2000));
    expect(link.client.status, LinkStatus.lost);
    expect(banner, findsOneWidget);
    expect(release, findsOneWidget);

    // the operator leaves and connects again
    link.client.disconnect();
    await tester.pump();
    expect(banner, findsOneWidget);
    expect(release, findsNothing, reason: 'no live link');
    link.answersLost = false;
    await link.up();
    expect(banner, findsOneWidget);
    expect(release, findsOneWidget);

    // a new press: its own 300 ms, without the words of the one before
    press = link.now;
    c.estop(StopSource.keyboard);
    await tester.pump();
    expect(banner, findsNothing);
    await link.at(press + ms(300));
    expect(banner, findsOneWidget);
    expect(find.text(refused), findsNothing);
  });

  testWidgets('one banner at a time: a STOP not confirmed wins over an e-stop state before it', (
    tester,
  ) async {
    final estop = find.byKey(const ValueKey('estop'));
    final (link, c) = await notices(tester);
    await link.up();
    link.state(estop: true); // the robot holds its e-stop
    await link.heard();
    expect(estop, findsOneWidget);

    // the robot is heard no more: its last state, from before the press, confirms nothing
    link.answersLost = true;
    final press = link.now;
    c.estop(StopSource.key);
    await link.at(press + ms(300));
    expect(banner, findsOneWidget);
    expect(estop, findsNothing);
    expect(find.text('E-stop on: the robot is held still'), findsNothing);
    // the state shows the e-stop: no release while the press is not confirmed
    expect(release, findsNothing);

    // the link is lost and keeps the state: still the one banner
    await link.at(press + ms(2000));
    expect(link.client.status, LinkStatus.lost);
    expect(banner, findsOneWidget);
    expect(estop, findsNothing);
    expect(release, findsNothing);

    // the robot is heard again: a state after the press confirms it, the e-stop banner takes over
    link.answersLost = false;
    link.state(estop: true);
    await link.heard();
    expect(banner, findsNothing);
    expect(estop, findsOneWidget);
  });

  testWidgets('busy, refused, unreachable: the banner above the overlay\'s blur, off its card', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    // in logical pixels: the Retroid Pocket (1334 x 750 at 2x) and the G12
    for (final size in const [Size(667, 375), Size(753, 423)]) {
      tester.view.physicalSize = size;
      for (final status in const [LinkStatus.busy, LinkStatus.denied, LinkStatus.unreachable]) {
        final reason = '${status.name} at $size';
        // the controller's test disposes the client
        final link = MemoryLink(tester, dispose: false);
        final c = await controllerFor(tester, link.client);
        await tester.runAsync(() => c.s.settings.update(language: 'en'));
        link.client.status = status;
        // a new screen each time, with its own controller on these services
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(),
            home: DriveScreen(key: ValueKey(reason), services: c.s),
          ),
        );

        // G12 key B: nothing can be sent, so the banner shows at once
        final b = SkydroidInput.keyChannels[SkydroidKey.b]!;
        c.s.skydroid.onEvent([
          for (var channel = 1; channel <= 10; channel++) channel == b ? 1950 : 1500,
        ]);
        await tester.pump();
        expect(banner, findsOneWidget, reason: reason);
        expect(find.byType(StopBanner), findsOneWidget, reason: 'none under the blur, $reason');
        expect(release, findsNothing, reason: 'no live link, $reason');
        // on top where it shows, and clear of the card with the reason and the way on
        final shown = tester.getRect(banner);
        final hit = tester.hitTestOnBinding(shown.center).path.map((entry) => entry.target);
        expect(hit, contains(tester.renderObject(find.byType(StopBanner))), reason: reason);
        final card = find.ancestor(of: find.text(c.s.t('retry')), matching: find.byType(Glass));
        expect(shown.overlaps(tester.getRect(card)), isFalse, reason: reason);
      }
    }
  });
}
