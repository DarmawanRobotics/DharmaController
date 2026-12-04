<div align="center">

<img src="assets/images/logo.png" width="112" alt="Pashupati Controller logo">

# Pashupati Controller

**One handheld app for the small patrol robots (Genisom L1W EDU, Unitree Go2 EDU, DEEP Robotics
Lite3 and Lynx S10): drive them, watch through their camera, teach routes and run their AI
inspection, from a Skydroid G12, a Retroid Pocket or any Android phone in landscape.**

[![CI](https://github.com/DarmawanRobotics/PashupatiController/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/DarmawanRobotics/PashupatiController/actions/workflows/ci.yml)
![Version](https://img.shields.io/badge/version-3.0.0-4FD1C5)
![Flutter](https://img.shields.io/badge/Flutter-3.35%2B-02569B?logo=flutter&logoColor=white)
![Android](https://img.shields.io/badge/Android-11%2B-3DDC84?logo=android&logoColor=white)
![Robot](https://img.shields.io/badge/robot-ROS%202%20Humble-22314E?logo=ros&logoColor=white)
![Video](https://img.shields.io/badge/video-WebRTC-333333?logo=webrtc&logoColor=white)
![Languages](https://img.shields.io/badge/UI-Indonesia%20%7C%20English-FF9F43)
[![License](https://img.shields.io/badge/license-Apache%202.0-blue)](LICENSE)

[Robots and handhelds](#robots-and-handhelds) · [Features](#features) · [Install](#install) ·
[Robot side](#robot-side) · [Controls](#controls) · [Dummy robot](#dummy-robot) · [Develop](#develop)

</div>

---

The app talks the UDP teleop protocol v1 straight to the robot's `teleop_udp_node`
([PROTOCOL.md](https://github.com/DarmawanRobotics/Pashupati/blob/dev/src/robot_bridge/PROTOCOL.md)),
and takes the video over WebRTC. There is no ROS on the handheld.

## Robots and handhelds

One app, one token, one receiver on every robot (`teleop_udp_node`). Each robot's address is
built in, so nothing has to be typed: the handheld drives the robot whose network its Wi-Fi is
on, and connects by itself as soon as it starts (of two robots on one network, the one that
answers). To drive another robot or use another controller, tap the version three times and set
them in the admin settings.

| Robot | Default address | Usual handheld |
|---|---|---|
| Genisom L1W EDU | `192.168.234.234` | any |
| Unitree Go2 EDU | `192.168.123.18` | any |
| DEEP Robotics Lite3 | `192.168.1.103` | Retroid Pocket |
| DEEP Robotics Lynx S10 | `192.168.1.110` | Skydroid G12 |

Each robot is defined in **`assets/robots.json`**: its default address, the controller usually
paired with it, its cameras (the Lynx S10 front, rear, left, right, a 360
view; the others a camera and a RealSense depth camera) and its actions: four `basic` ones on the right rail, the rest in groups behind **More**
(gait, posture, tricks, system), as Unitree's app does. Edit the file and rebuild; a test checks
it.

The Lynx S10 also has a **PTZ camera**: one picture with its visible view on the left and its
thermal view on the right (the robot streams them side by side as camera `ptz`). It moves
without leaving the sticks: on a **Retroid** the D-pad pans and tilts and L2 / R2 zoom; on a
**phone** drag the picture to pan and tilt and pinch it to zoom; anywhere **JOY PTZ** (also the
gamepad's Y) hands the sticks to it (left: pan and tilt, right: zoom) and holds the robot still
until it is off. Its pan, tilt and zoom read in the line of figures. While a route is recorded,
**PTZ pose** takes the camera's pose into it at the robot's place. On the wire:
`{"t": "ptz", "pan", "tilt", "zoom"}` (-1..1, while moving, zeros to stop), `ptz_home`,
`ptz_add_pose`, and `state.ptz` (pan, tilt in degrees, zoom, poses taken).

Every other camera zooms by hand: pinch its picture (up to 6×), drag to look around,
double tap for the whole picture again. Change an address on one handheld in the admin settings (tap the version three times). A robot that answers discovery with its model (`"robot": "lite3"` in the
beacon) lights up its card wherever it is. The big robots (X30 with a G16, M20 with a G20) keep
their own app.

The handheld is found by itself from Android's model name: a **Skydroid G12** drives with its own
sticks (Skydroid's SDK, `tool/skydroid_sdk.sh`), a **Retroid Pocket** with its gamepad, any
other **phone or tablet** with touch sticks (or a Bluetooth pad). The admin settings pick one by
hand.

The token is the same for every robot. Build it in so nobody types it:

```bash
flutter build apk --release --dart-define=TELEOP_TOKEN=<secret>
```

or enter it once in the admin settings. Put the robot pictures in `assets/images/robots/`
(`l1w.png`, `go2.png`, `lite3.png`, `s10.png`); without one a plain drawn robot shows.

## Features

**Drive**
- Physical sticks only: left stick drives and strafes, right stick turns. The touch screen is
  left free for the map.
- AUTO / REMOTE switch, three speed levels, the robot's own actions (stand up, sit down, gaits,
  ...) as icons. Anything that makes the robot move on its own asks first.
- **STOP** is the software e-stop. It is released only by holding the button for a second.

**See**
- Two views, camera and map: one big and one small, swapped with a tap.
- Camera as H.264 over WebRTC, about 0.1 s behind live. When WebRTC is unavailable or fails, the
  app falls back to JPEG frames over the teleop link.
- AprilTags and detected people are boxed on the video as the robot sees them.
- The map shows the route with its waypoints and stop points, the robot's trail, the lidar and
  the robot. Pinch to zoom, drag to move, twist to rotate, or let the map turn with the robot.

**Patrol**
- Record a route, mark stop points, record AprilTags, localize, pick a route, then start, pause,
  resume or end the patrol, all from icons on the main screen.
- The robot can join a route from beside it, and a route loaded again starts over.

**AI inspection** (Inspection page)
- Turn the VLM inspection on or off, and choose the model running on the robot through Ollama.
- Three paces. *Continuous* inspects frames back to back. *Interval* takes a frame every 0.1 s
  to 5 min into a queue that is processed first in, first out. *Stop points only* inspects when
  the robot stops on its route.
- Own finding types: add a type with a description of what the AI should look for, and choose
  whether it is reported to NETRA or only shown on the handheld. Types can also be edited or
  removed.
- The last result is shown on the main screen, e.g. **Clean · 3 s ago** or **Trash · 12 s ago**.
  The queue length is shown there too. A haptic toast pops up on every finding.
- Person detection on or off, with the people count. Patrol speed is set with a slider.

**Monitor**
- Battery, link quality, protective field, health and the localization source (identity, tag or
  pose).
- The robot's CPU, GPU and RAM use and its temperature, at a glance, for development.
- The robot's own internet (a ping through its modem, every 5 s): **Internet 38 ms**, yellow
  when pings get lost or slow, **Internet offline** in red. Needs Pashupati with `state.net`.
- Trip meter under the glance panel: distance and moving time, speed now, average and top speed
  since the last reset. The robot counts (also with no handheld connected) and keeps it across
  restarts; hold the panel to reset it to zero. Needs Pashupati with `odometry/trip`.

**Map and lidar**
- Lidar points coloured by height or by distance (or plain), sized with the zoom; the last scans
  fade out behind the newest. Range rings, a view cone, the point count and scan rate.
- Drawn from flat reused buffers, one batch per colour: smooth at 10 Hz scans of thousands of
  points. The sticks go out the moment they move (up to 40 Hz), a stop at once.

**Everything else**
- Finds robots on the LAN by itself, and connects with a token.
- Indonesian and English.

## Install

**From a release (no Flutter needed).** Open
[Releases](https://github.com/DarmawanRobotics/PashupatiController/releases/latest), download
`pashupati-controller-<version>.apk` on the handheld and open it (allow installing from the
browser or file manager once), or from a computer:

```bash
adb install -r pashupati-controller-3.0.0.apk     # -r: update in place, settings kept
```

Releases are signed with one release key, so a newer release installs over an older one.

**From CI.** Every push to `main` also builds a release APK.

1. Open [Actions](https://github.com/DarmawanRobotics/PashupatiController/actions/workflows/ci.yml)
   and pick the latest green run.
2. Download the `pashupati-controller-apk` artifact.
3. Unzip it and install the APK:

```bash
adb uninstall com.darmawanrobotics.flutter_teleop   # only when switching from a locally built APK
adb install app-release.apk
```

**From source.** You need Flutter 3.35 or newer, and the handheld on USB showing in `adb devices`.

```bash
git clone git@github.com:DarmawanRobotics/PashupatiController.git && cd PashupatiController
flutter pub get
flutter build apk --release
adb install -r build/app/outputs/flutter-apk/app-release.apk     # or: flutter run --release
```

APKs built locally are signed with your debug key, releases and CI ones with the release key.
Android only updates an app in place with the same key, so when you switch between the two,
uninstall first. Uninstalling clears the app's settings.

**First connection.** Join the robot's Wi-Fi; the app picks that robot and connects by itself.
Unless the token is built in, tap the version three times, enter the admin PIN (1234 unless
changed there or built in with `--dart-define=ADMIN_PIN=...`) and enter the token once (the same
for every robot); the robots' addresses can be changed there too.

## Robot side

The token and the action icons come from the robot's `/etc/pashupati/site.yaml`:

```yaml
teleop_udp_node:
  ros__parameters:
    token: "<secret>"           # the same in the app
    robot_commands: [stand_up, sit_down, balance_stand_mode, move_mode, slow_speed, normal_speed,
                     fast_speed, emergency_stop]
```

What the app can do depends on what the robot runs, set in `/etc/pashupati/pashupati.env`:

| Feature | On the robot | In the app |
|---|---|---|
| WebRTC video | `WEBRTC=true`, `script/setup.sh install webrtc` (MediaMTX) | smooth video; JPEG without it |
| AI inspection | `INSPECTION=true`, `script/setup.sh install ollama` | Inspection page, results on the main screen |
| Person detection | `PEOPLE=true`, `script/setup.sh install people_model` | people count and boxes on the video |
| Fleet | `CC_URL`, `CC_TOKEN`, `ROBOT_ID` | findings and telemetry reach NETRA |

A robot running an older stack simply offers fewer commands, and the app hides or explains the
features it lacks.

## Controls

| | Gamepad | Touch |
|---|---|---|
| Drive and strafe | left stick | |
| Turn | right stick | |
| STOP (software e-stop) | B, on every page | red button |
| AUTO / REMOTE | Start | switch on top |
| Swap camera and map | Select | tap the small view |
| Speed level (30 / 60 / 100 % of the robot's limits) | D-pad up / down | Settings, Speed |
| Robot actions | L1 + A stand up, L1 + Y sit down | icons under STOP |
| Map | | pinch, drag, twist; double tap follows the robot |

There is no AUTO / REMOTE button: **Start** (or Resume) hands the robot to AUTO and its
navigation, and the sticks take it over (REMOTE) as soon as they move while it stands or a
patrol is paused; during a patrol they say to pause first. The gamepad's Start still switches.
The robot only takes the joystick in REMOTE; in AUTO, navigation drives. After a STOP, nothing
but zero reaches the robot until *Hold to release* is held for a second.

**Routes.** The Routes page lists the routes newest first by the day and time they were
recorded, with their length, stop points and how long a patrol takes, and draws the picked one
(start, direction, stop points) before it is loaded. The robot describes them in `list_routes`
(objects `{file, points: [[x, y, dwell], ...], created}`) or, per route, in `route_info {file}`;
a robot that lists only the file names still works, without the preview.

**Teach and patrol.**
1. Switch to REMOTE and tap Record.
2. Drive the route. Tap Point wherever the robot should stop and inspect.
3. Tap Finish.
4. Open Routes, pick the route, switch to AUTO and tap Start.

**Settings** (gear) apply at once: speed level, R1 to drive, video, lidar on the map, robot load
on screen, language, and how long the robot inspects at a stop point. A gamepad test is there
too.

## Dummy robot

A pretend robot for trying every screen without one (`tool/dummy_robot/dummy_robot.py`, Python
with numpy and Pillow): a hall with pillars, shelves and crates, a 5-layer lidar, a camera view,
a patrol loop with stop points, battery, inspection, people and the trip meter. It drives in
REMOTE, records routes and patrols in AUTO.

```bash
tool/dummy_robot/run.sh --robot lite3     # or l1w, go2, s10; --token to require one
```

`run.sh` makes its own `.venv` the first time. Put the computer and the handheld on the same
network, a phone's hotspot is fine: off the robots' networks the app probes every address of its
network, finds the dummy (it names the model it plays) and connects by itself. On an Android
emulator set the robot's address to `10.0.2.2` in the admin settings. On the computer itself
(`flutter run -d macos`, needs Xcode) the app probes `127.0.0.1`; a keyboard drives there:
W A S D, Q E or the arrows, Space STOP, M mode, V views, 1 2 3 speed.

Its cameras and actions come from `assets/robots.json`, as the app's do: `--robot s10` streams
the front, rear, left, right and 360 views.

`flutter test --dart-define=DUMMY=true test/dummy_live_test.dart` drives the app against a
running dummy (`--dart-define=DUMMY_PORT=9871` for one on another port) and saves screenshots in
`build/screenshots`.

## Develop

```
lib/
├── protocol/   messages.dart (JSON of the teleop protocol), streams.dart (camera / lidar / route)
├── net/        teleop_client.dart (session, commands, joystick), discovery.dart,
│               webrtc_video.dart + whep.dart (camera over WebRTC), robot_finder.dart
├── input/      gamepad_input.dart (gamepads, normalized)
├── widgets/    industrial (bars, tiles, switches), camera (tags, people, badges), map, ptz_pad,
│               robot_art, pin_pad, hud
├── screens/    connect, drive (home), patrol (inspection), routes, settings
├── robot_actions.dart   icons and labels of known robot commands
└── l10n.dart            Indonesian and English text
```

```bash
flutter analyze
flutter test                  # protocol, widgets and pages at Retroid Pocket size
```

CI runs on every push. It analyzes the code, runs the tests and turns failures into annotations,
reports formatting, and builds the release APK. When a dependency changes, commit the
`pubspec.lock` that `flutter pub get` writes.

### Releases

Bump `version` in `pubspec.yaml` (the name and the `+` build number), merge it to `main`, then tag
that commit with the same version:

```bash
git tag v3.0.0 && git push origin v3.0.0
```

The `release` workflow tests, builds and publishes `pashupati-controller-3.0.0.apk` (and its
SHA-256) as the GitHub Release `v3.0.0`. A tag that differs from `pubspec.yaml` fails the run.

The release key lives in four repository secrets (Settings → Secrets and variables → Actions):
`ANDROID_KEYSTORE_BASE64` (the keystore, `base64 -w0 release.jks`), `ANDROID_KEYSTORE_PASSWORD`,
`ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD`. Without them the APK is signed with a debug key
that changes every run. Keep the keystore file and its passwords outside the repository: losing
them means every handheld has to uninstall the app once to take a new key.

Barlow Semi Condensed is under the SIL Open Font License (`assets/fonts/OFL.txt`). The app is
released under the [Apache License 2.0](LICENSE).
