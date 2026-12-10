/// Recording tags per site from the app (docs/briefs/tag-record.md): the state's `tags`, the
/// commands `record_tag`, `edit_tag` and `delete_tag` with their answers, the site screen's Tag
/// list, its add form and edit sheet, and the tags on the map.
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_teleop/l10n/l10n.dart';
import 'package:flutter_teleop/l10n/strings_en.dart';
import 'package:flutter_teleop/l10n/strings_id.dart';
import 'package:flutter_teleop/net/teleop_client.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_teleop/screens/routes/routes_screen.dart';
import 'package:flutter_teleop/theme/theme.dart';
import 'package:flutter_teleop/widgets/map/map_paint_cache.dart';
import 'package:flutter_teleop/widgets/map/map_painter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/memory_link.dart';
import 'support/screens.dart';
import 'support/site_robot.dart';

/// The brief's two tags: one recorded, the charger's not yet.
const _lobby = <String, Object?>{
  'name': 'Pintu lobby',
  'frame': 'tag36h11:5',
  'id': 5,
  'family': 'tag36h11',
  'size': 0.162,
  'role': '',
  'surveyed': true,
  'x': 3.214,
  'y': -1.07,
  'yaw': 1.571,
};
const _charger = <String, Object?>{
  'name': 'Charger',
  'frame': 'tag36h11:0',
  'id': 0,
  'family': 'tag36h11',
  'size': 0.1,
  'role': 'dock',
  'surveyed': false,
};
const _tags = [_charger, _lobby];

const _tagCommands = ['record_tag', 'edit_tag', 'delete_tag'];

/// The robot's answers, as the brief words them.
const _recorded = 'Pintu depan recorded as tag36h11:7 from 18 detections (0.4 cm, 0.3 deg)';
const _kept =
    'Pintu depan declared but not recorded: tag36h11:7 not in view; record_tag again to record it';
const _notLocalized = 'not localized: localize first, a tag is saved as a map pose';
const _idTaken = 'id 5 is used by Pintu lobby';
const _dockTwice = 'Charger is the dock tag already: one per site';
const _changed = 'Pintu lobby changed, not surveyed any more: record it again';

/// Interface text by key, as the rules take it: the key itself, its places after it.
String _key(String key, [Map<String, Object> args = const {}]) =>
    args.isEmpty ? key : '$key ${args.values.join(' ')}';

Finder _by(String key) => find.byKey(ValueKey(key), skipOffstage: false);

/// The sites page of a robot offering the site commands and [commands], its state [state] (the
/// brief's tags and localized unless it says), at [size] in [language].
Future<SiteRobot> _open(
  WidgetTester tester, {
  Size size = const Size(1506, 846),
  String language = 'id',
  String controller = 'g12',
  List<String> commands = _tagCommands,
  Map<String, Object?> state = const {'tags': _tags},
}) async {
  screenAt(tester, size);
  final robot = SiteRobot();
  addTearDown(robot.dispose);
  robot.offer([...siteCommands, ...commands]);
  robot.push(state);
  final services = await servicesFor(
    tester,
    robot,
    prefs: {'language': language, 'controller': controller},
  );
  await tester.pumpWidget(const SizedBox.shrink());
  await showScreen(tester, RoutesScreen(services: services, onRun: robot.run));
  await tester.pumpAndSettle();
  return robot;
}

