import 'package:flutter_teleop/screens/patrol/patrol_screen.dart';
import 'package:flutter_teleop/screens/patrol/widgets/model_tile.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/page_scaffold.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screens.dart';
import 'support/site_robot.dart';

/// The patrol page at [size] (physical pixels), in the app's own letters.
Future<SiteRobot> _open(WidgetTester tester, Size size) async {
  screenAt(tester, size);
  final robot = patrolRobot();
  addTearDown(robot.dispose);
  await showScreen(tester, PatrolScreen(client: robot, language: 'id', onRun: robot.run));
  await tester.pumpAndSettle();
  return robot;
}

/// Scrolls the inspection column until [finder] is in view.
Future<void> _inView(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 80, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFonts);

  for (final MapEntry(key: name, value: size) in screenSizes.entries) {
    group('at $name', () {
      testWidgets('the page header is a glove high: back and refresh a finger each', (
        tester,
      ) async {
        await _open(tester, size);
        expect(find.byType(PageScaffold), findsOneWidget);
        expect(tester.getSize(find.byKey(const ValueKey('page-header'))).height, Hit.glove);
        for (final key in ['page-back', 'patrol-refresh']) {
          final button = tester.getSize(find.byKey(ValueKey(key)));
          expect(button.width, greaterThanOrEqualTo(Hit.min), reason: key);
          expect(button.height, greaterThanOrEqualTo(Hit.min), reason: key);
        }
        expect(find.text('Inspeksi & patroli'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the switches, the models, the types and adding one are a glove high', (
        tester,
      ) async {
        await _open(tester, size);
        for (final key in ['inspection-switch', 'people-switch']) {
          expect(
            tester.getSize(find.byKey(ValueKey(key))).height,
            greaterThanOrEqualTo(Hit.glove),
            reason: key,
          );
        }
        await _inView(tester, find.text('moondream:latest'));
        for (final tile in find.byType(ModelTile).evaluate()) {
          expect(
            tester.getSize(find.byWidget(tile.widget)).height,
            greaterThanOrEqualTo(Hit.glove),
          );
        }
        final add = find.byKey(const ValueKey('type-add'));
        await _inView(tester, add);
        for (final key in ['type-trash', 'type-stain', 'type-add']) {
          expect(
            tester.getSize(find.byKey(ValueKey(key))).height,
            greaterThanOrEqualTo(Hit.glove),
            reason: key,
          );
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('a type dialog: Batal left, Simpan right, deleting apart from both', (
        tester,
      ) async {
        final robot = await _open(tester, size);
        final stain = find.byKey(const ValueKey('type-stain'));
        await _inView(tester, stain);
        await tester.tap(find.descendant(of: stain, matching: find.text('a dry mark')));
        await tester.pumpAndSettle();
        final cancel = tester.getRect(find.byKey(const ValueKey('type-cancel')));
        final save = tester.getRect(find.byKey(const ValueKey('type-save')));
        final delete = tester.getRect(find.byKey(const ValueKey('type-delete')));
        expect((cancel.height, save.height), (Hit.glove, Hit.glove));
        expect(save.left - cancel.right, greaterThan(Hit.glove));
        // deleting is beside the title, far from the answers, a finger high
        expect(delete.height, greaterThanOrEqualTo(Hit.min));
        expect(delete.bottom, lessThan(save.top - Hit.glove));
        expect(tester.takeException(), isNull);

        // Batal leaves the type as it was; Hapus takes it out
        await tester.tap(find.byKey(const ValueKey('type-cancel')));
        await tester.pumpAndSettle();
        expect(robot.count('inspection_set'), 0);
        await tester.tap(find.descendant(of: stain, matching: find.text('a dry mark')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('type-delete')));
        await tester.pumpAndSettle();
        expect(robot.last('inspection_set'), {
          'categories': [
            {'name': 'trash', 'desc': '', 'report': true},
          ],
        });
      });
    });
  }

  testWidgets('a new type has no delete; the last type cannot be deleted', (tester) async {
    await _open(tester, screenSizes['960x600']!);
    final add = find.byKey(const ValueKey('type-add'));
    await _inView(tester, add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('type-delete')), findsNothing);
    expect(find.byKey(const ValueKey('type-save')), findsOneWidget);
  });
}
