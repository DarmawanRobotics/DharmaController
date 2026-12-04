/// The primitives of the teleop protocol v2 (X25519, ChaCha20-Poly1305, SHA-256), from
/// `package:cryptography`'s pure Dart implementations, which answer at once: a datagram is
/// sealed or opened where it is sent or received, with no waiting in between.
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

const keySize = 32;
const tagSize = 16;

const _sha256 = DartSha256();
const _hmac = DartHmac(DartSha256());
const _aead = DartChacha20.poly1305Aead();
const _x25519 = DartX25519();

Uint8List sha256(List<int> data) => Uint8List.fromList(_sha256.hashSync(data).bytes);

Uint8List hmacSha256(List<int> key, List<int> data) => Uint8List.fromList(
  _hmac.calculateMacSync(data, secretKeyData: SecretKeyData(key), nonce: const []).bytes,
);

/// Noise's HKDF: [outputs] keys of 32 bytes from a chaining key and new key material.
List<Uint8List> hkdf(List<int> chainingKey, List<int> material, int outputs) {
  final temp = hmacSha256(chainingKey, material);
  final out = <Uint8List>[];
  var last = Uint8List(0);
  for (var i = 1; i <= outputs; i++) {
    last = hmacSha256(temp, [...last, i]);
    out.add(last);
  }
  return out;
}

final _basePoint = Uint8List(keySize)..[0] = 9;

SimplePublicKey _public(List<int> bytes) => SimplePublicKey(bytes, type: KeyPairType.x25519);

/// X25519 of a private key and a public key (RFC 7748).
Uint8List x25519(Uint8List private, Uint8List public) {
  final secret = _x25519.sharedSecretSync(
    keyPairData: SimpleKeyPairData(private, publicKey: _public(public), type: KeyPairType.x25519),
    remotePublicKey: _public(public),
  );
  return Uint8List.fromList((secret as SecretKeyData).bytes);
}

/// The public key of a private key.
Uint8List x25519Public(Uint8List private) => x25519(private, _basePoint);

/// The nonce of Noise's ChaChaPoly: four zero bytes, then the counter, little-endian.
Uint8List nonceOf(int counter) {
  final nonce = ByteData(12)..setUint64(4, counter, Endian.little);
  return nonce.buffer.asUint8List();
}

/// ChaCha20-Poly1305 (RFC 8439): the ciphertext, then the 16-byte tag.
Uint8List aeadSeal(SecretKeyData key, int counter, List<int> aad, List<int> plaintext) {
  final box = _aead.encryptSync(plaintext, secretKey: key, nonce: nonceOf(counter), aad: aad);
  final out = Uint8List(box.cipherText.length + tagSize)
    ..setAll(0, box.cipherText)
    ..setAll(box.cipherText.length, box.mac.bytes);
  return out;
}

/// The plaintext of [sealed], or null when its tag does not match.
Uint8List? aeadOpen(SecretKeyData key, int counter, List<int> aad, Uint8List sealed) {
  if (sealed.length < tagSize) return null;
  final cut = sealed.length - tagSize;
  final box = SecretBox(
    Uint8List.sublistView(sealed, 0, cut),
    nonce: nonceOf(counter),
    mac: Mac(Uint8List.sublistView(sealed, cut)),
  );
  try {
    return Uint8List.fromList(_aead.decryptSync(box, secretKey: key, aad: aad));
  } on SecretBoxAuthenticationError {
    return null;
  }
}

/// [length] bytes from the system's secure random source.
Uint8List randomBytes(int length, [Random? random]) {
  final source = random ?? Random.secure();
  return Uint8List.fromList([for (var i = 0; i < length; i++) source.nextInt(256)]);
}
