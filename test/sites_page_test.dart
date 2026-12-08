import 'package:flutter/rendering.dart';
import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/screens/routes/routes_screen.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/toast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/site_robot.dart';

/// The handhelds the page must fit: a Retroid Pocket and the size assumed for the Skydroid G12
/// (to be confirmed with `adb shell wm size` and `wm density` once a G12 is connected), both in
/// landscape at 2x.
const _sizes = {'667x375': Size(1334, 750), '960x600': Size(1920, 1200)};

/// What the page said on the drive screen once it closed.
final _toasts = <Toast>[];

/// Opens the sites page over a stand-in drive screen, the robot offering [commands], its state
/// [state] (localized at its start point unless it says).
Future<SiteRobot> _open(
  WidgetTester tester,
  Size size, {
  SiteRobot? robot,
  List<String> commands = siteCommands,
  Map<String, Object?> state = const {},
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData({
    'language': 'id',
  });
  final settings = (await tester.runAsync(AppSettings.load))!;
  robot ??= SiteRobot();
  robot.offer(commands);
  robot.push(state);
  addTearDown(robot.dispose);
  final services = Services(
    settings: settings,
    client: robot,
    discovery: Discovery(),
    gamepad: GamepadInput(),
    video: WebRtcVideo(),
  );
  _toasts.clear();
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigator,
      theme: buildTheme(),
      home: const Scaffold(body: Center(child: Text('drive'))),
    ),
  );
  navigator.currentState!.push(
    MaterialPageRoute<void>(
      builder: (_) => RoutesScreen(services: services, onRun: robot!.run, onToast: _toasts.add),
    ),
  );
  await tester.pumpAndSettle();
  return robot;
}

/// The widget under [key], also when it is scrolled out of the narrow list (but built).
Finder _key(String key) => find.byKey(ValueKey(key), skipOffstage: false);

/// The button under [key]: null when it is off.
VoidCallback? _pressed(WidgetTester tester, String key) =>
    tester.widget<ButtonStyleButton>(_key(key)).onPressed;

/// Scrolls [key] into view, then taps it.
Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

/// Lets the page's last message go.
Future<void> _quiet(WidgetTester tester) => tester.pump(const Duration(seconds: 7));

