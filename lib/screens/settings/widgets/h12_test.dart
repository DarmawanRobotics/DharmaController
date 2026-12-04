import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../theme/theme.dart';

/// The H12's channels as bars, to find which stick, key and switch is which.
class H12Test extends StatelessWidget {
  const H12Test({super.key, required this.services});

  final Services services;

  String t(String key, [Map<String, Object> args = const {}]) => services.t(key, args);

  @override
  Widget build(BuildContext context) {
    final skydroid = services.skydroid;
    return ListenableBuilder(
      listenable: skydroid,
      builder: (context, _) {
        final values = skydroid.channels;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('h12_sticks'), style: Txt.title),
            const SizedBox(height: 6),
            for (var c = 1; c <= values.length && c <= 12; c++)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  children: [
                    SizedBox(width: 34, child: Text('CH$c', style: Txt.small)),
                    Expanded(
                      child: LinearProgressIndicator(
                        value: ((values[c - 1] - 1000) / 1000).clamp(0.0, 1.0),
                        minHeight: 6,
                        color: Palette.remote,
                        backgroundColor: Palette.line,
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text('${values[c - 1]}', style: Txt.small, textAlign: TextAlign.end),
                    ),
                  ],
                ),
              ),
            if (values.isEmpty) Text(skydroid.state, style: Txt.small),
          ],
        );
      },
    );
  }
}
