import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';

/// The card of one section of the settings: its title over its settings.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Palette.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Shape.panel),
        side: BorderSide(color: Palette.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        children: [
          Text(title, style: Txt.title.copyWith(fontSize: 20)),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}
