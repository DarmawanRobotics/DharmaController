import 'package:flutter_teleop/protocol/v2/replay_window.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('takes each counter once, in any order', () {
    final window = ReplayWindow();
    for (final counter in [0, 1, 5, 3]) {
      expect(window.fresh(counter), isTrue, reason: '$counter');
      window.mark(counter);
    }
    for (final counter in [0, 1, 3, 5]) {
      expect(window.fresh(counter), isFalse, reason: '$counter again');
    }
    expect([2, 4, 6].every(window.fresh), isTrue);
  });

  test('nothing older than the window, taken or not', () {
    final window = ReplayWindow()..mark(5);
    window.mark(5 + ReplayWindow.size);
    expect(window.fresh(5), isFalse);
    expect(window.fresh(4), isFalse);
    expect(window.fresh(6), isTrue);
    expect(window.fresh(5 + ReplayWindow.size - 1), isTrue);
    expect(window.fresh(-1), isFalse);
  });

  test('a jump far ahead forgets what was behind it', () {
    final window = ReplayWindow();
    for (var counter = 0; counter < 40; counter++) {
      window.mark(counter);
    }
    window.mark(1 << 40);
    expect(window.fresh(1 << 40), isFalse);
    expect(window.fresh((1 << 40) - 1), isTrue);
    expect(window.fresh((1 << 40) - ReplayWindow.size + 1), isTrue);
    expect(window.fresh((1 << 40) - ReplayWindow.size), isFalse);
    expect(window.fresh(39), isFalse);
  });

  test('a long run in order, with every counter repeated', () {
    final window = ReplayWindow();
    for (var counter = 0; counter < 5000; counter++) {
      expect(window.fresh(counter), isTrue);
      window.mark(counter);
      expect(window.fresh(counter), isFalse);
      if (counter > 3) expect(window.fresh(counter - 3), isFalse);
    }
  });
}
