import 'package:flutter/material.dart';

import '../../../theme/theme.dart';

/// Text straight on the picture: bright, with a shadow so it reads on any picture.
TextStyle figureStyle(Color color, [double size = 12.5]) => Txt.figure.copyWith(
  fontSize: size,
  color: color,
  fontWeight: FontWeight.w700,
  shadows: [Shadow(color: Palette.shade.withAlpha(0xE6), blurRadius: 6)],
);

/// One figure of the quiet line along the bottom of the view.
class Figure extends StatelessWidget {
  const Figure(this.icon, this.text, {super.key, Color? color}) : _color = color;

  /// What the figure is about. Not drawn: the line is text only.
  final IconData icon;
  final String text;
  Color get color => _color ?? Palette.text;
  final Color? _color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: figureStyle(color),
          ),
        ),
      ],
    );
  }
}
