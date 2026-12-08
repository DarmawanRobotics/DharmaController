// Renders the System settings and the start screen with Dharma's brand and with a vendor's own
// (Ezra, with a logo drawn here), in the light and the dark look, at Retroid Pocket size with
// the app's real fonts. Off in normal test runs:
//   flutter test --dart-define=SCREENSHOTS=true test/branding_screenshots_test.dart
// --dart-define=SHOTS_DIR=<folder> saves the pictures there instead of build/screenshots/branding.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/logo_store.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/connect/connect_screen.dart';
import 'package:flutter_teleop/screens/settings/settings_screen.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _enabled = bool.fromEnvironment('SCREENSHOTS');
const _folder = String.fromEnvironment('SHOTS_DIR', defaultValue: 'build/screenshots/branding');
final _frame = GlobalKey();

/// A vendor's logo as a PNG: a rounded square in a warm gradient with a white E of three bars.
Future<Uint8List> _ezraLogo() async {
  const size = 256.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final square = RRect.fromRectAndRadius(
    const Rect.fromLTWH(8, 8, size - 16, size - 16),
    const Radius.circular(56),
  );
  canvas.drawRRect(
    square,
    Paint()
      ..shader = ui.Gradient.linear(const Offset(0, 0), const Offset(size, size), const [
        Color(0xFFFF8A3D),
        Color(0xFFE5484D),
      ]),
  );
  final white = Paint()..color = const Color(0xFFFFFFFF);
  const left = 74.0;
  canvas.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTWH(left, 62, 30, 132), const Radius.circular(8)),
    white,
  );
  for (final (top, width) in const [(62.0, 112.0), (113.0, 84.0), (164.0, 112.0)]) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(left, top, width, 30), const Radius.circular(8)),
      white,
    );
  }
  final image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}

/// The app's services with these settings, on a Retroid Pocket or a Skydroid G12.
Future<Services> _services(
  WidgetTester tester, {
  required String look,
  String language = 'id',
  String? vendor,
  String? logo,
  bool g12 = false,
  LogoStore? logos,
}) async {
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData({
    'language': language,
    'look': look,
    'token': 'demo',
    'vendor_name': ?vendor,
    'vendor_logo': ?logo,
  });
  final settings = (await tester.runAsync(AppSettings.load))!
    ..detected = g12 ? Controller.g12 : Controller.retroid;
  final services = Services(
    settings: settings,
    client: TeleopClient(),
    discovery: Discovery(),
    gamepad: GamepadInput(),
    video: WebRtcVideo(),
    logos: logos,
  );
  services.skydroid
    ..model = g12 ? 'Skydroid G12' : 'Retroid Pocket 5'
    ..device = g12 ? 'H12' : 'none'
    ..state = g12 ? 'connected' : '';
  return services;
}

Future<void> _show(WidgetTester tester, String look, Widget home) async {
  Palette.use(paletteOf(look));
  tester.view.physicalSize = const Size(1334, 750); // Retroid Pocket in landscape
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _frame,
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: home),
    ),
  );
  await _settle(tester);
}

/// Lets what loads for real (the logo files, the handheld's addresses) arrive, and the
/// animations end.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump(const Duration(milliseconds: 250));
  }
}

Future<void> _save(WidgetTester tester, String name) async {
  await _settle(tester);
  await tester.runAsync(() async {
    final boundary = _frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.5);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_folder/$name.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

/// Opens the System section of the settings opened while driving.
Future<void> _openSystem(WidgetTester tester, Services services) async {
  await _show(tester, services.settings.look, SettingsScreen(services: services));
  await tester.tap(find.text(services.t('section_system')));
  await _settle(tester);
}

/// Scrolls the settings page down by [dy] (to the vendor's controls).
Future<void> _scrollBy(WidgetTester tester, double dy) async {
  await tester.drag(find.byType(Scrollable).last, Offset(0, -dy));
  await _settle(tester);
}

/// Scrolls the settings page to its end: a few drags, as the list learns its length while it
/// builds what comes into view.
Future<void> _scrollDown(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -400));
    await tester.pump(const Duration(milliseconds: 300));
  }
  await _settle(tester);
}

