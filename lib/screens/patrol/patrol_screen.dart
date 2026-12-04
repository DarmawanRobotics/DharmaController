import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../net/teleop_client.dart';
import '../../protocol/messages.dart';
import '../../theme/theme.dart';
import '../../widgets/glass.dart';
import 'inspection_look.dart';
import 'widgets/model_tile.dart';
import 'widgets/type_dialog.dart';

/// Inspection and patrol, live on the robot: the VLM inspection on or off, its pace and model,
/// what it saw last, person detection on or off, and the patrol speed.
class PatrolScreen extends StatefulWidget {
  const PatrolScreen({
    super.key,
    required this.client,
    required this.language,
    required this.onRun,
  });

  final TeleopClient client;
  final String language;
  final RunCommand onRun;

  @override
  State<PatrolScreen> createState() => _PatrolScreenState();
}

class _PatrolScreenState extends State<PatrolScreen> {
  /// Seconds between interval frames the slider steps through.
  static const _intervals = [
    0.1,
    0.2,
    0.5,
    1.0,
    2.0,
    3.0,
    5.0,
    10.0,
    15.0,
    20.0,
    30.0,
    45.0,
    60.0,
    90.0,
    120.0,
    180.0,
    300.0,
  ];
  static const _maxTypes = 12;

  List<InspectionModel>? _models;
  String? _modelsError;
  List<InspectionCategory>? _types;
  String? _typesError;
  Timer? _typesRefresh;
  final Set<String> _busy = {};
  String? _switchingTo;
  int? _intervalDraft; // index into _intervals while the slider is dragged

  TeleopClient get client => widget.client;

  String t(String key, [Map<String, Object> args = const {}]) => tr(widget.language, key, args);

  bool _has(String command) => client.welcome?.has(command) ?? false;

