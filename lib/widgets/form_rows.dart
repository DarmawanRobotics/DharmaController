import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// The title of a group of settings.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Text(
        title.toUpperCase(),
        style: Txt.small.copyWith(
          color: Palette.auto,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}

/// One setting with its control under its name, and a hint under that.
class ChoiceRow extends StatelessWidget {
  const ChoiceRow(this.label, this.control, {super.key, this.hint});

  final String label;
  final Widget control;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Txt.body),
          const SizedBox(height: 6),
          control,
          if (hint != null) ...[const SizedBox(height: 4), Text(hint!, style: Txt.small)],
        ],
      ),
    );
  }
}

/// One setting that is on or off.
class SwitchRow extends StatelessWidget {
  const SwitchRow(this.title, this.value, this.onChanged, {super.key, this.hint});

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// A line under the title, saying what the switch does.
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: Txt.body),
      subtitle: hint == null ? null : Text(hint!, style: Txt.small),
      value: value,
      onChanged: onChanged,
    );
  }
}
