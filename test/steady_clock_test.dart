import 'dart:async';
import 'dart:convert';

import 'package:flutter_teleop/net/steady_clock.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_link.dart';

Duration ms(int n) => Duration(milliseconds: n);

/// Network time, or the operator, sets the wall clock back by this much.
const setBack = Duration(seconds: -1);

void main() {
  test('the wall time once, then the time that passes: setting the wall clock moves it not', () {
    final t0 = DateTime.utc(2026, 12, 9, 10);
    var wall = t0;
    var elapsed = Duration.zero;
    final clock = SteadyClock(wall: () => wall, elapsed: () => elapsed);
    expect(clock.now(), t0);

    wall = t0.add(setBack);
    elapsed = ms(100);
    expect(clock.now(), t0.add(ms(100)));

    wall = t0.add(const Duration(hours: 1));
    elapsed = ms(250);
    expect(clock.now(), t0.add(ms(250)));
  });

  test('by default it starts at the wall time and counts with a stopwatch', () {
    final clock = SteadyClock();
    final first = clock.now();
    expect(first.difference(DateTime.now()).abs(), lessThan(const Duration(seconds: 1)));
    expect(clock.now().isBefore(first), isFalse);
  });

  testWidgets('the wall clock set back 1 s: a STOP still goes on every tick, the banner shows', (
    tester,
  ) async {
    final link = MemoryLink(tester, steady: true);
    await link.up();
    final press = link.now;
    unawaited(link.client.estop());
    await link.at(press + ms(100));
    link.wallStep = setBack;
    link.state(); // the telemetry keeps the link up
    await link.at(press + ms(600));

    // the ticks from +120 to +600 ms: the unanswered STOP and the keepalive on each
    List<Duration> after(Iterable<Sent> sends) => [
      for (final sent in sends)
        if (sent.at > press + ms(100)) sent.at - press,
    ];
    final ticks = [for (var at = 120; at <= 600; at += 20) ms(at)];
    expect(after(link.stops), ticks);
    expect(after(link.joys), ticks);
    expect(link.client.unconfirmedStop, isNotNull, reason: 'the banner from 300 ms');
    expect(link.client.status, LinkStatus.connected);
  });

  testWidgets('the wall clock set back 1 s: the link still reads lost 1.5 s after the robot', (
    tester,
  ) async {
    final link = MemoryLink(tester, steady: true);
    await link.up(); // the robot's last state at 20 ms
    await link.at(ms(100));
    link.wallStep = setBack;
    await link.at(ms(1520));
    expect(link.client.status, LinkStatus.connected);
    await link.at(ms(1540)); // the first tick more than 1.5 s after the last state
    expect(link.client.status, LinkStatus.lost);
  });

  testWidgets('the test message carries the wall clock; its pong is timed on the same clock', (
    tester,
  ) async {
    final link = MemoryLink(tester, steady: true);
    final fake = tester.binding.clock.now();
    expect(fake.difference(DateTime.now()).abs(), greaterThan(const Duration(days: 1)));
    await link.up();
    await link.at(ms(1100));
    final pings = [
      for (final sent in link.sent)
        if (sent.message['t'] == 'ping') sent.message['ts'] as int,
    ];
    expect(pings, isNotEmpty);
    // a time of day: the wall clock's, not the link's own clock (on the fake time here)
    final ping = DateTime.fromMillisecondsSinceEpoch(pings.last);
    expect(ping.difference(DateTime.now()).abs(), lessThan(const Duration(minutes: 1)));

    link.client.debugReceive(utf8.encode(jsonEncode({'t': 'pong', 'ts': pings.last})));
    expect(link.client.rttMs, inInclusiveRange(0, 1000));
  });
}
