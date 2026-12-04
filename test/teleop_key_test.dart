import 'package:flutter_teleop/protocol/v2/key.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const text = '5c1e0b1f6d0a4c27a3f1e98d2b74c6509e8f7a6b5c4d3e2f1a0b9c8d7e6f5a4b';

  test('is 64 hex digits, spaces and colons between them allowed', () {
    final key = parseTeleopKey(text)!;
    expect(key.length, 32);
    expect(key.first, 0x5C);
    expect(formatTeleopKey(key), text);
    expect(parseTeleopKey(text.toUpperCase()), key);
    expect(parseTeleopKey('  5c1e 0b1f ${text.substring(8)}\n'), key);
    final pairs = [for (var i = 0; i < 64; i += 2) text.substring(i, i + 2)];
    expect(parseTeleopKey(pairs.join(':')), key);
  });

  test('anything else is no key', () {
    expect(parseTeleopKey(''), isNull);
    expect(parseTeleopKey(text.substring(2)), isNull, reason: 'too short');
    expect(parseTeleopKey('${text}00'), isNull, reason: 'too long');
    expect(parseTeleopKey('${text.substring(0, 63)}g'), isNull, reason: 'not a hex digit');
    expect(parseTeleopKey('0x$text'), isNull);
    expect(parseTeleopKey(text.replaceRange(8, 8, '-')), isNull);
    expect(parseTeleopKey('password'), isNull);
  });

  test('a new key is a key, and another one each time', () {
    final first = generateTeleopKey();
    expect(parseTeleopKey(first), isNotNull);
    expect(generateTeleopKey(), isNot(first));
  });
}
