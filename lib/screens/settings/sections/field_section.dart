import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import '../../../widgets/confirm_dialog.dart';
import '../../../widgets/select.dart';
import '../field_size_control.dart';
import '../widgets/settings_page.dart';

/// Field: the protective field's size (`field_size`), on a robot that takes it and offers the
/// Field layer ([offeredBy]). Opening the tab reads the sizes. Each size has its name, the size in
/// use, the change when there is one, and − and + a glove wide; Terapkan sends the changed sizes,
/// Reset ke profil, after asking, removes the saved ones (`{"reset": true}`). It shows what the
/// robot says it uses ([FieldSizeControl]), never what was sent, a refusal in its words, sizes
/// that apply but were not saved, and that a reset takes effect after Dharma restarts; the robot
/// keeps the sizes permanently.
class FieldSection extends StatefulWidget {
  const FieldSection({super.key, required this.services});

  final Services services;

  /// The robot takes `field_size` and offers the Field layer: the tab shows.
  static bool offeredBy(TeleopClient client) =>
      (client.welcome?.has('field_size') ?? false) &&
      (client.layers?.contains(Layers.field) ?? false);

  @override
  State<FieldSection> createState() => _FieldSectionState();
}

class _FieldSectionState extends State<FieldSection> {
  late final _f = FieldSizeControl(widget.services);

  /// The robot is in REMOTE (its state's mode): which front gap is in use while the field view
  /// does not say.
  late final _remote = Selected(_client, () => _client.state.remote);

  TeleopClient get _client => widget.services.client;
  String t(String key, [Map<String, Object> args = const {}]) => widget.services.t(key, args);

  @override
  void initState() {
    super.initState();
    _f.read();
  }

