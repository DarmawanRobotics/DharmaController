# Changelog

All notable changes to this app are written down here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the app uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- A red *STOP not confirmed* banner ("STOP NOT CONFIRMED - use the robot's hardware stop", in
  Indonesian "STOP BELUM TERKONFIRMASI - pakai stop darurat di robot") when the robot has not
  confirmed a STOP 300 ms after the press, or at once when nothing could be sent. A STOP counts as
  confirmed only when the robot says the stop is engaged or a state shows the e-stop; "running"
  alone is not enough. The banner adds the robot's words when it refused the stop, carries *Hold
  to release* while the link is up and the robot shows no e-stop, and shows with the warnings off
  too. It stays across a lost link and a reconnect to the same robot, and clears when the stop is
  confirmed, a state shows the e-stop, or the release is answered ok; a new STOP replaces it, and
  connecting to another robot ends it. While it shows, the regular e-stop banner does not (a state
  from before the press said nothing about it). In busy, refused and unreachable it shows above
  the blur of the link's card, where it can be read.
- Timing lines in the Android log, for the tests on the robot
  (`adb logcat -v epoch -s flutter | grep '\[timing\]'`; README "Timing log"):
  - per STOP, when it went out and when it settled:
    `[timing] estop press=… id=… src=… link=… to_send_us=…`, then
    `[timing] estop press=… running_ms=… engaged_ms=… state_ms=… e2_ms=- banner=… released=…`;
  - every 10 s while driving, the joystick's rate and gaps:
    `[timing] joy 10s sent=… hz=… gap_ms_p50=… gap_ms_p95=… gap_ms_max=…`;
  - per WebRTC attempt, the ICE gathering and the first frame:
    `[timing] video cam=… path=… ice_ms=… first_frame_ms=… jpeg=…` (`-` where the attempt
    failed before it; `jpeg=1` when JPEG frames were asked for during the attempt);
  - every 10 s while a G12's sticks are read, how fast Skydroid's SDK answers:
    `[timing] sdk 10s n=… p50_ms=… p95_ms=… p99_ms=… max_ms=… skipped=…` (`n` is 0 on an H16,
    which pushes its channels; a build without the SDK logs nothing).
- More gaits from the robot in the gait menu, each with its own glyph: `basic_gait` (Gait dasar,
  the vendor's regular walk: the walk on the flat with an R), `stairs_regular_gait` (Gait tangga
  reguler: the stairs with an R) and `high_obstacle_gait` (Gait rintangan tinggi: the front feet
  up on a tall block). The S10 offers them once a test shows it keeps obeying Dharma in them;
  until then it offers `flat_gait` and `stairs_gait` only, and the menu stays as it is.
- Any other robot command named like a gait (`*_gait`, `gait_*`) goes to the gait menu too, with a
  generic glyph (the walk on a row of dots) and its name as the label (`foo_gait` reads "Foo
  gait"), so a gait the robot adds later shows without an app update. It goes out like every
  robot command, a refusal shows the robot's own words, and it is locked while the robot's own
  charging program has the robot.

- A gait menu: the robot's gaits and speed gears are behind the rail's Gait button, apart from its
  actions, each with its own drawn glyph (flat, stairs, slope, rough ground, silent, crawl, the
  three speed gears); the one switched to last is lit, and the rail's button shows it. The actions
  drawer has no gaits any more. With a gait menu the rail keeps three basic actions (the fourth is
  in the drawer).
- The robot computer's memory in the info strip: `RAM 47%`, or `RAM 7.3/7.6 GB` when the robot
  sends only gigabytes (`state.health`: `ram`, `ram_used`, `ram_total`). The line turns to the
  caution colour when the CPU or the RAM reaches 90 % (or the hottest zone 80 °C, as before).
- Deleting a route on the routes page, when the robot offers `delete_route`: it asks first, sends
  `delete_route {"file": ...}`, and lists the routes again. The robot keeps the file in the site's
  `routes/.deleted/`; a refusal (the route is being recorded or driven, an unknown file) shows the
  robot's own words.
- Renaming a route on the routes page, when the robot offers `rename_route`
  (`{"file": ..., "to": ...}`): the name is typed in lowercase with `_` for a space, the rule
  (1-48 of a-z, 0-9, `_`, `-`) shows under it, and the route stays picked under its new file.
- Charging from the site's charging point, when the robot offers `dock_start`:
  - The routes page sets the charging point at the robot's place now (`mark_dock`), after asking
    to park the robot just in front of the dock, facing it.
  - The actions drawer's Charging menu sends Dock (`dock_start`), Undock (`dock_stop`) and Cancel
    (`dock_cancel`), each after a confirmation. The raw driver commands `dock` and `undock` move
    to an Advanced menu.
  - A banner shows `state.docking` while it is not idle: the state, whether the robot charges and
    the robot's own words, with Cancel on the way to the dock and Undock on it.
  - While the robot's own charging program has the robot (`program`, `undocking`, also after a
    raw `dock`), the sticks, AUTO / REMOTE, Berdiri, Duduk, the gaits and Ambil kendali are
    locked; the e-stop stays, and the banner warns that it aborts the charging program. After
    undocking: "Dorong stik atau tekan Berdiri untuk jalan".