void main() {
  late String logo;

  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));
  tearDownAll(() => Palette.use(darkPalette));
  setUpAll(() async {
    if (!_enabled) return;
    final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    for (final family in manifest.cast<Map<String, dynamic>>()) {
      final loader = FontLoader(family['family'] as String);
      for (final font in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
    final folder = Directory.systemTemp.createTempSync('vendor_logo_');
    logo = '${folder.path}/vendor_logo_1.png';
    File(logo).writeAsBytesSync(await _ezraLogo());
  });

  for (final look in const ['light', 'dark']) {
    testWidgets('system, Dharma, $look', skip: !_enabled, (tester) async {
      final services = await _services(tester, look: look);
      await _openSystem(tester, services);
      await _save(tester, 'system_dharma_$look');
      await _scrollBy(tester, 200);
      await _save(tester, 'system_dharma_${look}_mid');
      await _scrollDown(tester);
      await _save(tester, 'system_dharma_${look}_end');
    });

    testWidgets('system, Ezra, $look', skip: !_enabled, (tester) async {
      final services = await _services(tester, look: look, vendor: 'Ezra', logo: logo, g12: true);
      await _openSystem(tester, services);
      await _save(tester, 'system_ezra_$look');
      // the vendor's controls ask for the admin PIN
      await tester.tap(find.byKey(const ValueKey('vendor-rename')));
      await _settle(tester);
      await _save(tester, 'system_pin_$look');
      for (final digit in '1234'.split('')) {
        await tester.tap(find.text(digit).last);
        await tester.pump();
      }
      await _settle(tester);
      await tester.enterText(find.byKey(const ValueKey('vendor-name')), 'Ezra Robotics');
      await _settle(tester);
      await _save(tester, 'system_name_$look');
      await tester.tap(find.text(services.t('cancel')));
      await _settle(tester);
      await _save(tester, 'system_ezra_${look}_open');
      await _scrollBy(tester, 200);
      await _save(tester, 'system_ezra_${look}_mid');
      await _scrollDown(tester);
      await _save(tester, 'system_ezra_${look}_end');
      await tester.tap(find.byKey(const ValueKey('reset-display')));
      await _settle(tester);
      await _save(tester, 'system_reset_$look');
    });

    testWidgets('start screen, Dharma, $look', skip: !_enabled, (tester) async {
      final services = await _services(tester, look: look);
      await _show(tester, look, ConnectScreen(services: services, autoConnect: false));
      await _save(tester, 'start_dharma_$look');
    });

    testWidgets('start screen, Ezra, $look', skip: !_enabled, (tester) async {
      final services = await _services(tester, look: look, vendor: 'Ezra', logo: logo);
      await _show(tester, look, ConnectScreen(services: services, autoConnect: false));
      await _save(tester, 'start_ezra_$look');
    });
  }

  testWidgets('a logo being picked', skip: !_enabled, (tester) async {
    // the gallery stays open: the row shows that it waits
    final services = await _services(
      tester,
      look: 'dark',
      vendor: 'Ezra',
      logos: LogoStore(pick: () => Completer<XFile?>().future),
    );
    await _openSystem(tester, services);
    await tester.tap(find.byKey(const ValueKey('vendor-logo')));
    await _settle(tester);
    for (final digit in '1234'.split('')) {
      await tester.tap(find.text(digit).last);
      await tester.pump();
    }
    await _settle(tester);
    await _save(tester, 'system_picking_dark');
  });

  testWidgets('the longest vendor name', skip: !_enabled, (tester) async {
    const name = 'Nusantara Robotika Prima'; // 24 letters, the most kept
    final services = await _services(tester, look: 'light', vendor: name, logo: logo, g12: true);
    await _show(tester, 'light', ConnectScreen(services: services, autoConnect: false));
    await _save(tester, 'start_long_light');
    await _openSystem(tester, services);
    await _save(tester, 'system_long_light');
  });

  testWidgets('system and about, Ezra, in English', skip: !_enabled, (tester) async {
    final services = await _services(
      tester,
      look: 'light',
      language: 'en',
      vendor: 'Ezra',
      logo: logo,
      g12: true,
    );
    await _openSystem(tester, services);
    await _save(tester, 'system_ezra_en');
    await _scrollDown(tester);
    await _save(tester, 'system_ezra_en_end');
    await tester.tap(find.text(services.t('section_about')));
    await _settle(tester);
    await _save(tester, 'about_ezra_en');
  });
}
