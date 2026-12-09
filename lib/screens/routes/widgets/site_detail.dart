import 'package:material_ui/material_ui.dart';

import '../../../protocol/messages.dart';
import '../../../theme/theme.dart';
import '../route_words.dart';
import 'site_header.dart';

/// What can be done with a site, each null when the robot does not offer it.
class SiteActions {
  const SiteActions({
    this.use,
    this.rename,
    this.delete,
    this.origin,
    this.continueMap,
    this.remap,
    this.markDock,
    this.localize,
    this.recordTags,
  });

  /// Make it the active site (`load_site`).
  final VoidCallback? use;
  final VoidCallback? rename;
  final VoidCallback? delete;

  /// The robot stands at the active site's start point (`load_site` with `origin`).
  final VoidCallback? origin;

  /// Map it on (`mapping_start`), or again from the start (`reset`).
  final VoidCallback? continueMap;
  final VoidCallback? remap;

  /// The robot's place now as the active site's charging point (`mark_dock`).
  final VoidCallback? markDock;

  /// Localize from a tag, record the tags in view.
  final VoidCallback? localize;
  final VoidCallback? recordTags;
}

/// The picked site: its name and what it has, then what can be done with it. The active site
/// keeps its routes' tools (the charging point, the tags, the start point, the map); another
/// site can be used, renamed or deleted. What the robot would refuse now ([busy]) is off, the
/// reason one line above it.
class SiteDetail extends StatelessWidget {
  const SiteDetail({
    super.key,
    required this.site,
    required this.mapping,
    required this.actions,
    required this.language,
    required this.t,
    this.busy,
    this.running,
    this.runningLine,
    this.refusal,
    this.notice,
    this.tags,
  });

  final SiteInfo site;

  /// It is being mapped now.
  final bool mapping;
  final SiteActions actions;
  final String language;
  final String Function(String key, [Map<String, Object> args]) t;

  /// Why a site change would be refused now (the state's busy rule), in words; null when free.
  final String? busy;

  /// The action under way on this page (`use`, `origin`, `map`, `remap`, `rename`, `delete`,
  /// `mark_dock`, `localize`, `record_tags`): its button spins, the others wait.
  final String? running;

  /// Said while [running] (loading the site takes up to a minute).
  final String? runningLine;

  /// The robot's last refusal of an action here, in words.
  final String? refusal;

  /// What the last action here left undone (used, not localized at the start point), in words.
  final String? notice;

  /// The active site's tags, under everything else; null for none.
  final Widget? tags;

  @override
  Widget build(BuildContext context) {
    final mapped = site.mapped;
    final facts = [
      for (final (text, _) in SiteHeader.facts(site, t)) text,
      if (mapped != null) t('site_mapped_at', {'date': formatDay(mapped, language)}),
    ].join(' · ');
    final busy = this.busy;
    final free = busy == null && running == null;
    return Padding(
      padding: const EdgeInsets.only(left: Gap.s),
      child: Container(
        decoration: BoxDecoration(
          color: Palette.panel,
          borderRadius: BorderRadius.circular(Shape.panel),
          border: Border.all(color: Palette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Gap.l, 14, Gap.l, Gap.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      site.site,
                      style: Txt.title.copyWith(fontSize: 20),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (SitePlate.of(site, mapping, t) case final plate?) ...[
                    const SizedBox(width: 8),
                    plate,
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Text(facts, style: Txt.small),
              if (!site.map) ...[
                const SizedBox(height: 8),
                Text(t('site_no_map_detail'), style: Txt.body.copyWith(color: Palette.caution)),
              ],
              const SizedBox(height: 14),
              if (runningLine != null) _line(runningLine!, Palette.auto, spinner: true),
              if (refusal != null)
                _line(refusal!, Palette.stop, key: const ValueKey('site-refusal')),
              if (notice != null)
                _line(notice!, Palette.caution, key: const ValueKey('site-notice'), rows: 3),
              if (busy != null) _line(busy, Palette.caution, key: const ValueKey('site-busy')),
              if (site.active) ..._active(free) else ..._other(free),
              if (site.active) ?tags,
            ],
          ),
        ),
      ),
    );
  }

