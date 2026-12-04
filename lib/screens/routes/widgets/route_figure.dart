import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// A figure of the picked route: a small label over its value.
class RouteFigure extends StatelessWidget {
  const RouteFigure({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: Txt.micro),
          const SizedBox(height: 3),
          Text(value, style: Txt.figure.copyWith(fontSize: 17)),
        ],
      ),
    );
  }
}
