import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// One cell of the status bar: a small-capitals label over its value, in the middle of the
/// height it is given (a tap anywhere on it shows the details).
class StatusCell extends StatelessWidget {
  const StatusCell({super.key, required this.label, required this.value, this.onTap});

  final String label;
  final Widget value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cell = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Txt.micro.copyWith(fontSize: 11),
          ),
          const SizedBox(height: 3),
          value,
        ],
      ),
    );
    if (onTap == null) return cell;
    return InkWell(onTap: onTap, child: cell);
  }
}

/// An icon and a value in one line, for a [StatusCell].
class CellValue extends StatelessWidget {
  const CellValue({super.key, required this.text, this.icon, this._color, this.lead});

  final String text;
  final IconData? icon;
  Color get color => _color ?? Palette.text;
  final Color? _color;

  /// Drawn before the text instead of [icon] (signal bars, a status light).
  final Widget? lead;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (lead != null) ...[lead!, const SizedBox(width: 5)],
        // the label says what it is: no icon
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Txt.figure.copyWith(fontSize: 14, color: color),
          ),
        ),
      ],
    );
  }
}

/// A small round light: green, amber, red.
class StatusLight extends StatelessWidget {
  const StatusLight({super.key, required this.color, this.size = 8});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    );
  }
}
