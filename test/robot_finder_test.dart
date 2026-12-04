import 'dart:io';

import 'package:flutter_teleop/net/robot_finder.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));
  String hostOf(RobotProfile robot) => robot.host;

  test('the robot whose network the Wi-Fi is on', () {
    final go2 = robotById('go2');
    final on = robotsOnNetwork(['192.168.123.40'], hostOf);
    expect(on, [go2]);
    expect(
      pickRobot(chosen: null, onNetwork: on, answering: const {}, last: robotById('lite3')),
      go2,
    );
  });

  test('of two robots on one network, the one answering, else the last driven', () {
    final on = robotsOnNetwork(['192.168.1.17'], hostOf);
    expect(on.map((r) => r.id), ['lite3', 's10']);
    final last = robotById('lite3');
    expect(pickRobot(chosen: null, onNetwork: on, answering: {'s10'}, last: last).id, 's10');
    expect(pickRobot(chosen: null, onNetwork: on, answering: const {}, last: last).id, 'lite3');
  });

  test('the L1W on its own network', () {
    final on = robotsOnNetwork(['192.168.234.50'], hostOf);
    expect(on.map((r) => r.id), ['l1w']);
  });

  test('a robot set in the settings wins; off every network the last one stays', () {
    final s10 = robotById('s10');
    final on = robotsOnNetwork(['10.0.0.5'], hostOf);
    expect(on, isEmpty);
    expect(pickRobot(chosen: s10, onNetwork: on, answering: const {}, last: s10), s10);
    expect(
      pickRobot(chosen: null, onNetwork: on, answering: const {}, last: robotById('go2')).id,
      'go2',
    );
    // the dummy robot on a laptop names its model
    expect(
      pickRobot(chosen: null, onNetwork: on, answering: {'lite3'}, last: robotById('go2')).id,
      'lite3',
    );
  });

  test('subnets', () {
    expect(subnetOf('192.168.1.110'), '192.168.1');
    expect(subnetOf('robot.local'), isNull);
  });
}