  @override
  void initState() {
    super.initState();
    // after the first frame: asking the robot marks the screen below busy, which rebuilds it
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _fetchModels();
      _fetchTypes();
    });
  }

  @override
  void dispose() {
    _typesRefresh?.cancel();
    super.dispose();
  }

  Future<void> _fetchTypes({bool spinner = true}) async {
    if (!_has('inspection_categories')) return;
    if (spinner) {
      setState(() {
        _types = null;
        _typesError = null;
      });
    }
    final result = await widget.onRun(
      'inspection_categories',
      label: t('section_types'),
      quiet: true,
    );
    if (!mounted) return;
    setState(() {
      _types = InspectionCategory.listFromJson(result.data);
      _typesError = result.ok ? null : (result.message.isEmpty ? t('failed') : result.message);
    });
  }

  /// Sends the whole list of finding types; the robot replaces its own with it.
  Future<void> _saveTypes(List<InspectionCategory> types) async {
    final ok = await _send('types', 'inspection_set', {
      'categories': [for (final type in types) type.toJson()],
    }, t('types_saved'));
    if (!ok || !mounted) return;
    setState(() => _types = types);
    // the robot's texts (built-in descriptions) once its status has caught up
    _typesRefresh?.cancel();
    _typesRefresh = Timer(const Duration(milliseconds: 1500), () => _fetchTypes(spinner: false));
  }

  Future<void> _editType(InspectionCategory? type) async {
    final types = _types ?? const <InspectionCategory>[];
    final edited = await showDialog<TypeEdit>(
      context: context,
      builder: (context) => TypeDialog(
        type: type,
        taken: {for (final other in types) other.name},
        canDelete: type != null && types.length > 1,
        t: t,
        language: widget.language,
      ),
    );
    if (edited == null) return;
    if (edited.delete) {
      await _saveTypes([
        for (final other in types)
          if (other.name != type!.name) other,
      ]);
      return;
    }
    final changed = InspectionCategory(
      name: edited.name,
      desc: edited.desc.isEmpty && type != null ? type.desc : edited.desc,
      report: edited.report,
      builtin: type?.builtin ?? builtinFindingTypes.contains(edited.name),
      ownDesc: edited.desc.isNotEmpty,
    );
    await _saveTypes(
      type == null
          ? [...types, changed]
          : [for (final other in types) other.name == type.name ? changed : other],
    );
  }

  Future<void> _fetchModels() async {
    if (!_has('inspection_models')) {
      setState(() => _models = const []);
      return;
    }
    setState(() {
      _models = null;
      _modelsError = null;
    });
    final result = await widget.onRun('inspection_models', label: t('models'), quiet: true);
    if (!mounted) return;
    setState(() {
      _models = InspectionModel.listFromJson(result.data);
      _modelsError = result.ok ? null : (result.message.isEmpty ? t('failed') : result.message);
    });
  }

  /// Runs a command; [key] marks its control busy meanwhile. A failure shows why.
  Future<bool> _send(String key, String name, Map<String, Object?> args, String label) async {
    setState(() => _busy.add(key));
    final result = await widget.onRun(name, args: args, label: label, quiet: true);
    if (!mounted) return result.ok;
    setState(() => _busy.remove(key));
    if (!result.ok) {
      final why = result.message.isEmpty ? t('failed') : result.message;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$label: $why')));
    }
    return result.ok;
  }

  void _setPeople(bool on) {
    _send('people', 'people_set', {'enabled': on}, t(on ? 'people_on' : 'people_off_done'));
  }

  void _setEnabled(bool on) {
    _send('enabled', 'inspection_set', {'enabled': on}, t(on ? 'inspection_on' : 'inspection_off'));
  }

  void _setPace(String pace, double current) {
    final interval = switch (pace) {
      'continuous' => 0.0,
      'stops' => -1.0,
      _ => current > 0 ? current : 10.0,
    };
    _send('pace', 'inspection_set', {'interval': interval}, t('pace'));
  }

  Future<void> _setInterval(double seconds) async {
    await _send('pace', 'inspection_set', {'interval': seconds}, t('pace'));
    if (mounted) setState(() => _intervalDraft = null);
  }

  String _every(double seconds) {
    if (seconds >= 120 && seconds % 60 == 0) return t('every_min', {'n': seconds ~/ 60});
    return t('every_s', {'n': seconds < 1 ? seconds.toStringAsFixed(1) : '${seconds.round()}'});
  }

  Future<void> _setModel(String name) async {
    setState(() => _switchingTo = name);
    await _send('model', 'inspection_set', {'model': name}, t('model'));
    if (mounted) setState(() => _switchingTo = null);
  }

  /// The index of the offered interval closest to [seconds].
  static int _nearest(double seconds) {
    var best = 0;
    for (var i = 1; i < _intervals.length; i++) {
      if ((_intervals[i] - seconds).abs() < (_intervals[best] - seconds).abs()) best = i;
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.night,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: client,
          builder: (context, _) => Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    Expanded(child: Text(t('patrol_page'), style: Txt.title)),
                    IconButton(
                      onPressed: _models == null ? null : _fetchModels,
                      tooltip: t('refresh'),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 6, child: _inspection(client.state.inspection)),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 5,
                        child: ListView(
                          padding: const EdgeInsets.only(bottom: 16),
                          children: [_people(client.state.people)],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _inspection(InspectionStatus? status) {
    final live = _has('inspection_set') && status != null && status.state != 'offline';
    final pace = status?.pace ?? 'continuous';
    final current = status?.interval ?? 0.0;
    return ListView(
      padding: const EdgeInsets.only(left: 8, right: 4, bottom: 16),
      children: [
        _section(t('section_inspection')),
        _statusCard(status),
        const SizedBox(height: 6),
        SwitchListTile(
          key: const ValueKey('inspection-switch'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(t('inspection_switch'), style: Txt.body),
          subtitle: Text(t('inspection_switch_hint'), style: Txt.small),
          value: status?.on ?? false,
          onChanged: live && !_busy.contains('enabled') ? _setEnabled : null,
        ),
        _choice(
          t('pace'),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'continuous', label: Text(t('pace_continuous'))),
              ButtonSegment(value: 'interval', label: Text(t('pace_interval'))),
              ButtonSegment(value: 'stops', label: Text(t('pace_stops'))),
            ],
            selected: {pace},
            showSelectedIcon: false,
            expandedInsets: EdgeInsets.zero,
            onSelectionChanged: live && !_busy.contains('pace')
                ? (selection) => _setPace(selection.first, current)
                : null,
          ),
          hint: t('pace_hint_$pace'),
        ),
        if (pace == 'interval') _intervalSlider(current, live),
        _section(t('section_model')),
        ..._modelTiles(status, live),
        _section(t('section_types')),
        ..._typeTiles(live),
      ],
    );
  }

  List<Widget> _typeTiles(bool live) {
    if (!_has('inspection_categories')) return [Text(t('types_unsupported'), style: Txt.small)];
    final types = _types;
    final error = _typesError;
    if (types == null) {
      return const [
        Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator(color: Palette.auto)),
        ),
      ];
    }
    if (error != null) return [Text(error, style: Txt.body.copyWith(color: Palette.stop))];
    final editable = live && !_busy.contains('types');
    return [
      // its own Material: list tiles paint their ink there
      Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            for (final type in types)
              ListTile(
                key: ValueKey('type-${type.name}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  type.report ? Icons.campaign_rounded : Icons.visibility_rounded,
                  color: type.report ? Palette.stop : Palette.muted,
                ),
                title: Text(categoryLabel(widget.language, type.name), style: Txt.body),
                subtitle: Text(
                  type.desc,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Txt.small,
                ),
                trailing: Switch(
                  value: type.report,
                  onChanged: editable
                      ? (report) => _saveTypes([
                          for (final other in types)
                            other.name == type.name ? other.copyWith(report: report) : other,
                        ])
                      : null,
                ),
                onTap: editable ? () => _editType(type) : null,
              ),
          ],
        ),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('type-add'),
          onPressed: editable && types.length < _maxTypes ? () => _editType(null) : null,
          icon: const Icon(Icons.add_rounded),
          label: Text(t('type_add')),
        ),
      ),
      Text(t('types_hint'), style: Txt.small),
    ];
  }

  /// How often interval mode takes a frame for the queue: 0.1 s to 5 min.
  Widget _intervalSlider(double current, bool live) {
    final index = _intervalDraft ?? _nearest(current);
    final seconds = _intervalDraft == null ? current : _intervals[index];
    final enabled = live && !_busy.contains('pace');
    return _choice(
      _every(seconds),
      Slider(
        key: const ValueKey('interval-slider'),
        value: index.toDouble(),
        max: (_intervals.length - 1).toDouble(),
        divisions: _intervals.length - 1,
        label: _every(_intervals[index]),
        onChanged: enabled ? (v) => setState(() => _intervalDraft = v.round()) : null,
        onChangeEnd: enabled ? (v) => _setInterval(_intervals[v.round()]) : null,
      ),
      hint: t('pace_hint_queue'),
    );
  }

  Widget _statusCard(InspectionStatus? status) {
    final look = inspectionLook(status);
    final lines = <String>[];
    if (status == null) {
      lines.add(t('inspection_missing'));
    } else {
      if (status.model.isNotEmpty) lines.add(status.model);
      lines.add(t('inspection_counts', {'n': status.count, 'm': status.reports}));
      if (status.queue > 0 || (status.pace == 'interval' && status.queueMax > 0)) {
        lines.add(t('queue_line', {'n': status.queue, 'm': status.queueMax}));
      }
      final last = status.last;
      if (last != null) lines.add(_lastText(last));
      if (status.state == 'error' && status.error.isNotEmpty) lines.add(status.error);
    }
    return Glass(
      color: Palette.panel,
      border: look.color.withValues(alpha: 0.5),
      radius: 14,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(look.icon, size: 18, color: look.color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(t(look.key), style: Txt.title.copyWith(color: look.color)),
              ),
            ],
          ),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(line, style: Txt.small.copyWith(color: Palette.text)),
            ),
        ],
      ),
    );
  }

  String _lastText(InspectionResult last) {
    final what = last.clear ? t('cat_none') : categoryLabel(widget.language, last.category);
    final age = last.age;
    final parts = [
      t('last_result', {'what': what}),
      '${(last.latencyMs / 1000).toStringAsFixed(1)} s',
      if (age != null) age < 60 ? t('ago_s', {'n': age}) : t('ago_min', {'n': age ~/ 60}),
      if (last.waited > 1) t('waited', {'n': last.waited}),
      if (last.reported) t('reported'),
    ];
    final text = parts.join('  ·  ');
    return last.description.isEmpty ? text : '$text\n${last.description}';
  }

  List<Widget> _modelTiles(InspectionStatus? status, bool live) {
    final models = _models;
    final error = _modelsError;
    if (models == null) {
      return const [
        Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator(color: Palette.auto)),
        ),
      ];
    }
    if (error != null) return [Text(error, style: Txt.body.copyWith(color: Palette.stop))];
    if (models.isEmpty) return [Text(t('no_models'), style: Txt.small)];
    final current = status == null ? '' : fullModelName(status.model);
    final loading = status?.state == 'loading';
    return [
      for (final model in models)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ModelTile(
            name: model.name,
            note: fullModelName(model.name) == current
                ? t('model_active')
                : switch (model.installed) {
                    true => t('model_ready'),
                    false => t('model_missing', {'name': model.name}),
                    null => t('model_unknown'),
                  },
            active: fullModelName(model.name) == current,
            working:
                _switchingTo == model.name || (loading && fullModelName(model.name) == current),
            onTap:
                live &&
                    _switchingTo == null &&
                    model.installed != false &&
                    fullModelName(model.name) != current
                ? () => _setModel(model.name)
                : null,
          ),
        ),
    ];
  }

  Widget _people(PeopleStatus? people) {
    final live = _has('people_set') && people != null && people.state != 'offline';
    final lines = <String>[];
    if (people == null) {
      lines.add(t('people_missing'));
    } else {
      final count = people.count;
      if (count != null) {
        lines.add(
          t('people_detail', {'n': count, 'ms': people.latencyMs, 'backend': people.backend}),
        );
      }
      if (people.state == 'error' && people.error.isNotEmpty) lines.add(people.error);
    }
    return Glass(
      color: Palette.panel,
      radius: 14,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t('section_people'), style: Txt.title),
          // its own Material: the panel's colour would hide the tile's ink
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              key: const ValueKey('people-switch'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(t('people_switch'), style: Txt.body),
              subtitle: Text(t('people_switch_hint'), style: Txt.small),
              value: people?.on ?? false,
              onChanged: live && !_busy.contains('people') ? _setPeople : null,
            ),
          ),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(line, style: Txt.small.copyWith(color: Palette.text)),
            ),
        ],
      ),
    );
  }

  Widget _section(String title) {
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

  Widget _choice(String label, Widget control, {String? hint}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Txt.body),
          const SizedBox(height: 6),
          control,
          if (hint != null) ...[const SizedBox(height: 4), Text(hint, style: Txt.small)],
        ],
      ),
    );
  }
}
