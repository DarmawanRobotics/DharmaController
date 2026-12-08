import 'dart:math' as math;

import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/segments.dart';
import 'package:flutter_teleop/widgets/status_banner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// WCAG 2 relative luminance of an opaque colour.
double _luminance(Color c) {
  double channel(double v) => v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4) * 1.0;
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

/// [top] laid over [bottom]: what the eye sees of a see-through colour.
Color _over(Color top, Color bottom) => Color.alphaBlend(top, bottom);

/// The WCAG contrast ratio of [fg] on [bg] (a see-through one laid over [under] first).
double _contrast(Color fg, Color bg, {Color under = const Color(0xFF000000)}) {
  final back = _over(bg, under);
  final a = _luminance(_over(fg, back)), b = _luminance(back);
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}

/// Text and its ground, by what they are.
typedef _Pair = (String, Color, Color);

const _black = Color(0xFF000000), _white = Color(0xFFFFFFFF);

void main() {
  tearDown(() => Palette.use(darkPalette));

  test('the contrast math gives the known ratios', () {
    expect(_contrast(_white, _black), closeTo(21, 0.01));
    expect(_contrast(_white, _white), closeTo(1, 0.01));
    // the plan's figures
    Palette.use(lightPalette);
    expect(_contrast(_white, Palette.remote), closeTo(3.68, 0.01));
    expect(_contrast(Palette.onRemote, Palette.remote), closeTo(4.90, 0.01));
    expect(_contrast(_white, Palette.stopStrong), closeTo(6.54, 0.01));
    Palette.use(darkPalette);
    expect(_contrast(_white, Palette.caution), closeTo(1.53, 0.01));
  });

  for (final (name, palette) in [('dark', darkPalette), ('light', lightPalette)]) {
    group('$name look', () {
      setUp(() => Palette.use(palette));

      test('words read on every fill and panel: 4.5:1 and more', () {
        final pairs = <_Pair>[
          ('text on panel', Palette.text, Palette.panel),
          ('text on night', Palette.text, Palette.night),
          ('text on raised', Palette.text, Palette.raised),
          ('text on bar', Palette.text, Palette.bar),
          ('small on panel', Txt.small.color!, Palette.panel),
          ('small on night', Txt.small.color!, Palette.night),
          ('small on raised', Txt.small.color!, Palette.raised),
          ('micro on bar', Txt.micro.color!, Palette.bar),
          ('onRemote on remote (filled button, connect)', Palette.onRemote, Palette.remote),
          ('onPrimary on primary', buildTheme().colorScheme.onPrimary, Palette.remote),
          ('onCaution on caution', Palette.onCaution, Palette.caution),
          ('onCaution on stop (blocked chip)', Palette.onCaution, Palette.stop),
          ('white on stopStrong (danger, destructive)', _white, Palette.stopStrong),
          ('remoteText on panel (mapping plate)', Palette.remoteText, Palette.panel),
          for (final tone in BannerTone.values)
            ('banner ${tone.name}', StatusBanner.colors(tone).$2, StatusBanner.colors(tone).$1),
          // the segmented switch picks its words for the fill it is on
          for (final (fill, color) in [
            ('auto', Palette.auto),
            ('remote', Palette.remote),
            ('text', Palette.text),
          ])
            ('segment on $fill', Segments.inkOn(color), color),
        ];
        for (final (what, fg, bg) in pairs) {
          final ratio = _contrast(fg, bg, under: Palette.night);
          expect(ratio, greaterThanOrEqualTo(4.5), reason: '$what: ${ratio.toStringAsFixed(2)}');
        }
      });

      test('a greyed tile still reads: 3:1 and more', () {
        final off = Palette.muted.withValues(alpha: 0.7);
        for (final (what, bg) in [
          ('panel', Palette.panel),
          ('bar', Palette.bar),
          ('raised', Palette.raised),
          ('night', Palette.night),
        ]) {
          final ratio = _contrast(off, bg, under: Palette.night);
          expect(ratio, greaterThanOrEqualTo(3.0), reason: 'off on $what: $ratio');
        }
      });
    });
  }
}
