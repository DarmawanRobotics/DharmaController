import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show SecretKeyData;
import 'package:flutter_teleop/protocol/v2/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/hex.dart';

void main() {
  test('X25519 gives the keys of RFC 7748', () {
    final alice = unhex('77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a');
    final bob = unhex('5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb');
    expect(
      hex(x25519Public(alice)),
      '8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a',
    );
    expect(
      hex(x25519Public(bob)),
      'de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f',
    );
    const shared = '4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742';
    expect(hex(x25519(alice, x25519Public(bob))), shared);
    expect(hex(x25519(bob, x25519Public(alice))), shared);
  });

  test('the seal is ChaCha20-Poly1305 with the counter as the nonce', () {
    final key = SecretKeyData(List.generate(32, (i) => 0x80 + i));
    final aad = unhex('50515253c0c1c2c3c4c5c6c7');
    final text = 'the robot stops'.codeUnits;
    final sealed = aeadSeal(key, 7, aad, text);
    expect(sealed.length, text.length + tagSize);
    expect(aeadOpen(key, 7, aad, sealed), text);
    expect(aeadOpen(key, 8, aad, sealed), isNull, reason: 'another counter');
    expect(aeadOpen(key, 7, [...aad, 0], sealed), isNull, reason: 'other associated data');
    expect(
      aeadOpen(SecretKeyData(List.filled(32, 1)), 7, aad, sealed),
      isNull,
      reason: 'another key',
    );
    for (var i = 0; i < sealed.length; i++) {
      final changed = Uint8List.fromList(sealed)..[i] ^= 0x01;
      expect(aeadOpen(key, 7, aad, changed), isNull, reason: 'byte $i changed');
    }
    expect(aeadOpen(key, 7, aad, Uint8List(tagSize - 1)), isNull);
  });

  test('HKDF gives as many keys as asked, each from the one before', () {
    final keys = hkdf(List.filled(32, 1), List.filled(32, 2), 3);
    expect(keys.map((k) => k.length), [32, 32, 32]);
    expect(hex(keys[0]), hex(hkdf(List.filled(32, 1), List.filled(32, 2), 2)[0]));
    expect(hex(keys[1]), isNot(hex(keys[0])));
  });
}
