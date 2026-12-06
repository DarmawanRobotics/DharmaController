import 'package:material_ui/material_ui.dart';

import '../screens/connect/connect_screen.dart';
import '../theme/theme.dart';
import 'app_name.dart';
import 'app_settings.dart';
import 'services.dart';

/// The app: its theme, in the look the settings name, and the start screen.
class TeleopApp extends StatefulWidget {
  const TeleopApp({super.key, required this.services});

  final Services services;

  @override
  State<TeleopApp> createState() => _TeleopAppState();
}

class _TeleopAppState extends State<TeleopApp> {
  AppSettings get _settings => widget.services.settings;
  late String _look = _settings.look;

  @override
  void initState() {
    super.initState();
    Palette.use(paletteOf(_look));
    _settings.addListener(_followLook);
  }

  @override
  void dispose() {
    _settings.removeListener(_followLook);
    super.dispose();
  }

  /// The look was changed in the settings: every page takes the other colours, as it is.
  void _followLook() {
    if (_settings.look == _look) return;
    setState(() {
      _look = _settings.look;
      Palette.use(paletteOf(_look));
    });
    redraw(context as Element);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      themeAnimationDuration: Duration.zero, // with the app's own colours, not after them
      home: ConnectScreen(services: widget.services),
    );
  }
}
