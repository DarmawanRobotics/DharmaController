import 'dart:async';
import 'dart:math';

import 'package:flutter_teleop/net/link_timing.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_link.dart';

Duration ms(int n) => Duration(milliseconds: n);

/// The joysticks of [link] from [from] on, as their vx.
List<Object?> vxFrom(MemoryLink link, Duration from) => [
  for (final joy in link.joys)
    if (joy.at >= from) joy.message['vx'],
];

void main() {
  test('the limit: at once 10 ms after the last joystick, else when they end; zero at once', () {
    final last = DateTime.utc(2026, 12, 9, 10);
    expect(JoyLimit.wait(last.add(ms(10)), last, zero: false), Duration.zero);
    expect(JoyLimit.wait(last.add(ms(25)), last, zero: false), Duration.zero);
    expect(JoyLimit.wait(last.add(ms(3)), last, zero: false), ms(7));
    expect(JoyLimit.wait(last, last, zero: false), ms(10));
    expect(JoyLimit.wait(last.add(ms(3)), last, zero: true), Duration.zero);
    expect(
      JoyLimit.wait(last.subtract(ms(500)), last, zero: false),
      Duration.zero,
      reason: 'the clock jumped back',
    );
  });

  testWidgets('1000 changes in 1 s: at most 101 joysticks, the last value within 10 ms', (
    tester,
  ) async {
    final random = Random(23);
    final link = MemoryLink(tester);
    await link.up();
    final from = link.now;
    final times = [
      for (var i = 0; i < 1000; i++) from + Duration(microseconds: random.nextInt(1000000)),
    ]..sort();
    var vx = 0.0;
    for (final (i, at) in times.indexed) {
      await link.at(at);
      if (i % 100 == 0) link.state(); // the telemetry keeps the link up
      vx = (i + 1) / 1000; // never zero: zero goes at once
      link.client.drive(vx, 0, 0);
    }
    final last = link.now;
    await link.at(last + ms(50));

    final joys = [
      for (final joy in link.joys)
        if (joy.at >= from && joy.at <= from + ms(1000)) joy.at,
    ];
    expect(joys.length, lessThanOrEqualTo(101));
    for (var i = 1; i < joys.length; i++) {
      expect(joys[i] - joys[i - 1], greaterThanOrEqualTo(JoyLimit.every));
    }
    final lastValue = link.joys.firstWhere((joy) => joy.message['vx'] == vx);
    expect(lastValue.at, greaterThanOrEqualTo(last));
    expect(lastValue.at - last, lessThanOrEqualTo(JoyLimit.every));
  });

  testWidgets('a zero goes out at once, also right after a joystick', (tester) async {
    final link = MemoryLink(tester);
    await link.up();
    await link.at(ms(61)); // the keepalive went at 60
    link.client.drive(0.4, 0, 0); // waits for 70
    expect(vxFrom(link, ms(61)), isEmpty);
    await link.at(ms(63));
    link.client.drive(0, 0, 0);
    expect(vxFrom(link, ms(61)), [0]);
    expect(link.joys.last.at, ms(63));
    await link.at(ms(120));
    expect(vxFrom(link, ms(61)).every((vx) => vx == 0), isTrue, reason: 'the 0.4 is gone');
  });

  testWidgets('a STOP between a change and its trailing send leaves only zeros', (tester) async {
    final link = MemoryLink(tester);
    await link.up();
    await link.at(ms(61)); // the keepalive went at 60
    link.client.drive(0.5, 0, 0); // waits for 70
    await link.at(ms(64));
    unawaited(link.client.estop());
    await link.at(ms(200));
    final after = vxFrom(link, ms(61));
    expect(after, isNotEmpty);
    expect(after.every((vx) => vx == 0), isTrue);
  });

  testWidgets('every joystick goes through the one send: it sets the last joystick time', (
    tester,
  ) async {
    final link = MemoryLink(tester);
    await link.up(mode: 'auto');
    final client = link.client;
    void sentNow(String path, {double vx = 0}) {
      expect(client.debugLastJoy, tester.binding.clock.now(), reason: path);
      expect(link.joys.last.at, link.now, reason: path);
      expect(link.joys.last.message['vx'], vx, reason: path);
    }

    // the robot answers set_mode remote: the sticks go out at once
    await link.at(ms(45));
    unawaited(client.setMode('remote'));
    await link.at(ms(47));
    final setMode = link.sent.lastWhere((sent) => sent.message['name'] == 'set_mode');
    link.answer(setMode.message['id'] as int, ok: true);
    await link.heard();
    sentNow('set_mode remote');

    await link.at(ms(60));
    sentNow('the keepalive');

    await link.at(ms(71));
    client.drive(0.2, 0, 0);
    sentNow('a change', vx: 0.2);

    await link.at(ms(74));
    client.drive(0.3, 0, 0); // 3 ms after the last joystick: waits for 81
    expect(client.debugLastJoy, tester.binding.clock.now().subtract(ms(3)));
    await link.at(ms(81));
    sentNow('the trailing change', vx: 0.3);

    await link.at(ms(95));
    unawaited(client.estop());
    sentNow('the zero of a STOP');
    await link.at(ms(100));
    sentNow('the copy at +5');
    await link.at(ms(105));
    sentNow('the copy at +10');

    await link.at(ms(110));
    client.disconnect();
    sentNow('the zero of leaving');
  });
}
