import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../net/teleop_client.dart';
import '../../protocol/messages.dart';
import '../../theme/theme.dart';
import '../../widgets/build_probe.dart';
import '../../widgets/form_rows.dart';
import '../../widgets/select.dart';
import 'widgets/inspection_card.dart';
import 'widgets/interval_slider.dart';
import 'widgets/model_list.dart';
import 'widgets/people_card.dart';
import 'widgets/type_dialog.dart';
import 'widgets/type_list.dart';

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
  List<InspectionModel>? _models;
  String? _modelsError;
  List<InspectionCategory>? _types;
  String? _typesError;
  Timer? _typesRefresh;
  final Set<String> _busy = {};
  String? _switchingTo;

  /// What the page shows of the robot: built again when that changes, not for every state.
  late final Selected<Object?> _shown = Selected(client, () => _pick(client));

  TeleopClient get client => widget.client;

  /// What the page shows of the robot, as plain values: the session (what it offers), the
  /// inspection and what it saw last, the person detection. A state that only moved the robot
  /// leaves it as it was.
  static Object? _pick(TeleopClient client) {
    final inspection = client.state.inspection;
    final last = inspection?.last;
    final people = client.state.people;
    return (
      client.welcome,
      inspection == null
          ? null
          : (
              inspection.on,
              inspection.state,
              inspection.model,
              inspection.interval,
              inspection.error,
              inspection.count,
              inspection.reports,
              inspection.queue,
              inspection.queueMax,
            ),
      last == null
          ? null
          : (
              last.category,
              last.reported,
              last.latencyMs,
              last.age,
              last.description,
              last.source,
              last.waited,
            ),
      people == null
          ? null
          : (
              people.on,
              people.state,
              people.count,
              people.latencyMs,
              people.age,
              people.backend,
              people.error,
            ),
    );
  }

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
    _shown.dispose();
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

  Future<void> _setInterval(double seconds) =>
      _send('pace', 'inspection_set', {'interval': seconds}, t('pace'));

  Future<void> _setModel(String name) async {
    setState(() => _switchingTo = name);
    await _send('model', 'inspection_set', {'model': name}, t('model'));
    if (mounted) setState(() => _switchingTo = null);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.night,
      body: SafeArea(
        child: ListenableBuilder(listenable: _shown, builder: (context, _) => _page()),
      ),
    );
  }

  Widget _page() {
    BuildProbe.hit('patrol.page');
    return Padding(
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
    );
  }

  Widget _inspection(InspectionStatus? status) {
    final live = _has('inspection_set') && status != null && status.state != 'offline';
    final pace = status?.pace ?? 'continuous';
    final current = status?.interval ?? 0.0;
    return ListView(
      padding: const EdgeInsets.only(left: 8, right: 4, bottom: 16),
      children: [
        SectionTitle(t('section_inspection')),
        InspectionCard(status: status, language: widget.language),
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
        ChoiceRow(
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
        if (pace == 'interval')
          IntervalSlider(
            current: current,
            enabled: live && !_busy.contains('pace'),
            language: widget.language,
            onChanged: _setInterval,
          ),
        SectionTitle(t('section_model')),
        ModelList(
          models: _models,
          error: _modelsError,
          status: status,
          live: live,
          switchingTo: _switchingTo,
          language: widget.language,
          onPick: _setModel,
        ),
        SectionTitle(t('section_types')),
        TypeList(
          supported: _has('inspection_categories'),
          types: _types,
          error: _typesError,
          editable: live && !_busy.contains('types'),
          language: widget.language,
          onSave: _saveTypes,
          onEdit: _editType,
        ),
      ],
    );
  }

  Widget _people(PeopleStatus? people) {
    final live = _has('people_set') && people != null && people.state != 'offline';
    return PeopleCard(
      people: people,
      language: widget.language,
      onChanged: live && !_busy.contains('people') ? _setPeople : null,
    );
  }
}
