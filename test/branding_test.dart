import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_teleop/app/app.dart';
import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/branding.dart';
import 'package:flutter_teleop/app/logo_store.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/app/version.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/connect/widgets/connect_header.dart';
import 'package:flutter_teleop/screens/settings/sections/about_section.dart';
import 'package:flutter_teleop/screens/settings/sections/system_section.dart';
import 'package:flutter_teleop/screens/settings/widgets/vendor_name_dialog.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

const _key = '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f';

/// A small picture as a PNG.
Future<Uint8List> _png({int width = 64, int height = 64}) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFFFF8A3D),
  );
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

/// A folder of its own for the logo files, gone after the test.
Directory _folder() {
  final folder = Directory.systemTemp.createTempSync('vendor_logos_');
  addTearDown(() => folder.deleteSync(recursive: true));
  return folder;
}

/// Settings from these stored values.
Future<AppSettings> _settings([Map<String, Object> stored = const {}]) {
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData(stored);
  return AppSettings.load();
}

/// A logo store that only counts what it is asked to do.
class _CountingLogos extends LogoStore {
  int picks = 0;
  int resets = 0;

  @override
  Future<LogoResult> pick(AppSettings settings) async {
    picks++;
    return LogoResult.cancelled;
  }

  @override
  Future<void> reset(AppSettings settings) async {
    resets++;
    await settings.resetVendor();
  }
}

/// Settings in memory whose text is written only once [release] completes, as on a slow disk.
final class _HeldPrefs extends InMemorySharedPreferencesAsync {
  _HeldPrefs() : super.empty();

  final release = Completer<void>();

