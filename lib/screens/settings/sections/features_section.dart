import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../net/teleop_client.dart';
import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import '../../../widgets/confirm_dialog.dart';
import '../../../widgets/form_rows.dart';
import '../features_control.dart';
import '../widgets/settings_page.dart';

/// Fitur: the S10's safety features (`features`), on a robot whose welcome lists the command in
/// a sealed session ([offeredBy]). The same look as the Field tab: a switch per feature, its
/// steppers a glove's square (grey while the switch is off), the side cameras' mode and status,
/// the body height, Terapkan (only the changed keys) and Reset ke profil (asked first).
class FeaturesSection extends StatefulWidget {
  const FeaturesSection({super.key, required this.services});

  final Services services;

  /// The robot offers `features` in a v2 session: the tab shows.
  static bool offeredBy(TeleopClient client) =>
      client.protocol == 2 && (client.welcome?.has('features') ?? false);

  @override
  State<FeaturesSection> createState() => _FeaturesSectionState();
}

class _FeaturesSectionState extends State<FeaturesSection> {
  late final _f = FeaturesControl(widget.services);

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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_f, _client]),
      builder: (context, _) {
        final offered = _f.inUse ?? const <String, Feature>{};
        final height = _client.bodyHeight;
        return SettingsPage(
          title: t('features'),
          children: [
            Text(t('field_size_saved'), style: Txt.small),
            for (final feature in FeatureKeys.all)
              if (offered.containsKey(feature)) ..._feature(feature),
            if (height != null) ...[
              const SizedBox(height: Gap.m),
              Row(
                key: const ValueKey('features-body-height'),
                children: [
                  Expanded(child: Text(t('features_body_height'), style: Txt.body)),
                  Text(
                    '${(height * 100).toStringAsFixed(1)} cm',
                    key: const ValueKey('features-body-height-value'),
                    style: Txt.body.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              Text(t('features_body_height_note'), style: Txt.small),
            ],
            if (_f.unsaved case final message?)
              _notice('features-unsaved', Palette.caution, t('field_size_unsaved'), message),
            if (_f.resetNote case final message?)
              _notice('features-reset-note', Palette.auto, t('field_size_reset_note'), message),
            const SizedBox(height: Gap.m),
            _actions(),
          ],
        );
      },
    );
  }

  /// One feature: its switch, then its steppers (grey while off), or the side cameras' mode and
  /// status line.
  List<Widget> _feature(String feature) {
    final on = _f.on(feature);
    return [
      KeyedSubtree(
        key: ValueKey('features-$feature'),
        child: SwitchRow(
          t('features_$feature'),
          on,
          _f.canEdit ? (value) => _f.setEnabled(feature, value) : null,
        ),
      ),
      for (final key in FeatureKeys.numbers[feature]!) _row(feature, key, on),
      // what the robot keeps whatever the switch says, and why a pivot turns fast
      if (feature == FeatureKeys.staticPass || feature == FeatureKeys.pivot)
        Padding(
          padding: const EdgeInsets.only(bottom: Gap.s),
          child: Text(
            t('features_${feature}_note'),
            key: ValueKey('features-$feature-note'),
            style: Txt.small,
          ),
        ),
      if (feature == FeatureKeys.sideCamera) ...[
        Text(t('features_side_camera_mode'), style: Txt.small),
        if (_client.sideCamera case final status?)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              _statusLine(status),
              key: const ValueKey('features-side-camera-status'),
              style: Txt.small.copyWith(color: status.troubled ? Palette.caution : Palette.text),
            ),
          ),
      ],
    ];
  }

  /// "Status: OK · 3.0 / 3.0 fps · 4 halangan".
  String _statusLine(SideCameraStatus status) => [
    t('features_side_camera_status', {'state': t('side_camera_state_${status.state}')}),
    if (status.fps.isNotEmpty) '${status.fps.map((v) => v.toStringAsFixed(1)).join(' / ')} fps',
    if (status.obstacles case final n?) t('features_side_camera_obstacles', {'n': n}),
  ].join(' · ');

  Widget _row(String feature, String key, bool on) {
    final path = '$feature.$key';
    final now = _f.inUse?[feature]?.numbers[key];
    final edit = _f.edited(feature, key) as double?;
    final current = _f.current(feature, key) as double?;
    final (low, high, _) = FeaturesControl.ranges[path]!;
    final enabled = on && _f.canEdit && current != null;
    final color = on ? Palette.text : Palette.muted;
    final label = t('features_${feature}_$key');
    return Padding(
      key: ValueKey('features-$path'),
      padding: const EdgeInsets.only(bottom: Gap.s),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Txt.body.copyWith(color: color)),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Text(
                      now == null ? '–' : FeaturesControl.format(key, now),
                      key: ValueKey('features-$path-now'),
                      style: Txt.body.copyWith(fontWeight: FontWeight.w700, color: color),
                    ),
                    if (edit != null) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Gap.xs),
                        child: Icon(Icons.arrow_forward_rounded, size: 14, color: Palette.muted),
                      ),
                      Text(
                        FeaturesControl.format(key, edit),
                        key: ValueKey('features-$path-edit'),
                        style: Txt.body.copyWith(fontWeight: FontWeight.w700, color: Palette.auto),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          _step(feature, key, label, up: false, enabled: enabled && current > low + 1e-6),
          const SizedBox(width: Gap.s),
          _step(feature, key, label, up: true, enabled: enabled && current < high - 1e-6),
        ],
      ),
    );
  }

  Widget _step(
    String feature,
    String key,
    String label, {
    required bool up,
    required bool enabled,
  }) => Tooltip(
    message: '$label ${up ? '+' : '−'}',
    child: OutlinedButton(
      key: ValueKey('features-$feature.$key-${up ? 'up' : 'down'}'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.square(Hit.glove),
        padding: EdgeInsets.zero,
      ),
      onPressed: enabled ? () => _f.step(feature, key, up: up) : null,
      child: Icon(up ? Icons.add_rounded : Icons.remove_rounded, size: 24),
    ),
  );

  Widget _notice(String key, Color color, String title, String message) => Padding(
    key: ValueKey(key),
    padding: const EdgeInsets.only(top: Gap.s),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Txt.small.copyWith(color: color, fontWeight: FontWeight.w700),
        ),
        if (message.isNotEmpty) Text(message, key: ValueKey('$key-message'), style: Txt.small),
      ],
    ),
  );

  Future<void> _reset() async {
    final ok = await confirmAction(
      context,
      title: t('field_size_reset_title'),
      body: t('features_reset_body'),
      action: t('field_size_reset'),
      cancel: t('cancel'),
      icon: Icons.restart_alt_rounded,
      actionKey: const ValueKey('features-reset-confirm'),
    );
    if (ok && mounted) _f.resetToProfile();
  }

  Widget _actions() {
    final refusal = _f.refusal;
    return Row(
      children: [
        Expanded(
          child: _f.waiting
              ? Text(t('field_size_asking'), style: Txt.small)
              : refusal == null
              ? const SizedBox.shrink()
              : Text(
                  refusal,
                  key: const ValueKey('features-refused'),
                  style: Txt.small.copyWith(color: Palette.text),
                ),
        ),
        const SizedBox(width: Gap.m),
        OutlinedButton.icon(
          key: const ValueKey('features-reset'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(112, Hit.glove)),
          onPressed: _f.canReset ? _reset : null,
          icon: const Icon(Icons.restart_alt_rounded, size: 18),
          label: Text(t('field_size_reset')),
        ),
        const SizedBox(width: Gap.m),
        FilledButton.icon(
          key: const ValueKey('features-apply'),
          style: FilledButton.styleFrom(minimumSize: const Size(140, Hit.glove)),
          onPressed: _f.canApply ? _f.apply : null,
          icon: const Icon(Icons.check_rounded, size: 18),
          label: Text(t('field_size_apply')),
        ),
      ],
    );
  }
}
