import 'package:flutter/material.dart';

/// Colours of the handheld: dark glass over the video, and one colour per driver.
abstract final class Palette {
  static const night = Color(0xFF080D10);
  static const panel = Color(0xFF111A1F);
  static const glass = Color(0xA6111A1F);
  static const glassHigh = Color(0xE6111A1F);
  static const line = Color(0x24FFFFFF);

  /// The status bar, the bottom bar and the rail: solid, a shade above the night.
  static const bar = Color(0xFA0C1317);

  /// A panel over the video: nearly solid, so text stays readable on any picture.
  static const plate = Color(0xFC0D151A);

  /// Raised parts in a bar or a panel (an unselected segment, a tile).
  static const raised = Color(0xFF17232A);

  /// Panel edges, a little stronger than [line].
  static const edge = Color(0x33FFFFFF);
  static const text = Color(0xFFF1F4F5);
  static const muted = Color(0xFF9DA9AF);

  /// The operator drives (REMOTE).
  static const remote = Color(0xFFFF9F43);

  /// The robot drives itself (AUTO).
  static const auto = Color(0xFF4FD1C5);
  static const stop = Color(0xFFFF4D4F);
  static const ok = Color(0xFF59D98E);
  static const caution = Color(0xFFF5CD47);

  static Color forMode(String mode) => mode == 'remote' ? remote : auto;
}
