import 'package:material_ui/material_ui.dart';

import '../../../app/app_settings.dart';
import '../../../app/services.dart';
import '../../../theme/theme.dart';

/// The Skydroid sticks are read: on a handheld the SDK knows, or with the G12 picked by hand on
/// one it does not know (never without the SDK in the build).
bool skydroidReads(Services services) =>
    services.skydroid.available ||
    (services.settings.controller == Controller.g12 && services.skydroid.device != 'none');

/// Which H12 channel drives, strafes and turns, and which are reversed.
class H12Mapping extends StatelessWidget {
  const H12Mapping({super.key, required this.services});

  final Services services;

  AppSettings get _settings => services.settings;
  String t(String key, [Map<String, Object> args = const {}]) => services.t(key, args);

  @override
  Widget build(BuildContext context) {
    final skydroid = services.skydroid;
    final channels = _settings.skydroidChannels;
    final invert = _settings.skydroidInvert;
    final rows = [('h12_forward', 0), ('h12_right', 1), ('h12_turn', 2)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          skydroidReads(services)
              ? t('h12_state', {'state': skydroid.state.isEmpty ? '…' : skydroid.state})
              : t(skydroid.device == 'none' ? 'h12_none' : 'h12_not_here'),
          style: Txt.small,
        ),
        for (final (key, i) in rows)
          Row(
            children: [
              Expanded(child: Text(t(key), style: Txt.body)),
              DropdownButton<int>(
                value: channels[i],
                items: [
                  for (var c = 1; c <= 12; c++)
                    DropdownMenuItem(value: c, child: Text('${t('h12_channel')} $c')),
                ],
                onChanged: (c) {
                  if (c == null) return;
                  _settings.update(skydroidChannels: [...channels]..[i] = c);
                },
              ),
              const SizedBox(width: 8),
              Text(t('h12_invert'), style: Txt.small),
              Checkbox(
                value: invert[i],
                onChanged: (value) =>
                    _settings.update(skydroidInvert: [...invert]..[i] = value ?? false),
              ),
            ],
          ),
      ],
    );
  }
}
