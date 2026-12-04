import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'palette.dart';

/// Barlow Semi Condensed: compact signage letters that stay legible over moving video. The
/// styles take their colours from the palette in use.
abstract final class Txt {
  static const family = 'Barlow';
  static const _tabular = [ui.FontFeature.tabularFigures()];

  static TextStyle get display => TextStyle(
    fontFamily: family,
    fontSize: 40,
    fontWeight: FontWeight.w700,
    height: 0.95,
    letterSpacing: 1.2,
    color: Palette.text,
  );
  static TextStyle get title => TextStyle(
    fontFamily: family,
    fontSize: 18,
    fontWeight: FontWeight.w700,
    height: 1.1,
    color: Palette.text,
  );
  static TextStyle get body => TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.25,
    color: Palette.text,
  );
  static TextStyle get label => TextStyle(
    fontFamily: family,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1.1,
    color: Palette.text,
  );
  static TextStyle get small => TextStyle(
    fontFamily: family,
    fontSize: 11.5,
    fontWeight: FontWeight.w500,
    height: 1.2,
    color: Palette.muted,
  );

  /// Small capitals over a value: the labels of an instrument panel.
  static TextStyle get micro => TextStyle(
    fontFamily: family,
    fontSize: 9.5,
    fontWeight: FontWeight.w700,
    height: 1.0,
    letterSpacing: 1.3,
    color: Palette.muted,
  );
  static TextStyle get figure => TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 1.0,
    color: Palette.text,
    fontFeatures: _tabular,
  );
}
