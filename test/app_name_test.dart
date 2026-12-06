import 'dart:io';

import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/app/version.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/l10n/strings_en.dart';
import 'package:flutter_teleop/l10n/strings_id.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/connect/widgets/connect_header.dart';
import 'package:flutter_teleop/screens/settings/sections/about_section.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

// The application is called Dharma Controller everywhere a person sees its name.
void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));

  Future<Services> services(WidgetTester tester) async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final settings = (await tester.runAsync(AppSettings.load))!;
    return Services(
      settings: settings,
      client: TeleopClient(),
      discovery: Discovery(),
      gamepad: GamepadInput(),
      video: WebRtcVideo(),
    );
  }

  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1334, 750);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: page),
      ),
    );
  }

  test('the Android launcher shows Dharma Controller', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:label="Dharma Controller"'));
  });

  testWidgets('the About page names Dharma Controller and its version', (tester) async {
    await show(tester, AboutSection(services: await services(tester)));
    expect(find.text('Dharma Controller $appVersion'), findsOneWidget);
  });

  testWidgets('the start screen header says DHARMA', (tester) async {
    await show(tester, ConnectHeader(services: await services(tester), local: const []));
    expect(find.text('DHARMA'), findsOneWidget);
    expect(find.text('PASHUPATI'), findsNothing);
  });

  test('a release publishes dharma-controller files under the title Dharma Controller', () {
    final release = File('.github/workflows/release.yml').readAsStringSync();
    expect(release, contains('apk="dharma-controller-'));
    expect(release, contains(r'--title "Dharma Controller $VERSION"'));
    expect(release, isNot(contains('pashupati-controller')));
    final ci = File('.github/workflows/ci.yml').readAsStringSync();
    expect(ci, contains('name: dharma-controller-apk'));
  });

  test('the README links the DharmaController repository, not the old name', () {
    final readme = File('README.md').readAsStringSync();
    expect(readme, contains('# Dharma Controller'));
    expect(readme, isNot(contains('DarmawanRobotics/PashupatiController')));
  });

  test('no on-screen string names Pashupati, whatever robot is connected', () {
    for (final table in [stringsEn, stringsId]) {
      final named = table.entries.where((e) => e.value.toLowerCase().contains('pashupati'));
      expect(named.map((e) => e.key), isEmpty);
    }
  });
}
