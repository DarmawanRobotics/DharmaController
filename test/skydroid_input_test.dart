import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_teleop/input/skydroid_input.dart';
import 'package:flutter_test/flutter_test.dart';

/// Twelve H12 channels: sticks 1..4, keys A 5 and B 6, switch E 7, keys C 9 and D 10.
List<int> channels({
  int ch1 = 1500,
  int ch2 = 1500,
  int ch3 = 1500,
  int keyA = 1050,
  int keyB = 1050,
  int e = 1050,
}) => [ch1, ch2, ch3, 1500, keyA, keyB, e, 1500, 1050, 1050, 1500, 1500];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized(); // the fake Android side, outside fake time

  test('the H12 channels become axes, the middle is zero', () {
    final input = SkydroidInput()..onEvent(channels(ch1: 1950, ch2: 1275));
    expect(input.live, isTrue);
    expect(input.axis(1), 1.0);
    expect(input.axis(2), closeTo(-0.5, 1e-9));
    expect(input.axis(2, invert: true), closeTo(0.5, 1e-9));
    expect(input.axis(3), 0.0);
    expect(input.axis(13), 0.0); // no such channel
  });

  test('a key counts once when it goes down, the E switch sets the speed level', () async {
    final input = SkydroidInput();
    final keys = <SkydroidKey>[];
    final levels = <int>[];
    input.presses.listen(keys.add);
    input.levels.listen(levels.add);
    input.onEvent(channels());
    input.onEvent(channels(keyB: 1950));
    input.onEvent(channels(keyB: 1950)); // still held
    input.onEvent(channels(keyA: 1950, e: 1500));
    input.onEvent(channels(e: 1950));
    await Future<void>.delayed(Duration.zero);
    expect(keys, [SkydroidKey.b, SkydroidKey.a]);
    expect(levels, [1, 2, 3]);
  });

  test('the link state comes as text and junk is ignored', () {
    final input = SkydroidInput()
      ..onEvent('connected')
      ..onEvent(42)
      ..onEvent(<Object?>[]);
    expect(input.state, 'connected');
    expect(input.channels, isEmpty);
    expect(input.live, isFalse);
    expect(SkydroidInput.levelOf(const [1500]), isNull);
  });

  test('without the Android side (tests, desktop) nothing starts', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final input = SkydroidInput();
    await input.start(force: true);
    expect(input.available, isFalse);
    expect(input.device, 'none');
    expect(input.live, isFalse);
  });

  group('how fast the SDK answers, every 10 s', () {
    const methods = MethodChannel('robot/skydroid');
    const events = EventChannel('robot/skydroid/channels');
    const window = {
      'n': 498,
      'p50_ms': 4.26,
      'p95_ms': 7.91,
      'p99_ms': 12.0,
      'max_ms': 31.04,
      'skipped': 3,
    };
    late List<String> lines;
    late int asked;
    late int listens;

    /// The Android side of a handheld whose SDK knows it, or not ([available]), with sdkStats
    /// answered by [stats] and counted in [asked], the subscriptions to the channel values in
    /// [listens]; what debugPrint prints goes to [lines].
    void android({bool available = true, required Object? Function() stats}) {
      lines = [];
      asked = 0;
      listens = 0;
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(methods, (call) async {
        switch (call.method) {
          case 'available':
            return available;
          case 'device':
            return available ? 'H12' : 'UNKNOWN';
          case 'sdkStats':
            asked++;
            return stats();
        }
        return null;
      });
      messenger.setMockStreamHandler(
        events,
        MockStreamHandler.inline(onListen: (_, _) => listens++),
      );
      final before = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => lines.add(message ?? '');
      addTearDown(() {
        debugPrint = before;
        messenger.setMockMethodCallHandler(methods, null);
        messenger.setMockStreamHandler(events, null);
      });
    }

    test('logged every 10 s while the sticks are read, until they stop', () {
      fakeAsync((async) {
        android(stats: () => window);
        final input = SkydroidInput()..start();
        async.elapse(const Duration(milliseconds: 9999));
        expect(asked, 0);
        async.elapse(const Duration(milliseconds: 1));
        expect(asked, 1);
        expect(lines, [
          '[timing] sdk 10s n=498 p50_ms=4.3 p95_ms=7.9 p99_ms=12.0 max_ms=31.0 skipped=3',
        ]);
        async.elapse(const Duration(seconds: 20));
        expect(asked, 3);
        expect(lines, hasLength(3));
        input.dispose(); // the reading stops
        async.elapse(const Duration(minutes: 1));
        expect(asked, 3);
      });
    });

    test('not asked while the sticks are not read', () {
      fakeAsync((async) {
        android(available: false, stats: () => window); // not a Skydroid handheld
        final input = SkydroidInput()..start();
        async.elapse(const Duration(minutes: 1));
        expect(asked, 0);
        expect(lines, isEmpty);
        input.dispose();
      });
    });

    test('n 0 on the pushed path; nothing without the SDK; quiet on errors', () {
      fakeAsync((async) {
        final answers = <Object? Function()>[
          // the H16 pushes its channels: nothing asked, nothing timed
          () => {'n': 0, 'p50_ms': 0.0, 'p95_ms': 0.0, 'p99_ms': 0.0, 'max_ms': 0.0, 'skipped': 0},
          () => <String, Object?>{}, // the build without the SDK
          () => throw PlatformException(code: 'error'),
          () => throw MissingPluginException(),
        ];
        android(stats: () => answers[asked - 1]());
        final input = SkydroidInput()..start();
        async.elapse(const Duration(seconds: 40));
        expect(asked, 4);
        expect(lines, [
          '[timing] sdk 10s n=0 p50_ms=0.0 p95_ms=0.0 p99_ms=0.0 max_ms=0.0 skipped=0',
        ]);
        input.dispose();
      });
    });

    test('one poller when the sticks are read again, forced', () async {
      final async = FakeAsync();
      late SkydroidInput input;
      async.run((_) {
        android(stats: () => window);
        input = SkydroidInput()..start();
      });
      async.elapse(const Duration(seconds: 5));
      async.run((_) => input.start(force: true)); // the G12 chosen in the settings
      async.flushMicrotasks();
      // the old subscription's cancel completes in the root zone, outside fake time
      await Future<void>.value();
      expect(listens, 2); // subscribed again at 5 s
      async.elapse(const Duration(seconds: 10));
      expect(asked, 1); // at 10 s; a second poller would ask at 15 s too
      async.elapse(const Duration(seconds: 10));
      expect(asked, 2);
      expect(lines, hasLength(2));
      async.run((_) => input.dispose());
      async.elapse(const Duration(minutes: 1));
      expect(asked, 2);
    });
  });
}
