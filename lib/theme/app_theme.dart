import 'package:material_ui/material_ui.dart';

import 'palette.dart';
import 'shape.dart';
import 'typography.dart';

/// The Material theme of the palette in use.
ThemeData buildTheme() {
  final light = Palette.light;
  final scheme = (light ? ColorScheme.light : ColorScheme.dark)(
    primary: Palette.remote,
    onPrimary: light ? Colors.white : const Color(0xFF221303),
    secondary: Palette.auto,
    onSecondary: light ? Colors.white : const Color(0xFF04201D),
    error: Palette.stop,
    surface: Palette.panel,
    onSurface: Palette.text,
  );
  const corner = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(Shape.control)),
  );
  final edge = BorderSide(color: Palette.edge);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: Txt.family,
    scaffoldBackgroundColor: Palette.night,
    visualDensity: VisualDensity.compact,
    dividerColor: Palette.line,
    appBarTheme: AppBarTheme(backgroundColor: Palette.bar, elevation: 0),
    cardTheme: CardThemeData(color: Palette.panel, shape: corner, elevation: 0),
    dialogTheme: DialogThemeData(
      backgroundColor: Palette.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(Shape.panel)),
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
        side: WidgetStatePropertyAll(edge),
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
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: Palette.night,
      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(Shape.control))),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(Shape.control)),
        borderSide: edge,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Palette.ink : Palette.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Palette.auto : Palette.raised,
      ),
      trackOutlineColor: WidgetStatePropertyAll(Palette.edge),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: Palette.auto,
      thumbColor: Palette.auto,
      inactiveTrackColor: Palette.raised,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Palette.raised,
      contentTextStyle: Txt.body,
      shape: corner,
      behavior: SnackBarBehavior.floating,
    ),
  );
}
