import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// A painter that never asks to be painted again; it notes the colour it last painted with.
class _Ground extends CustomPainter {
  const _Ground();

  static Color? painted;

  @override
  void paint(Canvas canvas, Size size) {
    painted = Palette.night;
    canvas.drawRect(Offset.zero & size, Paint()..color = Palette.night);
  }

  @override
  bool shouldRepaint(_Ground old) => false;
}

/// A constant widget: built again only when its element is told to.
class _Words extends StatelessWidget {
  const _Words();

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: const _Ground(),
    child: Text('robot', style: Txt.body),
  );
}

void main() {
  tearDown(() => Palette.use(darkPalette));

  test('the look is light until dark is chosen, and is kept', () async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final settings = await AppSettings.load();
    expect(settings.look, 'light');
    await settings.update(look: 'dark');
    expect((await AppSettings.load()).look, 'dark');
  });

  test('a look has its set of colours', () {
    expect(paletteOf('dark'), same(darkPalette));
    expect(paletteOf('light'), same(lightPalette));
    expect(paletteOf(''), same(lightPalette));
    expect(lightPalette.brightness, Brightness.light);
  });

  testWidgets('another palette reaches constant widgets and quiet painters', (tester) async {
    Palette.use(darkPalette);
    await tester.pumpWidget(
      const Directionality(textDirection: TextDirection.ltr, child: _Words()),
    );
    Color? words() => tester.widget<Text>(find.text('robot')).style!.color;
    expect(words(), darkPalette.text);
    expect(_Ground.painted, darkPalette.night);

    Palette.use(lightPalette);
    await tester.pump();
    expect(words(), darkPalette.text, reason: 'nothing told the widget to build again');

    redraw(tester.binding.rootElement!);
    await tester.pump();
    expect(words(), lightPalette.text);
    expect(_Ground.painted, lightPalette.night);
  });
}
