import 'dart:ui' as ui;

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

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    primary: Palette.remote,
    onPrimary: Color(0xFF221303),
    secondary: Palette.auto,
    onSecondary: Color(0xFF04201D),
    error: Palette.stop,
    surface: Palette.panel,
    onSurface: Palette.text,
  );
  const corner = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(6)));
  const edge = BorderSide(color: Palette.edge);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: Txt.family,
    scaffoldBackgroundColor: Palette.night,
    visualDensity: VisualDensity.compact,
    dividerColor: Palette.line,
    appBarTheme: const AppBarTheme(backgroundColor: Palette.bar, elevation: 0),
    cardTheme: const CardThemeData(color: Palette.panel, shape: corner, elevation: 0),
    dialogTheme: const DialogThemeData(
      backgroundColor: Palette.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        side: edge,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: corner,
        textStyle: Txt.label.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(shape: corner, side: edge, foregroundColor: Palette.text),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: corner)),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(corner),
        side: const WidgetStatePropertyAll(edge),
        textStyle: WidgetStatePropertyAll(
          Txt.label.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.4),
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? Palette.text : Palette.night,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? Palette.night : Palette.muted,
        ),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: Palette.night,
      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(6))),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(6)),
        borderSide: edge,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Palette.night : Palette.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Palette.auto : Palette.raised,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Palette.edge),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: Palette.auto,
      thumbColor: Palette.auto,
      inactiveTrackColor: Palette.raised,
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Palette.raised,
      contentTextStyle: Txt.body,
      shape: corner,
      behavior: SnackBarBehavior.floating,
    ),
  );
}
