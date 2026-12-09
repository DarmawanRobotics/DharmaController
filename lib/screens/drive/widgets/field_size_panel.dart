import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import '../drive_controller.dart';
import '../field_size_control.dart';

/// The protective field's size, in a panel over the left of the drive screen: no page, so the
/// map (the big view meanwhile), its zones and the robot stay in view and the layers stay on.
/// Four steppers, each with the size the robot uses now and the change when there is one; at
/// the foot close, Reset (the sizes read when the panel opened) and Terapkan (the changed sizes).
/// It shows what the robot says ([FieldSizeControl]), never what was sent. Compact enough for
/// all four sizes on a G12; a Retroid scrolls them.
class FieldSizePanel extends StatelessWidget {
  const FieldSizePanel({super.key, required this.c});

  final DriveController c;

  Services get s => c.s;
  FieldSizeControl get f => c.fieldSize;

  /// How wide the panel is beside a small view [side] wide.
  static double widthFor(double side) => (side + 80).clamp(260.0, 300.0);

  @override
  Widget build(BuildContext context) {
    final low = [
      for (final name in FieldSize.names)
        ...[
          f.inUse?[name],
          f.edited(name),
        ].nonNulls.map((value) => FieldSizeControl.low(name, value)),
    ].any((low) => low);
    final refusal = f.refusal;
    return Container(
      key: const ValueKey('field-size-panel'),
      // solid: the small view and the buttons under it do not show through
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(Shape.panel),
        border: Border.all(color: Palette.edge),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // what it is, and for how long: this session only (the robot sets them back after it)
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.m, Gap.xs, Gap.m, 0),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  Icon(Icons.tune_rounded, size: 16, color: Palette.auto),
                  const SizedBox(width: 6),
                  Text(s.t('field_size'), style: Txt.label.copyWith(fontWeight: FontWeight.w700)),
                  Text('  ·  ', style: Txt.small),
                  Text(
                    s.t('field_size_session'),
                    key: const ValueKey('field-size-session'),
                    style: Txt.small.copyWith(fontSize: 12.5),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(Gap.xs, 2, Gap.xs, Gap.xs),
              children: [
                for (final name in FieldSize.names) _row(name),
                if (low)
                  _line(
                    Icons.warning_amber_rounded,
                    s.t('field_size_low'),
                    Palette.caution,
                    key: const ValueKey('field-size-low'),
                  ),
                _line(Icons.info_outline_rounded, s.t('field_size_profile'), Palette.muted),
              ],
            ),
          ),
          if (f.waiting)
            _line(Icons.hourglass_top_rounded, s.t('field_size_asking'), Palette.muted)
          else if (refusal != null)
            _line(
              Icons.error_outline_rounded,
              refusal,
              Palette.stop,
              key: const ValueKey('field-size-refused'),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.s, Gap.xs, Gap.s, 6),
            child: Row(
              children: [
                IconButton.outlined(
                  key: const ValueKey('field-size-close'),
                  tooltip: s.t('close'),
                  style: IconButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(Shape.control),
                    ),
                    side: BorderSide(color: Palette.edge),
                  ),
                  onPressed: c.closeFieldSize,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
                const SizedBox(width: Gap.s),
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('field-size-reset'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: Gap.s),
                    ),
                    onPressed: f.canReset ? _tap(f.reset) : null,
                    child: Text(s.t('field_size_reset'), maxLines: 1),
                  ),
                ),
                const SizedBox(width: Gap.s),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('field-size-apply'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: Gap.s),
                    ),
                    onPressed: f.canApply ? _tap(f.apply) : null,
                    child: Text(s.t('field_size_apply'), maxLines: 1),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// [action] with a click under the thumb.
  VoidCallback _tap(VoidCallback action) => () {
    HapticFeedback.selectionClick();
    action();
  };

  /// One size, a glove high: − and +, between them its name (marked when it is the margin in use
  /// now) and the size in use, then the change; amber below 0.05 m.
  Widget _row(String name) {
    final now = f.inUse?[name];
    final edit = f.edited(name);
    final current = f.current(name);
    final remote = f.inUse?.inRemote;
    final marked =
        remote != null && (name == 'margin' && !remote || name == 'remote_margin' && remote);
    final label = s.t('field_size_$name');
    TextStyle value(Color color) =>
        Txt.figure.copyWith(fontSize: 15, fontWeight: FontWeight.w700, color: color);
    Color colorOf(double size, Color normal) =>
        FieldSizeControl.low(name, size) ? Palette.caution : normal;
    return SizedBox(
      key: ValueKey('field-size-$name'),
      height: Hit.glove,
      child: Row(
        children: [
          _step(name, label, up: false, enabled: f.canStep && current != null && current > 1e-6),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(label, style: Txt.small.copyWith(fontSize: 12.5)),
                      if (marked) ...[
                        const SizedBox(width: Gap.xs),
                        Container(
                          key: ValueKey('field-size-$name-in-use'),
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(
                            color: Palette.ok.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(Shape.chip),
                          ),
                          child: Text(
                            s.t('field_size_in_use'),
                            style: Txt.micro.copyWith(color: Palette.ok, letterSpacing: 0.4),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        now == null ? '–' : FieldSizeControl.format(name, now),
                        key: ValueKey('field-size-$name-now'),
                        style: value(now == null ? Palette.muted : colorOf(now, Palette.text)),
                      ),
                      if (edit != null) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Gap.xs),
                          child: Icon(Icons.arrow_forward_rounded, size: 14, color: Palette.muted),
                        ),
                        Text(
                          FieldSizeControl.format(name, edit),
                          key: ValueKey('field-size-$name-edit'),
                          style: value(colorOf(edit, Palette.auto)),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          _step(
            name,
            label,
            up: true,
            enabled: f.canStep && current != null && current < FieldSizeControl.maxOf(name) - 1e-6,
          ),
        ],
      ),
    );
  }

  /// − or + of [name]: a glove's square to tap, a finger's square to see, so the rows stand
  /// apart.
  Widget _step(String name, String label, {required bool up, required bool enabled}) {
    final radius = BorderRadius.circular(Shape.control);
    return Tooltip(
      message: '$label ${up ? '+' : '−'}',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('field-size-$name-${up ? 'up' : 'down'}'),
          borderRadius: radius,
          onTap: enabled ? _tap(() => f.step(name, up: up)) : null,
          child: SizedBox.square(
            dimension: Hit.glove,
            child: Center(
              child: Container(
                width: Hit.min,
                height: Hit.min,
                decoration: BoxDecoration(
                  color: enabled ? Palette.raised : null,
                  borderRadius: radius,
                  border: Border.all(color: enabled ? Palette.edge : Palette.line),
                ),
                child: Icon(
                  up ? Icons.add_rounded : Icons.remove_rounded,
                  size: 24,
                  color: enabled ? Palette.text : Palette.muted.withValues(alpha: 0.5),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A line of the panel: [icon] and [text] in [color], whole.
  Widget _line(IconData icon, String text, Color color, {Key? key}) => Padding(
    key: key,
    padding: const EdgeInsets.fromLTRB(Gap.s, Gap.xs, Gap.s, 0),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 15, color: color),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text, style: Txt.small.copyWith(fontSize: 12.5, color: color)),
        ),
      ],
    ),
  );
}
