import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'palette.dart';

/// Barlow Semi Condensed: compact signage letters that stay legible over moving video. The
/// styles take their colours from the palette in use.
abstract final class Txt {
  static const family = 'Barlow';
  static const _tabular = [ui.FontFeature.tabularFigures()];

  // Each style is built once for the palette in use, not at every read: they are read in nearly
  // every build. [Palette.use] forgets them, and the next read takes the new palette's colours.
  static TextStyle? _display, _title, _body, _label, _small, _micro, _figure, _button;

  /// Forgets the styles built for the palette in use; [Palette.use] calls it.
  static void forget() =>
      _display = _title = _body = _label = _small = _micro = _figure = _button = null;

  static TextStyle get display => _display ??= TextStyle(
    fontFamily: family,
    fontSize: 40,
    fontWeight: FontWeight.w700,
    height: 0.95,
    letterSpacing: 1.2,
    color: Palette.text,
  );
  static TextStyle get title => _title ??= TextStyle(
    fontFamily: family,
    fontSize: 18,
    fontWeight: FontWeight.w700,
    height: 1.1,
    color: Palette.text,
  );
  static TextStyle get body => _body ??= TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.25,
    color: Palette.text,
  );
  static TextStyle get label => _label ??= TextStyle(
    fontFamily: family,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1.1,
    color: Palette.text,
  );
  static TextStyle get small => _small ??= TextStyle(
    fontFamily: family,
    fontSize: 13,
    fontWeight: FontWeight.w500,
    height: 1.2,
    color: Palette.muted,
  );

  /// Small capitals over a value: the labels of an instrument panel.
  static TextStyle get micro => _micro ??= TextStyle(
    fontFamily: family,
    fontSize: 11.5,
    fontWeight: FontWeight.w700,
    height: 1.0,
    letterSpacing: 1.3,
    color: Palette.muted,
  );
  static TextStyle get figure => _figure ??= TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 1.0,
    color: Palette.text,
    fontFeatures: _tabular,
  );

  /// The words on a button: the theme's buttons take it, coloured by the button.
  static TextStyle get button => _button ??= TextStyle(
    fontFamily: family,
    fontSize: 15,
    fontWeight: FontWeight.w700,
    height: 1.1,
    letterSpacing: 0.3,
    color: Palette.text,
  );
}
