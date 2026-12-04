/// The header of every datagram of the teleop protocol v2 (docs/protocol-v2.md, section 2).
library;

import 'dart:typed_data';

const apciSize = 16;
const apciStart = 0x68;
const protocolVersion = 2;

/// What an APDU is, by the last bits of an IEC 60870-5-104 control field.
abstract final class ApduFormat {
  /// Information: the body is a sealed ASDU.
  static const information = 0x00;

  /// Unnumbered: the handshake and the end of a session.
  static const unnumbered = 0x03;
}

/// The functions of an unnumbered APDU.
abstract final class UFunction {
  /// The handheld starts a session: Noise message 1.
  static const startAct = 0x07;

  /// The robot's answer: Noise message 2.
  static const startCon = 0x0B;

  /// The robot refuses the handshake: one reason byte, not sealed.
  static const startRej = 0x0F;

  /// The session ends: sealed, nothing inside.
  static const stopAct = 0x13;
}

/// Why a robot refuses a handshake.
abstract final class RejectReason {
  /// The request was not made with this robot's key.
  static const key = 1;

  /// The robot does not speak the request's version.
  static const version = 2;
}

/// Start byte, version, format, control, session number and counter: 16 bytes, little-endian.
class Apci {
  const Apci({
    required this.format,
    this.control = 0,
    required this.session,
    this.counter = 0,
    this.version = protocolVersion,
  });

  const Apci.information(this.session, this.counter)
    : format = ApduFormat.information,
      control = 0,
      version = protocolVersion;

  const Apci.unnumbered(this.control, this.session, [this.counter = 0])
    : format = ApduFormat.unnumbered,
      version = protocolVersion;

  /// The header of [datagram]; null when it is no APDU (too short, another start byte, or a
  /// counter past 2^63, which no sender reaches).
  static Apci? parse(Uint8List datagram) {
    if (datagram.length < apciSize || datagram[0] != apciStart) return null;
    final view = ByteData.sublistView(datagram, 0, apciSize);
    final counter = view.getUint64(8, Endian.little);
    if (counter < 0) return null;
    return Apci(
      version: view.getUint8(1),
      format: view.getUint8(2),
      control: view.getUint8(3),
      session: view.getUint32(4, Endian.little),
      counter: counter,
    );
  }

  final int version;
  final int format;

  /// The function of an unnumbered APDU; 0 in an information APDU.
  final int control;

  /// The session's number, picked at random by the handheld.
  final int session;

  /// The number of this sealed APDU in its direction: the nonce of its seal.
  final int counter;

  bool get isInformation => format == ApduFormat.information;
  bool isFunction(int function) => format == ApduFormat.unnumbered && control == function;

  Uint8List encode() {
    final view = ByteData(apciSize)
      ..setUint8(0, apciStart)
      ..setUint8(1, version)
      ..setUint8(2, format)
      ..setUint8(3, control)
      ..setUint32(4, session, Endian.little)
      ..setUint64(8, counter, Endian.little);
    return view.buffer.asUint8List();
  }
}
