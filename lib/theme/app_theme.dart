import 'package:material_ui/material_ui.dart';

import 'palette.dart';
import 'shape.dart';
import 'spacing.dart';
import 'typography.dart';

/// The Material theme of the palette in use. Sized for a thumb in a glove: every button, icon
/// button and switch is at least [Hit.min] to touch, the standard density, not the compact one.
ThemeData buildTheme() {
  final light = Palette.light;
  final scheme = (light ? ColorScheme.light : ColorScheme.dark)(
    primary: Palette.remote,
    onPrimary: Palette.onRemote,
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
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    dividerColor: Palette.line,
    appBarTheme: AppBarTheme(backgroundColor: Palette.bar, elevation: 0),
    cardTheme: CardThemeData(color: Palette.panel, shape: corner, elevation: 0),
    dialogTheme: DialogThemeData(
      backgroundColor: Palette.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(Shape.panel)),
        side: edge,
      ),
      titleTextStyle: Txt.title.copyWith(fontSize: 20),
      contentTextStyle: Txt.body.copyWith(fontSize: 16),
      actionsPadding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.l),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: corner, minimumSize: _button, textStyle: Txt.button),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: corner,
        side: edge,
        foregroundColor: Palette.text,
        minimumSize: _button,
        textStyle: Txt.button,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: corner, minimumSize: _button, textStyle: Txt.button),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size.square(Hit.min)),
    ),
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
    // a row with a switch is pressed as a whole
    listTileTheme: const ListTileThemeData(minTileHeight: Hit.glove),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Palette.ink : Palette.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Palette.auto : Palette.raised,
      ),
      trackOutlineColor: WidgetStatePropertyAll(Palette.edge),
    ),
    // a thumb to find with a glove, and as much to touch around it
    sliderTheme: SliderThemeData(
      activeTrackColor: Palette.auto,
      thumbColor: Palette.auto,
      inactiveTrackColor: Palette.raised,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 12),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: Hit.min / 2),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Palette.raised,
      contentTextStyle: Txt.body,
      shape: corner,
      behavior: SnackBarBehavior.floating,
    ),
  );
}

/// The smallest a theme's button is: as wide as a short word, as high as a finger.
const _button = Size(64, Hit.min);
