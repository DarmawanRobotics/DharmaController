import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/app_settings.dart';
import '../../../app/logo_store.dart';
import '../../../app/services.dart';
import '../../../app/version.dart';
import '../../../net/robot_finder.dart';
import '../../../theme/theme.dart';
import '../../../widgets/form_rows.dart';
import '../../../widgets/pin_pad.dart';
import '../widgets/brand_preview.dart';
import '../widgets/settings_page.dart';
import '../widgets/vendor_name_dialog.dart';

/// System: the language, the vendor's brand (its controls behind the admin PIN), what this
/// handheld is, and the display and control settings back to their defaults.
class SystemSection extends StatefulWidget {
  const SystemSection({super.key, required this.services});

  final Services services;

  @override
  State<SystemSection> createState() => _SystemSectionState();
}

class _SystemSectionState extends State<SystemSection> {
  /// The admin PIN was entered on this visit: the vendor's controls stay open until the page is
  /// left.
  bool _unlocked = false;

  /// A logo is being picked.
  bool _picking = false;

  /// This handheld's addresses, as the start screen shows them; null until they are known.
  List<String>? _local;

  Services get s => widget.services;
  AppSettings get _settings => s.settings;
  String t(String key, [Map<String, Object> args = const {}]) => s.t(key, args);

  @override
  void initState() {
    super.initState();
    unawaited(
      localAddresses().then((local) {
        if (mounted) setState(() => _local = local);
      }),
    );
  }

  /// Opens the vendor's controls: asks for the admin PIN, once on this visit.
  Future<bool> _unlock() async {
    if (_unlocked) return true;
    final ok = await askPin(
      context,
      pin: _settings.adminPin,
      title: t('pin_title'),
      wrong: t('pin_wrong'),
    );
    if (!ok || !mounted) return false;
    setState(() => _unlocked = true);
    return true;
  }

  Future<void> _rename() async {
    if (!await _unlock() || !mounted) return;
    final vendor = _settings.vendorName;
    final name = await showDialog<String>(
      context: context,
      builder: (context) =>
          VendorNameDialog(name: vendor == Brand.defaultVendor ? '' : vendor, t: t),
    );
    if (name == null || !mounted) return;
    await _settings.update(vendorName: name);
    if (mounted) _say(t('vendor_name_saved'));
  }

