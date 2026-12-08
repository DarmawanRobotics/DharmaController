import 'dart:async';

import 'package:flutter_teleop/net/joy_stats.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_link.dart';

Duration ms(int n) => Duration(milliseconds: n);

void main() {
  final t0 = DateTime.utc(2026, 12, 9, 10);

  group('the e-stop lines', () {
    test('at the press: the id, what pressed, the link, the time to the send', () {
      final press = StopPress(number: 3, source: StopSource.key, link: LinkStatus.lost, at: t0)
        ..id = 4711
        ..toSendUs = 812;
      expect(press.pressLine, '[timing] estop press=3 id=4711 src=key link=lost to_send_us=812');

      final unsent = StopPress(
        number: 1,
        source: StopSource.keyboard,
        link: LinkStatus.connecting,
        at: t0,
      );
      expect(
        unsent.pressLine,
        '[timing] estop press=1 id=- src=keyboard link=connecting to_send_us=-',
      );
    });

    test('when it settles: each time from the press, - when not within 2 s; no E2 yet', () {
      final engaged =
          StopPress(number: 7, source: StopSource.gamepad, link: LinkStatus.connected, at: t0)
            ..markRunning(t0.add(ms(12)))
            ..markEngaged(t0.add(ms(35)));
      expect(
        engaged.settleLine,
        '[timing] estop press=7 running_ms=12 engaged_ms=35 state_ms=- e2_ms=- banner=0 released=0',
      );

      final late =
          StopPress(number: 8, source: StopSource.screen, link: LinkStatus.connected, at: t0)
            ..markRunning(t0.add(ms(2000)))
            ..markStopState(t0.add(ms(2001)))
            ..markReleased(t0.add(ms(1800)))
            ..bannered = true;
      expect(
        late.settleLine,
        '[timing] estop press=8 running_ms=2000 engaged_ms=- state_ms=- e2_ms=- banner=1 released=1',
      );
    });
  });

  group('the joystick line', () {
    test('every 10 s from the first joystick: sent, rate, and the gap percentiles of T5', () {
      final stats = JoyStats();
      // 500 joysticks: 470 gaps of 20 ms, 25 of 25 ms and 4 of 40 ms (10.185 s)
      final gaps = [...List.filled(200, 20), ...List.filled(25, 25), 40, 40, 40, 40];
      gaps.addAll(List.filled(499 - gaps.length, 20));
      var at = t0;
      stats.add(at);
      for (final gap in gaps) {
        at = at.add(ms(gap));
        stats.add(at);
      }
      expect(stats.summary(t0.add(ms(9999))), isNull);
      // sorted: p50 is gap 249 (20), p95 is gap 474 (25), the max 40
      expect(
        stats.summary(at),
        '[timing] joy 10s sent=500 hz=49.1 gap_ms_p50=20.0 gap_ms_p95=25.0 gap_ms_max=40.0',
      );
      // a new window starts with the next joystick
      expect(stats.summary(at.add(const Duration(seconds: 20))), isNull);
      stats.add(at.add(ms(20)));
      stats.add(at.add(ms(41)));
      expect(
        stats.summary(at.add(ms(10020))),
        '[timing] joy 10s sent=2 hz=0.2 gap_ms_p50=21.0 gap_ms_p95=21.0 gap_ms_max=21.0',
        reason: 'the gap from the last joystick of the window before counts',
      );
    });

    test('no gap spans a rest; leaving starts again; no line without a gap', () {
      final stats = JoyStats()
        ..add(t0)
        ..add(t0.add(ms(20)))
        ..rest()
        ..add(t0.add(ms(5000)))
        ..add(t0.add(ms(5030)));
      expect(
        stats.summary(t0.add(ms(10000))),
        '[timing] joy 10s sent=4 hz=0.4 gap_ms_p50=30.0 gap_ms_p95=30.0 gap_ms_max=30.0',
      );

      stats
        ..add(t0.add(ms(10020)))
        ..add(t0.add(ms(10040)))
        ..reset();
      expect(stats.summary(t0.add(ms(30000))), isNull);

      stats.add(t0.add(ms(40000)));
      expect(stats.summary(t0.add(ms(50000))), isNull, reason: 'a single joystick has no gap');
    });

    test('the buffer is made once: gaps past its room count in sent only', () {
      final stats = JoyStats(room: 4);
      for (var i = 0; i < 10; i++) {
        stats.add(t0.add(ms(i * 1000 + (i > 4 ? 500 : 0))));
      }
      expect(
        stats.summary(t0.add(ms(10000))),
        '[timing] joy 10s sent=10 hz=1.0 gap_ms_p50=1000.0 gap_ms_p95=1000.0 gap_ms_max=1000.0',
      );
    });
  });

  group('the client prints them', () {
    testWidgets('a press: the first line after the send, the second when the robot confirms', (
      tester,
    ) async {
      final link = MemoryLink(tester);
      await link.up();
      final press = link.now;
      unawaited(link.client.estop(source: StopSource.key));
      final id = link.stops.last.message['id'] as int;
      expect(link.timing, hasLength(1));
      expect(
        link.timing.single,
        matches(
          RegExp('^\\[timing\\] estop press=1 id=$id src=key link=connected to_send_us=\\d+\$'),
        ),
      );

      await link.at(press + ms(12));
      link.answer(id, ok: null);
      await link.at(press + ms(30));
      link.answer(id, ok: true, message: 'e-stop engaged');
      await link.heard();
      expect(
        link.timing.last,
        '[timing] estop press=1 running_ms=12 engaged_ms=30 state_ms=- e2_ms=- banner=0 released=0',
      );
      await link.at(press + ms(2500));
      expect(link.timing, hasLength(2), reason: 'the second line goes once');
    });

    testWidgets('a state with the e-stop settles the press', (tester) async {
      final link = MemoryLink(tester);
      await link.up();
      final press = link.now;
      unawaited(link.client.estop(source: StopSource.gamepad));
      await link.at(press + ms(80));
      link.state(estop: true);
      await link.heard();
      expect(
        link.timing.last,
        '[timing] estop press=1 running_ms=- engaged_ms=- state_ms=80 e2_ms=- banner=0 released=0',
      );
    });

    testWidgets('nothing sent at the press: the banner, and the second line 2 s after it', (
      tester,
    ) async {
      final link = MemoryLink(tester);
      await link.connect();
      unawaited(link.client.estop(source: StopSource.keyboard));
      expect(link.timing, [
        '[timing] estop press=1 id=- src=keyboard link=connecting to_send_us=-',
      ]);

      // the session opens and the STOP goes; the robot runs it and never says it is engaged
      await link.at(ms(20));
      final id = link.stops.last.message['id'] as int;
      await link.at(ms(50));
      link.answer(id, ok: null);
      await link.at(ms(1999));
      expect(link.timing, hasLength(1));
      await link.at(ms(2000));
      expect(
        link.timing.last,
        '[timing] estop press=1 running_ms=50 engaged_ms=- state_ms=- e2_ms=- banner=1 released=0',
      );
    });

    testWidgets('the operator\'s release settles the press', (tester) async {
      final link = MemoryLink(tester);
      await link.up();
      final press = link.now;
      unawaited(link.client.estop());
      await link.at(press + ms(400));
      unawaited(link.client.command('estop_release'));
      final release = link.sent.lastWhere((sent) => sent.message['name'] == 'estop_release');
      link.answer(release.message['id'] as int, ok: true, message: 'e-stop was not engaged');
      await link.heard();
      expect(
        link.timing.last,
        '[timing] estop press=1 running_ms=- engaged_ms=- state_ms=- e2_ms=- banner=1 released=1',
      );
    });

    testWidgets('the joystick line every 10 s while driving', (tester) async {
      final link = MemoryLink(tester);
      await link.up();
      for (var second = 1; second <= 11; second++) {
        await link.at(ms(1000 * second));
        link.state(); // the telemetry keeps the link up
      }
      // the keepalive from 40 ms on, every tick: the line at 10.04 s
      expect(link.timing, [
        '[timing] joy 10s sent=500 hz=50.0 gap_ms_p50=20.0 gap_ms_p95=20.0 gap_ms_max=20.0',
      ]);
    });
  });
}
