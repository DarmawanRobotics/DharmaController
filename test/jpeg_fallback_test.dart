import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_test/flutter_test.dart';

/// When the camera asks for the robot's JPEG frames while WebRTC is wanted, on explicit times.
void main() {
  final t0 = DateTime.utc(2026, 12, 9, 10);
  DateTime at(int ms) => t0.add(Duration(milliseconds: ms));

  test('nothing is wanted before an attempt', () {
    expect(JpegFallback().wanted(t0), isFalse);
  });

  test('a first attempt connects without them for 2 s', () {
    final fallback = JpegFallback()..start(t0);
    expect(fallback.wanted(t0), isFalse);
    expect(fallback.wanted(at(1999)), isFalse);
    expect(fallback.wanted(at(2000)), isTrue);
    expect(fallback.wanted(at(9000)), isTrue);
  });

  test('a first frame within 2 s: never wanted', () {
    final fallback = JpegFallback()..start(t0);
    fallback.played(); // at 640 ms, say
    expect(fallback.wanted(at(640)), isFalse);
    expect(fallback.wanted(at(60000)), isFalse);
  });

  test('a first frame after 2 s ends them', () {
    final fallback = JpegFallback()..start(t0);
    expect(fallback.wanted(at(2500)), isTrue);
    fallback.played(); // at 2600 ms
    expect(fallback.wanted(at(2600)), isFalse);
  });

  test('a failure wants them until a frame plays, through the next attempts', () {
    final fallback = JpegFallback()..start(t0);
    fallback.failed(); // at 900 ms
    expect(fallback.wanted(at(900)), isTrue);
    // the next attempt after the 2 s pause: no gap while it connects, however short
    fallback.start(at(2900));
    expect(fallback.wanted(at(2900)), isTrue);
    expect(fallback.wanted(at(4000)), isTrue);
    fallback.failed(); // at 4100 ms
    fallback.start(at(9100)); // after the 5 s pause
    expect(fallback.wanted(at(9100)), isTrue);
    fallback.played(); // at 9700 ms
    expect(fallback.wanted(at(9700)), isFalse);
    // a later attempt for the same endpoint starts afresh: 2 s without them
    fallback.start(at(20000));
    expect(fallback.wanted(at(21999)), isFalse);
    expect(fallback.wanted(at(22000)), isTrue);
  });

  test('a picture that stalls after its first frame wants them again', () {
    final fallback = JpegFallback()..start(t0);
    fallback.played(); // at 700 ms
    expect(fallback.wanted(at(7000)), isFalse);
    fallback.failed(); // the stall rule, at 7000 ms
    expect(fallback.wanted(at(7000)), isTrue);
  });

  test('another endpoint starts over', () {
    final fallback = JpegFallback()..start(t0);
    fallback.failed();
    fallback.failed();
    expect(fallback.wanted(at(5000)), isTrue);
    fallback.reset(); // another camera at 5000 ms, and its first attempt
    fallback.start(at(5000));
    expect(fallback.wanted(at(5000)), isFalse);
    expect(fallback.wanted(at(6999)), isFalse);
    expect(fallback.wanted(at(7000)), isTrue);
  });

  test('failures count from the last frame, for the pause before the next attempt', () {
    final fallback = JpegFallback()..start(t0);
    expect(fallback.failures, 0);
    for (var n = 1; n <= 3; n++) {
      fallback.failed();
      expect(fallback.failures, n);
      fallback.start(at(n * 10000));
    }
    fallback.played();
    expect(fallback.failures, 0);
    fallback.failed();
    expect(fallback.failures, 1);
    fallback.reset();
    expect(fallback.failures, 0);
  });
}
