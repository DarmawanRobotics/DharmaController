import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show SecretKeyData;

import 'apci.dart';
import 'asdu.dart';
import 'crypto.dart';
import 'noise.dart';
import 'replay_window.dart';

/// One session's keys and counters at one end (docs/protocol-v2.md, section 4): seals what
/// goes out, each APDU under the next counter, and opens what comes in once.
class SecureChannel {
  SecureChannel({required this.session, required SessionKeys keys})
    : _send = SecretKeyData(keys.send),
      _receive = SecretKeyData(keys.receive);

  /// The session's number, in the header of each of its APDUs.
  final int session;

  final SecretKeyData _send;
  final SecretKeyData _receive;
  final _window = ReplayWindow();
  int _counter = 0;

  /// An information APDU with [asdu] sealed inside.
  Uint8List seal(Asdu asdu) => _sealed(Apci.information(session, _counter++), asdu.encode());

  /// The `STOPDT act` that ends the session: sealed, nothing inside.
  Uint8List sealStop() =>
      _sealed(Apci.unnumbered(UFunction.stopAct, session, _counter++), const []);

  /// The header in the clear, then the body sealed with the header as associated data.
  Uint8List _sealed(Apci apci, List<int> body) {
    final head = apci.encode();
    final sealed = aeadSeal(_send, apci.counter, head, body);
    return Uint8List(apciSize + sealed.length)
      ..setAll(0, head)
      ..setAll(apciSize, sealed);
  }

  /// What is sealed in [datagram], whose header is [apci]. Null when it was not sealed by the
  /// other end of this session, came before, or is older than the window.
  Uint8List? open(Apci apci, Uint8List datagram) {
    if (apci.session != session || !_window.fresh(apci.counter)) return null;
    final body = aeadOpen(
      _receive,
      apci.counter,
      Uint8List.sublistView(datagram, 0, apciSize),
      Uint8List.sublistView(datagram, apciSize),
    );
    if (body == null) return null;
    _window.mark(apci.counter);
    return body;
  }
}