void main() {
  for (final MapEntry(key: name, value: size) in _sizes.entries) {
    group(name, () {
      testWidgets('the sites: the active one first, marked and open; another opened on demand', (
        tester,
      ) async {
        final robot = await _open(tester, size);
        expect(find.text('Situs & rute'), findsOneWidget);
        final a = tester.getTopLeft(_key('site-mall_a')).dy;
        expect(a, lessThan(tester.getTopLeft(_key('site-mall_b')).dy));
        expect(
          find.descendant(
            of: _key('site-mall_a'),
            matching: find.text('AKTIF', skipOffstage: false),
            skipOffstage: false,
          ),
          findsOneWidget,
        );
        expect(find.text('2 rute · ada peta · titik cas'), findsWidgets);
        expect(find.text('0 rute · belum ada peta', skipOffstage: false), findsOneWidget);
        // the active site's routes, as every robot lists them; the others wait to be opened
        expect(robot.asked.where((c) => c.$1 == 'list_routes').map((c) => c.$2), [isEmpty]);
        expect(_key('route-mall_a-lobby_loop.csv'), findsOneWidget);
        expect(_key('route-mall_b-gate.csv'), findsNothing);
        // the active site is picked: its detail
        expect(_key('site-detail-mall_a'), findsOneWidget);

        await _tap(tester, 'site-toggle-mall_b');
        expect(robot.last('list_routes'), {'site': 'mall_b'});
        expect(_key('route-mall_b-gate.csv'), findsOneWidget);
        // closed and opened again: asked once per visit
        await _tap(tester, 'site-toggle-mall_b');
        expect(_key('route-mall_b-gate.csv'), findsNothing);
        await _tap(tester, 'site-toggle-mall_b');
        expect(robot.count('list_routes'), 2);

        // the refresh asks for everything again
        await tester.tap(_key('routes-refresh'));
        await tester.pumpAndSettle();
        expect(robot.count('list_sites'), 2);
        expect(robot.count('list_routes'), 4);
      });

      testWidgets('without list_sites the page is the routes page it was', (tester) async {
        final robot = await _open(tester, size, commands: ['list_routes', 'load_route']);
        expect(find.text('Rute'), findsOneWidget);
        expect(find.text('Situs & rute'), findsNothing);
        expect(_key('site-mall_a'), findsNothing);
        expect(robot.names, isNot(contains('list_sites')));
        expect(find.text('lobby_loop'), findsWidgets);
      });

      testWidgets('switching asks about the start point: yes sends origin true', (tester) async {
        final robot = await _open(tester, size);
        robot.routePoints.value = const [RoutePoint(0, 0, 0), RoutePoint(1, 0, 0)];
        await _tap(tester, 'site-mall_b');
        await _tap(tester, 'site-use');
        expect(_key('origin-dialog'), findsOneWidget);
        expect(find.text('Pakai situs mall_b?'), findsOneWidget);
        expect(find.text('Apakah robot dinyalakan di titik awal mall_b?'), findsOneWidget);
        await _tap(tester, 'origin-yes');
        expect(robot.last('load_site'), {'site': 'mall_b', 'origin': true});
        expect(
          find.text('Situs mall_b dipakai. Robot terlokalisasi di titik awal.'),
          findsOneWidget,
        );
        // the route drawn belongs to the old site's map
        expect(robot.routePoints.value, isEmpty);
        // listed again: mall_b is the active site now, first and picked
        final b = tester.getTopLeft(_key('site-mall_b')).dy;
        expect(b, lessThan(tester.getTopLeft(_key('site-mall_a')).dy));
        expect(_key('site-detail-mall_b'), findsOneWidget);
        await _quiet(tester);
      });

      testWidgets('switching: no sends origin false, cancel sends nothing', (tester) async {
        final robot = await _open(tester, size);
        await _tap(tester, 'site-mall_b');
        await _tap(tester, 'site-use');
        await _tap(tester, 'origin-cancel');
        expect(robot.names, isNot(contains('load_site')));

        await _tap(tester, 'site-use');
        await _tap(tester, 'origin-no');
        expect(robot.last('load_site'), {'site': 'mall_b', 'origin': false});
        expect(
          find.text(
            'Situs mall_b dipakai. Robot belum terlokalisasi: lokalisasi dari tag atau nyalakan '
            'ulang di titik awal.',
          ),
          findsOneWidget,
        );
        await _quiet(tester);
      });

      testWidgets('a robot localized from tags is not asked about the start point', (tester) async {
        final robot = await _open(
          tester,
          size,
          state: {'localization': 'apriltag "base_map" (auto start)'},
        );
        await _tap(tester, 'site-mall_b');
        // the active site has no start point button either
        await _tap(tester, 'site-use');
        expect(_key('origin-dialog'), findsNothing);
        await _tap(tester, 'site-switch-confirm');
        expect(robot.last('load_site'), {'site': 'mall_b', 'origin': false});
        expect(_key('site-origin'), findsNothing);
        await _quiet(tester);
      });

      testWidgets('a refusal shows in Indonesian, on the page and in the message', (tester) async {
        final robot = await _open(tester, size);
        robot.answers['load_site'] = SiteRobot.refused('a route is running: stop it first');
        await _tap(tester, 'site-mall_b');
        await _tap(tester, 'site-use');
        await _tap(tester, 'origin-no');
        expect(
          find.descendant(
            of: _key('site-refusal'),
            matching: find.text('Rute sedang berjalan: hentikan dulu'),
          ),
          findsOneWidget,
        );
        expect(find.text('Pakai situs ini: Rute sedang berjalan: hentikan dulu'), findsOneWidget);
        // still the old site
        expect(
          find.descendant(
            of: _key('site-mall_a'),
            matching: find.text('AKTIF', skipOffstage: false),
            skipOffstage: false,
          ),
          findsOneWidget,
        );
        await _quiet(tester);
      });

      testWidgets('while a route runs the site changes are off, the reason above them', (
        tester,
      ) async {
        final robot = await _open(tester, size, state: {'nav': 'FOLLOWING'});
        expect(_pressed(tester, 'site-new'), isNull);
        expect(
          find.descendant(
            of: _key('site-new-busy'),
            matching: find.text('Rute sedang berjalan: hentikan dulu'),
          ),
          findsOneWidget,
        );
        // the active site: the start point and the map wait; the charging point does not
        for (final key in ['site-origin', 'site-map-continue', 'site-remap']) {
          expect(_pressed(tester, key), isNull, reason: key);
        }
        expect(_pressed(tester, 'mark-dock'), isNotNull);
        await _tap(tester, 'site-mall_b');
        for (final key in ['site-use', 'site-rename', 'site-delete']) {
          expect(_pressed(tester, key), isNull, reason: key);
        }
        expect(_key('site-busy'), findsOneWidget);

        // the patrol ended: free again
        robot.push({'nav': 'GOAL_REACHED'});
        await tester.pumpAndSettle();
        for (final key in ['site-use', 'site-rename', 'site-delete', 'site-new']) {
          expect(_pressed(tester, key), isNotNull, reason: key);
        }
        expect(_key('site-busy'), findsNothing);
      });

      testWidgets('the active site keeps its tools; renaming and deleting it are off', (
        tester,
      ) async {
        final robot = await _open(tester, size);
        expect(_pressed(tester, 'site-rename'), isNull);
        expect(_pressed(tester, 'site-delete'), isNull);
        expect(
          find.text('Situs aktif tidak bisa diganti nama atau dihapus. Pakai situs lain dulu.'),
          findsOneWidget,
        );
        // the charging point is in the detail, not in the header
        expect(
          find.descendant(of: _key('site-detail-mall_a'), matching: _key('mark-dock')),
          findsOneWidget,
        );
        await _tap(tester, 'site-localize');
        expect(robot.names, contains('localize'));
        await _tap(tester, 'site-tags');
        expect(robot.names, contains('record_tags'));

        // the start point: asked, then load_site with origin
        await _tap(tester, 'site-origin');
        await _tap(tester, 'origin-yes');
        expect(robot.last('load_site'), {'site': 'mall_a', 'origin': true});
        expect(find.text('Robot terlokalisasi di titik awal mall_a'), findsOneWidget);
        await _quiet(tester);

        // the map: on where it was, or again from the start after a warning
        await _tap(tester, 'site-map-continue');
        expect(robot.last('mapping_start'), {'site': 'mall_a', 'reset': false});
        expect(find.byType(RoutesScreen), findsNothing);
        expect(_toasts.single.text, 'Memetakan mall_a. Kemudikan pelan-pelan dalam REMOTE.');
      });

      testWidgets('mapping again warns that the routes are archived', (tester) async {
        final robot = await _open(tester, size);
        await _tap(tester, 'site-remap');
        expect(find.text('Petakan ulang mall_a?'), findsOneWidget);
        expect(
          find.textContaining('semua 2 rute mall_a dipindahkan ke arsip robot'),
          findsOneWidget,
        );
        await tester.tap(find.text('Batal'));
        await tester.pumpAndSettle();
        expect(robot.names, isNot(contains('mapping_start')));
        await _tap(tester, 'site-remap');
        await _tap(tester, 'site-remap-confirm');
        expect(robot.last('mapping_start'), {'site': 'mall_a', 'reset': true});
        expect(find.byType(RoutesScreen), findsNothing);
      });

      testWidgets('a new site: the name rule, a name taken, the confirmation, then mapping', (
        tester,
      ) async {
        final robot = await _open(tester, size);
        robot.routePoints.value = const [RoutePoint(0, 0, 0), RoutePoint(1, 0, 0)];
        await _tap(tester, 'site-new');
        final field = _key('site-name');
        await tester.enterText(field, 'Mall.D');
        await tester.pump();
        expect(find.text('Nama tidak sesuai aturan'), findsOneWidget);
        expect(_pressed(tester, 'site-name-save'), isNull);
        await tester.enterText(field, 'Mall B');
        await tester.pump();
        expect(tester.widget<TextField>(field).controller!.text, 'mall_b');
        expect(find.text('Nama ini sudah dipakai'), findsOneWidget);
        expect(_pressed(tester, 'site-name-save'), isNull);
        await tester.enterText(field, 'Mall D');
        await tester.pump();
        await _tap(tester, 'site-name-save');

        // localized at its start point: the note about where the robot is switched on
        expect(find.text('Petakan situs mall_d?'), findsOneWidget);
        expect(find.textContaining('Titik awal situs ini adalah tempat robot'), findsOneWidget);
        await _tap(tester, 'mapping-confirm');
        expect(robot.last('mapping_start'), {'site': 'mall_d'});
        expect(find.byType(RoutesScreen), findsNothing);
        expect(find.text('drive'), findsOneWidget);
        expect(_toasts.single.text, 'Memetakan mall_d. Kemudikan pelan-pelan dalam REMOTE.');
        expect(robot.routePoints.value, isEmpty);
      });

      testWidgets('a new site with a robot localized from tags: no note; a refusal stays', (
        tester,
      ) async {
        final robot = await _open(tester, size, state: {'localization': 'tag:gate'});
        robot.answers['mapping_start'] = SiteRobot.refused('mapping/start is not available');
        await _tap(tester, 'site-new');
        await tester.enterText(_key('site-name'), 'mall_d');
        await tester.pump();
        await _tap(tester, 'site-name-save');
        expect(find.textContaining('Titik awal situs ini'), findsNothing);
        await _tap(tester, 'mapping-confirm');
        expect(find.byType(RoutesScreen), findsOneWidget);
        expect(find.text('Situs baru: mapping/start tidak tersedia di robot'), findsOneWidget);
        expect(_toasts, isEmpty);
        await _quiet(tester);
      });

      testWidgets('rename: asked with the name, the new name picked', (tester) async {
        final robot = await _open(tester, size);
        await _tap(tester, 'site-mall_b');
        await _tap(tester, 'site-rename');
        expect(find.text('Ganti nama situs mall_b'), findsOneWidget);
        expect(tester.widget<TextField>(_key('site-name')).controller!.text, 'mall_b');
        expect(_pressed(tester, 'site-name-save'), isNull); // the name it has
        await tester.enterText(_key('site-name'), 'mall_x');
        await tester.pump();
        await _tap(tester, 'site-name-save');
        expect(robot.last('rename_site'), {'site': 'mall_b', 'to': 'mall_x'});
        expect(find.text('Situs mall_b sekarang mall_x'), findsOneWidget);
        expect(_key('site-detail-mall_x'), findsOneWidget);
        expect(_key('site-mall_b'), findsNothing);
        await _quiet(tester);
      });

      testWidgets('delete: asked with what goes to the archive, then the active site picked', (
        tester,
      ) async {
        final robot = await _open(tester, size);
        await _tap(tester, 'site-mall_b');
        await _tap(tester, 'site-delete');
        expect(find.text('Hapus situs mall_b?'), findsOneWidget);
        expect(
          find.text(
            'Peta, tag, titik cas dan 1 rute dipindahkan ke arsip robot. Aplikasi tidak bisa '
            'mengembalikannya.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Batal'));
        await tester.pumpAndSettle();
        expect(robot.names, isNot(contains('delete_site')));

        await _tap(tester, 'site-delete');
        await _tap(tester, 'site-delete-confirm');
        expect(robot.last('delete_site'), {'site': 'mall_b'});
        expect(find.text('Situs mall_b dihapus'), findsOneWidget);
        expect(_key('site-mall_b'), findsNothing);
        expect(_key('site-detail-mall_a'), findsOneWidget);
        await _quiet(tester);
      });

      testWidgets('another site\'s route is shown, not loaded, renamed or deleted', (tester) async {
        final robot = await _open(tester, size);
        await _tap(tester, 'site-toggle-mall_b');
        await _tap(tester, 'route-mall_b-gate.csv');
        expect(robot.last('route_info'), {'file': 'gate.csv', 'site': 'mall_b'});
        expect(find.text('Rute ini milik situs mall_b. Pakai situs itu dulu.'), findsOneWidget);
        expect(_key('route-load'), findsNothing);
        // renaming and deleting wait for its site: not here at all, the route has the room
        expect(_key('route-rename'), findsNothing);
        expect(_key('route-delete'), findsNothing);
        expect(find.text('Pakai situs mall_b'), findsOneWidget);
        await _tap(tester, 'route-site-use');
        expect(_key('origin-dialog'), findsOneWidget);
        await _tap(tester, 'origin-cancel');

        // the active site's route: loaded as ever
        await _tap(tester, 'route-mall_a-lobby_loop.csv');
        expect(robot.last('route_info'), {'file': 'lobby_loop.csv'});
        expect(_pressed(tester, 'route-load'), isNotNull);
        await _tap(tester, 'route-load');
        expect(robot.last('load_route'), {'file': 'lobby_loop.csv', 'site': 'mall_a'});
        expect(find.byType(RoutesScreen), findsNothing);
      });

      testWidgets('a route: renaming left, deleting right, apart; loading a glove high', (
        tester,
      ) async {
        await _open(tester, size);
        await _tap(tester, 'route-mall_a-lobby_loop.csv');
        // the pane's plate, inside its 1 px edge
        final pane = tester.getRect(
          find.descendant(of: _key('route-detail-mall_a'), matching: find.byType(Container)).first,
        );
        final rename = tester.getRect(_key('route-rename'));
        final delete = tester.getRect(_key('route-delete'));
        final load = tester.getRect(_key('route-load'));
        expect(rename.height, greaterThanOrEqualTo(Hit.min));
        expect(delete.height, greaterThanOrEqualTo(Hit.min));
        expect(load.height, Hit.glove);
        // renaming at the pane's left edge; deleting at its right edge, or under renaming where
        // the two do not fit side by side (the test's letters are wide): never touching
        expect(rename.left - pane.left, Gap.l + 1);
        expect(rename.overlaps(delete.inflate(Gap.s / 2 - 0.1)), isFalse);
        if (delete.top == rename.top) {
          expect(pane.right - delete.right, Gap.l + 1);
          expect(delete.left - rename.right, greaterThan(Hit.glove));
        }
        // deleting is at the top, loading at the foot: far apart
        expect(load.top - delete.bottom, greaterThan(Hit.glove));
        // the words on REMOTE's orange read: onRemote, not white
        final words = tester.renderObject<RenderParagraph>(
          find.descendant(of: _key('route-load'), matching: find.text('Muat rute')),
        );
        expect(words.text.style?.color, Palette.onRemote);
        expect(tester.takeException(), isNull);
      });

      testWidgets('deleting the active site\'s route lists again, the count follows', (
        tester,
      ) async {
        final robot = await _open(tester, size);
        await _tap(tester, 'route-mall_a-lobby_loop.csv');
        await _tap(tester, 'route-delete');
        expect(find.text('Rute lobby_loop dipindahkan ke arsip robot.'), findsOneWidget);
        await _tap(tester, 'route-delete-confirm');
        expect(robot.last('delete_route'), {'file': 'lobby_loop.csv', 'site': 'mall_a'});
        expect(_key('route-mall_a-lobby_loop.csv'), findsNothing);
        expect(find.text('1 rute · ada peta · titik cas'), findsWidgets);
        await _quiet(tester);
      });

      testWidgets('no sites yet: how to make the first', (tester) async {
        await _open(
          tester,
          size,
          robot: SiteRobot(routes: {}, active: ''),
        );
        expect(
          find.text('Belum ada situs. Petakan situs pertama untuk menyimpan rute di sana.'),
          findsOneWidget,
        );
        expect(_pressed(tester, 'site-new'), isNotNull);
      });

      testWidgets('sites but none active: pick one, then use it', (tester) async {
        await _open(tester, size, robot: SiteRobot(active: ''));
        expect(
          find.text('Belum ada situs aktif. Pilih situs, lalu tekan Pakai situs ini.'),
          findsOneWidget,
        );
        expect(_key('site-use'), findsOneWidget);
      });

      testWidgets('a site without routes or without a map says so', (tester) async {
        await _open(tester, size, robot: SiteRobot(routes: {'mall_a': [], 'mall_c': []}));
        expect(
          find.text('Belum ada rute. Rekam rute dari layar kemudi dengan Rekam.'),
          findsOneWidget,
        );
        await _tap(tester, 'site-mall_c');
        expect(find.text('Belum ada rute.'), findsOneWidget);
        expect(find.text('Situs ini belum punya peta.'), findsOneWidget);
      });

      testWidgets('the list failed: why, and a retry; a spinner while it is asked', (tester) async {
        final robot = SiteRobot()
          ..answers['list_sites'] = SiteRobot.refused('control status stale');
        await _open(tester, size, robot: robot);
        expect(
          find.text('Daftar situs gagal dimuat: Status kontrol robot terlambat'),
          findsOneWidget,
        );
        robot.answers.remove('list_sites');
        final held = robot.hold('list_sites');
        await tester.tap(_key('sites-retry'));
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        held.complete(robot.command('list_sites'));
        await tester.pumpAndSettle();
        expect(_key('site-mall_a'), findsOneWidget);
      });
    });
  }
}
