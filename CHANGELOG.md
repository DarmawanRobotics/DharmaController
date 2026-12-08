# Changelog

All notable changes to this app are written down here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the app uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- WebRTC video in a sealed (protocol v2) session, when the robot names video credentials of its
  own in `welcome.video` (`user`, `token`): the WHEP request authenticates with them, never with
  the teleop password. Without them a sealed session keeps the camera as JPEG frames, unless the
  robot says its MediaMTX needs no credentials.
- `"auth": "none"` in `welcome.video`: the robot's MediaMTX lets anyone on its network read the
  video. The WHEP request then carries no credentials at all (no `Authorization` header), in v1
  as well, and a sealed session plays WebRTC with it. Video credentials of the robot's own win
  over it; any other `auth` value is ignored.
- `welcome.video` may name the MediaMTX `host` and a path per camera (`paths`): every camera with
  a path plays over WebRTC, and switching the camera switches the WHEP endpoint. A camera without
  a path comes as JPEG frames. An invalid host or path is ignored; the offer stays. Robots that
  send neither work as before.

### Changed

- The app is now called Dharma Controller: the Android launcher label, the window title, the
  About page and the start screen header (`DHARMA`) say so, and the repository is
  `DarmawanRobotics/DharmaController`. The Android application ID stays
  `com.darmawanrobotics.flutter_teleop`, so an installed app updates in place, and the protocol
  v2 prologue stays `pashupati-teleop-v2`.
- Releases publish `dharma-controller-<version>.apk` with its `.sha256` under the title
  `Dharma Controller <version>`, and the CI artifact is `dharma-controller-apk`.
- The hints for a missing inspection, missing person detection and an unsupported patrol speed
  no longer name Pashupati or `pashupati.env`: they point at the robot configuration and the
  robot software, because they show for every robot.
- The names left from the rename now say Dharma: the stack's own commands are `stackCommands`
  (`STACK_COMMANDS` in the pretend robot, which reports the version `dharma 3.0 (dummy)`), the
  unused `note` fields are gone from `assets/robots.json`, and the screenshots for the user manual
  point at the Dharma repository with neutral route paths. The protocol v2 prologue stays
  `pashupati-teleop-v2`.

### Fixed

- A STOP is no longer dropped when the robot does not answer it in time. Only an answer of the
  robot (or its report of the stop) settles the STOP; until then the sticks send nothing but zero,
  and the STOP goes out again: when the telemetry comes back, not only when a new session starts,
  and every command timeout while the link is connected.
- A stick still pushed when the STOP is released no longer drives the robot at once at the held
  speed: after a STOP the sticks send zero until they rest once.
- Leaving the drive screen zeroes the velocity the client repeats at 20 Hz in REMOTE, whatever
  way the screen goes, not only through the exit that disconnects.

## [2.7.0] - 2026-11-14

### Added

- The robot's trip meter on the drive screen; holding it resets it.

## [2.6.1] - 2026-11-14

### Added

- A version tag publishes a signed APK as a GitHub Release.

### Changed

- Android Gradle Plugin 9.1.1, the minimum of the current Flutter stable.

[Unreleased]: https://github.com/DarmawanRobotics/DharmaController/compare/v2.7.0...HEAD
[2.7.0]: https://github.com/DarmawanRobotics/DharmaController/releases/tag/v2.7.0
[2.6.1]: https://github.com/DarmawanRobotics/DharmaController/releases/tag/v2.6.1
