import 'dart:io';

import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/drive/drive_layout.dart';
import 'package:flutter_teleop/screens/settings/sections/system_section.dart';
import 'package:flutter_teleop/screens/settings/settings_screen.dart';
import 'package:flutter_teleop/screens/settings/widgets/tab_tile.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/form_rows.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screens.dart';
import 'support/site_robot.dart';

/// The settings opened from the drive screen (leaving the robot at the column's foot) at [size],
/// with [prefs] saved before.
Future<Services> _open(
  WidgetTester tester,
  Size size, {
  Map<String, Object> prefs = const {},
}) async {
  screenAt(tester, size);
  final robot = SiteRobot();
  addTearDown(robot.dispose);
  final services = await servicesFor(tester, robot, prefs: prefs);
  await showScreen(tester, SettingsScreen(services: services, onLeave: () {}));
  return services;
}

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));
  setUpAll(loadAppFonts);

  for (final MapEntry(key: name, value: size) in screenSizes.entries) {
    group('at $name', () {
      testWidgets('the tabs are for a glove; leaving the robot stays in view', (tester) async {
        await _open(tester, size);
        final short = size.height / 2 < 400;
        for (final tile in find.byType(TabTile).evaluate()) {
          final height = tester.getSize(find.byWidget(tile.widget)).height;
          // 52 and the gap under it; on a Retroid a finger's 48, closer together
          expect(height, short ? Hit.min : 52 + Gap.xs, reason: (tile.widget as TabTile).label);
        }
        final leave = find.byKey(const ValueKey('settings-leave'));
        final screen = Offset.zero & (size / 2);
        expect(screen.intersect(tester.getRect(leave)), tester.getRect(leave));
        expect(leave.hitTestable(), findsOneWidget);
        expect(tester.getSize(leave).height, greaterThanOrEqualTo(Hit.min));
        expect(tester.takeException(), isNull);
      });

      testWidgets('a switch row and an action row are a glove high', (tester) async {
        final s = await _open(tester, size);
        await tester.tap(find.text(s.t('section_display')));
        await tester.pumpAndSettle();
        for (final row in find.byType(SwitchRow).evaluate()) {
          expect(
            tester.getSize(find.byWidget(row.widget)).height,
            greaterThanOrEqualTo(Hit.glove),
            reason: (row.widget as SwitchRow).title,
          );
        }
        await tester.tap(find.text(s.t('section_system')));
        await tester.pumpAndSettle();
        expect(find.byType(ActionRow), findsWidgets);
        for (final row in find.byType(ActionRow).evaluate()) {
          expect(tester.getSize(find.byWidget(row.widget)).height, greaterThanOrEqualTo(Hit.glove));
        }
      });
    });
  }

  testWidgets('the panels are 60 % solid at least: the slider, an old saved value, the glass', (
    tester,
  ) async {
    final s = await _open(tester, screenSizes['960x600']!, prefs: {'panel_opacity': 0.3});
    // saved before the floor: read as the floor
    expect(s.settings.panelOpacity, AppSettings.minPanelOpacity);
    await tester.tap(find.text(s.t('section_display')));
    await tester.pumpAndSettle();
    final slider = tester.widget<Slider>(
      find.byWidgetPredicate((w) => w is Slider && w.max == 1 && w.min != 2),
    );
    expect((slider.min, slider.value), (AppSettings.minPanelOpacity, AppSettings.minPanelOpacity));
    // whatever a panel is given, it keeps its words readable
    expect(glassColor(0.3).a, closeTo(AppSettings.minPanelOpacity, 0.01));
    expect(glassColor(0.8).a, closeTo(0.8, 0.01));
    await s.settings.update(panelOpacity: 0.2);
    expect(s.settings.panelOpacity, AppSettings.minPanelOpacity);
  });

  testWidgets('the reset asks through the one confirmation: Batal left, the action right', (
    tester,
  ) async {
    final s = await _open(tester, screenSizes['960x600']!);
    await tester.tap(find.text(s.t('section_system')));
    await tester.pumpAndSettle();
    final reset = find.byKey(const ValueKey('reset-display'));
    await tester.scrollUntilVisible(
      reset,
      120,
      scrollable: find.descendant(
        of: find.byType(SystemSection),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pumpAndSettle();
    final cancel = tester.getRect(find.byKey(const ValueKey('confirm-cancel')));
    final action = tester.getRect(find.byKey(const ValueKey('system-confirm')));
    expect(cancel.height, Hit.glove);
    expect(action.height, Hit.glove);
    expect(action.left - cancel.right, greaterThan(Hit.glove));
    await tester.tap(find.byKey(const ValueKey('confirm-cancel')));
    await tester.pumpAndSettle();
  });
}
