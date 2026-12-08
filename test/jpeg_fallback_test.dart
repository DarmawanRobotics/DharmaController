import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_test/flutter_test.dart';

/// When the camera asks for the robot's JPEG frames while WebRTC is wanted, and the timing line
/// of each attempt, on explicit times.
void main() {
  final t0 = DateTime.utc(2026, 12, 9, 10);
  DateTime at(int ms) => t0.add(Duration(milliseconds: ms));

  group('wanted', () {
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
      fallback.played(at(640));
      expect(fallback.wanted(at(640)), isFalse);
      expect(fallback.wanted(at(60000)), isFalse);
    });

    test('a first frame after 2 s ends them', () {
      final fallback = JpegFallback()..start(t0);
      expect(fallback.wanted(at(2500)), isTrue);
      fallback.played(at(2600));
      expect(fallback.wanted(at(2600)), isFalse);
    });

    test('a failure wants them until a frame plays, through the next attempts', () {
      final fallback = JpegFallback()..start(t0);
      fallback.failed(at(900));
      expect(fallback.wanted(at(900)), isTrue);
      // the next attempt after the 2 s pause: no gap while it connects, however short
      fallback.start(at(2900));
      expect(fallback.wanted(at(2900)), isTrue);
      expect(fallback.wanted(at(4000)), isTrue);
      fallback.failed(at(4100));
      fallback.start(at(9100)); // after the 5 s pause
      expect(fallback.wanted(at(9100)), isTrue);
      fallback.played(at(9700));
      expect(fallback.wanted(at(9700)), isFalse);
      // a later attempt for the same endpoint starts afresh: 2 s without them
      fallback.start(at(20000));
      expect(fallback.wanted(at(21999)), isFalse);
      expect(fallback.wanted(at(22000)), isTrue);
    });

    test('a picture that stalls after its first frame wants them again', () {
      final fallback = JpegFallback()..start(t0);
      fallback.played(at(700));
      expect(fallback.wanted(at(7000)), isFalse);
      fallback.failed(at(7000)); // the stall rule
      expect(fallback.wanted(at(7000)), isTrue);
    });

    test('another endpoint starts over', () {
      final fallback = JpegFallback()..start(t0);
      fallback.failed(at(100));
      fallback.start(at(2100));
      fallback.failed(at(2200));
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
        fallback.failed(at(n * 10000 - 100));
        expect(fallback.failures, n);
        fallback.start(at(n * 10000));
      }
      fallback.played(at(30500));
      expect(fallback.failures, 0);
      fallback.failed(at(40000));
      expect(fallback.failures, 1);
      fallback.reset();
      expect(fallback.failures, 0);
    });
  });

  group('timing line', () {
    test('an attempt that plays within 2 s: WebRTC alone', () {
      final fallback = JpegFallback()..start(t0, camera: 'front', path: 'video4');
      fallback.iceGathered(const Duration(milliseconds: 35));
      expect(
        fallback.played(at(640)),
        '[timing] video cam=front path=video4 ice_ms=35 first_frame_ms=640 jpeg=0',
      );
    });

    test('an attempt that plays after 2 s asked for the JPEG frames meanwhile', () {
      final fallback = JpegFallback()..start(t0, camera: 'rear', path: 'video0');
      fallback.iceGathered(const Duration(milliseconds: 901)); // the gathering ran into its cap
      expect(
        fallback.played(at(2300)),
        '[timing] video cam=rear path=video0 ice_ms=901 first_frame_ms=2300 jpeg=1',
      );
    });

    test('attempts that fail first, the second one after a failure', () {
      final fallback = JpegFallback()..start(t0, camera: 'left', path: 'video2');
      fallback.iceGathered(const Duration(milliseconds: 12));
      expect(
        fallback.failed(at(1500)),
        '[timing] video cam=left path=video2 ice_ms=12 first_frame_ms=- jpeg=0',
      );
      // the next one fails before its ICE gathering ends
      fallback.start(at(3500), camera: 'left', path: 'video2');
      expect(
        fallback.failed(at(3600)),
        '[timing] video cam=left path=video2 ice_ms=- first_frame_ms=- jpeg=1',
      );
      // and the one after it plays, still with the JPEG frames until then
      fallback.start(at(8600), camera: 'left', path: 'video2');
      fallback.iceGathered(const Duration(milliseconds: 20));
      expect(
        fallback.played(at(9000)),
        '[timing] video cam=left path=video2 ice_ms=20 first_frame_ms=400 jpeg=1',
      );
    });

    test('a first attempt that fails after 2 s had the JPEG frames', () {
      final fallback = JpegFallback()..start(t0, camera: 'front', path: 'video4');
      fallback.iceGathered(const Duration(milliseconds: 30));
      expect(
        fallback.failed(at(20000)),
        '[timing] video cam=front path=video4 ice_ms=30 first_frame_ms=- jpeg=1',
      );
    });

    test('one line per attempt: none for a stall after the first frame', () {
      final fallback = JpegFallback()..start(t0, camera: 'front', path: 'video4');
      expect(fallback.played(at(500)), isNotNull);
      expect(fallback.failed(at(9000)), isNull);
      expect(fallback.played(at(9100)), isNull); // no attempt connects
    });

    test('a robot that names no camera, a path in parts', () {
      final fallback = JpegFallback()..start(t0, path: 'robot/front');
      expect(
        fallback.played(at(800)),
        '[timing] video cam=- path=robot/front ice_ms=- first_frame_ms=800 jpeg=0',
      );
    });
  });
}
