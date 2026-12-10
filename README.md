<div align="center">

<img src="assets/images/logo.png" width="104" alt="Dharma Controller logo">

# Dharma Controller

**One handheld app for every small patrol robot.**<br>
Drive it, see through its cameras, teach it a route and let it patrol.

[![CI](https://github.com/DarmawanRobotics/DharmaController/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/DarmawanRobotics/DharmaController/actions/workflows/ci.yml)
![Version](https://img.shields.io/badge/version-3.0.0-4FD1C5)
![Flutter](https://img.shields.io/badge/Flutter-3.47%2B-02569B?logo=flutter&logoColor=white)
![Android](https://img.shields.io/badge/Android-11%2B-3DDC84?logo=android&logoColor=white)
![Video](https://img.shields.io/badge/video-WebRTC-333333?logo=webrtc&logoColor=white)
![Languages](https://img.shields.io/badge/UI-Indonesia%20%7C%20English-FF9F43)
[![License](https://img.shields.io/badge/license-Apache%202.0-blue)](LICENSE)

<img src="../../blob/screenshots/03_main_patrol.png?raw=true" width="820" alt="The driving screen during a patrol">

<img src="../../blob/screenshots/01_start.png?raw=true" width="270" alt="Start screen">
<img src="../../blob/screenshots/06_routes.png?raw=true" width="270" alt="Routes">
<img src="../../blob/screenshots/07_inspection.png?raw=true" width="270" alt="AI inspection">

</div>

## What it does

- **Drive.** Left stick drives and strafes, right stick turns, with an expo curve for fine
  control. Three speed levels, the robot's own actions (stand up, sit down) one tap away, and its
  gaits in a menu of their own, a gait the robot adds later included.
- **Charge.** On a robot with Dharma's docking: set the site's charging point, then Dock, Undock
  or Cancel from the drive screen. While the robot's own charging program runs the robot cannot
  be moved from the handheld; STOP aborts that program, and Undock still goes out.
- **Stop.** A software e-stop on every page. It is released only by holding a button. A STOP
  the robot has not confirmed within 0.3 s turns into a red warning to use the robot's own stop.
- **See.** Live camera over WebRTC, about 0.1 s behind, with AprilTags and people boxed on
  the picture. Pan, tilt and zoom on robots with a PTZ camera.
- **Map.** Lidar, the route, the robot and its trail. Pinch, drag and twist. On a robot that
  offers them: the map it builds as it goes, and its protective field (what slows or stops it),
  each switched on or off in Settings > Tampilan > Lapisan peta. Settings > Field sizes the protective field, saved on
  the robot permanently.
- **Features.** On a robot that offers them, Settings > Fitur switches its safety features
  (back up before turning, back away in an emergency, side camera detection) and the map shows
  what the side cameras see.
- **Tags.** Record a site's AprilTags from the sites page: name, ID and size, then Rekam with
  the robot's front camera on the tag; the map shows where each one is.
- **Patrol.** Record a route, mark stop points, then start, pause and resume the patrol. On a
  robot with Dharma's docking, "Start & end at the dock" lets the robot leave its dock, run the
  route and dock again by itself; End stops it wherever it is. On a robot with NeuPAN, the patrol
  settings choose who drives the routes, Standard or NeuPAN (which steers around obstacles on the
  LiDAR), and the map shows NeuPAN's plan ahead of the robot. While the robot steps aside to pass
  an obstacle, a chip says how far ("Geser 0.45 m kanan") and the map dashes the lane it takes.
- **Inspect.** The robot's AI looks at what it sees and reports findings; you choose what
  it looks for.
- **Monitor.** Battery, link, localization, the robot's internet, CPU, GPU and temperature.
- **Outdoors.** A light look for daylight and a dark one for the night.
- **Sealed link.** With a key on both sides, everything said to the robot is encrypted.

The app finds the robot on the Wi-Fi and connects by itself. In Indonesian and English.

**Your own brand.** Under Settings > System, behind the admin PIN, a vendor can put its own name
and logo on the app: the start screen's header shows the logo and the name in capitals, and the
About page and the app's title say `<name> Controller`. The logo comes from the gallery and stays
on the handheld; *Back to Dharma* undoes both. The Android launcher label stays Dharma Controller.

## Robots and handhelds

| Robot | Default address | Usual handheld |
|---|---|---|
| Genisom L1W EDU | `192.168.234.234` | any |
| Unitree Go2 EDU | `192.168.123.18` | any |
| DEEP Robotics Lite3 | `192.168.1.103` | Retroid Pocket |
| DEEP Robotics Lynx S10 | `192.168.1.110` | Skydroid G12 |

The app knows which handheld it runs on and picks the sticks to match:

| Handheld | Drives with |
|---|---|
| Skydroid G12 | its own sticks and keys |
| Retroid Pocket | its gamepad |
| Phone or tablet | touch sticks on the screen, or a Bluetooth gamepad |

Each robot (address, cameras, actions) is one entry in
[`assets/robots.json`](assets/robots.json).

## Install

Download the APK of the latest release from
[Releases](https://github.com/DarmawanRobotics/DharmaController/releases/latest) and open it
on the handheld, or install it from a computer. Releases from 3.0.0 on publish
`dharma-controller-<version>.apk`; the 2.x releases are named `pashupati-controller-<version>.apk`.
Either updates the other in place only when both carry the same application ID and are signed
with the same release key. A release built without the release key (the workflow then warns
"No release key") is signed with a debug key: uninstall the installed app before you install it.

```bash
adb install -r dharma-controller-<version>.apk
```

Then join the robot's Wi-Fi and open the app. To enter the token, the encryption key or an
address, tap the
version on the start screen three times (admin PIN `1234` unless changed).

## Controls

| | Gamepad | Skydroid G12 | Touch |
|---|---|---|---|
| Drive and strafe | left stick | left stick | left stick |
| Turn | right stick | right stick | right stick |
| STOP | B | B | red button |
| AUTO / REMOTE | Start | A | follows Start and the sticks |
| Speed level | D-pad up / down | C / D, switch E | Settings |
| Swap camera and map | Select | | tap the small view |
| Stand up / sit down | L1 + A / L1 + Y | | action icons |

**Start** hands the robot to AUTO. Moving the sticks takes it back (REMOTE) while it stands or
a patrol is paused. After a STOP nothing but zero reaches the robot until *Hold to release* is
held for a second. A STOP goes out the moment it is pressed, before the buzz, and while the robot
has not answered it goes again 5 and 10 ms later, then every 20 ms. It counts only once the robot
says the stop is engaged (or its state shows it): 0.3 s without that, a red banner says *STOP not
confirmed* and to use the robot's hardware stop. A STOP not settled is sent again when the link
comes back, and every 8 seconds while the link is up.
After the release a stick still pushed does not drive: it has to rest once first.

## Try it without a robot

A pretend robot with a hall to drive in, a lidar, a camera, routes, sites (mall_a, mall_b and
office_tower, to use, map, rename and delete) and inspection:

```bash
tool/dummy_robot/run.sh --robot l1w     # or go2, lite3, s10
```

Put the computer and the handheld on the same Wi-Fi. The app finds the dummy and connects.
With `--key <64 hex digits>` the dummy speaks the encrypted protocol; set the same key in the
app's admin settings.

## Build

Flutter 3.47 or newer, the handheld on USB.

```bash
flutter pub get
tool/skydroid_sdk.sh fetch          # only for a Skydroid G12: its sticks need Skydroid's SDK
flutter build apk --release
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

Build the token in so nobody has to type it, and the encryption key the same way:

```bash
flutter build apk --release --dart-define=TELEOP_TOKEN=<secret> \
  --dart-define=TELEOP_KEY=<64 hex digits>
```

A local build is signed with your debug key and a release with the release key. Android only
updates an app signed with the same key, so uninstall once when you switch between the two.

```bash
flutter analyze
flutter test
```

```
lib/
├── app/        the app, its settings and what the screens share
├── theme/      colours (a light and a dark set), text styles, the Material theme
├── l10n/       the texts, Indonesian and English
├── robots/     the robot models, their actions and the handhelds
├── protocol/   the teleop protocol: messages and streams; v2/ is the encrypted one
├── net/        the session with the robot (v1 and v2), discovery, video over WebRTC
├── input/      gamepad, Skydroid G12 and touch sticks
├── widgets/    what several screens use: camera, map, touch sticks, buttons
└── screens/    connect, drive, routes, patrol, settings: each with its own widgets/
```

The app speaks the teleop protocol over UDP. With a key it speaks
[protocol v2](docs/protocol-v2.md): JSON messages in sealed datagrams, after a handshake only a
holder of the key gets through. The robot side of the Dharma stack is
[`dharma_bridge`](https://github.com/DarmawanRobotics/dharma_bridge), which speaks v2 only and
needs the key and the password. Without a key (an empty key) the app speaks v1, plain JSON with
the token in every message, which only older robots with `teleop_udp_node` understand.

### Timing log

For the tests on the robot the app logs how fast it is:

```bash
adb logcat -v epoch -s flutter | grep '\[timing\]'
```

- `estop`: two lines per STOP. The first when it went out (`to_send_us`, from the press to the
  socket); the second when it settled: when the robot ran it, said it engaged and showed it in its
  state (ms from the press), and whether the *STOP not confirmed* banner showed.
- `joy`: every 10 s while driving, how many joysticks went out, their rate and their gaps.
- `video`: per WebRTC attempt, the ICE gathering and the first frame (ms), and whether JPEG frames
  were asked for meanwhile.
- `sdk`: every 10 s while a G12's sticks are read, how fast Skydroid's SDK answered and how many
  20 ms turns it missed.

The times are the handheld's own: never compare them with the robot's clock.

### Release

Bump `version` in `pubspec.yaml`, merge to `main`, then tag that commit:

```bash
git tag v3.0.0 && git push origin v3.0.0
```

The `release` workflow tests, builds and publishes the signed APK. A tag that differs from
`pubspec.yaml` fails the run.

## License

[Apache License 2.0](LICENSE). Barlow Semi Condensed is under the SIL Open Font License
(`assets/fonts/OFL.txt`).