  @override
  void dispose() {
    _f.dispose();
    _remote.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_f, _remote]),
      builder: (context, _) {
        final low = FieldSize.names.any(
          (name) => [
            _f.inUse?[name],
            _f.edited(name),
          ].nonNulls.any((value) => FieldSizeControl.low(name, value)),
        );
        return SettingsPage(
          title: t('field_size'),
          children: [
            // the robot keeps them: stored on it and read at every start
            Text(t('field_size_saved'), style: Txt.small),
            const SizedBox(height: Gap.m),
            for (final name in FieldSize.names) _row(name),
            if (low)
              Text(
                t('field_size_low'),
                key: const ValueKey('field-size-low'),
                style: Txt.small.copyWith(color: Palette.caution),
              ),
            if (_f.unsaved case final message?)
              _notice(
                'field-size-unsaved',
                Icons.warning_amber_rounded,
                Palette.caution,
                t('field_size_unsaved'),
                message,
              ),
            if (_f.resetNote case final message?)
              _notice(
                'field-size-reset-note',
                Icons.info_outline_rounded,
                Palette.auto,
                t('field_size_reset_note'),
                message,
              ),
            const SizedBox(height: Gap.m),
            _actions(),
          ],
        );
      },
    );
  }

  /// One size, a glove high: its name (marked when it is the front gap in use now), under it the
  /// size in use and the change, then − and +; amber below 0.05 m.
  Widget _row(String name) {
    final now = _f.inUse?[name];
    final edit = _f.edited(name);
    final current = _f.current(name);
    final remote = _f.inUse?.inRemote ?? _remote.value;
    final marked = name == 'margin' && !remote || name == 'remote_margin' && remote;
    final label = t('field_size_$name');
    TextStyle value(double? size, Color normal) => Txt.body.copyWith(
      fontWeight: FontWeight.w700,
      color: size == null
          ? Palette.muted
          : (FieldSizeControl.low(name, size) ? Palette.caution : normal),
    );
    return Padding(
      key: ValueKey('field-size-$name'),
      padding: const EdgeInsets.only(bottom: Gap.s),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(child: Text(label, style: Txt.body)),
                    if (marked) ...[const SizedBox(width: Gap.s), _inUse(name)],
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Text(
                      now == null ? '–' : FieldSizeControl.format(name, now),
                      key: ValueKey('field-size-$name-now'),
                      style: value(now, Palette.text),
                    ),
                    if (edit != null) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Gap.xs),
                        child: Icon(Icons.arrow_forward_rounded, size: 14, color: Palette.muted),
                      ),
                      Text(
                        FieldSizeControl.format(name, edit),
                        key: ValueKey('field-size-$name-edit'),
                        style: value(edit, Palette.auto),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          _step(name, label, up: false, enabled: _f.canStep && current != null && current > 1e-6),
          const SizedBox(width: Gap.s),
          _step(
            name,
            label,
            up: true,
            enabled: _f.canStep && current != null && current < FieldSizeControl.maxOf(name) - 1e-6,
          ),
        ],
      ),
    );
  }

  /// The mark of the front gap the robot uses now: a chip, as the vendor's lock in System.
  Widget _inUse(String name) => Container(
    key: ValueKey('field-size-$name-in-use'),
    padding: const EdgeInsets.fromLTRB(6, 3, 8, 3),
    decoration: BoxDecoration(
      color: Palette.ok.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(Shape.chip),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.check_rounded, size: 12, color: Palette.ok),
        const SizedBox(width: 5),
        Text(t('field_size_in_use').toUpperCase(), style: Txt.micro.copyWith(color: Palette.ok)),
      ],
    ),
  );

  /// What the last answer said beyond the sizes: an icon in [color], [title] and under it the
  /// robot's [message] word for word (none when it said nothing).
  Widget _notice(String key, IconData icon, Color color, String title, String message) => Padding(
    key: ValueKey(key),
    padding: const EdgeInsets.only(top: Gap.s),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: Gap.s),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Txt.small.copyWith(color: color, fontWeight: FontWeight.w700),
              ),
              if (message.isNotEmpty)
                Text(message, key: ValueKey('$key-message'), style: Txt.small),
            ],
          ),
        ),
      ],
    ),
  );

  /// Reset ke profil: asks first, then the robot removes the saved sizes.
  Future<void> _reset() async {
    final ok = await confirmAction(
      context,
      title: t('field_size_reset_title'),
      body: t('field_size_reset_body'),
      action: t('field_size_reset'),
      cancel: t('cancel'),
      icon: Icons.restart_alt_rounded,
      actionKey: const ValueKey('field-size-reset-confirm'),
    );
    if (ok && mounted) _f.resetToProfile();
  }

  /// − or + of [name], a glove's square.
  Widget _step(String name, String label, {required bool up, required bool enabled}) => Tooltip(
    message: '$label ${up ? '+' : '−'}',
    child: OutlinedButton(
      key: ValueKey('field-size-$name-${up ? 'up' : 'down'}'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.square(Hit.glove),
        padding: EdgeInsets.zero,
      ),
      onPressed: enabled ? () => _f.step(name, up: up) : null,
      child: Icon(up ? Icons.add_rounded : Icons.remove_rounded, size: 24),
    ),
  );

  /// At the card's end: the robot asked (the path controller's hint) or its refusal in its words,
  /// then Reset ke profil and Terapkan as a dialog's answers, a glove high.
  Widget _actions() {
    final refusal = _f.refusal;
    return Row(
      children: [
        Expanded(
          child: _f.waiting
              ? Text(t('field_size_asking'), style: Txt.small)
              : refusal == null
              ? const SizedBox.shrink()
              : Row(
                  key: const ValueKey('field-size-refused'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.error_outline_rounded, size: 18, color: Palette.caution),
                    const SizedBox(width: Gap.s),
                    Expanded(
                      child: Text(refusal, style: Txt.small.copyWith(color: Palette.text)),
                    ),
                  ],
                ),
        ),
        const SizedBox(width: Gap.m),
        OutlinedButton.icon(
          key: const ValueKey('field-size-reset'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(112, Hit.glove)),
          onPressed: _f.canReset ? _reset : null,
          icon: const Icon(Icons.restart_alt_rounded, size: 18),
          label: Text(t('field_size_reset')),
        ),
        const SizedBox(width: Gap.m),
        FilledButton.icon(
          key: const ValueKey('field-size-apply'),
          style: FilledButton.styleFrom(minimumSize: const Size(140, Hit.glove)),
          onPressed: _f.canApply ? _f.apply : null,
          icon: const Icon(Icons.check_rounded, size: 18),
          label: Text(t('field_size_apply')),
        ),
      ],
    );
  }
}
