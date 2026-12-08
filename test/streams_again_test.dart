import 'package:flutter_teleop/net/link_timing.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_link.dart';

Duration ms(int n) => Duration(milliseconds: n);

/// The stream selections the client sent, the lost ones too.
List<Sent> selections(MemoryLink link) =>
    link.sent.where((sent) => sent.message['t'] == 'streams').toList();

/// Lets the fake time run to [until] with a robot state every 100 ms (the link stays up), and a
/// camera frame with each while [frames].
Future<void> run(MemoryLink link, Duration until, {bool frames = false}) async {
  while (link.now < until) {
    link.state();
    if (frames) link.cameraFrame();
    await link.at(link.now + ms(100) > until ? until : link.now + ms(100));
  }
}

void main() {
  group('the rule', () {
    final t0 = DateTime(2026, 12, 9, 10);
    DateTime at(int n) => t0.add(ms(n));

    test('only while the camera frames are asked for', () {
      expect(StreamsAgain.due(at(5000), camera: false, lastAsk: t0), isFalse);
      expect(StreamsAgain.due(at(5000), camera: true, lastAsk: t0), isTrue);
    });

    test('2 s after the ask, while no camera frame came for 2 s', () {
      expect(StreamsAgain.due(at(1999), camera: true, lastAsk: t0), isFalse);
      expect(StreamsAgain.due(at(2000), camera: true, lastAsk: t0), isTrue);
      expect(StreamsAgain.due(at(3000), camera: true, lastAsk: t0, lastFrame: at(1500)), isFalse);
      expect(StreamsAgain.due(at(3500), camera: true, lastAsk: t0, lastFrame: at(1500)), isTrue);
      // a frame from before the ask says nothing about it
      expect(StreamsAgain.due(at(2000), camera: true, lastAsk: t0, lastFrame: at(-100)), isTrue);
    });

    test('a clock that jumped back waits for the ask again', () {
      expect(StreamsAgain.due(at(-5000), camera: true, lastAsk: t0), isFalse);
    });
  });

  group('the client', () {
    testWidgets('a lost selection that asked for the camera goes again, until its frames come', (
      tester,
    ) async {
      final link = MemoryLink(tester);
      await link.up();
      link.lose = (message) => message['t'] == 'streams';
      link.client.setStreams(camera: true); // the ask after the welcome, lost
      final asked = link.now;
      expect(selections(link).single.lost, isTrue);

      await run(link, asked + ms(1990));
      expect(selections(link), hasLength(1));

      link.lose = null;
      await run(link, asked + ms(2030));
      expect(selections(link), hasLength(2));
      expect(selections(link).last.message['camera'], isTrue);
      expect((selections(link).last.at - asked).inMilliseconds, inInclusiveRange(2000, 2020));

      // the frames come: nothing more
      await run(link, asked + ms(7000), frames: true);
      expect(selections(link), hasLength(2));

      // they stop: again 2 s after the last one
      await run(link, asked + ms(8900));
      expect(selections(link), hasLength(2));
      await run(link, asked + ms(9100));
      expect(selections(link), hasLength(3));
    });

    testWidgets('no selection again while the camera frames are not asked for', (tester) async {
      final link = MemoryLink(tester);
      await link.up();
      link.client.setStreams(camera: false); // WebRTC shows the camera
      final asked = link.now;
      await run(link, asked + ms(10000));
      expect(selections(link), hasLength(1));
    });
  });
}
