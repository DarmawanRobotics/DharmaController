import 'dart:io';

import 'package:flutter_teleop/app/app_settings.dart';
import 'package:flutter_teleop/input/gamepad_input.dart';
import 'package:flutter_teleop/input/skydroid_input.dart';
import 'package:flutter_teleop/input/sticks.dart';
import 'package:flutter_teleop/robots/robots.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Future<AppSettings> settingsWith(Map<String, Object> values) async {
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData(values);
  return AppSettings.load();
}

void main() {
  setUpAll(() => setRobots(File('assets/robots.json').readAsStringSync()));
  TestWidgetsFlutterBinding.ensureInitialized();

  test("the G12's sticks drive through the channels of the settings", () async {
    final settings = await settingsWith({
      'controller': 'g12',
      'h12_channels': '2,1,3',
      'h12_invert': '001',
    });
    final skydroid = SkydroidInput()
      ..onEvent([1950, 1950, 1950, 1500, 1050, 1050, 1050, 1500, 1050, 1050, 1500, 1500]);
    final sticks = Sticks(skydroid: skydroid, gamepad: GamepadInput())
      ..touch(left: const Offset(0, 1));
    final reading = sticks.read(settings);
    expect(reading.source, StickSource.skydroid);
    expect(reading.forward, 1.0);
    expect(reading.right, 1.0);
    expect(reading.turn, -1.0); // channel 3 reversed
    expect(reading.hold, isTrue);
    expect(sticks.showTouch(settings), isFalse);
  });

  test('a phone drives with the touch sticks (the default controller)', () async {
    final settings = await settingsWith({});
    expect(settings.controller, Controller.phone);
    final sticks = Sticks(skydroid: SkydroidInput(), gamepad: GamepadInput())
      ..touch(left: const Offset(0.5, 1), right: const Offset(-1, 0));
    final reading = sticks.read(settings);
    expect(reading.source, StickSource.touch);
    expect(reading.forward, 1.0);
    expect(reading.right, greaterThan(0.4));
    expect(reading.turn, -1.0);
    expect(sticks.any(settings), isTrue);
    expect(sticks.showTouch(settings), isTrue);
  });

  test('the chosen controller is the only one that drives', () async {
    final settings = await settingsWith({'controller': 'phone'});
    final skydroid = SkydroidInput()..onEvent(List.filled(12, 1950));
    final sticks = Sticks(skydroid: skydroid, gamepad: GamepadInput())
      ..touch(left: const Offset(0, -1));
    // phone: the screen drives even while a G12's sticks are live
    expect(sticks.read(settings).source, StickSource.touch);
    expect(sticks.read(settings).forward, -1.0);
    // Retroid without its controls: nothing drives, and the screen says so
    await settings.update(controller: Controller.retroid);
    expect(sticks.read(settings).source, StickSource.none);
    expect(sticks.any(settings), isFalse);
    // G12 chosen while its sticks are silent: nothing drives
    await settings.update(controller: Controller.g12);
    final silent = Sticks(skydroid: SkydroidInput(), gamepad: GamepadInput());
    expect(silent.read(settings), same(StickReading.idle));
    expect(silent.any(settings), isFalse);
  });

  test('an unknown controller falls back on the phone', () async {
    final settings = await settingsWith({'controller': 'joystick'});
    expect(settings.controller, Controller.phone);
  });

  test('the Skydroid settings keep three channels and fall back on junk', () async {
    final settings = await settingsWith({'h12_channels': '4,x', 'h12_invert': '1'});
    // the G12's left stick drives (3) and strafes (4), the right one turns (1)
    expect(settings.skydroidChannels, [3, 4, 1]);
    expect(settings.skydroidInvert, [false, false, false]);
    await settings.update(skydroidChannels: [4, 1, 3], skydroidInvert: [true, false, false]);
    expect(settings.skydroidChannels, [4, 1, 3]);
    expect(settings.skydroidInvert, [true, false, false]);
  });

  test('every robot has its own address, one token for all', () async {
    final settings = await settingsWith({'robot': 's10', 'host_go2': '10.0.0.7'});
    expect(settings.robot.id, 's10');
    expect(settings.host, robotById('s10').host);
    expect(settings.hostOf(robotById('go2')), '10.0.0.7');
    expect(settings.hostOf(robotById('lite3')), '192.168.1.103');
    await settings.update(hosts: {'go2': ''}, token: 'secret');
    expect(settings.hostOf(robotById('go2')), robotById('go2').host);
    expect(settings.token, 'secret');
  });

  test('the handheld is found by itself, and a choice by hand wins', () async {
    expect(detectController(model: 'Retroid Pocket 4', skydroidDevice: 'none'), Controller.retroid);
    expect(detectController(model: 'SKYDROID G12', skydroidDevice: 'none'), Controller.g12);
    expect(detectController(model: 'rockchip G12', skydroidDevice: 'UNKNOWN'), Controller.g12);
    expect(detectController(model: 'Xiaomi 2201117TG', skydroidDevice: 'G12'), Controller.g12);
    expect(detectController(model: 'samsung SM-A546E', skydroidDevice: 'none'), Controller.phone);
    final settings = await settingsWith({})
      ..detected = Controller.retroid;
    expect(settings.controller, Controller.retroid);
    await settings.update(controller: Controller.phone);
    expect(settings.controller, Controller.phone);
    await settings.update(autoController: true);
    expect(settings.controller, Controller.retroid);
  });

  test("the handheld's name follows the controller unless given one", () async {
    final settings = await settingsWith({'name': 'Phone'})
      ..detected = Controller.retroid;
    expect(settings.handheldName, 'Retroid');
    await settings.update(handheldName: 'Retroid Budi');
    expect(settings.handheldName, 'Retroid Budi');
  });

  test('touch sticks hidden while a finger held one come back at rest', () async {
    final settings = await settingsWith({'controller': 'g12'});
    final skydroid = SkydroidInput()..onEvent(List.filled(12, 1500));
    final sticks = Sticks(skydroid: skydroid, gamepad: GamepadInput())
      ..touch(left: const Offset(0, 1), right: const Offset(1, 0));
    expect(sticks.read(settings).source, StickSource.skydroid); // the screen does not drive
    expect(sticks.left, Offset.zero);
    expect(sticks.right, Offset.zero);
  });

  test('rest puts the touch sticks back in the middle', () async {
    final settings = await settingsWith({});
    final sticks = Sticks(skydroid: SkydroidInput(), gamepad: GamepadInput())
      ..touch(left: const Offset(0, 1))
      ..rest();
    expect(sticks.read(settings).strongest, 0);
  });
}
