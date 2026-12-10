import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// The title of a group of settings, with, when given, a mark of the group's state on the right.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing});

  final String title;

  /// On the right of the title: a chip saying how the group is now (locked, open).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      title.toUpperCase(),
      style: Txt.small.copyWith(
        color: Palette.auto,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.2,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: trailing == null
          ? text
          : Row(
              children: [
                Expanded(child: text),
                trailing!,
              ],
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

/// One setting that is on or off: the whole row, a glove high, turns it.
class SwitchRow extends StatelessWidget {
  const SwitchRow(this.title, this.value, this.onChanged, {super.key, this.hint});

  final String title;
  final bool value;

  /// Null: greyed, it does not turn.
  final ValueChanged<bool>? onChanged;

  /// A line under the title, saying what the switch does.
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      dense: true,
      minTileHeight: Hit.glove,
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: Txt.body),
      subtitle: hint == null ? null : Text(hint!, style: Txt.small),
      value: value,
      onChanged: onChanged,
    );
  }
}

/// A setting that opens something (a dialog, the gallery): its icon and name, its value on the
/// right and a chevron, a glove high. Without [onTap] it is dimmed; while [busy] a spinner takes
/// the chevron's place.
class ActionRow extends StatelessWidget {
  const ActionRow({
    super.key,
    required this.icon,
    required this.title,
    this.value,
    this.onTap,
    this.busy = false,
  });

  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return InkWell(
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.circular(Shape.control),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: Hit.glove),
        child: Row(
          children: [
            Icon(icon, size: 22, color: enabled ? Palette.auto : Palette.faint),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: Txt.body.copyWith(color: enabled ? Palette.text : Palette.muted),
              ),
            ),
            if (value != null)
              // on the right, by the chevron; a long one is cut short
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 170),
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Text(
                    value!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: Txt.small,
                  ),
                ),
              ),
            const SizedBox(width: 6),
            SizedBox.square(
              dimension: 20,
              child: busy
                  ? const Padding(
                      padding: EdgeInsets.all(2),
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: enabled ? Palette.muted : Palette.faint,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A fact about the handheld or the app: its icon, its name and its value.
class FactRow extends StatelessWidget {
  const FactRow({super.key, required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 17, color: Palette.muted),
          const SizedBox(width: 14),
          SizedBox(width: 118, child: Text(label, style: Txt.small)),
          Expanded(child: Text(value, style: Txt.body)),
        ],
      ),
    );
  }
}
