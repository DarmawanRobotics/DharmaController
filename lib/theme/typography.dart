import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'palette.dart';

/// Barlow Semi Condensed: compact signage letters that stay legible over moving video.
abstract final class Txt {
  static const family = 'Barlow';
  static const _tabular = [ui.FontFeature.tabularFigures()];

  static const display = TextStyle(
    fontFamily: family,
    fontSize: 40,
    fontWeight: FontWeight.w700,
    height: 0.95,
    letterSpacing: 1.2,
    color: Palette.text,
  );
  static const title = TextStyle(
    fontFamily: family,
    fontSize: 18,
    fontWeight: FontWeight.w700,
    height: 1.1,
    color: Palette.text,
  );
  static const body = TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.25,
    color: Palette.text,
  );
  static const label = TextStyle(
    fontFamily: family,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1.1,
    color: Palette.text,
  );
  static const small = TextStyle(
    fontFamily: family,
    fontSize: 11.5,
    fontWeight: FontWeight.w500,
    height: 1.2,
    color: Palette.muted,
  );

  /// Small capitals over a value: the labels of an instrument panel.
  static const micro = TextStyle(
    fontFamily: family,
    fontSize: 9.5,
    fontWeight: FontWeight.w700,
    height: 1.0,
    letterSpacing: 1.3,
    color: Palette.muted,
  );
  static const figure = TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 1.0,
    color: Palette.text,
    fontFeatures: _tabular,
  );
}