- The routes page shows the robot's answers itself (a load, delete or rename that failed); before,
  they only showed on the drive screen under it.

- A big AUTO / REMOTE switch on the drive screen, from the robot's `state.mode`, sending
  `set_mode`; START, the H12's A key, M on a keyboard and the stick takeover still work. In REMOTE
  a chip over the picture says why the robot does not move as asked: "Terhalang" (Blocked) when
  its protective field reads `stop`, "Diperlambat" (Slowed) for `limited`, "Sensor" for `stale` or
  `blind`.
- Obstacle avoidance in REMOTE can be turned off and on from the drive screen, when the robot
  offers `remote_avoidance` (`{"on": false}` / `{"on": true}`). Turning it off asks first ("the
  robot does not stop for obstacles in Remote mode; the e-stop and the speed limits stay on").
  While it is off (`mode` remote with `field` off) a red banner says so, with a button to turn it
  on again. The bridge turns it on again when the session ends.
- The camera badge says how the picture comes: WebRTC; `WebRTC…` while it starts; JPEG for a
  camera without WebRTC or after WebRTC failed; `JPEG · WebRTC…` while the JPEG frames show and
  WebRTC connects (after a failure, or once an attempt has taken 2 s).
- The S10 driver's commands have their labels: `flat_gait` (Gait datar), `stairs_gait` (Gait
  tangga), `dock` (Dock bawaan), `undock` (Undock bawaan). The S10 rail shows Berdiri, Duduk,
  Ambil kendali and the gait menu; the motor stop and the charging are behind More, the robot's
  own dock and undock under Advanced.
- While a robot is connected the app holds an Android Wi-Fi lock (`WIFI_MODE_FULL_LOW_LATENCY`,
  else `WIFI_MODE_FULL_HIGH_PERF`), so Wi-Fi power save cannot hold a datagram back; the screen
  stays on as before. The app asks for the `WAKE_LOCK` permission for it.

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

- A vendor brand in the System settings, behind the admin PIN: the vendor's own name (trimmed, at
  most 24 characters; empty is Dharma) and logo. The logo is picked from the gallery through the
  Android photo picker, scaled down to 512 px, checked that it decodes, and kept in the app's
  support folder under a new name each time; the one before it is deleted, and so are the
  picker's own copies in the app's cache. "Kembali ke Dharma" (Back to Dharma) forgets both. A
  logo whose file is gone shows Dharma's. A pick that is cancelled, does not decode or is too
  large (over 2 MB or 4096 px) changes nothing and says why.
- The System settings show the language, the vendor brand, this handheld (the controller,
  detected or chosen, the device model, the Skydroid SDK and its state, the Wi-Fi address, the
  app version) and a reset.
- A reset of the display and controls in the System settings ("Atur ulang", Reset), after asking:
  the look, the panels, the camera and its rate, the lidar and its colours and trail, the main
  view, the dead-man key, the figures and warnings on screen, the speed level and the G12's stick
  channels and their reversal go back to their defaults, so a G12 has the 3/4/1 sticks again. The
  connection, the controller, the admin PIN, the handheld's name, the vendor brand, the language
  and the patrol settings stay.

### Changed

- The joystick goes out at most once per 10 ms. A change within 10 ms of the last joystick goes
  when the 10 ms end, with the sticks as they are then, so it is late by less than 10 ms and never
  lost; a zero goes at once. A gamepad no longer pushes hundreds of joysticks a second to the
  robot.
- The JPEG camera frames are only a fallback for WebRTC. They are asked for a camera without
  WebRTC (no valid `welcome.video`, or no path for the camera), after a WebRTC attempt failed or
  its picture stalled until a frame plays again (also while the next attempt connects), and once
  an attempt has gone 2 s without a first frame. They no longer come while WebRTC starts: each
  start costs the robot's encoder about 20 s of half a core, and each frame costs the bridge its
  sealing. The session open asks for none either: the stream selection right after the welcome
  asks for them where needed, and goes again every 2 s while the frames it asked for stay away
  (the robot confirms no selection, and a lost one left a JPEG camera black). Switching the
  camera sends one stream selection, with the streams the new camera needs.
- The WebRTC video has no playout delay: each frame shows as soon as it is decoded
  (`zeroPlayoutDelay`, the field trial `WebRTC-ForcePlayoutDelay/min_ms:0,max_ms:0/`).
  `flutter_webrtc` is now `^1.7.0`, and `fake_async` a dev dependency for the timing tests.
- A robot command named like a gait that the app does not know no longer shows among the other
  actions (the rail, the drawer, "Other"): it is in the gait menu.
- Driving feel: the sticks have an expo curve (fine control near the centre, full speed at the
  end), and while the turn stick dominates a forward or sideways push below 15 % is dropped, so a
  turn in place stays a pure rotation (the robot checks a pure rotation much tighter). The speed
  level starts at 2 (60 %) instead of 1 (30 %).
