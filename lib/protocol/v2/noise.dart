/// The handshake of the teleop protocol v2 (docs/protocol-v2.md, section 3):
/// `Noise_NNpsk0_25519_ChaChaPoly_SHA256`. Each side makes a fresh X25519 key for the session
/// and the 32-byte key both hold goes in before anything else, so only a holder of the key gets
/// through and what was recorded stays unreadable when the key leaks later.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show SecretKeyData;

import 'crypto.dart';

const noiseName = 'Noise_NNpsk0_25519_ChaChaPoly_SHA256';
const _prologue = 'pashupati-teleop-v2';

/// A handshake message: an ephemeral public key and the tag of an empty payload.
const handshakeSize = keySize + tagSize;

/// The transport keys of a session, as one end uses them.
class SessionKeys {
  const SessionKeys({required this.send, required this.receive});

  final Uint8List send;
  final Uint8List receive;
}

/// Noise's symmetric state: the handshake hash, the chaining key and the current cipher key.
class _Noise {
  /// [apci]: the header of the `STARTDT act`, which both sides have before they start.
  _Noise(Uint8List key, Uint8List apci) : _h = sha256(ascii.encode(noiseName)) {
    _ck = _h;
    _mixHash([...ascii.encode(_prologue), ...apci]);
    // psk0: the key is the first token of the first message
    final [ck, temp, k] = hkdf(_ck, key, 3);
    _ck = ck;
    _mixHash(temp);
    _k = k;
  }

  _Noise._copy(_Noise other) : _h = other._h, _ck = other._ck, _k = other._k, _n = other._n;

  Uint8List _h;
  late Uint8List _ck;
  late Uint8List _k;
  int _n = 0;

  _Noise copy() => _Noise._copy(this);

  void _mixHash(List<int> data) => _h = sha256([..._h, ...data]);

  void mixKey(List<int> material) {
    final [ck, k] = hkdf(_ck, material, 2);
    _ck = ck;
    _k = k;
    _n = 0;
  }

  /// An `e` token: with a pre-shared key it goes into the chaining key too.
  void ephemeral(Uint8List public) {
    _mixHash(public);
    mixKey(public);
  }

  /// Mixes in what the two ephemeral keys share; false for a point of low order (no secret).
  bool agree(Uint8List private, Uint8List public) {
    final secret = x25519(private, public);
    if (secret.every((byte) => byte == 0)) return false;
    mixKey(secret);
    return true;
  }

  Uint8List encryptAndHash(List<int> plaintext) {
    final sealed = aeadSeal(SecretKeyData(_k), _n++, _h, plaintext);
    _mixHash(sealed);
    return sealed;
  }

  Uint8List? decryptAndHash(Uint8List sealed) {
    final plaintext = aeadOpen(SecretKeyData(_k), _n, _h, sealed);
    if (plaintext == null) return null;
    _n++;
    _mixHash(sealed);
    return plaintext;
  }

  /// The transport keys: the initiator's sending key, then the responder's.
  (Uint8List, Uint8List) split() {
    final [first, second] = hkdf(_ck, const [], 2);
    return (first, second);
  }
}

/// The handheld's half of a handshake.
class Initiator {
  /// [apci]: the encoded header the request goes out under. [ephemeral]: a fixed private key,
  /// for tests only.
  Initiator({required Uint8List key, required Uint8List apci, Uint8List? ephemeral})
    : _noise = _Noise(key, apci),
      _private = ephemeral ?? randomBytes(keySize) {
    final public = x25519Public(_private);
    _noise.ephemeral(public);
    message = Uint8List.fromList([...public, ..._noise.encryptAndHash(const [])]);
  }

  final _Noise _noise;
  final Uint8List _private;

  /// Noise message 1: the body of the `STARTDT act`.
  late final Uint8List message;

  /// Reads the robot's answer (the body of a `STARTDT con`). Null when it is not the answer of
  /// a robot with the key; the handshake can still take the right answer after that.
  SessionKeys? finish(Uint8List answer) {
    if (answer.length != handshakeSize) return null;
    final noise = _noise.copy();
    final theirs = Uint8List.sublistView(answer, 0, keySize);
    noise.ephemeral(theirs);
    if (!noise.agree(_private, theirs)) return null;
    if (noise.decryptAndHash(Uint8List.sublistView(answer, keySize)) == null) return null;
    final (toRobot, toHandheld) = noise.split();
    return SessionKeys(send: toRobot, receive: toHandheld);
  }
}

/// The robot's answer to a request, and the keys of the session it would make.
class Response {
  const Response(this.message, this.keys);

  /// Noise message 2: the body of the `STARTDT con`.
  final Uint8List message;
  final SessionKeys keys;
}

/// The robot's half of a handshake: reads the body of a `STARTDT act` that came under [apci].
/// Null when it was not made with [key]. [ephemeral]: a fixed private key, for tests only.
Response? respond({
  required Uint8List key,
  required Uint8List apci,
  required Uint8List message,
  Uint8List? ephemeral,
}) {
  if (message.length != handshakeSize) return null;
  final noise = _Noise(key, apci);
  final theirs = Uint8List.sublistView(message, 0, keySize);
  noise.ephemeral(theirs);
  if (noise.decryptAndHash(Uint8List.sublistView(message, keySize)) == null) return null;
  final private = ephemeral ?? randomBytes(keySize);
  final public = x25519Public(private);
  noise.ephemeral(public);
  if (!noise.agree(private, theirs)) return null;
  final answer = Uint8List.fromList([...public, ...noise.encryptAndHash(const [])]);
  final (toRobot, toHandheld) = noise.split();
  return Response(answer, SessionKeys(send: toHandheld, receive: toRobot));
}
