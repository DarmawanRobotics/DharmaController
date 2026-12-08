import 'package:material_ui/material_ui.dart';

import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import '../route_words.dart';
import '../sites_book.dart';
import 'route_row.dart';
import 'site_header.dart';

/// The sites, the active one first and open, each with its routes under it once opened; under
/// the list, always in reach, the button for a new site. While nothing is listed yet a spinner,
/// when the list failed why and a retry, without sites how to make the first.
class SiteList extends StatelessWidget {
  const SiteList({
    super.key,
    required this.book,
    required this.language,
    required this.t,
    required this.onSite,
    required this.onToggle,
    required this.onRoute,
    required this.onRetry,
    required this.error,
    this.onNew,
    this.busy,
    this.waiting = false,
    this.mappingSite,
  });

  final SitesBook book;
  final String language;
  final String Function(String key, [Map<String, Object> args]) t;

  /// A site's header was tapped, its chevron, one of its routes.
  final void Function(String site) onSite;
  final void Function(String site) onToggle;
  final void Function(String site, String file) onRoute;
  final VoidCallback onRetry;

  /// Why the list failed, in words.
  final String error;

  /// Maps a new site; null when the robot cannot (no `mapping_start` and `mapping_stop`).
  final VoidCallback? onNew;

  /// Why a new site would be refused now (the state's busy rule), in words; null when free.
  final String? busy;

  /// Another site action is under way on the page: the new site waits for it.
  final bool waiting;

  /// The site being mapped now.
  final String? mappingSite;

  @override
  Widget build(BuildContext context) {
    if (book.loading) {
      return Center(child: CircularProgressIndicator(color: Palette.auto));
    }
    if (book.error != null) return _failed();
    final sites = book.ordered;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: sites.isEmpty ? _empty() : _list(sites)),
        if (onNew != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(0, Gap.s, Gap.s, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _new(),
            ),
          ),
      ],
    );
  }

  Widget _list(List<SiteInfo> sites) {
    final pick = book.selection;
    return ListView(
      key: const ValueKey('site-list'),
      padding: const EdgeInsets.fromLTRB(0, 0, Gap.s, Gap.s),
      children: [
        if (book.active == null)
          _note(t('site_none_active'), Palette.caution, const ValueKey('site-none-active')),
        for (final site in sites) ...[
          SiteHeader(
            key: ValueKey('site-${site.site}'),
            site: site,
            selected: pick is SiteSel && pick.site == site.site,
            expanded: book.expanded.contains(site.site),
            mapping: mappingSite == site.site,
            onTap: () => onSite(site.site),
            onToggle: () => onToggle(site.site),
            t: t,
          ),
          if (book.expanded.contains(site.site)) ..._routes(site, pick),
          const SizedBox(height: Gap.s),
        ],
      ],
    );
  }

  /// The routes of an open [site]: listed, being listed, none, or why they could not be.
  List<Widget> _routes(SiteInfo site, Selection? pick) {
    final list = book.routes[site.site];
    final error = book.routeErrors[site.site];
    Widget indent(Widget child) =>
        Padding(padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, 0, 0), child: child);
    if (list == null) {
      return [
        indent(
          error != null
              ? Text(
                  error.isEmpty ? t('failed') : error,
                  style: Txt.small.copyWith(color: Palette.stop),
                )
              : const Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
        ),
      ];
    }
    if (list.isEmpty) {
      return [
        indent(
          Text(
            t(site.active ? 'site_routes_empty_active' : 'site_routes_empty'),
            key: ValueKey('site-routes-empty-${site.site}'),
            style: Txt.small,
          ),
        ),
      ];
    }
    return [
      for (final route in list)
        indent(
          RouteRow(
            key: ValueKey('route-${site.site}-${route.file}'),
            title: routeTitle(route, language),
            subtitle: routeSubtitle(route, language),
            selected: pick is RouteSel && pick.site == site.site && pick.file == route.file,
            onTap: () => onRoute(site.site, route.file),
          ),
        ),
    ];
  }

  /// The button for a new site, and above it why it waits.
  List<Widget> _new() {
    final busy = this.busy;
    return [
      if (busy != null) _note(busy, Palette.caution, const ValueKey('site-new-busy')),
      // a rare action: outlined, not as loud as using a site or loading a route
      OutlinedButton.icon(
        key: const ValueKey('site-new'),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(Hit.glove)),
        onPressed: busy == null && !waiting ? onNew : null,
        icon: const Icon(Icons.add_rounded),
        label: Text(t('site_new')),
      ),
    ];
  }

  Widget _failed() => Padding(
    padding: const EdgeInsets.fromLTRB(0, Gap.s, Gap.s, 0),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t('sites_failed', {'msg': error}),
          key: const ValueKey('sites-failed'),
          style: Txt.body.copyWith(color: Palette.stop),
        ),
        const SizedBox(height: Gap.m),
        OutlinedButton.icon(
          key: const ValueKey('sites-retry'),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(Hit.min)),
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded),
          label: Text(t('retry')),
        ),
      ],
    ),
  );

  Widget _empty() => ListView(
    key: const ValueKey('sites-empty'),
    padding: const EdgeInsets.fromLTRB(0, Gap.l, Gap.s, Gap.s),
    children: [
      Icon(Icons.map_outlined, size: 40, color: Palette.muted),
      const SizedBox(height: 10),
      Text(t('sites_empty'), textAlign: TextAlign.center, style: Txt.body),
    ],
  );

  Widget _note(String text, Color color, Key key) => Container(
    key: key,
    margin: const EdgeInsets.only(bottom: Gap.s),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: Gap.s),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(Shape.control),
      border: Border.all(color: color.withValues(alpha: 0.5)),
    ),
    child: Row(
      children: [
        Icon(Icons.info_outline_rounded, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: Txt.small.copyWith(color: Palette.text)),
        ),
      ],
    ),
  );
}
