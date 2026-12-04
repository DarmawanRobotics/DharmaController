import 'package:flutter/material.dart';

/// One set of the handheld's colours.
class PaletteData {
  const PaletteData({
    required this.brightness,
    required this.night,
    required this.panel,
    required this.glass,
    required this.glassHigh,
    required this.line,
    required this.bar,
    required this.plate,
    required this.raised,
    required this.edge,
    required this.text,
    required this.muted,
    required this.remote,
    required this.auto,
    required this.stop,
    required this.ok,
    required this.caution,
  });

  final Brightness brightness;

  final Color night;
  final Color panel;
  final Color glass;
  final Color glassHigh;
  final Color line;

  /// The status bar, the bottom bar and the rail: solid, a shade above the night.
  final Color bar;

  /// A panel over the video: nearly solid, so text stays readable on any picture.
  final Color plate;

  /// Raised parts in a bar or a panel (an unselected segment, a tile).
  final Color raised;

  /// Panel edges, a little stronger than [line].
  final Color edge;
  final Color text;
  final Color muted;

  /// The operator drives (REMOTE).
  final Color remote;

  /// The robot drives itself (AUTO).
  final Color auto;
  final Color stop;
  final Color ok;
  final Color caution;
}

/// Dark glass over the video: indoors and at night.
const darkPalette = PaletteData(
  brightness: Brightness.dark,
  night: Color(0xFF080D10),
  panel: Color(0xFF111A1F),
  glass: Color(0xA6111A1F),
  glassHigh: Color(0xE6111A1F),
  line: Color(0x24FFFFFF),
  bar: Color(0xFA0C1317),
  plate: Color(0xFC0D151A),
  raised: Color(0xFF17232A),
  edge: Color(0x33FFFFFF),
  text: Color(0xFFF1F4F5),
  muted: Color(0xFF9DA9AF),
  remote: Color(0xFFFF9F43),
  auto: Color(0xFF4FD1C5),
  stop: Color(0xFFFF4D4F),
  ok: Color(0xFF59D98E),
  caution: Color(0xFFF5CD47),
);

/// Colours of the handheld, and one colour per driver. They come from the set in use
/// ([darkPalette] unless [use] picked another), so every widget follows it.
abstract final class Palette {
  static PaletteData _now = darkPalette;

  /// The set in use.
  static PaletteData get now => _now;

  /// Picks the set every colour comes from. The app is built again after it.
  static void use(PaletteData data) => _now = data;

  static Color get night => _now.night;
  static Color get panel => _now.panel;
  static Color get glass => _now.glass;
  static Color get glassHigh => _now.glassHigh;
  static Color get line => _now.line;

  /// The status bar, the bottom bar and the rail: solid, a shade above the night.
  static Color get bar => _now.bar;

  /// A panel over the video: nearly solid, so text stays readable on any picture.
  static Color get plate => _now.plate;

  /// Raised parts in a bar or a panel (an unselected segment, a tile).
  static Color get raised => _now.raised;

  /// Panel edges, a little stronger than [line].
  static Color get edge => _now.edge;
  static Color get text => _now.text;
  static Color get muted => _now.muted;

  /// The operator drives (REMOTE).
  static Color get remote => _now.remote;

  /// The robot drives itself (AUTO).
  static Color get auto => _now.auto;
  static Color get stop => _now.stop;
  static Color get ok => _now.ok;
  static Color get caution => _now.caution;
  static Color forMode(String mode) => mode == 'remote' ? remote : auto;
}
