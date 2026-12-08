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

  test('a text style is built once a palette; another palette builds it again', () {
    Palette.use(darkPalette);
    final styles = [
      Txt.display,
      Txt.title,
      Txt.body,
      Txt.label,
      Txt.small,
      Txt.micro,
      Txt.figure,
      Txt.button,
    ];
    // read in nearly every build: time 100000 reads of each, kept so none is optimized away
    final kept = List<TextStyle?>.filled(8, null);
    final watch = Stopwatch()..start();
    for (var i = 0; i < 100000; i++) {
      kept[0] = Txt.display;
      kept[1] = Txt.title;
      kept[2] = Txt.body;
      kept[3] = Txt.label;
      kept[4] = Txt.small;
      kept[5] = Txt.micro;
      kept[6] = Txt.figure;
      kept[7] = Txt.button;
    }
    watch.stop();
    debugPrint(
      'perf: 800000 text style reads in ${watch.elapsedMilliseconds} ms '
      '(${kept.whereType<TextStyle>().length} styles)',
    );
    expect(identical(Txt.body, Txt.body), isTrue);
    expect(identical(Txt.display, styles[0]), isTrue);
    expect(identical(Txt.figure, styles[6]), isTrue);
    expect(identical(Txt.button, styles[7]), isTrue);

    Palette.use(lightPalette);
    expect(identical(Txt.body, styles[2]), isFalse);
    expect(Txt.body.color, lightPalette.text);
    expect(Txt.small.color, lightPalette.muted);
    expect(Txt.micro.color, lightPalette.muted);
    expect(Txt.figure.fontFeatures, styles[6].fontFeatures);
    expect(identical(Txt.button, styles[7]), isFalse);
    expect((Txt.button.fontSize, Txt.button.color), (15, lightPalette.text));
    expect(identical(Txt.body, Txt.body), isTrue);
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