- The protective field's words: `limited` reads "Diperlambat" (with the share kept when the robot
  sends `speed_scale`), only `stop` reads "Terhalang"; `stale` and `blind` read "Sensor".
- `delete_route`, `rename_route`, `robot_command` and `remote_avoidance` count as the bridge's own
  commands: a robot that sends no `robot_commands` never shows them as robot actions.
- Driving is faster: a stick reading goes out from the stick's own event, at once (no timer and
  no 25 ms gate in between), and every 20 ms (50 Hz, was 20 Hz) while driving; the drive screen
  reads the sticks every 20 ms (was 30 ms) and the H12's SDK is asked every 20 ms (was 50 ms).
  After the robot answers `set_mode remote` the joystick goes out at once, not with the next
  state. The UDP datagrams are marked DSCP EF (the Wi-Fi voice queue).
- An emergency stop goes out first, before the buzz and the toast (one buzz per press, after the
  send), ahead of any other command waiting for an answer. While the robot has not answered, it
  goes again with a zero joystick at +5 and +10 ms, then on every 20 ms tick until the robot runs
  it (was every 250 ms): five sends in the first 50 ms, whatever the tick's phase. A STOP drops
  an `estop_release` the robot has not answered yet: it is not sent again after the STOP, where it
  could have released the stop just made, and its late answer ends nothing.
- A robot driver command goes out as `robot_command {"name": ...}` when the robot offers
  `robot_command`, else by its bare name as before.
- `dock` and `undock` ask first (they take the robot out of navigation mode) and are never on the
  rail: they are behind More.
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
- The start screen header, the About page and the app's title (the task switcher) wear the
  vendor's brand: `EZRA` and `Ezra Controller` for the vendor Ezra, its logo beside the name.
  The Android launcher label stays "Dharma Controller", fixed in the manifest when the app is
  built. New dependencies: `image_picker` (with `image_picker_android`, for the photo picker) and
  `path_provider`.

### Fixed

- The link's timing runs on a steady clock (the wall time once, then a stopwatch): setting the
  handheld's clock, by network time or by hand, stalled the STOP resends, the joystick's
  keepalive, the ping, the command timeouts and the lost check until the clock caught up. The
  test message still carries the wall clock.
- After a switch to another robot, a camera picked on the robot before, which the new one does
  not have, is replaced by the new robot's first camera: its WebRTC was never tried, and it was
  asked for JPEG frames of a camera it does not have.
- The G12's stick poller times a request without an answer on the monotonic clock: when the wall
  clock was set back while a request was stuck, the next request waited for the SDK's own 2 s
  timeout instead of 400 ms.
- While the robot's own charging program has the robot (`program` or `undocking`), Start and
  Resume on the bottom bar are off and refused (they sent `set_mode auto` and `nav_start`), also
  when the lock begins while the hand-over to AUTO is answered. Every robot action but the motor
  stop and the robot's own dock, undock and charge commands is off too: other robots' take-control,
  stand and balance actions went out. A move confirmed after the lock began stays home.
- A thumb held on a touch stick through the charging lock does not drive when the lock ends; the
  stick lives again once the thumb lifts.
- The docking banner's warning wraps on a small screen, and says what holds: the robot cannot be
  moved, STOP aborts its charging program (Undock and Cancel still go, so "only STOP works" was
  wrong). The drawer's Dock is off while a docking already runs.
- A renamed route is titled by its new name, its day under it: Dharma lists every route with the
  time its file was made, so a renamed one kept showing its date. A route Dharma recorded
  (`2026-10-15_09-30-12`) starts the rename dialog empty, as the dummy's do. A name starts with a
  letter or a digit, as Dharma's rule asks, and a pasted name ending in `.csv` drops it and fits
  the 48 letters.
- The joystick repeats at 50 Hz and an unanswered STOP goes out every 20 ms, as meant: half a tick
  early now counts as on time (the timer fires a little late, so they went every other tick, about
  30 Hz).
- The bottom bar keeps AUTO / REMOTE and Settings in view; only the tools between them scroll (on
  the Retroid the switch pushed Settings out).
- Why the robot does not move (Terhalang, Diperlambat, Sensor) shows over the picture in REMOTE,
  so the bar's buttons no longer jump when the protective field changes.
- The camera badge (WebRTC / JPEG) sits above the bottom bar, not under it.
- A STOP is no longer dropped when the robot does not answer it in time. Only an answer of the
  robot (or its report of the stop) settles the STOP; until then the sticks send nothing but zero,
  and the STOP goes out again: when the telemetry comes back, not only when a new session starts,
  and every command timeout while the link is connected.
- A stick still pushed when the STOP is released no longer drives the robot at once at the held
  speed: after a STOP the sticks send zero until they rest once.
- Leaving the drive screen zeroes the velocity the client repeats while driving in REMOTE, whatever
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
