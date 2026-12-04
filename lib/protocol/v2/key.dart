/// The key of the teleop protocol v2 as people handle it: 32 bytes, written as 64 hex digits.
library;

import 'dart:math';
import 'dart:typed_data';

import 'crypto.dart';

/// Reads a key. Spaces and colons between the digits are fine ("5c1e 0b1f …", "5c:1e:…").
/// Null for anything else: fewer or more than 64 digits, or a character that is not one.
Uint8List? parseTeleopKey(String text) {
  final digits = text.replaceAll(RegExp(r'[\s:]'), '');
  if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(digits)) return null;
  return Uint8List.fromList([
    for (var i = 0; i < digits.length; i += 2) int.parse(digits.substring(i, i + 2), radix: 16),
  ]);
}

/// A key as text: 64 lowercase hex digits.
String formatTeleopKey(List<int> key) =>
    key.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

/// A new random key as text, to set on a robot and on the handhelds that may drive it.
String generateTeleopKey([Random? random]) => formatTeleopKey(randomBytes(keySize, random));
