import 'dart:io';

import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/settings/settings_screen.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/state_pusher.dart';

/// The settings while driving, on the [tab] given, as big as a G12; counts the settings'
/// notifications from then on.
Future<(Services, List<int>)> _settings(WidgetTester tester, String tab) async {
  tester.view.physicalSize = const Size(1920, 1200);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData({
    'language': 'id',
    'panel_opacity': 0.9,
    'dwell': 10.0,
  });
  final settings = (await tester.runAsync(AppSettings.load))!;
  final client = PushClient();
  addTearDown(client.dispose);
  final services = Services(
    settings: settings,
    client: client,
    discovery: Discovery(),
    gamepad: GamepadInput(),
    video: WebRtcVideo(),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: SettingsScreen(services: services),
    ),
  );
  await tester.tap(find.text(services.t(tab)));
  await tester.pumpAndSettle();
  final notified = [0];
  settings.addListener(() => notified[0]++);
  return (services, notified);
}

/// Drags [slider] to the left in 12 small steps, a frame after each, as a finger does.
Future<void> _drag(WidgetTester tester, Finder slider) async {
  await tester.ensureVisible(slider);
  await tester.pumpAndSettle();
  final gesture = await tester.startGesture(tester.getCenter(slider));
  for (var i = 0; i < 12; i++) {
    await gesture.moveBy(const Offset(-16, 0));
    await tester.pump();
  }
  await gesture.up();
  await tester.pump();
}

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));

  testWidgets('the panel opacity slider saves and notifies once a drag', (tester) async {
    final (s, notified) = await _settings(tester, 'section_display');
    final slider = find.byWidgetPredicate(
      (w) => w is Slider && w.min == AppSettings.minPanelOpacity,
    );
    await _drag(tester, slider);
    debugPrint('perf: panel opacity drag notified the settings ${notified[0]} times');
    expect(notified[0], 1);
    final value = s.settings.panelOpacity;
    expect(value, lessThan(0.9));
    expect(tester.widget<Slider>(slider).value, value);
    expect(find.text(s.t('panel_opacity', {'p': (value * 100).round()})), findsOneWidget);
  });

  testWidgets('the stop time slider saves and notifies once a drag', (tester) async {
    final (s, notified) = await _settings(tester, 'section_patrol');
    final slider = find.byWidgetPredicate((w) => w is Slider && w.max == 120);
    await _drag(tester, slider);
    debugPrint('perf: stop time drag notified the settings ${notified[0]} times');
    expect(notified[0], 1);
    final value = s.settings.stopDwell;
    expect(value, lessThan(62.5));
    expect(value, value.roundToDouble()); // whole seconds
    expect(tester.widget<Slider>(slider).value, value);
    expect(find.text(s.t('stop_dwell_value', {'s': value.round()})), findsOneWidget);
  });

  testWidgets('while the finger is down the label follows the slider, nothing is saved', (
    tester,
  ) async {
    final (s, notified) = await _settings(tester, 'section_display');
    final slider = find.byWidgetPredicate(
      (w) => w is Slider && w.min == AppSettings.minPanelOpacity,
    );
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(tester.getCenter(slider));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(-16, 0));
      await tester.pump();
    }
    final shown = tester.widget<Slider>(slider).value;
    expect(shown, lessThan(0.9));
    expect(find.text(s.t('panel_opacity', {'p': (shown * 100).round()})), findsOneWidget);
    expect(notified[0], 0);
    expect(s.settings.panelOpacity, 0.9);
    await gesture.up();
    await tester.pump();
    expect(s.settings.panelOpacity, shown);
  });
}