  /// The active site: the charging point, the tags, the start point and the map; renaming and
  /// deleting wait until another site is active.
  List<Widget> _active(bool free) {
    final idle = running == null;
    final tools = <Widget>[
      if (actions.markDock != null)
        _tool(
          'mark-dock',
          Icons.ev_station_rounded,
          t('mark_dock'),
          'mark_dock',
          idle,
          actions.markDock,
        ),
      if (actions.localize != null)
        _tool(
          'site-localize',
          Icons.my_location_rounded,
          t('site_localize'),
          'localize',
          idle,
          actions.localize,
        ),
      if (actions.recordTags != null)
        _tool(
          'site-tags',
          Icons.qr_code_2_rounded,
          t('site_record_tags'),
          'record_tags',
          idle,
          actions.recordTags,
        ),
      if (actions.origin != null)
        _tool('site-origin', Icons.home_rounded, t('site_origin'), 'origin', free, actions.origin),
      if (actions.continueMap != null)
        _tool(
          'site-map-continue',
          Icons.map_rounded,
          t('site_map_continue'),
          'map',
          free,
          actions.continueMap,
        ),
      if (actions.remap != null)
        _tool(
          'site-remap',
          Icons.restart_alt_rounded,
          t('site_remap'),
          'remap',
          free,
          actions.remap,
          danger: true,
        ),
    ];
    final locked = actions.rename != null || actions.delete != null;
    return [
      Wrap(spacing: Gap.s, runSpacing: Gap.s, children: tools),
      if (locked) ...[
        const SizedBox(height: 18),
        Text(t('site_active_locked'), style: Txt.small),
        const SizedBox(height: 8),
        _renameDelete(false),
      ],
    ];
  }

  /// Another site: use it; rename or delete it, apart.
  List<Widget> _other(bool free) => [
    if (actions.use != null)
      FilledButton.icon(
        key: const ValueKey('site-use'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(Hit.glove)),
        onPressed: free ? actions.use : null,
        icon: running == 'use'
            ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.check_circle_outline_rounded),
        label: Text(
          t('site_use'),
          style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
    if (actions.rename != null || actions.delete != null) ...[
      const SizedBox(height: Gap.xl),
      _renameDelete(free),
    ],
  ];

  /// Rename on the left, delete on the right: apart, so one is not hit for the other; one over
  /// the other when the pane is too narrow for both.
  Widget _renameDelete(bool enabled) => OverflowBar(
    alignment: MainAxisAlignment.spaceBetween,
    overflowSpacing: Gap.l,
    children: [
      if (actions.rename != null)
        OutlinedButton.icon(
          key: const ValueKey('site-rename'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, Hit.min)),
          onPressed: enabled ? actions.rename : null,
          icon: running == 'rename'
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.drive_file_rename_outline_rounded),
          label: Text(t('site_rename')),
        ),
      if (actions.delete != null)
        OutlinedButton.icon(
          key: const ValueKey('site-delete'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, Hit.min),
            foregroundColor: Palette.stop,
            side: BorderSide(color: enabled ? Palette.stop : Palette.line),
          ),
          onPressed: enabled ? actions.delete : null,
          icon: running == 'delete'
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.delete_outline_rounded),
          label: Text(t('site_delete')),
        ),
    ],
  );

  Widget _tool(
    String key,
    IconData icon,
    String label,
    String what,
    bool enabled,
    VoidCallback? onPressed, {
    bool danger = false,
  }) => OutlinedButton.icon(
    key: ValueKey(key),
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(0, Hit.min),
      foregroundColor: danger ? Palette.stop : null,
    ),
    onPressed: enabled ? onPressed : null,
    icon: running == what
        ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
        : Icon(icon),
    label: Text(label),
  );

  Widget _line(String text, Color color, {Key? key, bool spinner = false, int rows = 2}) => Padding(
    key: key,
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        if (spinner)
          const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))
        else
          Icon(Icons.info_outline_rounded, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: Txt.body.copyWith(color: color),
            maxLines: rows,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );
}
