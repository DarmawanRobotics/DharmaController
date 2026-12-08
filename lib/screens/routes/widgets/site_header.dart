import 'package:material_ui/material_ui.dart';

import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';

/// One site in the list: its map mark, its name, what it has (routes, a map, a charging point),
/// a plate when it is being mapped or else the active one, and the chevron that opens its routes.
class SiteHeader extends StatelessWidget {
  const SiteHeader({
    super.key,
    required this.site,
    required this.selected,
    required this.expanded,
    required this.mapping,
    required this.onTap,
    required this.onToggle,
    required this.t,
  });

  final SiteInfo site;
  final bool selected;
  final bool expanded;

  /// It is being mapped now.
  final bool mapping;
  final VoidCallback onTap;
  final VoidCallback onToggle;
  final String Function(String key, [Map<String, Object> args]) t;

  /// A site's row: taller than a route's under it.
  static const height = 64.0;

  /// What it has, as the parts of one line; the missing map is the caution part.
  static List<(String, bool)> facts(
    SiteInfo site,
    String Function(String, [Map<String, Object>]) t,
  ) => [
    (t('site_routes_count', {'n': site.routes}), false),
    site.map ? (t('site_has_map'), false) : (t('site_no_map'), true),
    if (site.dock) (t('site_has_dock'), false),
  ];

  @override
  Widget build(BuildContext context) {
    final parts = facts(site, t);
    return Material(
      color: selected ? Palette.auto.withValues(alpha: 0.14) : Palette.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Shape.control),
        side: BorderSide(color: selected ? Palette.auto : Palette.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(Shape.control),
        onTap: onTap,
        child: SizedBox(
          height: SiteHeader.height,
          child: Row(
            children: [
              const SizedBox(width: Gap.m),
              Icon(
                site.map ? Icons.map_rounded : Icons.map_outlined,
                size: 22,
                color: site.map ? Palette.auto : Palette.muted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            site.site,
                            style: Txt.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (SitePlate.of(site, mapping, t) case final plate?) ...[
                          const SizedBox(width: 6),
                          plate,
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text.rich(
                      TextSpan(
                        children: [
                          for (final (i, (text, caution)) in parts.indexed) ...[
                            if (i > 0) const TextSpan(text: ' · '),
                            TextSpan(
                              text: text,
                              style: caution ? TextStyle(color: Palette.caution) : null,
                            ),
                          ],
                        ],
                      ),
                      style: Txt.small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              SizedBox.square(
                dimension: Hit.min,
                child: IconButton(
                  key: ValueKey('site-toggle-${site.site}'),
                  onPressed: onToggle,
                  icon: AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 160),
                    child: const Icon(Icons.expand_more_rounded),
                  ),
                ),
              ),
              const SizedBox(width: Gap.xs),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small plate on a site: AKTIF, MEMETAKAN.
class SitePlate extends StatelessWidget {
  const SitePlate({super.key, required this.text, required this.color});

  /// The plate of [site]: being mapped (a site mapped is the active one), else active, else
  /// none.
  static SitePlate? of(SiteInfo site, bool mapping, String Function(String key) t) => mapping
      ? SitePlate(text: t('site_mapping_badge'), color: Palette.remote)
      : site.active
      ? SitePlate(text: t('site_active'), color: Palette.ok)
      : null;

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(Shape.chip),
      border: Border.all(color: color.withValues(alpha: 0.6)),
    ),
    child: Text(text, style: Txt.micro.copyWith(color: color, letterSpacing: 0.8)),
  );
}
