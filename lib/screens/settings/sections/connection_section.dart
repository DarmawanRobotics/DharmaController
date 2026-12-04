import 'package:flutter/material.dart';

import '../../../app/app_settings.dart';
import '../../../app/services.dart';
import '../../../robots/robots.dart';
import '../../../widgets/form_rows.dart';
import '../widgets/settings_page.dart';

/// Connection (admin only): which robot and controller, each robot's address, the port, the
/// token, this handheld's name and the admin PIN.
class ConnectionSection extends StatefulWidget {
  const ConnectionSection({super.key, required this.services});

  final Services services;

  @override
  State<ConnectionSection> createState() => _ConnectionSectionState();
}

class _ConnectionSectionState extends State<ConnectionSection> {
  late final _hosts = {
    for (final robot in robots) robot.id: TextEditingController(text: _settings.hostOf(robot)),
  };
  late final _port = TextEditingController(text: '${_settings.port}');
  late final _token = TextEditingController(text: _settings.token);
  late final _name = TextEditingController(text: _settings.handheldName);
  final _pin = TextEditingController();
  bool _showToken = false;

  AppSettings get _settings => widget.services.settings;
  String t(String key, [Map<String, Object> args = const {}]) => widget.services.t(key, args);

  @override
  void dispose() {
    for (final field in _hosts.values) {
      field.dispose();
    }
    _port.dispose();
    _token.dispose();
    _name.dispose();
    _pin.dispose();
    super.dispose();
  }

  /// Keeps the connection fields: on Save and when leaving the page.
  Future<void> _save() async {
    final hosts = {
      for (final robot in robots)
        robot.id: _hosts[robot.id]!.text.trim() == robot.host ? '' : _hosts[robot.id]!.text.trim(),
    };
    final parsed = int.tryParse(_port.text.trim());
    final port = parsed != null && parsed > 0 && parsed < 65536 ? parsed : AppSettings.defaultPort;
    final name = _name.text.trim();
    final token = _token.text;
    final pin = _pin.text.trim();
    if (RegExp(r'^\d{4,6}$').hasMatch(pin) && pin != _settings.adminPin) {
      await _settings.update(adminPin: pin);
      _pin.clear();
    }
    if (robots.every(
          (robot) =>
              _settings.hostOf(robot) == (hosts[robot.id]!.isEmpty ? robot.host : hosts[robot.id]),
        ) &&
        port == _settings.port &&
        token == _settings.token &&
        name == _settings.handheldName) {
      return;
    }
    await _settings.update(hosts: hosts, port: port, token: token, handheldName: name);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('saved'))));
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration field(String label, {Widget? suffix}) =>
        InputDecoration(labelText: label, isDense: true, suffixIcon: suffix);
    // leaving the page keeps what was typed
    return PopScope<Object?>(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) _save();
      },
      child: SettingsPage(
        title: t('section_connection'),
        children: [
          ChoiceRow(
            t('robot_choice'),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'auto', label: Text(t('robot_auto'))),
                for (final robot in robots) ButtonSegment(value: robot.id, label: Text(robot.name)),
              ],
              selected: {_settings.chosenRobot?.id ?? 'auto'},
              showSelectedIcon: false,
              expandedInsets: EdgeInsets.zero,
              onSelectionChanged: (selection) => _settings.update(robotChoice: selection.first),
            ),
            hint: t('robot_choice_hint'),
          ),
          ChoiceRow(
            t('controller'),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: 'auto',
                  icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: Text(t('controller_auto')),
                ),
                for (final c in Controller.values)
                  ButtonSegment(
                    value: c.name,
                    icon: Icon(c.icon, size: 18),
                    label: Text(c.shortName),
                  ),
              ],
              selected: {_settings.chosenController?.name ?? 'auto'},
              showSelectedIcon: false,
              expandedInsets: EdgeInsets.zero,
              onSelectionChanged: (selection) => selection.first == 'auto'
                  ? _settings.update(autoController: true)
                  : _settings.update(controller: Controller.values.byName(selection.first)),
            ),
            hint:
                '${_settings.controller.label}: ${t('controller_hint_${_settings.controller.name}')}',
          ),

          for (final robot in robots) ...[
            TextField(
              controller: _hosts[robot.id],
              keyboardType: TextInputType.url,
              decoration: field('${robot.maker} ${robot.name}  ·  ${t('robot_address')}'),
            ),
            const SizedBox(height: 10),
          ],
          TextField(
            controller: _port,
            keyboardType: TextInputType.number,
            decoration: field(t('port')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _token,
            obscureText: !_showToken,
            autocorrect: false,
            enableSuggestions: false,
            decoration: field(
              t('token'),
              suffix: IconButton(
                onPressed: () => setState(() => _showToken = !_showToken),
                icon: Icon(_showToken ? Icons.visibility_off_rounded : Icons.visibility_rounded),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(controller: _name, decoration: field(t('handheld_name'))),
          const SizedBox(height: 12),
          TextField(
            controller: _pin,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: 6,
            decoration: field(t('pin_new')).copyWith(counterText: '', helperText: t('pin_hint')),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.check_rounded),
              label: Text(t('save')),
            ),
          ),
        ],
      ),
    );
  }
}