  Future<void> _upload() async {
    if (_picking || !await _unlock() || !mounted) return;
    setState(() => _picking = true);
    final LogoResult result;
    try {
      result = await s.logos.pick(_settings);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
    if (!mounted) return;
    _say(switch (result) {
      LogoResult.saved => t('logo_saved'),
      LogoResult.cancelled => t('logo_cancelled'),
      LogoResult.unreadable => t('logo_unreadable'),
      LogoResult.tooLarge => t('logo_too_large'),
      LogoResult.failed => t('logo_failed'),
    }, ok: result == LogoResult.saved);
  }

  /// Dharma's name and logo again, after asking.
  Future<void> _backToDefault() async {
    if (!await _unlock() || !mounted) return;
    const name = {'name': Brand.defaultVendor};
    final ok = await _confirm(
      t('vendor_default_title', name),
      t('vendor_default_body', name),
      t('vendor_default', name),
    );
    if (!ok || !mounted) return;
    await s.logos.reset(_settings);
    if (mounted) _say(t('vendor_default_done', name));
  }

  /// The display and control settings back to their defaults, after asking.
  Future<void> _reset() async {
    final ok = await _confirm(t('reset_display_title'), t('reset_display_body'), t('reset'));
    if (!ok || !mounted) return;
    await _settings.resetDisplayAndControl();
    if (mounted) _say(t('reset_display_done'));
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Palette.panel,
        title: Text(title, style: Txt.title),
        content: SizedBox(width: 380, child: Text(body, style: Txt.body)),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(t('cancel'))),
          FilledButton(
            key: const ValueKey('system-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  /// A short message at the foot of the screen: done, or why not.
  void _say(String text, {bool ok = true}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                size: 18,
                color: ok ? Palette.ok : Palette.caution,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(text, style: Txt.body)),
            ],
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final brand = _settings.brand;
    return SettingsPage(
      title: t('section_system'),
      children: [
        SectionTitle(t('language')),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'id', label: Text('Indonesia')),
            ButtonSegment(value: 'en', label: Text('English')),
          ],
          selected: {_settings.language},
          showSelectedIcon: false,
          expandedInsets: EdgeInsets.zero,
          onSelectionChanged: (selection) => _settings.update(language: selection.first),
        ),
        SectionTitle(t('vendor'), trailing: _lock()),
        BrandPreview(brand: brand),
        const SizedBox(height: 6),
        ActionRow(
          key: const ValueKey('vendor-rename'),
          icon: Icons.edit_rounded,
          title: t('vendor_name'),
          value: brand.vendor,
          onTap: _rename,
        ),
        ActionRow(
          key: const ValueKey('vendor-logo'),
          icon: Icons.add_photo_alternate_rounded,
          title: t('vendor_logo'),
          value: t(brand.logo.isEmpty ? 'vendor_logo_builtin' : 'vendor_logo_own'),
          onTap: _upload,
          busy: _picking,
        ),
        ActionRow(
          key: const ValueKey('vendor-default'),
          icon: Icons.settings_backup_restore_rounded,
          title: t('vendor_default', {'name': Brand.defaultVendor}),
          onTap: brand.isDefault ? null : _backToDefault,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(t('vendor_hint'), style: Txt.small),
        ),
        SectionTitle(t('this_handheld')),
        _handheld(),
        SectionTitle(t('reset')),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t('reset_display'), style: Txt.body),
                  const SizedBox(height: 3),
                  Text(t('reset_display_hint'), style: Txt.small),
                ],
              ),
            ),
            const SizedBox(width: 14),
            OutlinedButton.icon(
              key: const ValueKey('reset-display'),
              onPressed: _reset,
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: Text(t('reset')),
            ),
          ],
        ),
      ],
    );
  }

  /// Whether the vendor's controls are open: locked until the admin PIN is entered.
  Widget _lock() {
    final color = _unlocked ? Palette.ok : Palette.muted;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 3, 8, 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(Shape.chip),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_unlocked ? Icons.lock_open_rounded : Icons.lock_rounded, size: 12, color: color),
          const SizedBox(width: 5),
          Text(
            t(_unlocked ? 'vendor_unlocked' : 'vendor_locked').toUpperCase(),
            style: Txt.micro.copyWith(color: color),
          ),
        ],
      ),
    );
  }

  /// This handheld: the controller, the device, the Skydroid SDK, its address and the app's
  /// version.
  Widget _handheld() {
    final settings = _settings;
    final skydroid = s.skydroid;
    final local = _local;
    final how = t(settings.chosenController == null ? 'controller_detected' : 'controller_chosen');
    return ListenableBuilder(
      listenable: skydroid,
      builder: (context, _) => Column(
        children: [
          FactRow(
            icon: settings.controller.icon,
            label: t('controller'),
            value: '${settings.controller.label}  ·  $how',
          ),
          FactRow(
            icon: Icons.phone_android_rounded,
            label: t('device_model'),
            value: skydroid.model.isEmpty ? '–' : skydroid.model,
          ),
          FactRow(
            icon: Icons.settings_input_antenna_rounded,
            label: t('skydroid_sdk'),
            value: _sdk(),
          ),
          FactRow(
            icon: local == null || local.isNotEmpty ? Icons.wifi_rounded : Icons.wifi_off_rounded,
            label: t('wifi_address'),
            value: local == null ? '…' : (local.isEmpty ? t('no_network') : local.join('  ·  ')),
          ),
          FactRow(icon: Icons.info_outline_rounded, label: t('app_version'), value: appVersion),
        ],
      ),
    );
  }

  /// The Skydroid SDK: not in this build, in it on another device, or the handheld it found and
  /// its link to the handheld's controls.
  String _sdk() {
    final skydroid = s.skydroid;
    if (skydroid.device == 'none') return t('sdk_none');
    final known = skydroid.device.toUpperCase() != 'UNKNOWN';
    if (!known && skydroid.state.isEmpty) return t('sdk_not_here');
    final device = known ? skydroid.device : t('sdk_unknown_model');
    return '$device  ·  ${skydroid.state.isEmpty ? t('sdk_idle') : skydroid.state}';
  }
}