/// Scrolls [key] into view and taps it; lets what follows settle unless a spinner turns.
Future<void> _tap(WidgetTester tester, String key, {bool settle = true}) async {
  await tester.ensureVisible(_by(key));
  await tester.pump();
  await tester.tap(find.byKey(ValueKey(key)));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// The button [key] can be pressed.
bool _on(WidgetTester tester, String key) =>
    tester.widget<ButtonStyleButton>(_by(key)).onPressed != null;

/// The words of the text [key].
String? _text(WidgetTester tester, String key) => tester.widget<Text>(_by(key)).data;

/// The tag list's notice: what the last tag command said.
Text _notice(WidgetTester tester) => tester.widget<Text>(
  find.descendant(of: _by('tag-notice'), matching: find.byType(Text), skipOffstage: false),
);

/// The field [key]'s error under it, or null.
String? _error(WidgetTester tester, String key) =>
    tester.widget<TextField>(_by(key)).decoration?.errorText;

/// Types the form's fields.
Future<void> _fill(
  WidgetTester tester, {
  String? name,
  String? id,
  String? size,
  bool? dock,
}) async {
  if (name != null) await tester.enterText(_by('tag-name'), name);
  if (id != null) await tester.enterText(_by('tag-id'), id);
  if (size != null) await tester.enterText(_by('tag-size'), size);
  if (dock != null) {
    final box = tester.widget<CheckboxListTile>(_by('tag-dock'));
    if (box.value != dock) await tester.tap(_by('tag-dock'));
  }
  await tester.pump();
}

/// Lets the page's last message go.
Future<void> _quiet(WidgetTester tester) => tester.pump(const Duration(seconds: 7));

/// Everything a canvas is asked to draw, in order: what, and its arguments.
class _Canvas implements Canvas {
  final calls = <(Symbol, List<Object?>)>[];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls.add((invocation.memberName, invocation.positionalArguments));
    return null;
  }

  /// The index of the first call [what] whose paint is in [color].
  int first(Symbol what, Color color) => calls.indexWhere(
    (c) =>
        c.$1 == what && c.$2.whereType<Paint>().any((p) => p.color.toARGB32() == color.toARGB32()),
  );

  /// The lines drawn in [color].
  List<(Offset, Offset)> lines(Color color) => [
    for (final c in calls)
      if (c.$1 == #drawLine && (c.$2[2]! as Paint).color.toARGB32() == color.toARGB32())
        (c.$2[0]! as Offset, c.$2[1]! as Offset),
  ];
}

const _route = [RoutePoint(0, 2, 0), RoutePoint(6, 2, 0)];

MapPainter _painter(List<SiteTag> tags, {bool compact = false}) => MapPainter(
  scans: const [],
  scanCount: 0,
  colorMode: 'height',
  route: _route,
  trail: const [],
  trailLength: 0,
  marks: const [],
  markCount: 0,
  pose: const Pose(1, 2, 0),
  center: const Offset(1, 2),
  scale: 40,
  rotation: 0,
  modeColor: Palette.auto,
  compact: compact,
  area: Offset.zero & const Size(667, 375),
  cache: MapPaintCache(),
  tags: tags,
);

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));

  group('the robot says', () {
    test('tags: absent unknown, empty none, one surveyed and one not; malformed ones left out', () {
      expect(RobotState.fromJson(const {'mode': 'auto'}).siteTags, isNull);
      expect(RobotState.fromJson(const {'tags': []}).siteTags, isEmpty);
      expect(RobotState.fromJson(const {'tags': 'none'}).siteTags, isNull);

      final tags = RobotState.fromJson(const {'tags': _tags}).siteTags!;
      expect(tags, hasLength(2));
      final charger = tags[0], lobby = tags[1];
      expect(
        (lobby.name, lobby.id, lobby.family, lobby.size, lobby.role, lobby.surveyed),
        ('Pintu lobby', 5, 'tag36h11', 0.162, '', true),
      );
      expect(
        (lobby.x, lobby.y, lobby.yaw, lobby.placed, lobby.dock),
        (3.214, -1.07, 1.571, true, false),
      );
      expect(lobby.frame, 'tag36h11:5', reason: 'kept, never shown or sent');
      expect((charger.dock, charger.surveyed, charger.placed), (true, false, false));
      expect((charger.x, charger.y, charger.yaw), (null, null, null));

      // a pose without surveyed is no pose; malformed entries go, the others stay
      final odd = siteTagsFrom([
        {..._charger, 'x': 1.0, 'y': 2.0, 'yaw': 0.0},
        {..._lobby}..remove('name'),
        {..._lobby, 'id': '5'},
        {..._lobby, 'id': 5.5},
        {..._lobby, 'size': null},
        'tag',
        {..._lobby, 'id': 7.0, 'family': null},
      ])!;
      expect(odd.map((tag) => (tag.name, tag.id, tag.family)), [
        ('Charger', 0, 'tag36h11'),
        ('Pintu lobby', 7, 'tag36h11'),
      ]);
      expect(odd.first.x, isNull);

      // an older robot's camera rows: those tags, no site tags; and the other way round
      const row = [3, 0.1, 0.1, 0.2, 0.1, 0.2, 0.2, 0.1, 0.2];
      final older = RobotState.fromJson(const {
        'tags': [row],
      });
      expect((older.siteTags, older.tags.single.id), (null, 3));
      expect(RobotState.fromJson(const {'tags': _tags}).tags, isEmpty);

      // equal when they say the same
      expect(siteTagsFrom(_tags), siteTagsFrom([..._tags]));
    });

    test('the three commands are the stack\'s, never a robot action', () {
      for (final command in _tagCommands) {
        expect(stackCommands, contains(command));
      }
      final welcome = Welcome.fromJson({
        'commands': ['stand_up', ..._tagCommands],
      });
      expect(welcome.robotCommands, ['stand_up']);
    });

    test('the size: typed in cm, sent in m; shown in cm', () {
      expect(TagRules.metres(16.2), 0.162);
      expect(TagRules.metres(10), 0.1);
      expect(TagRules.metres(1), 0.01);
      expect(TagRules.metres(200), 2.0);
      expect(TagRules.metres(16.25), 0.1625);
      expect(TagRules.parseCm('16,2'), 16.2);
      expect(TagRules.parseCm(' 16.2 '), 16.2);
      expect(TagRules.parseCm('abc'), isNull);
      expect(TagRules.cm(0.162), '16.2');
      expect(TagRules.cm(0.1), '10');
    });

    test('the rules, before anything goes', () {
      final others = siteTagsFrom(_tags)!;
      // the name: 1-48 characters, one line, no space at either end, unique
      expect(TagRules.nameError('Pintu depan', others, _key), isNull);
      expect(TagRules.nameError('x' * 48, others, _key), isNull);
      for (final bad in ['', 'x' * 49, ' Pintu', 'Pintu ', 'Pintu\ndepan', 'Pintu\rdepan']) {
        expect(TagRules.nameError(bad, others, _key), 'tag_name_invalid', reason: bad);
      }
      expect(TagRules.nameError('Charger', others, _key), 'tag_name_taken');
      // the id: a whole number 0..586, unused
      expect(TagRules.idError(586, others, _key), isNull);
      expect(TagRules.idError(7, others, _key), isNull);
      for (final bad in [null, -1, 587]) {
        expect(TagRules.idError(bad, others, _key), 'tag_id_invalid');
      }
      expect(TagRules.idError(5, others, _key), 'tag_id_taken Pintu lobby');
      expect(TagRules.parseId('12'), 12);
      expect(TagRules.parseId('1.5'), isNull);
      // the size: 1..200 cm
      expect(TagRules.sizeError(1, _key), isNull);
      expect(TagRules.sizeError(200, _key), isNull);
      for (final bad in [null, 0.5, 200.5]) {
        expect(TagRules.sizeError(bad, _key), 'tag_size_invalid');
      }
      // one dock tag per site
      expect(TagRules.dockError(true, others, _key), 'tag_dock_taken Charger');
      expect(TagRules.dockError(false, others, _key), isNull);
      expect(TagRules.dockError(true, others.where((tag) => !tag.dock), _key), isNull);
    });

    test('the answers that are no plain success or refusal', () {
      expect(TagRules.keptNotRecorded(_kept), isTrue);
      expect(TagRules.keptNotRecorded(_recorded), isFalse);
      expect(TagRules.keptNotRecorded(_notLocalized), isFalse);
      expect(TagRules.notSurveyedAnyMore(_changed), isTrue);
      expect(TagRules.notSurveyedAnyMore('Pintu lobby renamed to Pintu depan'), isFalse);
    });
  });

  testWidgets('record_tag waits 90 s for its answer, whatever the 8 s of a command unanswered', (
    tester,
  ) async {
    final link = MemoryLink(tester);
    await link.up();
    Future<void> runTo(Duration time) async {
      while (link.now < time) {
        link.state(); // the telemetry keeps coming
        final next = link.now + const Duration(milliseconds: 500);
        await link.at(next < time ? next : time);
      }
    }

    const args = {'name': 'Pintu depan', 'id': 7, 'size': 0.162};
    CommandResult? answered, unanswered, plain;
    link.client.command('record_tag', args, TagRules.recordWait).then((r) => answered = r);
    final first = link.sent.lastWhere((s) => s.message['name'] == 'record_tag').message;
    link.client.command('record_tag', args, TagRules.recordWait).then((r) => unanswered = r);
    link.client.command('localize').then((r) => plain = r);
    expect(first['args'], args);

    await runTo(const Duration(seconds: 9));
    expect(plain?.message, 'timeout', reason: 'the client\'s own 8 s');
    expect((answered, unanswered), (null, null));

    // answered after a minute: the answer counts
    await runTo(const Duration(seconds: 60));
    link.answer(first['id'] as int, ok: true, message: _recorded, data: _lobby);
    await link.heard();
    expect((answered?.ok, answered?.message), (true, _recorded));
    expect(answered?.data, _lobby);

    await runTo(const Duration(seconds: 89, milliseconds: 900));
    expect(unanswered, isNull, reason: 'still waiting at 89.9 s');
    await runTo(const Duration(seconds: 90, milliseconds: 100));
    expect((unanswered?.ok, unanswered?.message), (false, 'timeout'));
  });

  group('the site screen', () {
    setUpAll(loadAppFonts);

    testWidgets('the Tag list under the active site: name, id, size in cm, Dock, the status', (
      tester,
    ) async {
      await _open(tester);
      expect(_by('tag-list'), findsOneWidget);
      // under the site's tools
      expect(
        tester.getTopLeft(_by('tag-list')).dy,
        greaterThan(tester.getBottomLeft(_by('site-map-continue')).dy),
      );
      expect(find.text('Tag', skipOffstage: false), findsOneWidget);
      expect(find.text('ID 5 · 16.2 cm', skipOffstage: false), findsOneWidget);
      expect(find.text('ID 0 · 10 cm', skipOffstage: false), findsOneWidget);
      expect(_text(tester, 'tag-status-Pintu lobby'), 'Terekam · x 3.21 m, y -1.07 m');
      expect(_text(tester, 'tag-status-Charger'), 'Belum direkam');
      expect(_by('tag-dock-Charger'), findsOneWidget);
      expect(_by('tag-dock-Pintu lobby'), findsNothing);
      // the robot's frame shows nowhere; nor does the family
      expect(find.textContaining('tag36h11', skipOffstage: false), findsNothing);
      // rows in the robot's order (by name)
      expect(
        tester.getTopLeft(_by('tag-Charger')).dy,
        lessThan(tester.getTopLeft(_by('tag-Pintu lobby')).dy),
      );

      // another site's detail has none: the tags are the active site's
      await tester.tap(find.byKey(const ValueKey('site-mall_b')));
      await tester.pumpAndSettle();
      expect(_by('tag-list'), findsNothing);
    });

    testWidgets('absent: no rows; empty: "Belum ada tag"; a change of the tags rebuilds the list', (
      tester,
    ) async {
      final robot = await _open(tester, state: const {});
      expect(_by('tag-list'), findsOneWidget);
      expect(_by('tag-add'), findsOneWidget);
      expect(find.text('Belum ada tag', skipOffstage: false), findsNothing);
      expect(find.text('Tag belum tersedia', skipOffstage: false), findsOneWidget);
      expect(
        find.byType(InkWell).evaluate().where((e) => '${e.widget.key}'.contains("'tag-")),
        isEmpty,
      );

      robot.push(const {'tags': []});
      await tester.pump();
      expect(find.text('Belum ada tag', skipOffstage: false), findsOneWidget);
      expect(find.text('Tag belum tersedia', skipOffstage: false), findsNothing);

      robot.push(const {'tags': _tags});
      await tester.pump();
      expect(_by('tag-Pintu lobby'), findsOneWidget);
      expect(find.text('Belum ada tag', skipOffstage: false), findsNothing);
    });

    testWidgets('the page only when the robot offers record_tag, edit_tag and delete_tag', (
      tester,
    ) async {
      // none, one or two of them: no page, the tags said or not
      for (final commands in const [
        <String>[],
        ['record_tag'],
        ['edit_tag'],
        ['delete_tag'],
        ['record_tag', 'edit_tag'],
        ['edit_tag', 'delete_tag'],
      ]) {
        await _open(tester, commands: commands);
        expect(_by('tag-list'), findsNothing, reason: '$commands');
      }

      // all three: Tambah tag, and a row opens its sheet with Simpan and Hapus
      await _open(tester);
      expect(_by('tag-add'), findsOneWidget);
      await _tap(tester, 'tag-Pintu lobby');
      expect(_by('tag-save'), findsOneWidget);
      expect(_by('tag-delete'), findsOneWidget);
      await _tap(tester, 'tag-cancel');
    });

    testWidgets('Rekam follows localization; the camera hint always', (tester) async {
      final robot = await _open(tester, state: const {'tags': _tags, 'localization': 'none'});
      await _tap(tester, 'tag-add');
      expect(_by('tag-form'), findsOneWidget);
      expect(_on(tester, 'tag-record'), isFalse);
      expect(_text(tester, 'tag-localize-first'), 'Lokalisasi dulu');
      expect(
        _text(tester, 'tag-aim'),
        'Robot harus melihat tag (maks 4 m, tidak terlalu miring) dan diam selama merekam',
      );

      robot.push(const {'localization': 'apriltag "base_map" (auto start)'});
      await tester.pump();
      expect(_on(tester, 'tag-record'), isTrue);
      expect(_by('tag-localize-first'), findsNothing);
      expect(_by('tag-aim'), findsOneWidget);

      robot.push(const {'localization': ''});
      await tester.pump();
      expect(_on(tester, 'tag-record'), isFalse);
      expect(_by('tag-localize-first'), findsOneWidget);
      // the family is never asked for: a fixed label
      expect(_text(tester, 'tag-family'), 'Family: tag36h11');
      expect(find.byType(TextField), findsNWidgets(3));
    });

    testWidgets('the form checks the rules first: each error under its field, nothing sent', (
      tester,
    ) async {
      final robot = await _open(tester, language: 'en');
      await _tap(tester, 'tag-add');
      await _tap(tester, 'tag-record');
      expect(_error(tester, 'tag-name'), tr('en', 'tag_name_invalid'));
      expect(_error(tester, 'tag-id'), tr('en', 'tag_id_invalid'));
      expect(_error(tester, 'tag-size'), tr('en', 'tag_size_invalid'));
      expect(robot.count('record_tag'), 0);

      // taken name, taken id, a second dock tag, a size too big
      await _fill(tester, name: 'Charger', id: '5', size: '250', dock: true);
      await _tap(tester, 'tag-record');
      expect(_error(tester, 'tag-name'), 'Another tag has this name');
      expect(_error(tester, 'tag-id'), 'Tag Pintu lobby has this ID');
      expect(_error(tester, 'tag-size'), 'From 1 to 200 cm');
      expect(_text(tester, 'tag-dock-error'), 'This site has a charger tag: Charger');
      expect(robot.count('record_tag'), 0);

      // a space at the end
      await _fill(tester, name: 'Pintu depan ', id: '7', size: '16.2', dock: false);
      await _tap(tester, 'tag-record');
      expect(_error(tester, 'tag-name'), tr('en', 'tag_name_invalid'));
      expect((_error(tester, 'tag-id'), _error(tester, 'tag-size')), (null, null));
      expect(_by('tag-dock-error'), findsNothing);
      expect(robot.count('record_tag'), 0);
    });

    testWidgets('Rekam: the size in m, a spinner and Rekam off for up to 90 s; ok: the robot\'s '
        'message', (tester) async {
      final robot = await _open(tester);
      await _tap(tester, 'tag-add');
      await _fill(tester, name: 'Pintu depan', id: '7', size: '16,2');
      final held = robot.hold('record_tag');
      await _tap(tester, 'tag-record', settle: false);
      expect(robot.last('record_tag'), {'name': 'Pintu depan', 'id': 7, 'size': 0.162});
      expect(robot.timeouts['record_tag'], const Duration(seconds: 90));
      expect(find.text('Mencari tag... maks 10 detik'), findsOneWidget);
      expect(_on(tester, 'tag-record'), isFalse);
      expect(_on(tester, 'tag-cancel'), isFalse);
      // the back key waits too
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(_by('tag-form'), findsOneWidget);

      held.complete(SiteRobot.ok(_recorded, {..._lobby, 'z': 0.4}));
      await tester.pumpAndSettle();
      expect(_by('tag-form'), findsNothing);
      expect(_notice(tester).data, _recorded);
      expect(_notice(tester).style?.color, Palette.ok);
      expect(_by('tag-rerecord'), findsNothing);
      await _quiet(tester);

      // a dock tag sends its role; a site without one
      await _tap(tester, 'tag-add');
      await _fill(tester, name: 'Dock 2', id: '9', size: '10', dock: true);
      final others = robot.hold('record_tag');
      robot.push(const {
        'tags': [_lobby],
      });
      await tester.pump();
      await _tap(tester, 'tag-record', settle: false);
      expect(robot.last('record_tag'), {'name': 'Dock 2', 'id': 9, 'size': 0.1, 'role': 'dock'});
      others.complete(SiteRobot.ok('Dock 2 recorded as tag36h11:9 from 12 detections'));
      await tester.pumpAndSettle();
      await _quiet(tester);
    });

    testWidgets('kept but not recorded: the warning and Rekam ulang, which sends the same again', (
      tester,
    ) async {
      final robot = await _open(tester);
      await _tap(tester, 'tag-add');
      await _fill(tester, name: 'Pintu depan', id: '7', size: '16.2');
      robot.answers['record_tag'] = SiteRobot.ok(_kept);
      await _tap(tester, 'tag-record');
      expect(_by('tag-form'), findsNothing);
      expect(_notice(tester).data, _kept);
      expect(_notice(tester).style?.color, Palette.caution);
      expect(_by('tag-rerecord'), findsOneWidget);
      expect(_by('tag-rerecord-Pintu lobby'), findsOneWidget, reason: 'each row has its own');
      final sent = robot.last('record_tag');

      robot.answers.remove('record_tag');
      final held = robot.hold('record_tag');
      await _tap(tester, 'tag-rerecord', settle: false);
      expect(robot.count('record_tag'), 2);
      expect(robot.last('record_tag'), sent);
      expect(robot.timeouts['record_tag'], const Duration(seconds: 90));
      expect(find.text('Mencari tag... maks 10 detik', skipOffstage: false), findsOneWidget);
      expect(_on(tester, 'tag-add'), isFalse);

      // a refusal of Rekam ulang: on the page, word for word
      held.complete(SiteRobot.refused(_notLocalized));
      await tester.pumpAndSettle();
      expect(_notice(tester).data, _notLocalized);
      expect(_notice(tester).style?.color, Palette.stop);
      expect(_on(tester, 'tag-add'), isTrue);
      await _quiet(tester);

      // the same answer as a refusal (ok false) is still the warning
      await _tap(tester, 'tag-add');
      await _fill(tester, name: 'Pintu depan', id: '7', size: '16.2');
      robot.answers['record_tag'] = SiteRobot.refused(_kept);
      await _tap(tester, 'tag-record');
      expect(_notice(tester).data, _kept);
      expect(_by('tag-rerecord'), findsOneWidget);
      await _quiet(tester);
    });

    testWidgets('refusals stay in the form as the robot words them: not localized, id taken, dock '
        'twice', (tester) async {
      final robot = await _open(tester, language: 'en');
      await _tap(tester, 'tag-add');
      await _fill(tester, name: 'Pintu depan', id: '7', size: '16.2');
      for (final refusal in [_notLocalized, _idTaken, _dockTwice]) {
        robot.answers['record_tag'] = SiteRobot.refused(refusal);
        await _tap(tester, 'tag-record');
        expect(_by('tag-form'), findsOneWidget, reason: refusal);
        expect(_text(tester, 'tag-refusal'), refusal);
        expect(_on(tester, 'tag-record'), isTrue, reason: 'fixed, it goes again');
      }
      expect(robot.count('record_tag'), 3);
      await _tap(tester, 'tag-cancel');
      expect(_by('tag-notice'), findsNothing);
    });

    testWidgets('the edit sheet sends what changed only; a new size: the warning and Rekam ulang', (
      tester,
    ) async {
      final robot = await _open(tester);
      await _tap(tester, 'tag-Pintu lobby');
      expect(_by('tag-sheet'), findsOneWidget);
      expect(tester.widget<TextField>(_by('tag-name')).controller!.text, 'Pintu lobby');
      expect(tester.widget<TextField>(_by('tag-id')).controller!.text, '5');
      expect(tester.widget<TextField>(_by('tag-size')).controller!.text, '16.2');
      expect(tester.widget<CheckboxListTile>(_by('tag-dock')).value, isFalse);
      expect(_on(tester, 'tag-save'), isFalse, reason: 'nothing changed');
      // the sheet's camera hint and Rekam are the form's only
      expect(_by('tag-aim'), findsNothing);
      expect(_by('tag-record'), findsNothing);

      // renamed: name and to only (the pose stays)
      await _fill(tester, name: 'Pintu depan');
      robot.answers['edit_tag'] = SiteRobot.ok('Pintu lobby renamed to Pintu depan');
      await _tap(tester, 'tag-save');
      expect(robot.last('edit_tag'), {'name': 'Pintu lobby', 'to': 'Pintu depan'});
      expect(_by('tag-sheet'), findsNothing);
      expect(_notice(tester).data, 'Pintu lobby renamed to Pintu depan');
      await _quiet(tester);

      // a new size, the same id typed again: size only, in m; the pose is gone
      await _tap(tester, 'tag-Pintu lobby');
      await _fill(tester, id: '5', size: '20');
      robot.answers['edit_tag'] = SiteRobot.ok(_changed);
      await _tap(tester, 'tag-save');
      expect(robot.last('edit_tag'), {'name': 'Pintu lobby', 'size': 0.2});
      expect(_notice(tester).data, _changed);
      expect(_notice(tester).style?.color, Palette.caution);
      robot.answers['record_tag'] = SiteRobot.ok('Pintu lobby recorded as tag36h11:5');
      await _tap(tester, 'tag-rerecord');
      expect(robot.last('record_tag'), {'name': 'Pintu lobby', 'id': 5, 'size': 0.2});
      expect(_notice(tester).data, 'Pintu lobby recorded as tag36h11:5');
      await _quiet(tester);

      // the dock role and a new id, the rules on the others only (its own id is free)
      await _tap(tester, 'tag-Charger');
      await _fill(tester, id: '3', dock: false);
      robot.answers['edit_tag'] = SiteRobot.ok(
        'Charger changed, not surveyed any more: record it again',
      );
      await _tap(tester, 'tag-save');
      expect(robot.last('edit_tag'), {'name': 'Charger', 'id': 3, 'role': ''});
      await _tap(tester, 'tag-rerecord');
      expect(robot.last('record_tag'), {'name': 'Charger', 'id': 3, 'size': 0.1});
      await _quiet(tester);

      // a refusal stays in the sheet, word for word
      await _tap(tester, 'tag-Pintu lobby');
      await _fill(tester, name: 'Pintu belakang');
      robot.answers['edit_tag'] = SiteRobot.refused('Pintu belakang is the name of another tag');
      await _tap(tester, 'tag-save');
      expect(_text(tester, 'tag-refusal'), 'Pintu belakang is the name of another tag');
      expect(_by('tag-sheet'), findsOneWidget);
      await _tap(tester, 'tag-cancel');
      await _quiet(tester);
    });

    testWidgets('Hapus asks "Hapus tag <name>?" first, then sends delete_tag', (tester) async {
      final robot = await _open(tester);
      await _tap(tester, 'tag-Pintu lobby');
      await _tap(tester, 'tag-delete');
      expect(find.text('Hapus tag Pintu lobby?'), findsOneWidget);
      await _tap(tester, 'confirm-cancel');
      expect(robot.count('delete_tag'), 0);

      await _tap(tester, 'tag-Pintu lobby');
      await _tap(tester, 'tag-delete');
      robot.answers['delete_tag'] = SiteRobot.ok('deleted Pintu lobby');
      await _tap(tester, 'tag-delete-confirm');
      expect(robot.last('delete_tag'), {'name': 'Pintu lobby'});
      expect(find.text('Tag Pintu lobby dihapus'), findsOneWidget);
      await _quiet(tester);

      // refused: as the robot says it
      await _tap(tester, 'tag-Charger');
      await _tap(tester, 'tag-delete');
      robot.answers['delete_tag'] = SiteRobot.refused('no tag Charger');
      await _tap(tester, 'tag-delete-confirm');
      expect(_notice(tester).data, 'no tag Charger');
      await _quiet(tester);
    });
  });

  group('the map', () {
    final tags = siteTagsFrom([
      {..._lobby, 'x': 3.0, 'y': 2.0, 'yaw': math.pi / 2},
      _charger,
      {..._lobby, 'name': 'Gate', 'id': 8, 'x': 1.0, 'y': 3.0, 'yaw': math.pi},
    ])!;

    test('a square, a tick the way it faces and its name for each surveyed tag only; above the '
        'route, below the robot', () {
      final canvas = _Canvas();
      _painter(tags).paint(canvas, const Size(667, 375));
      // the middle of the view is (1, 2) at (333.5, 187.5), 40 px a metre, north up
      final ticks = canvas.lines(MapPainter.tagColor);
      expect(ticks, hasLength(2), reason: 'the charger is not surveyed');
      final tick = _painter(tags).tagTick;
      // Pintu lobby at (3, 2) faces +y: up the screen
      expect(ticks[0].$1, const Offset(413.5, 187.5));
      expect(ticks[0].$2.dx, closeTo(413.5, 1e-9));
      expect(ticks[0].$2.dy, closeTo(187.5 - tick, 1e-9));
      // Gate at (1, 3) faces -x: left
      expect(ticks[1].$1, const Offset(333.5, 147.5));
      expect(ticks[1].$2.dx, closeTo(333.5 - tick, 1e-9));
      expect(ticks[1].$2.dy, closeTo(147.5, 1e-9));
      // the names beside them
      final names = canvas.calls.where((c) => c.$1 == #drawParagraph).length;
      final none = _Canvas();
      _painter(const []).paint(none, const Size(667, 375));
      expect(names - none.calls.where((c) => c.$1 == #drawParagraph).length, 2);

      final route = canvas.first(#drawPath, Palette.auto.withValues(alpha: 0.85));
      final square = canvas.first(#drawPath, MapPainter.tagColor);
      final robot = canvas.calls.lastIndexWhere(
        (c) =>
            c.$1 == #drawPath &&
            c.$2.whereType<Paint>().any((p) => p.color.toARGB32() == Palette.auto.toARGB32()),
      );
      expect(route, isNonNegative);
      expect(square, greaterThan(route));
      expect(robot, greaterThan(square));

      // the small map: no names
      final small = _Canvas();
      _painter(tags, compact: true).paint(small, const Size(667, 375));
      expect(small.lines(MapPainter.tagColor), hasLength(2));
      expect(small.calls.where((c) => c.$1 == #drawParagraph), isEmpty);
    });

    test('painted again only when the tags change', () {
      final same = siteTagsFrom([
        {..._lobby, 'x': 3.0, 'y': 2.0, 'yaw': math.pi / 2},
        _charger,
        {..._lobby, 'name': 'Gate', 'id': 8, 'x': 1.0, 'y': 3.0, 'yaw': math.pi},
      ])!;
      expect(_painter(tags).shouldRepaint(_painter(same)), isFalse);
      expect(_painter(tags).shouldRepaint(_painter(same.take(2).toList())), isTrue);
      final moved = [
        same[0],
        same[1],
        SiteTag.fromJson({..._lobby, 'name': 'Gate', 'id': 8, 'x': 1.5, 'y': 3.0, 'yaw': math.pi})!,
      ];
      expect(_painter(tags).shouldRepaint(_painter(moved)), isTrue);
    });
  });

  group('nothing overflows', () {
    setUpAll(loadAppFonts);

    const long = 'Pintu darurat lantai dua dekat lift barang utara';
    final many = [
      {..._charger, 'role': ''},
      {..._lobby, 'name': long, 'id': 586, 'size': 1.995, 'role': 'dock'},
      _lobby,
    ];

    for (final (name, size) in const [('753x423', Size(1506, 846)), ('667x375', Size(1334, 750))]) {
      for (final language in const ['en', 'id']) {
        for (final controller in const ['phone', 'retroid', 'g12']) {
          testWidgets('at $name in $language with the $controller controls: the tag list, the add '
              'form and the edit sheet', (tester) async {
            final robot = await _open(
              tester,
              size: size,
              language: language,
              controller: controller,
              state: {'tags': many, 'localization': 'none'},
            );
            expect(tester.takeException(), isNull);
            final screen = Offset.zero & (size / 2);
            // the longest notice: the warning with Rekam ulang
            await _tap(tester, 'tag-add');
            expect(tester.takeException(), isNull);
            expect(_by('tag-localize-first'), findsOneWidget);
            await _tap(tester, 'tag-record'); // off: nothing happens
            robot.push(const {'localization': 'start (identity)'});
            await tester.pump();
            await _tap(tester, 'tag-record');
            expect(_by('tag-size'), findsOneWidget);
            expect(tester.takeException(), isNull, reason: 'the errors under the fields');
            await _fill(tester, name: 'Pintu depan', id: '7', size: '16.2');
            final held = robot.hold('record_tag');
            await _tap(tester, 'tag-record', settle: false);
            expect(find.text(tr(language, 'tag_looking')), findsOneWidget);
            expect(tester.takeException(), isNull, reason: 'the spinner');
            final record = tester.getRect(_by('tag-record'));
            expect(screen.intersect(record), record);
            held.complete(SiteRobot.ok(_kept));
            await tester.pumpAndSettle();
            await tester.ensureVisible(_by('tag-rerecord'));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: 'the warning');
            expect(tester.getSize(_by('tag-rerecord')).height, greaterThanOrEqualTo(Hit.min));
            for (final row in ['tag-Charger', 'tag-$long', 'tag-Pintu lobby']) {
              expect(tester.getSize(_by(row)).height, greaterThanOrEqualTo(Hit.min), reason: row);
            }
            await _quiet(tester);

            // the edit sheet of the longest, with a refusal
            await _tap(tester, 'tag-$long');
            expect(tester.takeException(), isNull);
            await _fill(tester, size: '19');
            robot.answers['edit_tag'] = SiteRobot.refused('$long is the name of another tag');
            await _tap(tester, 'tag-save');
            expect(_by('tag-refusal'), findsOneWidget);
            expect(tester.takeException(), isNull, reason: 'the sheet with a refusal');
            for (final key in ['tag-save', 'tag-cancel', 'tag-delete']) {
              final rect = tester.getRect(_by(key));
              expect(screen.intersect(rect), rect, reason: key);
            }
            await _tap(tester, 'tag-delete');
            expect(tester.takeException(), isNull, reason: 'the confirmation');
            await _tap(tester, 'confirm-cancel');
            await _quiet(tester);
          });
        }
      }
    }
  });

  test('its words in both languages, the brief\'s in Indonesian', () {
    final en = stringsEn.keys.where((key) => key.startsWith('tag_')).toSet();
    expect(en, hasLength(54));
    expect(stringsId.keys.where((key) => key.startsWith('tag_')).toSet(), en);
    expect(tr('id', 'tag_title'), 'Tag');
    expect(tr('id', 'tag_add'), 'Tambah tag');
    expect(tr('id', 'tag_name'), 'Nama');
    expect(tr('id', 'tag_id'), 'ID (0-586)');
    expect(tr('id', 'tag_dock'), 'Tag charger (dock)');
    expect(tr('id', 'tag_record'), 'Rekam');
    expect(tr('id', 'tag_rerecord'), 'Rekam ulang');
    expect(tr('id', 'tag_looking'), 'Mencari tag... maks 10 detik');
    expect(tr('en', 'tag_looking'), 'Looking for the tag... at most 10 s');
    expect(tr('id', 'tag_localize_first'), 'Lokalisasi dulu');
    expect(
      tr('id', 'tag_aim'),
      'Robot harus melihat tag (maks 4 m, tidak terlalu miring) dan diam selama merekam',
    );
    expect(tr('id', 'tag_saved'), 'Terekam');
    expect(tr('id', 'tag_size_help'), 'ukur sisi kotak hitam, bukan kertasnya');
    expect(tr('id', 'tag_unknown'), 'Tag belum tersedia');
    expect(tr('id', 'tag_replace_title'), 'Ganti tag ini?');
    expect(tr('id', 'tag_rerecord_title'), 'Posisi lama dihapus, lalu tag direkam ulang?');
    expect(tr('id', 'tag_edit_clears'), contains('tag harus direkam ulang'));
    expect(tr('id', 'tag_localize'), 'Lokalisasi tag');
    expect(tr('id', 'tags_seen', {'names': 'Test'}), 'Tag: Test');
    expect(tr('id', 'tag_not_recorded'), 'Belum direkam');
    expect(tr('id', 'tag_dock_badge'), 'Dock');
    expect(tr('id', 'tag_delete_title', {'name': 'Pintu depan'}), 'Hapus tag Pintu depan?');
  });
}