  @override
  Future<bool> setString(String key, String value, SharedPreferencesOptions options) async {
    await release.future;
    return super.setString(key, value, options);
  }
}

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));
  tearDown(() => Palette.use(darkPalette));

  group('the brand in the settings', () {
    test('a fresh install wears Dharma: Dharma Controller, DHARMA, the built-in logo', () async {
      final settings = await _settings();
      expect(settings.vendorName, 'Dharma');
      expect(settings.vendorLogo, '');
      final brand = settings.brand;
      expect(brand.appName, 'Dharma Controller');
      expect(brand.headerWord, 'DHARMA');
      expect(brand.isDefault, isTrue);
      expect(const Brand().appName, 'Dharma Controller');
    });

    test('the vendor name is trimmed and at most 24 letters; empty is Dharma again', () async {
      final settings = await _settings();
      await settings.update(vendorName: '  Ezra  ');
      expect(settings.vendorName, 'Ezra');
      expect(settings.brand.appName, 'Ezra Controller');
      expect(settings.brand.headerWord, 'EZRA');
      expect((await AppSettings.load()).vendorName, 'Ezra');

      await settings.update(vendorName: 'A' * 30);
      expect(settings.vendorName, 'A' * 24);
      // whole letters: an emoji at the cut is never split in half
      await settings.update(vendorName: '${'B' * 23}👍🏽x');
      expect(settings.vendorName, '${'B' * 23}👍🏽');

      await settings.update(vendorName: '   ');
      expect(settings.vendorName, 'Dharma');
      expect((await AppSettings.load()).vendorName, 'Dharma');
    });

    test('a logo whose file is gone is the built-in logo', () async {
      final folder = _folder();
      final settings = await _settings({'vendor_logo': '${folder.path}/vendor_logo_1.png'});
      expect(settings.vendorLogo, '');
      expect(settings.brand.isDefault, isTrue);
    });

    test('back to the defaults forgets the vendor name and logo', () async {
      final logo = File('${_folder().path}/vendor_logo_1.png')..writeAsBytesSync(await _png());
      final settings = await _settings({'vendor_name': 'Ezra', 'vendor_logo': logo.path});
      expect(settings.brand.isDefault, isFalse);
      await settings.resetVendor();
      expect(settings.brand.isDefault, isTrue);
      expect((await AppSettings.load()).brand.isDefault, isTrue);
    });

    test('the reset brings display and control back, and keeps the connection, the PIN, the '
        'handheld name, the vendor and the language', () async {
      final logo = File('${_folder().path}/vendor_logo_1.png')..writeAsBytesSync(await _png());
      final settings = await _settings();
      await settings.update(
        // display and control
        look: 'dark',
        panelOpacity: 0.5,
        video: false,
        cameraFps: 5,
        lidar: false,
        lidarColor: 'mono',
        lidarTrail: false,
        mainView: 'map',
        deadman: true,
        showLoad: false,
        showTrip: false,
        showWarnings: false,
        gear: 3,
        skydroidChannels: [2, 1, 3], // the mapping from before 3/4/1
        skydroidInvert: [true, false, true],
        // what stays
        robot: 's10',
        robotChoice: 's10',
        hosts: {'s10': '10.0.0.9'},
        port: 9999,
        token: 'secret',
        key: _key,
        adminPin: '4321',
        handheldName: 'Pos 2',
        language: 'en',
        vendorName: 'Ezra',
        vendorLogo: logo.path,
        controller: Controller.g12,
        stopDwell: 30,
      );
      var told = 0;
      settings.addListener(() => told++);
      await settings.resetDisplayAndControl();
      expect(told, 1);
      for (final s in [settings, await AppSettings.load()]) {
        expect(s.look, 'light');
        expect(s.panelOpacity, 0.9);
        expect(s.video, isTrue);
        expect(s.cameraFps, 12);
        expect(s.lidar, isTrue);
        expect(s.lidarColor, 'height');
        expect(s.lidarTrail, isTrue);
        expect(s.mainView, 'camera');
        expect(s.deadman, isFalse);
        expect(s.showLoad, isTrue);
        expect(s.showTrip, isTrue);
        expect(s.showWarnings, isTrue);
        expect(s.gear, 2);
        expect(s.skydroidChannels, [3, 4, 1]);
        expect(s.skydroidInvert, [false, false, false]);

        expect(s.robot.id, 's10');
        expect(s.chosenRobot?.id, 's10');
        expect(s.hostOf(robotById('s10')), '10.0.0.9');
        expect(s.port, 9999);
        expect(s.token, 'secret');
        expect(s.key, _key);
        expect(s.adminPin, '4321');
        expect(s.handheldName, 'Pos 2');
        expect(s.language, 'en');
        expect(s.vendorName, 'Ezra');
        expect(s.vendorLogo, logo.path);
        expect(s.chosenController, Controller.g12);
        expect(s.stopDwell, 30);
      }
    });
  });

  group('the logo file', () {
    test(
      'a picked logo is copied under a new name and saved; the one before it is deleted',
      () async {
        final folder = _folder();
        final other = File('${folder.path}/other.txt')..writeAsStringSync('not a logo');
        final png = await _png();
        final settings = await _settings();
        final store = LogoStore(
          pick: () async => XFile.fromData(png, path: '/picker/scaled_photo.PNG'),
          folder: () async => folder,
        );

        expect(await store.pick(settings), LogoResult.saved);
        final first = settings.vendorLogo;
        expect(first, startsWith('${folder.path}/${LogoStore.prefix}'));
        expect(first, endsWith('.png'));
        expect(File(first).readAsBytesSync(), png);

        expect(await store.pick(settings), LogoResult.saved);
        final second = settings.vendorLogo;
        expect(
          second,
          isNot(first),
          reason: 'a new name each time: no picture cache shows the old',
        );
        expect(File(first).existsSync(), isFalse);
        expect(other.existsSync(), isTrue, reason: 'only logo files are swept');
        expect((await AppSettings.load()).vendorLogo, second);
      },
    );

    test('a cancelled, unreadable, too large or failed pick changes nothing', () async {
      final folder = _folder();
      final settings = await _settings({'vendor_name': 'Ezra'});
      final png = await _png();
      final before = File('${folder.path}/${LogoStore.prefix}1.png')..writeAsBytesSync(png);
      await settings.update(vendorLogo: before.path);
      final picks = <(Future<XFile?> Function(), LogoResult)>[
        (() async => null, LogoResult.cancelled),
        (
          () async =>
              XFile.fromData(Uint8List.fromList(utf8.encode('no picture')), path: '/picker/a.png'),
          LogoResult.unreadable,
        ),
        (
          () async => XFile.fromData(Uint8List(0), path: '/picker/empty.png'),
          LogoResult.unreadable,
        ),
        (
          () async => XFile.fromData(Uint8List(LogoStore.maxBytes + 1), path: '/picker/big.png'),
          LogoResult.tooLarge,
        ),
        (
          () async => XFile.fromData(await _png(width: 5000, height: 4), path: '/picker/wide.png'),
          LogoResult.tooLarge,
        ),
        (() async => throw PlatformException(code: 'already_active'), LogoResult.failed),
      ];
      for (final (pick, result) in picks) {
        final store = LogoStore(pick: pick, folder: () async => folder);
        expect(await store.pick(settings), result);
        expect(settings.vendorLogo, before.path);
        expect(settings.vendorName, 'Ezra');
        expect(folder.listSync().map((f) => f.path), [before.path]);
      }
    });

    test(
      'the photo picker\'s copies in the cache go once the picture is read, whatever it is',
      () async {
        final folder = _folder();
        final cache = _folder();
        final png = await _png();
        final settings = await _settings();
        final webView = Directory('${cache.path}/WebView')..createSync();
        final other = File('${cache.path}/other.txt')..writeAsStringSync('not the picker\'s');

        /// A picture picked as the Android picker leaves it: its copy in a folder named by a UUID,
        /// and the copy scaled down, which it gives.
        XFile picked(List<int> bytes) {
          final copy = Directory('${cache.path}/0f8e2a64-3b1c-4d5e-9f60-718293a4b5c6')
            ..createSync();
          File('${copy.path}/photo.png').writeAsBytesSync(bytes);
          return XFile((File('${cache.path}/scaled_photo.png')..writeAsBytesSync(bytes)).path);
        }

        for (final (bytes, result) in [
          (utf8.encode('no picture'), LogoResult.unreadable),
          (Uint8List(LogoStore.maxBytes + 1), LogoResult.tooLarge),
          (png, LogoResult.saved),
        ]) {
          final store = LogoStore(
            pick: () async => picked(bytes),
            folder: () async => folder,
            cache: () async => cache,
          );
          expect(await store.pick(settings), result);
          expect(
            cache.listSync().map((entry) => entry.path),
            unorderedEquals([webView.path, other.path]),
            reason: 'only the picker\'s copies go',
          );
        }
        expect(File(settings.vendorLogo).readAsBytesSync(), png);
      },
    );

    test('a long, thin logo is a logo too; a square one of the picker\'s size as well', () async {
      expect(await LogoStore.check(await _png(width: 512, height: 4)), LogoResult.saved);
      expect(await LogoStore.check(await _png(width: 3, height: 400)), LogoResult.saved);
      expect(await LogoStore.check(await _png(width: 512, height: 512)), LogoResult.saved);
    });

    test('back to Dharma forgets the name and deletes the logo files', () async {
      final folder = _folder();
      final other = File('${folder.path}/other.txt')..writeAsStringSync('not a logo');
      final png = await _png();
      final settings = await _settings({'vendor_name': 'Ezra'});
      final store = LogoStore(
        pick: () async => XFile.fromData(png, path: '/picker/logo.png'),
        folder: () async => folder,
      );
      expect(await store.pick(settings), LogoResult.saved);
      await store.reset(settings);
      expect(settings.vendorName, 'Dharma');
      expect(settings.vendorLogo, '');
      expect(folder.listSync().map((f) => f.path), [other.path]);
    });
  });

  group('the brand on screen', () {
    Future<Services> services(WidgetTester tester, [Map<String, Object> stored = const {}]) async {
      SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData(stored);
      final settings = (await tester.runAsync(AppSettings.load))!;
      return Services(
        settings: settings,
        client: TeleopClient(),
        discovery: Discovery(),
        gamepad: GamepadInput(),
        video: WebRtcVideo(),
        logos: _CountingLogos(),
      );
    }

    /// Shows [page] at Retroid Pocket size, built again on every change of the settings, as the
    /// settings screen does.
    Future<void> show(WidgetTester tester, Services s, Widget Function() page) async {
      tester.view.physicalSize = const Size(1334, 750);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: ListenableBuilder(listenable: s.settings, builder: (context, _) => page()),
          ),
        ),
      );
    }

    /// Opens the vendor name dialog on the System page: its row, then the admin PIN.
    Future<void> openNameDialog(WidgetTester tester, Services s) async {
      await tester.tap(find.byKey(const ValueKey('vendor-rename')));
      await tester.pumpAndSettle();
      for (final digit in s.settings.adminPin.split('')) {
        await tester.tap(find.text(digit).last);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.byType(VendorNameDialog), findsOneWidget);
    }

    /// Images that show the built-in logo.
    Finder builtInLogo() => find.byWidgetPredicate(
      (w) =>
          w is Image &&
          w.image is AssetImage &&
          (w.image as AssetImage).assetName == Brand.logoAsset,
    );

    testWidgets('the start screen header names the vendor', (tester) async {
      final s = await services(tester, {'vendor_name': 'Ezra'});
      await show(tester, s, () => ConnectHeader(services: s, local: const []));
      expect(find.text('EZRA'), findsOneWidget);
      expect(find.text('DHARMA'), findsNothing);
      expect(builtInLogo(), findsOneWidget);
    });

    testWidgets('the About page names the vendor', (tester) async {
      final s = await services(tester, {'vendor_name': 'Ezra'});
      await show(tester, s, () => AboutSection(services: s));
      expect(find.text('Ezra Controller $appVersion'), findsOneWidget);
    });

    testWidgets('the app title names the vendor and follows a change', (tester) async {
      final s = await services(tester);
      await tester.pumpWidget(TeleopApp(services: s));
      String? title() => tester.widget<MaterialApp>(find.byType(MaterialApp)).title;
      expect(title(), 'Dharma Controller');
      await s.settings.update(vendorName: 'Ezra');
      await tester.pump();
      expect(title(), 'Ezra Controller');
      await s.settings.update(vendorName: '');
      await tester.pump();
      expect(title(), 'Dharma Controller');
    });

    testWidgets('a logo file that is gone or broken shows the built-in logo, without an error', (
      tester,
    ) async {
      final folder = _folder();
      final broken = File('${folder.path}/vendor_logo_2.png')..writeAsStringSync('no picture');
      final gone = '${folder.path}/vendor_logo_1.png';
      final s = await services(tester, {'vendor_logo': gone});
      await show(
        tester,
        s,
        () => Column(
          children: [
            ConnectHeader(services: s, local: const []),
            VendorLogo(path: gone),
            VendorLogo(path: broken.path),
          ],
        ),
      );
      // the files are read and decoded for real, outside the test's clock
      for (var i = 0; i < 20 && builtInLogo().evaluate().length < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(builtInLogo(), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the vendor controls ask for the admin PIN; a wrong one opens nothing', (
      tester,
    ) async {
      final s = await services(tester);
      await show(tester, s, () => SystemSection(services: s));
      Future<void> enter(String pin) async {
        for (final digit in pin.split('')) {
          await tester.tap(find.text(digit).last);
          await tester.pump();
        }
        await tester.pumpAndSettle();
      }

      await tester.tap(find.byKey(const ValueKey('vendor-rename')));
      await tester.pumpAndSettle();
      expect(find.text(s.t('pin_title')), findsOneWidget);
      await enter('9999');
      expect(find.text(s.t('pin_wrong')), findsOneWidget);
      expect(find.byType(VendorNameDialog), findsNothing);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.byType(VendorNameDialog), findsNothing);
      expect(s.settings.vendorName, 'Dharma');

      await tester.tap(find.byKey(const ValueKey('vendor-rename')));
      await tester.pumpAndSettle();
      await enter(s.settings.adminPin);
      expect(find.byType(VendorNameDialog), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('vendor-name')), '  Ezra  ');
      await tester.pump(); // the save button follows the text
      await tester.tap(find.byKey(const ValueKey('vendor-name-save')));
      await tester.pumpAndSettle();
      expect(s.settings.vendorName, 'Ezra');
      expect(find.text('EZRA'), findsOneWidget, reason: 'the preview follows');

      // open until the page is left: no PIN the second time
      await tester.tap(find.byKey(const ValueKey('vendor-rename')));
      await tester.pumpAndSettle();
      expect(find.byType(VendorNameDialog), findsOneWidget);
    });

    testWidgets('the vendor name dialog scrolls above a landscape keyboard: the field stays in '
        'sight', (tester) async {
      final s = await services(tester);
      await show(tester, s, () => SystemSection(services: s));
      await openNameDialog(tester, s);
      // the field takes the focus and the keyboard comes up, in one step as on Android before 11:
      // 180 of the screen's 375 dp
      tester.view.viewInsets = const FakeViewPadding(bottom: 360);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final shown = tester.getRect(
        find.descendant(of: find.byType(AlertDialog), matching: find.byType(SingleChildScrollView)),
      );
      final field = find.byKey(const ValueKey('vendor-name'));
      expect(tester.getRect(field).top, greaterThanOrEqualTo(shown.top - 0.5));
      expect(
        tester.getRect(field).bottom,
        lessThanOrEqualTo(shown.bottom + 0.5),
        reason: 'the whole field in sight, above the buttons',
      );
      expect(find.byKey(const ValueKey('vendor-name-save')).hitTestable(), findsOneWidget);

      await tester.enterText(field, 'Ezra');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('vendor-name-save')));
      await tester.pumpAndSettle();
      expect(s.settings.vendorName, 'Ezra');
    });

    testWidgets('a name saved as the page goes away throws nothing', (tester) async {
      final prefs = _HeldPrefs();
      SharedPreferencesAsyncPlatform.instance = prefs;
      final s = Services(
        settings: (await tester.runAsync(AppSettings.load))!,
        client: TeleopClient(),
        discovery: Discovery(),
        gamepad: GamepadInput(),
        video: WebRtcVideo(),
        logos: _CountingLogos(),
      );
      await show(tester, s, () => SystemSection(services: s));
      await openNameDialog(tester, s);
      await tester.enterText(find.byKey(const ValueKey('vendor-name')), 'Ezra');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('vendor-name-save')));
      await tester.pumpAndSettle();
      expect(s.settings.vendorName, 'Ezra', reason: 'in use, while the disk still writes');

      // the page goes (the robot left, say) before the name is on the disk
      await tester.pumpWidget(const SizedBox());
      prefs.release.complete();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('uploading a logo and going back to Dharma need the PIN too', (tester) async {
      final s = await services(tester, {'vendor_name': 'Ezra'});
      final logos = s.logos as _CountingLogos;
      await show(tester, s, () => SystemSection(services: s));
      // the vendor's rows in the middle of the screen, clear of the messages at its foot
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -150));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('vendor-logo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(logos.picks, 0);

      await tester.tap(find.byKey(const ValueKey('vendor-default')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(logos.resets, 0);
      expect(s.settings.vendorName, 'Ezra');

      await tester.tap(find.byKey(const ValueKey('vendor-logo')));
      await tester.pumpAndSettle();
      for (final digit in s.settings.adminPin.split('')) {
        await tester.tap(find.text(digit).last);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(logos.picks, 1);
      expect(find.text(s.t('logo_cancelled')), findsOneWidget);
      await tester.pump(const Duration(seconds: 5)); // the message leaves
      await tester.pumpAndSettle();

      // open now: no PIN again, only the question
      await tester.tap(find.byKey(const ValueKey('vendor-default')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('system-confirm')));
      await tester.pumpAndSettle();
      expect(logos.resets, 1);
      expect(s.settings.vendorName, 'Dharma');
    });

    testWidgets('the reset asks first, then keeps the vendor and the language', (tester) async {
      final s = await services(tester, {
        'vendor_name': 'Ezra',
        'language': 'en',
        'look': 'dark',
        'h12_channels': '2,1,3',
      });
      await show(tester, s, () => SystemSection(services: s));
      final reset = find.byKey(const ValueKey('reset-display'));
      await tester.scrollUntilVisible(reset, 120, scrollable: find.byType(Scrollable).last);
      await tester.ensureVisible(reset);
      await tester.pumpAndSettle();

      await tester.tap(reset);
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.t('cancel')));
      await tester.pumpAndSettle();
      expect(s.settings.look, 'dark');

      await tester.tap(reset);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('system-confirm')));
      await tester.pumpAndSettle();
      expect(s.settings.look, 'light');
      expect(s.settings.skydroidChannels, [3, 4, 1]);
      expect(s.settings.vendorName, 'Ezra');
      expect(s.settings.language, 'en');
      expect(find.text(s.t('reset_display_done')), findsOneWidget);
    });
  });
}
