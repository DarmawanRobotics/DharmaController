import 'package:flutter/material.dart';

import 'palette.dart';
import 'typography.dart';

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
  const corner = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12)));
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(8)), side: edge),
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
      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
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
