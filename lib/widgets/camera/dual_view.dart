import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../theme/theme.dart';

/// A side-by-side frame shown full screen: its left picture fills the left half of the view and
/// its right picture the right half, each cropped to fill (as BoxFit.cover).
class DualPainter extends CustomPainter {
  DualPainter(this.image);

  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    final half = image.width / 2;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    for (var i = 0; i < 2; i++) {
      final source = Rect.fromLTWH(i * half, 0, half, image.height.toDouble());
      final target = Rect.fromLTWH(i * size.width / 2, 0, size.width / 2, size.height);
      final fitted = applyBoxFit(BoxFit.cover, source.size, target.size);
      final from = Alignment.center.inscribe(fitted.source, source);
      canvas.drawImageRect(image, from, target, paint);
    }
    // a hairline between the two
    canvas.drawRect(
      Rect.fromLTWH(size.width / 2 - 1, 0, 2, size.height),
      Paint()..color = Palette.shade.withAlpha(0xCC),
    );
  }

  @override
  bool shouldRepaint(DualPainter old) => old.image != image;
}

/// The names of the two pictures of a side-by-side frame, over the top middle of each half.
class SplitNames extends StatelessWidget {
  const SplitNames({super.key, required this.names});

  final (String, String) names;

  @override
  Widget build(BuildContext context) {
    Widget name(String text) => Expanded(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          // clear of the figures and the bottom bar
          padding: const EdgeInsets.only(bottom: 104),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: Palette.shade.withAlpha(0xB3),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(text.toUpperCase(), style: Txt.micro.copyWith(color: Palette.text)),
          ),
        ),
      ),
    );
    return IgnorePointer(child: Row(children: [name(names.$1), name(names.$2)]));
  }
}
