import 'package:flutter_teleop/protocol/welcome.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the Dharma bridge sends in a sealed session.
const bridge = {
  'host': '10.21.33.103',
  'port': 8889,
  'path': 'video4',
  'paths': {'front': 'video4', 'rear': 'video0', 'left': 'video2', 'right': 'video6'},
  'user': 'viewer',
  'token': 'v1de0',
};

/// What the Dharma bridge sends when the robot's MediaMTX needs no credentials.
const openBridge = {
  'host': '10.21.33.103',
  'port': 8889,
  'path': 'video4',
  'paths': {'front': 'video4', 'rear': 'video0', 'left': 'video2', 'right': 'video6'},
  'auth': 'none',
};

void main() {
  group('VideoOffer.fromJson', () {
    test('reads host, camera paths and credentials', () {
      final offer = VideoOffer.fromJson(bridge)!;
      expect(offer.port, 8889);
      expect(offer.path, 'video4');
      expect(offer.host, '10.21.33.103');
      expect(offer.paths, {
        'front': 'video4',
        'rear': 'video0',
        'left': 'video2',
        'right': 'video6',
      });
      expect(offer.user, 'viewer');
      expect(offer.token, 'v1de0');
      expect(offer.ownCredentials, isTrue);
    });

    test('an old offer has none of them', () {
      final offer = VideoOffer.fromJson({'port': 8890, 'path': 'camera'})!;
      expect(offer.host, isNull);
      expect(offer.paths, isEmpty);
      expect(offer.user, '');
      expect(offer.token, '');
      expect(offer.ownCredentials, isFalse);
      expect(offer.open, isFalse);
    });

    test('"auth": "none" makes it open, without credentials', () {
      final offer = VideoOffer.fromJson(openBridge)!;
      expect(offer.open, isTrue);
      expect(offer.ownCredentials, isFalse);
      expect(offer.host, '10.21.33.103');
      expect(offer.path, 'video4');
      expect(offer.paths['rear'], 'video0');
      expect(VideoOffer.fromJson(bridge)!.open, isFalse);
    });

    test('only "auth": "none" counts; any other value is ignored, the offer stays', () {
      for (final auth in [
        'None',
        'NONE',
        ' none',
        'none ',
        '',
        'basic',
        'null',
        true,
        0,
        null,
        ['none'],
        {'auth': 'none'},
      ]) {
        final offer = VideoOffer.fromJson({'port': 8889, 'path': 'v', 'auth': auth});
        expect(offer, isNotNull, reason: '$auth');
        expect(offer!.open, isFalse, reason: '$auth');
        expect(offer.allowedIn(2), isFalse, reason: '$auth');
      }
    });

    test('a valid host is kept', () {
      for (final host in ['10.21.33.103', 'robot.local', 'dharma-1', 'ROBOT', '0.0.0.0']) {
        expect(VideoOffer.fromJson({'port': 8889, 'path': 'v', 'host': host})!.host, host);
      }
    });

    test('a broken host is left out, the offer stays', () {
      for (final host in [
        '',
        'http://10.0.0.1',
        '10.0.0.1:8889',
        '10.0.0.1/video',
        'robot local',
        'robot_1',
        '-robot',
        'robot.',
        '.robot',
        'a..b',
        '256.1.1.1',
        '10.0.0',
        '10.0.0.1.2',
        'user@robot',
        '[::1]',
        8889,
      ]) {
        final offer = VideoOffer.fromJson({'port': 8889, 'path': 'v', 'host': host});
        expect(offer, isNotNull, reason: '$host');
        expect(offer!.host, isNull, reason: '$host');
      }
    });

    test('broken camera paths are dropped, the others stay', () {
      final offer = VideoOffer.fromJson({
        'port': 8889,
        'path': 'video4',
        'paths': {
          'front': 'video4',
          'rear': '../admin',
          'left': 'cam?x=1',
          'right': '',
          'top': 7,
          '': 'video9',
          'back': 'robot/back',
        },
      })!;
      expect(offer.paths, {'front': 'video4', 'back': 'robot/back'});
      expect(VideoOffer.fromJson({'port': 8889, 'path': 'v', 'paths': 'front'})!.paths, isEmpty);
    });

    test('credentials must be strings; a user with a colon does not count', () {
      final numbers = VideoOffer.fromJson({'port': 8889, 'path': 'v', 'user': 1, 'token': 2})!;
      expect(numbers.ownCredentials, isFalse);
      final half = VideoOffer.fromJson({'port': 8889, 'path': 'v', 'user': 'viewer'})!;
      expect(half.ownCredentials, isFalse);
      final colon = VideoOffer.fromJson({'port': 8889, 'path': 'v', 'user': 'a:b', 'token': 't'})!;
      expect(colon.user, '');
      expect(colon.ownCredentials, isFalse);
    });
  });

  group('endpoint', () {
    final offer = VideoOffer.fromJson(bridge)!;

    test('a camera with a path plays it, on the offer host', () {
      expect(
        offer.whep('192.168.1.5', path: offer.pathFor('rear', isDefault: false)).toString(),
        'http://10.21.33.103:8889/video0/whep',
      );
      expect(offer.pathFor('front', isDefault: true), 'video4');
    });

    test('a camera without a path: the default path for the default camera, else none', () {
      expect(offer.pathFor('thermal', isDefault: true), 'video4');
      expect(offer.pathFor('thermal', isDefault: false), isNull);
      final old = VideoOffer.fromJson({'port': 8890, 'path': 'camera'})!;
      expect(old.pathFor('', isDefault: true), 'camera');
      expect(old.pathFor('rear', isDefault: false), isNull);
    });

    test('without a host of its own the teleop host serves', () {
      final old = VideoOffer.fromJson({'port': 8890, 'path': 'camera'})!;
      expect(old.whep('192.168.234.234').toString(), 'http://192.168.234.234:8890/camera/whep');
    });
  });

  group('target', () {
    WhepTarget? target(
      VideoOffer offer,
      String camera, {
      bool isDefault = false,
      int protocol = 2,
    }) => offer.target(
      camera: camera,
      isDefault: isDefault,
      teleopHost: '192.168.1.5',
      teleopToken: 'teleop-pass',
      protocol: protocol,
    );

    test('sealed with own credentials: WebRTC with them, every camera with a path', () {
      final offer = VideoOffer.fromJson(bridge)!;
      expect(offer.allowedIn(2), isTrue);
      final left = target(offer, 'left')!;
      expect(left.endpoint.toString(), 'http://10.21.33.103:8889/video2/whep');
      expect(left.user, 'viewer');
      expect(left.token, 'v1de0');
      expect(target(offer, 'thermal'), isNull); // no path: JPEG frames
    });

    test('sealed without own credentials: no WebRTC', () {
      final offer = VideoOffer.fromJson({'port': 8890, 'path': 'camera', 'user': 'viewer'})!;
      expect(offer.allowedIn(2), isFalse);
      expect(target(offer, '', isDefault: true), isNull);
    });

    test('v1: the default camera with the teleop token, as before', () {
      final offer = VideoOffer.fromJson({'port': 8890, 'path': 'camera'})!;
      expect(offer.allowedIn(1), isTrue);
      final front = target(offer, 'front', isDefault: true, protocol: 1)!;
      expect(front.endpoint.toString(), 'http://192.168.1.5:8890/camera/whep');
      expect(front.user, 'teleop');
      expect(front.token, 'teleop-pass');
      expect(target(offer, 'rear', protocol: 1), isNull);
    });

    test('sealed and open: WebRTC without any credentials, every camera with a path', () {
      final offer = VideoOffer.fromJson(openBridge)!;
      expect(offer.allowedIn(2), isTrue);
      final rear = target(offer, 'rear')!;
      expect(rear.endpoint.toString(), 'http://10.21.33.103:8889/video0/whep');
      expect(rear.user, '');
      expect(rear.token, '');
      final front = target(offer, 'front', isDefault: true)!;
      expect(front.endpoint.toString(), 'http://10.21.33.103:8889/video4/whep');
      expect(front.user, '');
      expect(front.token, '');
      expect(target(offer, 'thermal'), isNull); // no path: JPEG frames
    });

    test('v1 and open: no credentials either, not the teleop token', () {
      final offer = VideoOffer.fromJson({'port': 8890, 'path': 'camera', 'auth': 'none'})!;
      expect(offer.allowedIn(1), isTrue);
      final front = target(offer, 'front', isDefault: true, protocol: 1)!;
      expect(front.endpoint.toString(), 'http://192.168.1.5:8890/camera/whep');
      expect(front.user, '');
      expect(front.token, '');
      expect(target(offer, 'rear', protocol: 1), isNull);
    });

    test('own credentials win over "auth": "none"', () {
      final offer = VideoOffer.fromJson({...bridge, 'auth': 'none'})!;
      expect(offer.open, isTrue);
      for (final protocol in [1, 2]) {
        final left = target(offer, 'left', protocol: protocol)!;
        expect(left.user, 'viewer', reason: 'v$protocol');
        expect(left.token, 'v1de0', reason: 'v$protocol');
      }
    });

    test('any other auth: the teleop token in v1, no WebRTC when sealed', () {
      final offer = VideoOffer.fromJson({'port': 8890, 'path': 'camera', 'auth': 'None'})!;
      final front = target(offer, 'front', isDefault: true, protocol: 1)!;
      expect(front.user, 'teleop');
      expect(front.token, 'teleop-pass');
      expect(target(offer, 'front', isDefault: true), isNull);
    });
  });
}
