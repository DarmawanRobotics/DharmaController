import 'package:flutter_teleop/l10n/l10n.dart';
import 'package:flutter_teleop/l10n/refusal_words.dart';
import 'package:flutter_teleop/protocol/messages.dart';
import 'package:flutter_test/flutter_test.dart';

String _id(String key, [Map<String, Object> args = const {}]) => tr('id', key, args);
String _en(String key, [Map<String, Object> args = const {}]) => tr('en', key, args);

void main() {
  test('a site from list_sites: its facts, mapped only with a map, a bad entry dropped', () {
    final site = SiteInfo.fromJson({
      'site': 'mall_a',
      'active': true,
      'map': true,
      'mapped': 1765262400.123,
      'routes': 4,
      'dock': true,
    })!;
    expect(
      (site.site, site.active, site.map, site.routes, site.dock),
      ('mall_a', true, true, 4, true),
    );
    expect(site.mapped, DateTime.fromMillisecondsSinceEpoch(1765262400123));

    // no map: no time, whatever the robot says
    final bare = SiteInfo.fromJson({'site': 'mall_b', 'map': false, 'mapped': 1765262400})!;
    expect(
      (bare.active, bare.map, bare.mapped, bare.routes, bare.dock),
      (false, false, null, 0, false),
    );
    for (final bad in [
      null,
      'mall_a',
      {'site': 3},
      {'site': ''},
      {'site': 'Mall A'},
      {'site': '.deleted'},
      {'site': 'a' * 49},
    ]) {
      expect(SiteInfo.fromJson(bad), isNull, reason: '$bad');
    }
    expect(SiteInfo.fromJson({'site': 'b', 'routes': -2})!.routes, 0);
  });

  test('state.site: absent from an older robot, empty while none is active, else its name', () {
    expect(RobotState.fromJson({'seq': 1}).site, isNull);
    expect(RobotState.fromJson({'seq': 1, 'site': ''}).site, '');
    expect(RobotState.fromJson({'seq': 1, 'site': 'mall_a'}).site, 'mall_a');
    expect(RobotState.fromJson({'seq': 1, 'site': 7}).site, isNull);
  });

  test('state.mapping: the site mapped, the figures once the mapper said them', () {
    expect(RobotState.fromJson({'seq': 1}).mapping, isNull);
    expect(RobotState.fromJson({'mapping': 'mall_b'}).mapping, isNull);
    final starting = RobotState.fromJson({
      'mapping': {'site': 'mall_b'},
    }).mapping!;
    expect(
      (starting.site, starting.scans, starting.rejected, starting.area),
      ('mall_b', null, null, null),
    );
    expect(starting.heard, isFalse);
    final going = RobotState.fromJson({
      'mapping': {'site': 'mall_b', 'scans': 412, 'rejected': 3, 'area': 1234.5},
    }).mapping!;
    expect((going.scans, going.rejected, going.area, going.heard), (412, 3, 1234.5, true));
  });

  test('the site name rule and what typing makes of a name', () {
    for (final good in ['mall_a', 'a', '9-lantai', 'a' * 48, 'pos-2_lantai-3']) {
      expect(siteNameRule.hasMatch(good), isTrue, reason: good);
    }
    for (final bad in ['', '_mall', '-mall', 'Mall', 'mall a', 'mall.a', 'a' * 49, 'mall/a']) {
      expect(siteNameRule.hasMatch(bad), isFalse, reason: bad);
    }
    expect(normalizeSiteName('  Mall Kelapa Gading '), 'mall_kelapa_gading');
    expect(normalizeSiteName('MALL_A'), 'mall_a');
  });

  test(
    'the busy rule as the state shows it: route, recording, docking, mapping, in that order',
    () {
      RobotState state(Map<String, Object?> json) => RobotState.fromJson({'seq': 1, ...json});
      for (final nav in ['JOINING', 'FOLLOWING', 'APPROACHING', 'DWELLING', 'PAUSED', 'BLOCKED']) {
        expect(siteBusyKey(state({'nav': nav})), 'site_busy_route', reason: nav);
      }
      for (final nav in ['NAV_INACTIVE', 'NO_PATH', 'OFF_PATH', 'GOAL_REACHED', 'FAILED']) {
        expect(siteBusyKey(state({'nav': nav})), isNull, reason: nav);
      }
      expect(siteBusyKey(state({'recording': true})), 'site_busy_recording');
      for (final dock in ['going', 'aligning', 'program', 'docked', 'undocking']) {
        expect(
          siteBusyKey(
            state({
              'docking': {'state': dock},
            }),
          ),
          'site_busy_docking',
          reason: dock,
        );
      }
      for (final dock in ['idle', 'failed']) {
        expect(
          siteBusyKey(
            state({
              'docking': {'state': dock},
            }),
          ),
          isNull,
          reason: dock,
        );
      }
      expect(
        siteBusyKey(
          state({
            'mapping': {'site': 'mall_b'},
          }),
        ),
        'site_busy_mapping',
      );
      // the first match wins
      expect(
        siteBusyKey(
          state({
            'nav': 'FOLLOWING',
            'recording': true,
            'mapping': {'site': 'mall_b'},
          }),
        ),
        'site_busy_route',
      );
      // not localized blocks nothing
      expect(siteBusyKey(state({'localization': 'none'})), isNull);
    },
  );

  test('the site commands are the stack\'s own, no robot actions', () {
    final welcome = Welcome.fromJson({
      'commands': [
        'stand_up',
        'list_sites',
        'load_site',
        'mapping_start',
        'mapping_save',
        'mapping_stop',
        'rename_site',
        'delete_site',
      ],
    });
    expect(welcome.robotCommands, ['stand_up']);
  });

  test('the robot\'s refusals in Indonesian, the site named; an unknown one as it came', () {
    expect(
      refusalText(_id, 'a route is running: stop it first'),
      'Rute sedang berjalan: hentikan dulu',
    );
    expect(
      refusalText(_id, 'the loaded route is not of mall_b: load one of its routes first'),
      'Rute yang dimuat bukan milik mall_b: muat salah satu rutenya dulu',
    );
    expect(
      refusalText(_id, 'mall_b is not the active site: load it first'),
      'mall_b bukan situs aktif: pakai situs itu dulu',
    );
    expect(
      refusalText(
        _id,
        'mall_b is not the active site: load it first, or map it again from the start',
      ),
      'mall_b bukan situs aktif: pakai situs itu dulu, atau petakan ulang dari awal',
    );
    expect(
      refusalText(_id, 'mapping mall_c: stop mapping first'),
      'Sedang memetakan mall_c: hentikan pemetaan dulu',
    );
    expect(refusalText(_id, 'no site mall_x'), 'Situs mall_x tidak ada');
    expect(refusalText(_id, 'mall_b already exists'), 'Situs mall_b sudah ada');
    expect(
      refusalText(_id, 'mall_a is the active site: load another site first'),
      'mall_a adalah situs aktif: pakai situs lain dulu',
    );
    expect(
      refusalText(_id, "the robot's charge task runs (charging)"),
      'Robot sedang docking atau mengisi daya: tunggu atau hentikan docking dulu',
    );
    expect(
      refusalText(_id, 'no site status: the site manager does not run'),
      'Pengelola situs robot tidak berjalan',
    );
    expect(refusalText(_id, 'site/load is not available'), 'site/load tidak tersedia di robot');
    expect(refusalText(_id, 'mapping/start did not answer'), 'mapping/start tidak menjawab');
    expect(
      refusalText(_id, 'site must be a site name: a-z 0-9 _ -, 1-48, starting with a-z or 0-9'),
      'Nama tidak sesuai aturan',
    );
    // English too
    expect(
      refusalText(_en, 'a site change is running: wait for it'),
      'A site change is running: wait for it',
    );
    // not one of the site refusals: as the robot said it
    for (final other in ['route is being driven', 'camera is not available', 'saved map.yaml']) {
      expect(refusalText(_id, other), other);
    }
  });
}
