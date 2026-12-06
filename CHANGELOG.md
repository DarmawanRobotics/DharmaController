# Changelog

All notable changes to this app are written down here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the app uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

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

### Fixed

- A STOP is no longer dropped when the robot does not answer it in time. Only an answer of the
  robot (or its report of the stop) settles the STOP; until then the sticks send nothing but zero,
  and the STOP goes out again: when the telemetry comes back, not only when a new session starts,
  and every command timeout while the link is connected.
