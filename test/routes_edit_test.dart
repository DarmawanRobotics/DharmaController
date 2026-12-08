import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/app/services.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/net/discovery.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/net/webrtc_video.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/screens/drive/widgets/info_strip.dart';
import 'package:flutter_teleop/screens/routes/routes_screen.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _older = '/home/robot/sites/2026-10-15/093012_path.csv';
const _newer = '/home/robot/sites/2026-10-16/061744_path.csv';

/// The robot's routes and its answers; every command the page sent, in order.
class RouteRobot {
  RouteRobot(this.files);

  final List<String> files;
  final sent = <(String, Map<String, Object?>)>[];

  /// The answer to delete_route and rename_route when set (a refusal).
  CommandResult? refuse;

  Future<CommandResult> run(
    String name, {
    Map<String, Object?> args = const {},
    String? label,
    bool quiet = false,
  }) async {
    sent.add((name, args));
    switch (name) {
      case 'list_routes':
        return CommandResult(true, '', [
          for (final file in files)
            {'file': file, if (file == _older && renamed != null) 'name': renamed},
        ]);
      case 'delete_route':
        if (refuse != null) return refuse!;
        files.remove(args['file']);
        return CommandResult(true, 'deleted ${args['file']}', null, true);
      case 'rename_route':
        if (refuse != null) return refuse!;
        renamed = args['name'] as String?;
        return const CommandResult(true, 'renamed', null, true);
    }
    return const CommandResult(true, '');
  }

  String? renamed;

  Iterable<String> get names => sent.map((command) => command.$1);
}

Future<RouteRobot> openRoutes(WidgetTester tester, List<String> commands) async {
  tester.view.physicalSize = const Size(1334, 750); // a Retroid Pocket in landscape
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData({
    'language': 'en',
  });
  final settings = (await tester.runAsync(AppSettings.load))!;
  final client = TeleopClient()
    ..welcome = Welcome.fromJson({'commands': commands})
    ..status = LinkStatus.connected;
  addTearDown(client.dispose);
  final services = Services(
    settings: settings,
    client: client,
    discovery: Discovery(),
    gamepad: GamepadInput(),
    video: WebRtcVideo(),
  );
  final robot = RouteRobot([_older, _newer]);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: RoutesScreen(services: services, onRun: robot.run),
    ),
  );
  await tester.pumpAndSettle();
  return robot;
}

void main() {
  testWidgets('no delete or rename when the robot does not offer them', (tester) async {
    await openRoutes(tester, ['list_routes', 'load_route']);
    expect(find.byKey(const ValueKey('route-delete')), findsNothing);
    expect(find.byKey(const ValueKey('route-rename')), findsNothing);
  });

  testWidgets('delete asks first, sends delete_route, then lists the routes again', (tester) async {
    final robot = await openRoutes(tester, ['list_routes', 'load_route', 'delete_route']);
    // newest first: the one recorded on the 16th is picked
    await tester.tap(find.byKey(const ValueKey('route-delete')));
    await tester.pumpAndSettle();
    expect(find.text('Delete route 16 Oct 2026?'), findsOneWidget);

    // cancelled: nothing sent
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(robot.names, isNot(contains('delete_route')));

    await tester.tap(find.byKey(const ValueKey('route-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('route-delete-confirm')));
    await tester.pumpAndSettle();
    final delete = robot.sent.firstWhere((command) => command.$1 == 'delete_route');
    expect(delete.$2, {'file': _newer});
    expect(robot.names.where((name) => name == 'list_routes'), hasLength(2));
    expect(find.text('16 Oct 2026'), findsNothing);
    expect(find.text('15 Oct 2026'), findsWidgets);
    expect(find.text('Route deleted'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3)); // the message goes
  });

  testWidgets('a refused delete shows the robot\'s words and keeps the route', (tester) async {
    final robot = await openRoutes(tester, ['list_routes', 'delete_route']);
    robot.refuse = const CommandResult(false, 'route is being driven', null, true);
    await tester.tap(find.byKey(const ValueKey('route-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('route-delete-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Delete: route is being driven'), findsOneWidget);
    expect(robot.names.where((name) => name == 'list_routes'), hasLength(1));
    expect(find.text('16 Oct 2026'), findsWidgets);
    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets('rename sends rename_route and shows the new name', (tester) async {
    final robot = await openRoutes(tester, ['list_routes', 'rename_route']);
    await tester.tap(find.text('15 Oct 2026')); // the older one
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('route-rename')));
    await tester.pumpAndSettle();

    // an empty name cannot be saved
    final save = find.byKey(const ValueKey('route-name-save'));
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('route-name')), '  Lobby morning  ');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();

    final rename = robot.sent.firstWhere((command) => command.$1 == 'rename_route');
    expect(rename.$2, {'file': _older, 'name': 'Lobby morning'});
    expect(robot.names.where((name) => name == 'list_routes'), hasLength(2));
    // it stays picked, under its new name
    expect(find.text('Lobby morning'), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 3));
  });

  test('the robot computer\'s line has RAM, and turns to caution from 90 %', () {
    expect(
      InfoStrip.loadLine(
        SystemLoad.fromJson({'cpu': 31.0, 'gpu': 44.0, 'ram': 47.0, 'temp': 56.0})!,
      ),
      ('CPU 31% · GPU 44% · RAM 47% · 56°C', false),
    );
    // no percent: gigabytes used of the total (the S10's Mali GPU may report nothing)
    expect(
      InfoStrip.loadLine(SystemLoad.fromJson({'cpu': 20.0, 'ram_used': 7.25, 'ram_total': 7.6})!),
      ('CPU 20% · RAM 7.3/7.6 GB', true),
    );
    expect(InfoStrip.loadLine(SystemLoad.fromJson({'cpu': 20.0, 'ram': 90.0})!).$2, isTrue);
    expect(InfoStrip.loadLine(SystemLoad.fromJson({'cpu': 20.0, 'ram': 89.0})!).$2, isFalse);
  });

  test('the bridge\'s own commands are no robot actions', () {
    final welcome = Welcome.fromJson({
      'commands': ['stand_up', 'delete_route', 'rename_route', 'robot_command', 'remote_avoidance'],
    });
    expect(welcome.robotCommands, ['stand_up']);
  });
}
