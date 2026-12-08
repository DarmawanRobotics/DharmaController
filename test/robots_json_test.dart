import 'dart:convert';
import 'dart:io';

import 'package:flutter_teleop/robots/robot_actions.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));

  test('assets/robots.json has the four small robots, each complete', () {
    expect(robots.map((r) => r.id), ['l1w', 'go2', 'lite3', 's10']);
    for (final robot in robots) {
      expect(robot.host, matches(RegExp(r'^\d+\.\d+\.\d+\.\d+$')), reason: robot.id);
      expect(robot.cameras, isNotEmpty, reason: robot.id);
      // four on the rail, or three beside the gait menu (the S10's gaits are all in it)
      expect(robot.basic.length, inInclusiveRange(3, 4), reason: '${robot.id}: the rail');
      final all = [...robot.basic, for (final g in robot.more) ...g.items];
      final names = all.map((a) => a.name).toList();
      expect(names.toSet(), hasLength(names.length), reason: '${robot.id}: an action twice');
      for (final a in all) {
        // an action the app does not know needs its own label
        final known = robotAction(a.name).icon != robotAction('no_such_action').icon;
        expect(known || a.labelEn != null, isTrue, reason: '${robot.id}: ${a.name}');
      }
    }
  });

  test('a camera and a RealSense everywhere; the S10 sees around itself', () {
    for (final robot in robots.where((r) => r.id != 's10')) {
      expect(robot.cameras.map((c) => c.id), ['camera', 'realsense']);
      expect(robot.cameras.last.depth, isTrue);
    }
    final s10 = robotById('s10');
    expect(s10.cameras.map((c) => c.id), ['front', 'rear', 'left', 'right', '360', 'ptz']);
    expect(s10.cameras[4].panorama, isTrue);
    expect(s10.cameras.last.ptz, isTrue);
    expect(s10.cameras.last.dual, isTrue);
    expect(s10.hasPtz, isTrue);
    expect(robotById('go2').hasPtz, isFalse);
    expect(s10.cameras[1].label('id'), 'Belakang');
  });

  test('a broken file keeps the robots there are', () {
    final before = robots;
    setRobots('{"robots": oops');
    expect(robots, same(before));
  });

  test('the help of assets/robots.json names files that exist', () {
    final help = (jsonDecode(File('assets/robots.json').readAsStringSync()) as Map)['_help'];
    final named = RegExp(r'lib/[\w/]+\.dart').allMatches((help as List).join(' '));
    expect(named, isNotEmpty);
    for (final match in named) {
      expect(File(match[0]!).existsSync(), isTrue, reason: match[0]);
    }
  });
}
