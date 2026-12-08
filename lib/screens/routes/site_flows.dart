import 'package:material_ui/material_ui.dart';

import '../../net/teleop_client.dart';
import '../../protocol/messages.dart';
import '../../theme/theme.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/toast.dart';
import 'routes_screen.dart';
import 'sites_book.dart';
import 'widgets/origin_dialog.dart';
import 'widgets/site_name_dialog.dart';

/// What the sites page does with a site: use it (asking about its start point), set the robot at
/// the active site's start point, map a new site, map the active one on or again, rename and
/// delete one. Each asks first where it cannot be undone, runs one command and says how it
/// ended: a refusal in the handheld's words on the page, a mapping started on the drive screen
/// (the page closes: the operator drives now).
mixin SiteFlows on State<RoutesScreen> {
  /// The sites and their routes.
  SitesBook get book;

  /// Interface text.
  String t(String key, [Map<String, Object> args = const {}]);

  /// A message over the page.
  void show(Toast toast);

  /// The action under way (`use`, `origin`, `map`, `remap`, `rename`, `delete`) and its site:
  /// its button spins, the others wait.
  String? running;
  String? runningSite;

  /// The robot's last refusal of a site action, in the handheld's words, with its site.
  String? refusal;
  String? refusedSite;

  /// A site used with `origin` but not localized at its start point: why, in the handheld's
  /// words, and how to try again; with its site.
  String? notice;
  String? noticeSite;

  TeleopClient get _client => widget.services.client;

  /// Why the robot would refuse a site change now, as far as its state tells; null when free.
  String? busyText() {
    final key = siteBusyKey(_client.state);
    return key == null ? null : t(key, {'site': _client.state.mapping?.site ?? ''});
  }

  void _begin(String what, String site) => setState(() {
    running = what;
    runningSite = site;
    refusal = null;
    refusedSite = null;
    notice = null;
    noticeSite = null;
  });

  void _end() => setState(() {
    running = null;
    runningSite = null;
  });

  /// The robot refused [what] of [site]: its words, on the page and in a message.
  void _refused(String what, String site, CommandResult result) {
    final words = result.message.isEmpty ? t('failed') : widget.services.refusal(result.message);
    setState(() {
      refusal = words;
      refusedSite = site;
    });
    show(Toast('$what: $words', color: Palette.stop, icon: Icons.error_rounded));
  }

  /// Makes [site] the active site (`load_site`). Asks first whether the robot was switched on at
  /// its start point (`origin`), unless the robot localizes from tags. The route drawn on the
  /// map belongs to the old site's map: it goes until a route of [site] is loaded.
  Future<void> useSite(String site) async {
    if (running != null) return;
    final bool? origin;
    if (_client.state.localizationKind == 'tag') {
      final ok = await confirmAction(
        context,
        title: t('site_switch_title', {'site': site}),
        body: t('site_switch_body', {'site': site}),
        action: t('site_switch_go'),
        cancel: t('cancel'),
        actionKey: const ValueKey('site-switch-confirm'),
      );
      origin = ok ? false : null;
    } else {
      origin = await showDialog<bool>(
        context: context,
        builder: (context) => OriginDialog(key: const ValueKey('origin-dialog'), site: site, t: t),
      );
    }
    if (origin == null || !mounted) return;
    _begin('use', site);
    final result = await widget.onRun(
      'load_site',
      args: {'site': site, 'origin': origin},
      label: t('site_use'),
      quiet: true,
    );
    if (!mounted) return;
    _end();
    if (!result.ok) {
      _refused(t('site_use'), site, result);
      return;
    }
    final data = result.data;
    final localized = data is Map && data['localized'] == true;
    _client.routePoints.value = const [];
    // asked to localize at the start point and it did not: the robot's reason, and the retry
    final reason = origin && !localized ? _notLocalized(result.message) : null;
    if (reason != null) {
      setState(() {
        notice = t('site_origin_failed', {'reason': reason});
        noticeSite = site;
      });
    }
    show(
      Toast(
        reason != null
            ? t('site_switched_not_localized', {'site': site, 'reason': reason})
            : t(localized ? 'site_switched_localized' : 'site_switched', {'site': site}),
        color: localized ? Palette.ok : Palette.caution,
        icon: localized ? Icons.check_circle_rounded : Icons.location_searching_rounded,
      ),
    );
    book.select(SiteSel(site));
    await book.refresh();
  }

  /// Why a site was loaded but not localized at its start point, from the robot's answer
  /// `loaded <site>, not localized: <reason>`, in the handheld's words.
  String _notLocalized(String message) {
    const mark = 'not localized: ';
    final at = message.indexOf(mark);
    final reason = at < 0 ? '' : message.substring(at + mark.length).trim();
    return reason.isEmpty ? t('failed') : widget.services.refusal(reason);
  }

  /// The robot stands at the start point of [site], the active one: it is localized there
  /// (`load_site` with `origin`), after the operator said so.
  Future<void> setOrigin(String site) async {
    if (running != null) return;
    final ok = await confirmAction(
      context,
      title: t('site_origin_question', {'site': site}),
      body: t('site_origin_body', {'site': site}),
      action: t('site_origin_yes'),
      cancel: t('cancel'),
      icon: Icons.home_rounded,
      actionKey: const ValueKey('origin-yes'),
    );
    if (!ok || !mounted) return;
    _begin('origin', site);
    final result = await widget.onRun(
      'load_site',
      args: {'site': site, 'origin': true},
      label: t('site_origin'),
      quiet: true,
    );
    if (!mounted) return;
    _end();
    if (!result.ok) {
      _refused(t('site_origin'), site, result);
      return;
    }
    show(Toast(t('site_origin_done', {'site': site}), color: Palette.ok, icon: Icons.home_rounded));
  }

  /// A new site: named, confirmed, then mapped from where the robot stands (`mapping_start`).
  Future<void> newSite() async {
    if (running != null) return;
    final busy = busyText();
    if (busy != null) {
      show(Toast(busy, color: Palette.caution, icon: Icons.info_outline_rounded));
      return;
    }
    final name = await showDialog<String>(
      context: context,
      builder: (context) => SiteNameDialog(
        title: t('site_name_title'),
        name: '',
        taken: {for (final site in book.sites ?? const <SiteInfo>[]) site.site},
        action: t('site_name_next'),
        t: t,
      ),
    );
    if (name == null || !mounted) return;
    // the S10 maps from where it was switched on: that is the site's start point from now on
    final kind = _client.state.localizationKind;
    final ok = await confirmAction(
      context,
      title: t('mapping_confirm_title', {'site': name}),
      body: [
        t('mapping_confirm_body', {'site': name}),
        if (kind == 'start' || kind == 'none') t('mapping_start_point_note'),
      ].join('\n\n'),
      action: t('mapping_go'),
      cancel: t('cancel'),
      icon: Icons.map_rounded,
      actionKey: const ValueKey('mapping-confirm'),
    );
    if (!ok || !mounted) return;
    await _startMapping(name, const {}, 'map', t('site_new'));
  }

  /// Maps on the active site [site] where the robot can take it up (`reset` false).
  Future<void> continueMap(String site) async {
    if (running != null) return;
    await _startMapping(site, const {'reset': false}, 'map', t('site_map_continue'));
  }

  /// Maps [site] again from the start, after the operator read that its map, tags, charging
  /// point and every route go to the robot's archive.
  Future<void> remap(String site) async {
    if (running != null) return;
    final ok = await confirmAction(
      context,
      title: t('site_remap_title', {'site': site}),
      body: t('site_remap_body', {'site': site, 'n': book.site(site)?.routes ?? 0}),
      action: t('site_remap'),
      cancel: t('cancel'),
      destructive: true,
      icon: Icons.warning_amber_rounded,
      actionKey: const ValueKey('site-remap-confirm'),
    );
    if (!ok || !mounted) return;
    await _startMapping(site, const {'reset': true}, 'remap', t('site_remap'));
  }

  /// Starts mapping [site]; once the robot maps, the page closes: the drive screen shows the
  /// mapping and its tools, and says to drive slowly in REMOTE.
  Future<void> _startMapping(
    String site,
    Map<String, Object?> more,
    String what,
    String label,
  ) async {
    // the active site before: the robot makes [site] the active one as it starts
    final was = book.active;
    _begin(what, site);
    final result = await widget.onRun(
      'mapping_start',
      args: {'site': site, ...more},
      label: label,
      quiet: true,
    );
    if (!mounted) return;
    _end();
    if (!result.ok) {
      _refused(label, site, result);
      return;
    }
    // another site's map, or this one's from the start: the route drawn belongs to another map
    if (site != was || more['reset'] == true) _client.routePoints.value = const [];
    widget.onToast?.call(
      Toast(t('mapping_started', {'site': site}), color: Palette.remote, icon: Icons.map_rounded),
    );
    Navigator.of(context).pop();
  }

  /// Renames [site], which is not the active one (`rename_site`); the new name stays picked.
  Future<void> renameSite(String site) async {
    if (running != null) return;
    final to = await showDialog<String>(
      context: context,
      builder: (context) => SiteNameDialog(
        title: t('site_rename_title', {'site': site}),
        name: site,
        taken: {
          for (final other in book.sites ?? const <SiteInfo>[])
            if (other.site != site) other.site,
        },
        action: t('save'),
        t: t,
      ),
    );
    if (to == null || !mounted) return;
    _begin('rename', site);
    final result = await widget.onRun(
      'rename_site',
      args: {'site': site, 'to': to},
      label: t('site_rename'),
      quiet: true,
    );
    if (!mounted) return;
    _end();
    if (!result.ok) {
      _refused(t('site_rename'), site, result);
      return;
    }
    final data = result.data;
    final now = data is Map && data['site'] is String ? data['site'] as String : to;
    show(
      Toast(
        t('site_renamed', {'site': site, 'to': now}),
        color: Palette.ok,
        icon: Icons.check_circle_rounded,
      ),
    );
    // listed again first: the new name is picked once it is in the list
    await book.refresh();
    if (mounted) book.select(SiteSel(now));
  }

  /// Deletes [site], which is not the active one (`delete_site`): the robot moves it to its
  /// archive, where only a person at the robot can bring it back.
  Future<void> deleteSite(String site) async {
    if (running != null) return;
    final ok = await confirmAction(
      context,
      title: t('site_delete_title', {'site': site}),
      body: t('site_delete_body', {'n': book.site(site)?.routes ?? 0}),
      action: t('site_delete_go'),
      cancel: t('cancel'),
      destructive: true,
      icon: Icons.delete_outline_rounded,
      actionKey: const ValueKey('site-delete-confirm'),
    );
    if (!ok || !mounted) return;
    _begin('delete', site);
    final result = await widget.onRun(
      'delete_site',
      args: {'site': site},
      label: t('site_delete'),
      quiet: true,
    );
    if (!mounted) return;
    _end();
    if (!result.ok) {
      _refused(t('site_delete'), site, result);
      return;
    }
    show(Toast(t('site_deleted', {'site': site}), color: Palette.ok, icon: Icons.delete_rounded));
    book.select(null);
    await book.refresh();
  }
}
