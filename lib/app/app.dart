import 'package:material_ui/material_ui.dart';

import '../screens/connect/connect_screen.dart';
import '../theme/theme.dart';
import 'app_settings.dart';
import 'services.dart';

/// The app: its theme, in the look the settings name, its title, in the vendor's name, and the
/// start screen.
class TeleopApp extends StatefulWidget {
  const TeleopApp({super.key, required this.services});

  final Services services;

  @override
  State<TeleopApp> createState() => _TeleopAppState();
}

class _TeleopAppState extends State<TeleopApp> {
  AppSettings get _settings => widget.services.settings;
  late String _look = _settings.look;

  /// The vendor the title names (the task switcher shows it).
  late String _vendor = _settings.vendorName;

  @override
  void initState() {
    super.initState();
    Palette.use(paletteOf(_look));
    _settings.addListener(_followSettings);
  }

  @override
  void dispose() {
    _settings.removeListener(_followSettings);
    super.dispose();
  }

  /// The look or the vendor was changed in the settings. Another look: every page takes the
  /// other colours, as it is. Another vendor: the title says its name.
  void _followSettings() {
    final look = _settings.look;
    final vendor = _settings.vendorName;
    if (look == _look && vendor == _vendor) return;
    final lookChanged = look != _look;
    setState(() {
      _look = look;
      _vendor = vendor;
      if (lookChanged) Palette.use(paletteOf(look));
    });
    if (lookChanged) redraw(context as Element);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: Brand(vendor: _vendor).appName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      themeAnimationDuration: Duration.zero, // with the app's own colours, not after them
      home: ConnectScreen(services: widget.services),
    );
  }
}
