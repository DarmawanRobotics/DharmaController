import 'package:material_ui/material_ui.dart';

import 'typography.dart';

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
    required this.veil,
    required this.tint,
    required this.shade,
    required this.ink,
    required this.faint,
    required this.onCaution,
    required this.remoteText,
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

  /// What a see-through panel over the picture is made of; its users set how solid.
  final Color veil;

  /// Lifts a surface a little when laid over it thinly: a chip, a hairline, a grid.
  final Color tint;

  /// Goes under text that sits on the picture itself: a shadow, a chip.
  final Color shade;

  /// Text on a fill of [auto], [ok] or [caution]; on [remote] it is [Palette.onRemote].
  final Color ink;

  /// A mark that is there but not lit: a step still to come.
  final Color faint;

  /// Text and icons on a solid fill of [caution] or [stop]: white on the light set's deep
  /// colours, ink on the dark set's bright ones (white on its yellow is 1.53:1).
  final Color onCaution;

  /// [remote] as text on a panel: the light set's own is too pale on white (3.68:1).
  final Color remoteText;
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
  veil: Color(0xFF0B1216),
  tint: Color(0xFFFFFFFF),
  shade: Color(0xFF000000),
  ink: Color(0xFF080D10),
  faint: Color(0xFF3A4A52),
  onCaution: Color(0xFF080D10),
  remoteText: Color(0xFFFF9F43),
);

/// Paper white with dark text: outdoors, where a dark screen mirrors the sky. The driver
/// colours are deeper than the dark set's, so they read as text on white.
const lightPalette = PaletteData(
  brightness: Brightness.light,
  night: Color(0xFFE9EEF1),
  panel: Color(0xFFFFFFFF),
  glass: Color(0xD9FFFFFF),
  glassHigh: Color(0xF2FFFFFF),
  line: Color(0x24081014),
  bar: Color(0xFAFFFFFF),
  plate: Color(0xFCFFFFFF),
  raised: Color(0xFFE1E8EC),
  edge: Color(0x4D081014),
  text: Color(0xFF0A1216),
  muted: Color(0xFF47565E),
  remote: Color(0xFFD9620A),
  auto: Color(0xFF0A847C),
  stop: Color(0xFFD7262B),
  ok: Color(0xFF12803F),
  caution: Color(0xFF9A6200),
  veil: Color(0xFFFFFFFF),
  tint: Color(0xFF000000),
  shade: Color(0xFFFFFFFF),
  ink: Color(0xFFFFFFFF),
  faint: Color(0xFFB4C0C6),
  onCaution: Color(0xFFFFFFFF),
  remoteText: Color(0xFFB85000),
);

/// The set of a look by its name in the settings: 'dark', else the light one.
PaletteData paletteOf(String look) => look == 'dark' ? darkPalette : lightPalette;

/// Colours of the handheld, and one colour per driver. They come from the set in use
/// ([darkPalette] unless [use] picked another), so every widget follows it.
abstract final class Palette {
  static PaletteData _now = darkPalette;

  /// The set in use.
  static PaletteData get now => _now;

  /// Picks the set every colour comes from, and forgets the text styles made of the old one. The
  /// app is built again after it.
  static void use(PaletteData data) {
    _now = data;
    Txt.forget();
  }

  /// The set in use is a light one.
  static bool get light => _now.brightness == Brightness.light;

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

  /// What a see-through panel over the picture is made of; its users set how solid.
  static Color get veil => _now.veil;

  /// Lifts a surface a little when laid over it thinly: a chip, a hairline, a grid.
  static Color get tint => _now.tint;

  /// Goes under text that sits on the picture itself: a shadow, a chip.
  static Color get shade => _now.shade;

  /// Text on a fill of [auto], [ok] or [caution]; on [remote] it is [onRemote].
  static Color get ink => _now.ink;

  /// A mark that is there but not lit: a step still to come.
  static Color get faint => _now.faint;

  /// Text and icons on a solid fill of [remote], in both looks (4.90:1 on the light set's,
  /// 8.85:1 on the dark set's; white on the light one is 3.68:1).
  static const onRemote = Color(0xFF221303);

  /// Text and icons on a solid fill of [caution] or [stop].
  static Color get onCaution => _now.onCaution;

  /// A deep red for solid fills under white text (6.54:1): a danger banner, a destructive
  /// answer. [stop] stays the red of marks and of the STOP itself.
  static const stopStrong = Color(0xFFB3261E);

  /// [remote] as text on a panel.
  static Color get remoteText => _now.remoteText;

  static Color forMode(String mode) => mode == 'remote' ? remote : auto;
}
