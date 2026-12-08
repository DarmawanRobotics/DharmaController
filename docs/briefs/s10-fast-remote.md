# Brief: DharmaController build 37 for the S10 (app side)

This build has four goals:
- remove the app's last own waits from the remote;
- make a STOP impossible to lose without the operator knowing;
- play the video without a playout delay;
- verify the work PR #6 already holds: the 50 Hz tick fix (A1) and the S10 tasks B6-B10. Do not redo them.

You implement the app. The robot side (Dharma bridge, mux, S10 driver, robot OS) is built separately against the same contracts (section 8).

**Who this is for.** The Claude on the owner's Mac.
- You have the repository, Flutter, and adb when the owner plugs in the G12.
- You cannot reach the robot, ROS or the robot computer. The owner runs the robot tests in section 9.2.
- Talk to the owner in casual Indonesian. Code, comments, commits, PRs and docs are in English.
- For GitHub, use the `gh` CLI. Do not use the Chrome extension.

**What this brief fixes, and what it leaves to you.** It fixes:
- what goes on the wire;
- when it goes;
- what comes back;
- how each result is checked.

How you structure the Dart code is up to you, within the rules of section 6.

**Where each number comes from**

| Tag | Source |
|---|---|
| [L] | Header-only tcpdump at the robot's network card, plus a passive ROS probe. Taken 2026-12-08 over 10.01 s, with app build 33 on the G12 and the sticks centred. |
| [D3] | UDP echo marked DSCP EF, from a PC on the same access point, n=200. |
| [Me] | Checks on the robot: ffprobe, the router test, `ip route`, and `date +%s` on the robot and on the PC. |
| [G] | GitHub on 2026-12-08: `gh pr view 6` and `gh api repos/DarmawanRobotics/DharmaController/commits/<sha>`. |
| [C] | Read in the code at the cited file:line. App lines are at 0ccadbb. |
| [X] | Computed for this brief: byte counts and probabilities. |
| [E] | Estimate. |

## 1. Rules

**Repository and branch**
- Repository: `DarmawanRobotics/DharmaController`.
- On the Mac the clone is `~/.github/robotics/controller/PashupatiController`; its origin is DharmaController.
- `flutter` and `adb` are on the PATH only in an interactive zsh. If either is not found, run commands through `zsh -ic '...'`.
- Work on branch `feat/webrtc-sealed-video-credentials`, which is PR #6 (open against main).
- Start with `git fetch origin && git switch feat/webrtc-sealed-video-credentials && git pull --ff-only`. Then `git merge-base --is-ancestor 0ccadbb HEAD` must succeed.
  - The PR head was 0ccadbb (build 36) on 2026-12-08 [G].
  - If HEAD is newer, read the new commits first: they may already do part of this brief.
- Add commits on top and push to the same branch.
- Do not rebase, force-push, merge, tag or release. The owner merges.

**Authorship: no Claude attribution anywhere**
- Author every commit as `agus-darmawan <darmawandeveloper@gmail.com>`. In this repo, run `git config user.name agus-darmawan` and `git config user.email darmawandeveloper@gmail.com`.
- Never add a `Co-Authored-By` line or "Generated with Claude Code". This applies to commits, PR text, code comments and docs.
- Before every push, this command must print nothing:
  ```
  git log --format='%an <%ae>%n%B' origin/feat/webrtc-sealed-video-credentials..HEAD | grep -iE 'claude|anthropic|co-authored'
  ```

**Language, commits and docs**
- Write code, comments, commits and docs in English.
- UI text goes through `t()`, with an entry in both `lib/l10n/strings_en.dart` and `lib/l10n/strings_id.dart`.
- Write commit messages in the style of the log: `fix(net): ...`, `perf(drive): ...`, `feat(video): ...`, `test(net): ...`, `docs: ...`. One topic per commit.
- Any change to what goes on the wire, or to when it goes, updates `docs/protocol-v2.md` and `CHANGELOG.md` in the same commit. The CHANGELOG section is `[Unreleased]` (CHANGELOG.md:7).

**Version**
- Change `pubspec.yaml:4` from `3.0.0+36` to `3.0.0+37` for the build you hand over.
- Add +1 for each later build. The A7 decision is build 38.
- Never hand over a lower number than the G12 has: `adb install -r` refuses a lower versionCode (INSTALL_FAILED_VERSION_DOWNGRADE).
- Read the installed version with `adb shell dumpsys package com.darmawanrobotics.flutter_teleop | grep versionCode`.
- `lib/app/version.dart` stays `'3.0.0'`. `test/version_test.dart` checks that it matches the version name in pubspec.

**Checks before every push.** GitHub Actions do not run (billing), so run these yourself:
- `flutter analyze` reports no issues;
- `flutter test` passes.

**Secrets**
- Never print, log or commit any of these: `TELEOP_TOKEN`, `TELEOP_KEY`, the fleet key, K_e, keystores, passwords.
- Take them from the environment (section 10).
- The E2 handheld id and counters are not secret.

**No wire change in phases 1 and 2.** Phases 1 and 2 are everything in section 7 except P3.
- They change no byte on the wire: no new APDU types, no new fields, no new protocol version.
- Only the timing of datagrams changes.

## 2. The system

| What | Value | Source |
|---|---|---|
| Path of a stick command | G12 → Wi-Fi → router 10.21.33.103 → robot computer 10.21.33.106, UDP 9870 (bridge) → control mux → S10 driver → TCP 10.21.33.103:30003 | [Me] `ip route` on the robot: 10.21.41.0/24 via 10.21.33.103 |
| Router, vendor motion host and MediaMTX | All on 10.21.33.103, which is 10.21.41.1 on the Wi-Fi side | [Me] |
| G12 | On Wi-Fi 10.21.41.x (10.21.41.20 in [L]) | [L] |
| Router rule | Robot-to-Wi-Fi UDP passes only as a reply: from the port the handheld sent to, after the handheld sent. A new flow started by the robot is dropped. | [Me], tested 2026-12-08 |
| ICMP from the robot to Wi-Fi | Refused. The app's 1 Hz test message (type 104) is how Wi-Fi latency is measured. | [Me] |
| Wi-Fi delay | EF UDP echo round trip: p50 2.23 ms, p99 10.13 ms | [D3] |
| Video | MediaMTX WHEP at `http://10.21.33.103:8889/<path>/whep`, `auth: "none"`. Paths: front `video4`, rear `video0`, left `video2`, right `video6`. | Robot welcome; dharma_robots s10/stack.yaml:56-58; docs/briefs/s10-remote.md:11-13 |
| Video stream | H.264 Constrained Baseline, 1024x576, 30 fps, no B-frames, a key frame every 1.00 s | [Me] ffprobe on the robot, packets only, 6 s |
| `welcome.robot_commands` | stand_up, sit_down, emergency_stop, control_right, flat_gait, stairs_gait, dock, undock | Bridge journal "bridge ready", 2026-12-08 |
| Clocks | The robot's clock was 3600 s behind the owner's PC (`date +%s` 1796737844 vs 1796741444). Never compare app times with robot times. | [Me] |

**Consequence of the router rule.** The app opens every lane, and the robot answers only on that flow. Never design anything that needs the robot to send first.

## 3. What the robot offers now, and what is coming

How to detect features:
- Use only the welcome (the session-open confirmation) and the state. Never use `welcome.version`.
- The welcome parser already ignores unknown keys (welcome.dart:161-181).
- `Welcome.has(name)` checks `commands` (welcome.dart:205).

| Feature | On the robot now? (Dharma c48e443d is deployed) | How to detect it | App at 0ccadbb |
|---|---|---|---|
| Robot driver commands by bare name, or inside `robot_command` | Yes (Dharma #51) | `commands` has `robot_command`; the names are in `robot_commands` | Done. drive_controller.dart:420-442 sends inside `robot_command` when offered, otherwise the bare name. |
| WebRTC offer with `auth: "none"` and a `paths` entry per camera; JPEG frames as fallback | Yes (#49) | `welcome.video` is valid | Done. A5 narrows when JPEG is asked for. |
| LiDAR scan without the robot's own points | Yes (#49) | Nothing to detect: the same type-3 segments | n/a |
| Lighter LiDAR preview (`perception/cloud_preview`, at most 4000 points) | No: Dharma branch perf/lidar-single-subscriber, not pushed | Nothing to detect: the same type-3 segments | n/a |
| `remote_avoidance` | Yes: #52 is merged and running. The bridge restarted at 19:18 robot time, after `avoidance.py` was installed at 19:17. | `commands` has `remote_avoidance` | Done (f8581cc, ae94571): the toggle (bottom_bar.dart:69), a confirmation before off (drive_controller.dart:327-338) and the banner (avoidance_banner.dart:18-50). All hidden without the command. |
| System load in `state.health` | No: Dharma PR #54 is open | `SystemLoad.fromJson` returns non-null (telemetry.dart:96) | Done (B6) |
| `rename_route` | No: Dharma PR #53 is open | `commands` has `rename_route` | Done (B8) |
| `delete_route` | No: Dharma PR #55 is open | `commands` has `delete_route` | Done (B7) |
| Docking (`mark_dock`, `dock_start`, `dock_stop`, `dock_cancel`, `state.docking`) | No: Dharma local branch feat/waypoint-docking (6 commits, no PR) | `commands` has `dock_start`, or `state.docking` is present | Done (B9) |
| Robot-side fast lane: ingress thread, STOP hold, DSCP on replies, driver sends on receipt | No: planned | Nothing to detect: no wire change | n/a |
| E2, a second STOP path on UDP 9871 (phase 3) | No | `welcome.lanes.estop.v == 1`, then an authentic probe ack | P3 |

## 4. Measured today

**Joystick cadence with build 33: 30.6 Hz instead of 50** [L]
- Gaps at the robot NIC: p50 30.17, p95 47.88, p99 54.71, max 61.27 ms. The gap histogram has two humps, at 20-25 and 30-45 ms.
- Cause [C]: the keepalive needed a full 20 ms since the last Joy and was checked on a 20 ms timer, so a tick that came 19.x ms after a send skipped its turn.
- Fixed in 1d3279a: half a tick early now counts as on time (teleop_client.dart:510-512). The same rule covers command resends (:540-541; CHANGELOG.md "Fixed").
- Not yet measured on the robot with build 36. That is T5.

**DSCP marking already works.** tos 0xb8 on 316 of 316 datagrams from the G12 [L].

**Robot chain, from the robot's network card to the velocity frame** [L], n=304
- Mean 29.86, p50 30.12, p95 56.35, p99 58.06, max 67.09 ms.
- Most of it is two waits:
  - the bridge's 10 ms drain (bridge hop mean 6.83, p99 19.56 ms);
  - the driver's 20 Hz tick (mean 21.96 ms).
- The robot side removes them (target p50 ≤ 3, p99 ≤ 12 ms [E]). After that, the app's own waits dominate.

**STOP today** [C]
- The on-screen button runs two haptics and a toast before the send:
  - lib/widgets/estop_button.dart:23-26 gives a haptic, then calls `onPressed`, which is `c.estop` (action_rail.dart:50);
  - drive_controller.dart:285-292 gives a haptic (:286) and a toast (:287), and only then calls `client.estop()` (:288).
- A STOP pressed while `connecting` is refused (teleop_client.dart:383-385). It is sent when the session opens (:579) or when the state comes back (:604).
- An unanswered STOP is resent on every tick (:540-541), before any other command (:529-530).
- The only feedback on failure is a toast (drive_controller.dart:289-291). It comes either:
  - after the robot gives up at 1.0 s with "e-stop not confirmed by control/status" (Dharma utils/commands.py:207-208); or
  - after the 8 s command timeout (teleop_client.dart:85).
- Any robot answer, positive or negative, clears `_estopWanted` (:405-408). After a negative one, the sticks drive again once they rest.

**Tests** [C]
- test/fast_remote_test.dart:62 expects more than 35 Joy per second, and :81 more than 14 STOPs in 400 ms.
- Both run on the wall clock against the v1 LoopRobot (test/support/loop_robot.dart).
- No deterministic test of the tick rules exists.

## 5. Already done in PR #6 (verify, do not redo)

All commits are by agus-darmawan, oldest first [G]. Which build the G12 runs is unknown ([L] used build 33): read its versionCode (section 1).

| Commit | What |
|---|---|
| 666c0ce | feat(video): WebRTC in sealed sessions with the robot's own video credentials |
| e8b1ce7 | docs: welcome.video host, paths and credentials |
| 504aa1c | feat(video): WebRTC without credentials when `auth` is `none` |
| 2b3c254, 684849b | WHEP fixes |
| 0d51185 | `control_right` is "Ambil kendali" on the action rail |
| 0adbbec, a28c579 | docs: the S10 brief (docs/briefs/s10-remote.md) |
| f95a9c1 | perf(drive): the sticks reach the robot without the app's own delays (below) |
| f8581cc | feat(drive): REMOTE/AUTO switch; avoidance toggle with a confirmation before off; `robot_command` when offered, with confirmation for dock/undock; video badge |
| 323b3c4 | CHANGELOG, protocol notes, build 33 |
| 8f9870b, c4089a5, 6afc0a3, 4ca1a84 | Docs only: the brief gains tasks 6-10 (docs/briefs/s10-remote.md). No code. |
| ae94571 | feat: RAM figure, deleting and naming routes, a warnings switch, G12 sticks 3/4/1 (B6, B7, B8) |
| 8061502 | feat(drive): a drawn glyph for every gait |
| 261bfb2 | chore(dummy): the S10's robot_command, remote_avoidance and driver actions in the Python dummy robot |
| 4da2d88 | feat: charging from the charging point, the driving feel, rename_route `{file, to}` (B8, B9, B10). `dockLocked` holds the sticks at zero. |
| 1d3279a | feat(drive): one gait menu, the charging menu, review fixes. Includes A1, the half-tick rule. |
| 78413b6, e406f92, 25b1165 | Vendor brand, "this handheld" and a reset on the System page; docs; the dialog fix |
| 0ccadbb | chore: build 36; the reset test expects gear 2 |

What these already do [C]:
- 20 ms tick and STOP resend (teleop_client.dart:78, :89, :220);
- half a tick early counts as on time for the keepalive and for resends (:510-512, :540-541);
- Joy at once on change (:339-352), and at once after `set_mode remote` is answered (:616-620);
- DSCP EF on the socket (`_markVoice`, :256-270);
- Wi-Fi low-latency lock while connecting or live (MainActivity.kt:30-51; link_lock.dart:22-27);
- SDK polled every 20 ms (SkydroidSticks.java:40, :161-162);
- drive loop at 20 ms, plus input listeners (drive_input.dart:37-41);
- no drive commands while the robot's docking program holds the robot (teleop_client.dart:171, :340, :595-599).

**A0. Verify the base.** No commit unless something is broken.
- On 0ccadbb, run `flutter analyze` and `flutter test`.
- Read the half-tick rule and the B6-B10 code listed in section 7.
- Report any failure. Fix each in its own commit; do not rework what works.

## 6. Timing and thread rules (for every task)

1. **No waiting between input and send.**
   - From the input handler to `socket.send` there is no `await`, no Future and no timer. The handlers are: button tap-down, gamepad B, Space, G12 key B, a stick change.
   - Prepare everything a send needs beforehand: socket bound, keys derived, counters reserved.
   - The G12 keys and gamepad buttons reach Dart through Stream listeners (drive_input.dart:42-43). That hop is accepted and lies outside `to_send_us`. Do not add another.
2. **One periodic timer drives the link:** the 20 ms tick (teleop_client.dart:220).
   - Bursts use one-shot timers.
   - Exception: E2 (P3) has its own timers, because the link tick does nothing while idle, busy or denied, and stops at unreachable (:493-497, :518-522).
3. **Dart shares its thread with the SDK.** On Android, Flutter runs Dart on the platform thread (3.29+; this app needs ≥ 3.47). So these all share one thread: Skydroid SDK answers (posted with `main.post`, SkydroidSticks.java:177-183), timers, the pure-Dart decryption, and widget builds. Keep every drive-screen handler short:
   - no JSON and no log line per Joy (10 s summaries only);
   - no rebuild of the whole drive screen per stick event. The gamepad notifies on every event (gamepad_input.dart:94).
4. **Measure before moving the socket to an isolate.**
   - Move it only if a profile build (`flutter run --profile`, DevTools timeline) shows UI-thread stalls of more than 5 ms right before sends.
   - If you do, move the socket, WireV2 and the crypto together into one isolate, and keep the STOP path synchronous inside it.
5. **Video stays native and unmarked.** Leave video decoding native (flutter_webrtc). Never mark video or LiDAR EF.
6. **Timing logic is testable with explicit times.**
   - Put each new rule in a small class: the E1 burst, the Joy limit, the banner timer, the JPEG fallback, the E2 schedule.
   - The class takes `now` as an argument and returns what to send or show. No `DateTime.now()` and no Timer inside.
   - The client and the controller wire it to the real clock and timers.
   - Unit tests drive it with explicit times and seeded drops.
   - Alternative: package:clock with fake_async. `clock` is only a transitive dependency today, so add it to pubspec.yaml first.

## 7. Tasks

### Build 37: do these in this order

**A1. The due rule: done, add the deterministic test** (test(net))
- Done in 1d3279a: the keepalive (teleop_client.dart:510-512) and the command resend (:540-541) count half a tick early (10 ms) as on time. Keep this tolerance.
- Add a test with explicit times (rule 6). Ticks are spaced 19-21 ms (seeded) for 10 s while driving. Expect:
  - at least 49 keepalives per second;
  - an unanswered STOP resent on every tick;
  - another unanswered command every 240-260 ms;
  - an accepted one every 990-1010 ms.
- Keep the wall-clock tests (fast_remote_test.dart:62, :81).
- Robot test: T5. Build 36 already has this rule, so T5 can run before build 37.

**A2. STOP first, then a burst** (feat(net))

*Send before feedback*
- drive_controller.dart:285-292: call `client.estop()` first, then the haptic and the toast.
- lib/widgets/estop_button.dart:23-26: call `onPressed()` first, and drop the button's own `HapticFeedback.heavyImpact()`. `onPressed` is `c.estop` (action_rail.dart:50), which gives the haptic after the send. One haptic per press.
- The other triggers already call `c.estop()` directly:
  - drive_input.dart:128-132 (gamepad B);
  - :160-163 (Space);
  - :183-187 (G12 key B).
- Pass the trigger to `c.estop()` for the A6 log.

*The burst*, in `TeleopClient.estop()` (teleop_client.dart:400-410):
1. Keep these at t = 0, in this order: `drive(0, 0, 0)`, the zero Joy, and the `estop` command (E1).
2. Add two copies, at +5 and +10 ms (one-shot timers).
   - A copy is a zero Joy (through the one Joy send function, A4), then the same command id in a new sealed APDU (new counter).
   - Send the copy with `_send(Command(...))`, not with `_sendCommand` (:476-479). A copy must not move `pending.lastSent`, so the tick resend keeps its rhythm from the first send.
3. Skip a copy in any of these cases:
   - the robot has answered the id: cause 7 sets `pending.accepted` (:611-613), and a termination removes the pending (:615);
   - the link is not live;
   - a newer press has started.
4. Then the tick resend takes over (:528-543). It is due 10 ms after the first send or after the last tick resend, so it goes out on every tick until cause 7, then every 1 s until cause 10.

*Resulting schedule* [X]
- Let φ be the time from the press to the next tick, between 0 and 20 ms.
- Sends go out at 0, 5, 10, t1 and t1 + 20 ms, where t1 = φ when φ ≥ 10, and t1 = φ + 20 otherwise.
- So t1 is in [10, 30), and five sends go out before 50 ms for every phase.
- With independent 30% loss, all five are lost with p = 0.3^5 = 0.243%.
- For comparison: copies sent through `_sendCommand` would push the first tick resend to 20-40 ms. Only four sends would go out by 40 ms, and p would be 0.81%.

*Also*
- `estop()` cancels any pending trailing Joy (A4).
- Keep these existing rules:
  - `_estopWanted`;
  - zero until the sticks rest (:339-345);
  - re-issue on a new session (:579) and when the state comes back (:604);
  - the STOP is resent before any other command (:529-530).
- The copies are safe on the robot. It answers a repeated id from its ledger and publishes the stop only once (Dharma utils/commands.py:89-94).

*Tests* use explicit times and seeded drops (rule 6). Alternatively, use test/support/robot_v2.dart with a drop hook.
- For each tick phase from 0 to 19 ms: sends at 0, 5 and 10 ms (±1), then at t1 and t1 + 20. One id; five different counters (v2).
- A zero Joy goes out before each E1 send at 0, 5 and 10 ms.
- No copy goes out after cause 7, or after the termination.
- With the first k sends lost (k = 0 to 4), the first delivered send is the (k + 1)-th of the schedule.
- 100 presses at random phases with seeded 30% loss: a send is delivered within 50 ms in at least 98 of them.
  - 0.24 failures are expected [X].
  - This threshold fails a correct build with p ≈ 0.2%.
- Robot tests: T7 and T16. T7c runs the same schedule from a PC client (robot side).

**A3. "STOP not confirmed" banner, with release** (feat(drive))

*Timer*
- Every press starts a 300 ms timer, whatever the link status.
- Show the banner at once when nothing could be sent at the press: the link is not live and no E2 lane is known.

*What confirms a press*
- the termination of that `estop` id with ok true (`msg` "e-stop engaged", Dharma utils/commands.py:205-206);
- a state with `estop: true` (robot_state.dart:96, :132), received after the press;
- in phase 3, an authentic E2 ack with bit1 (latched) that echoes a token of this press.

The "running" confirmation (cause 7) is not enough. It means the bridge asked the mux to stop, not that the mux latched.

*Banner when the press is not confirmed at 300 ms*
- A persistent red banner in notices.dart.
- It shows whatever the warnings switch says: like the e-stop banner (notices.dart:93-98), not like the avoidance banner (:99).
- Text:
  - English: "STOP NOT CONFIRMED - use the robot's hardware stop";
  - Indonesian: "STOP BELUM TERKONFIRMASI - pakai stop darurat di robot".
- A negative termination adds the robot's message to the banner. For example, the robot answers "e-stop not confirmed by control/status" after 1.0 s (Dharma utils/commands.py:207-208).
- While the link is live and the state shows no e-stop, the banner carries the existing "Hold to release" button: `HoldButton` with `c.run('estop_release', ...)`, as in estop_banner.dart:39-43.
  - Why: after an unconfirmed STOP, the robot side forwards only zero for this session until the operator releases (plan WP3).
  - With the mux not latched, `estop_release` answers ok "e-stop was not engaged" (Dharma utils/commands.py:215-217), which ends that hold.

*When the banner clears*
- It clears when:
  - the press is confirmed;
  - a state shows the e-stop (the regular e-stop banner takes over);
  - the operator's `estop_release` is answered ok.
- It stays across link loss and reconnects.
- A new press replaces it.

*Compatibility.* Build 36 has no release button for this case. With the new bridge, its operator reconnects to end the hold: a session end clears it.

*Tests* (explicit times, with the robot's answers dropped):
- the banner shows at 300 ms (±20 ms), and at once when nothing could be sent;
- it clears on a positive termination, on `estop: true`, and on an ok `estop_release`;
- cause 7 does not clear it;
- it shows with the warnings switch off;
- a negative termination shows the robot's message.

*Robot test.* No banner in the 20 presses of T7.

**A4. Joystick at most once per 10 ms** (perf(net))
- `drive()` (teleop_client.dart:339-352) sends a changed value at once only if at least 10 ms have passed since the last Joy send.
- Otherwise, one trailing one-shot timer sends the value when the 10 ms end. A change is delayed, never dropped.
  - The trailing send reads `_vx, _vy, _wz` when it fires.
  - It goes out only while connected and `_driving`, so a STOP in between sends zero.
- An all-zero value always goes out at once.
- Every Joy goes through one Joy send function. It sets `_lastJoy` and cancels the trailing timer. That covers:
  - the change send and the trailing send;
  - the keepalive (:511-512);
  - the Joy after `set_mode remote` (:619);
  - the zero in `estop()` (:404, today a direct `_send`);
  - the burst zeros (A2).
- Why: a gamepad notifies on every axis event (gamepad_input.dart:94), and the listeners call `drive()` on each one (drive_input.dart:39-41). Today a gamepad can push hundreds of Joy per second into the mux.
- Tests (explicit times):
  - 1000 changes within 1 s give at most 101 sends, and the last value goes out within 10 ms of the last change;
  - a zero goes out at once;
  - a STOP between a change and its trailing send leaves only zeros.

**A5. Video: JPEG only as a fallback, and zero playout delay** (perf(video))

*JPEG only as a fallback*
- Today `jpeg = settings.video && s.video.renderer == null` (drive_controller.dart:235). It asks for JPEG whenever no WebRTC frame plays, including the ICE wait of up to 900 ms (webrtc_video.dart:41, :156).
- That is costly on the robot (the design's measurements):
  - each start costs the robot's ffmpeg 43-45% of an A55 core for about 20 s;
  - each 40 KB frame costs the bridge 5.65 ms of sealing.
- Ask for JPEG (`"camera": true`) only while one of these holds:
  - the current camera has no WebRTC target (`target == null` at :221-229): no valid `welcome.video`, or no path for this camera;
  - an attempt for the current endpoint failed, and no frame has played since. This includes the next attempt's `connecting` state, because every retry sets `connecting` (webrtc_video.dart:104), so the view never goes black between retries;
  - 2 s have passed since the current attempt started, with no first frame;
  - the stall rule fired (webrtc_video.dart:219-235). This rule fails the attempt.
- Stop asking at the first WebRTC frame (`VideoLink.playing`, webrtc_video.dart:208-215).
- Suggestion: a getter on WebRtcVideo, for example `needsFallback`.
  - `_failures` (:59) already counts the failures since the last play (reset at :79 and :212).
  - Add a 2 s one-shot timer per attempt that notifies listeners.

*Zero playout delay*
- In `main()` (lib/main.dart:16), right after `WidgetsFlutterBinding.ensureInitialized()` (:17) and before any other flutter_webrtc use, call `await WebRTC.initialize(options: {'zeroPlayoutDelay': true});`. `WebRTC` comes from `package:flutter_webrtc/flutter_webrtc.dart`.
  - It sets the field trial `WebRTC-ForcePlayoutDelay/min_ms:0,max_ms:0/`, so each frame is shown as soon as it is decoded (flutter_webrtc 1.7.0: lib/src/native/utils.dart:82-90; android MethodCallHandlerImpl.java:158-163).
  - It must be the first flutter_webrtc call. Any other call initializes with default options first (utils.dart:27-30), and later `initialize` calls are ignored, in Dart (:91-98) and on Android (MethodCallHandlerImpl.java:241-245).
  - Catch `MissingPluginException` and `PlatformException`, so tests and desktop still start.
- Raise pubspec.yaml:14 to `flutter_webrtc: ^1.7.0`. The lock already resolves 1.7.0; older versions were not checked for this option.
- If the picture stutters on the G12, make zero playout delay a setting, on by default.

*Leave alone*
- Do not set `enableWARP`. It also turns on DSCP marking for every peer connection (utils.dart:69-80), which would put video into the Wi-Fi voice queue with the sticks.
- Keep the 900 ms ICE cap. Log the gathering time and the time to the first frame (A6).

*Tests*, in the style of test/drive_video_test.dart:
- no JPEG while the first attempt connects (under 2 s);
- JPEG after a failure, and through the retry's `connecting`;
- JPEG 2 s after an attempt started without a frame;
- no JPEG after the first frame;
- JPEG for a camera without a path.

Robot tests: T17, and T14 (the badge shows WebRTC on all four cameras).

**A6. Timing log** (feat(diag))

The owner and the robot side parse these lines from `adb logcat -v epoch -s flutter`. Print them with `debugPrint`, exactly in these formats:

```
[timing] estop press=<n> id=<n|-> src=<screen|key|gamepad|keyboard> link=<idle|connecting|connected|lost|denied|busy|unreachable> to_send_us=<n|->
[timing] estop press=<n> running_ms=<n|-> engaged_ms=<n|-> state_ms=<n|-> e2_ms=<n|-> banner=<0|1> released=<0|1>
[timing] joy 10s sent=<n> hz=<x.x> gap_ms_p50=<x.x> gap_ms_p95=<x.x> gap_ms_max=<x.x>
[timing] sdk 10s n=<n> p50_ms=<x.x> p95_ms=<x.x> p99_ms=<x.x> max_ms=<x.x> skipped=<n>
[timing] video cam=<id> path=<path> ice_ms=<n> first_frame_ms=<n|-> jpeg=<0|1>
```

Fields:
- `press`: the number of the press in this app run, counting from 1.
- `id`: the E1 command id; `-` when E1 was not sent because the link was not live.
- `src`: `screen` for the on-screen button, `key` for G12 key B, `gamepad` for gamepad B, `keyboard` for Space.
- `link`: the LinkStatus at the press.
- `to_send_us`: from the handler's entry to the return of the first socket send of this press (E1 or E2); `-` when nothing could be sent.
- `running_ms`, `engaged_ms`, `state_ms` and `e2_ms`, each counted from the press; `-` when the event did not happen within 2 s:
  - `running_ms`: cause 7;
  - `engaged_ms`: the positive termination;
  - `state_ms`: the first state with `estop: true`;
  - `e2_ms`: the first E2 ack with bit1.
- `first_frame_ms`: from the attempt's start; `-` when the attempt failed first.

When lines are printed:
- The second estop line is printed when the press settles: when it is confirmed, when it is released, or 2 s after the press.
- Only the e-stop and video lines are per event. Everything else is a 10 s summary.

Never compare these times with robot clocks: the robot's clock was 3600 s behind the owner's PC on 2026-12-08 [Me].

**A7. How fast the Skydroid SDK answers** (feat(skydroid))
- In android/app/src/skydroid/java/com/darmawanrobotics/flutter_teleop/SkydroidSticks.java:
  - take `System.nanoTime()` when `ask()` sends a request (:165-175) and when `onSuccess` arrives (:57-60);
  - count the turns `ask()` skips (:168).
- `ask()` runs on the poller thread (:161-162) and `onSuccess` on an SDK thread. Guard the statistics with a lock (or atomics).
- Add an instance method `stats()`.
  - It returns `{n, p50_ms, p95_ms, p99_ms, max_ms, skipped}` for the window since the last call, then starts a new window.
  - On the pushed path (H16, :152-154) it returns n 0.
- Add the same method to the stub, android/app/src/noskydroid/java/com/darmawanrobotics/flutter_teleop/SkydroidSticks.java, returning an empty map. The stub is used when no AAR is present (android/app/build.gradle.kts:9-16); without the method, the build without the SDK breaks.
- MainActivity.kt:61-67: add `"sdkStats" -> result.success(sticks.stats())` to the `robot/skydroid` MethodChannel. Its other methods are static.
- Dart calls it every 10 s while the G12 sticks are read, and prints the `[timing] sdk` line.
- Decide after the owner's run, in a separate commit (build 38):
  - if p95 < 8 ms, set `PERIOD_MS` (:40) to 10, or ask again on each answer with a 10 ms floor;
  - lower `STUCK_MS` (400, :41) only if p99 < 15 ms;
  - otherwise keep 20 ms.

**A8. Docs, tests, build 37** (docs)

Edit three paragraphs in `docs/protocol-v2.md` section 5:
- the named-command paragraph (:212-217): an e-stop goes out at 0, 5 and 10 ms (the copies only while unanswered), then on every 20 ms tick until "running", then every 1 s until the termination;
- the joystick paragraph (:265-269):
  - on change at most once per 10 ms: a later change goes out when the 10 ms end, and a zero goes out at once;
  - plus on every 20 ms tick while driving; half a tick early counts as on time;
  - JPEG frames only in three cases: WebRTC has played no frame since a failure; for 2 s after an attempt started; or the camera has no WebRTC path;
- the DSCP paragraph (:271-273): add "a robot may mark its replies EF as well; segments (types 2-4) stay best effort".

Also:
- update CHANGELOG `[Unreleased]`, and set build 37;
- no wire change.

### Other tasks on this branch: verify only (B6-B10)

These are implemented (section 5). Verify each with its tests, and on the G12 once the robot offers the feature. Fix only what fails, in its own commit. The full contracts stay in docs/briefs/s10-remote.md.

**B6. RAM in the info strip** (ae94571). Robot side: Dharma PR #54.
- info_strip.dart:94-110 shows `RAM <ram>%`, or used/total.
- It uses the caution colour from 90%.
- It is hidden while the robot sends no load.

**B7. Delete a route** (ae94571). Robot side: PR #55.
- Only when `commands` has `delete_route`. The app asks first.
- It sends `{"name": "delete_route", "args": {"file": "<file from list_routes>"}}`.
- The ok answer is `deleted <file>` with `data: {"file": ...}`.
- A refusal's message is shown as it is.
- Then the app sends `list_routes` again.

**B8. Rename a route** (ae94571, 4da2d88). Robot side: PR #53.
- Only when `commands` has `rename_route`.
- The app sends `{"file": "<file>", "to": "<new name>"}`.
- The name rule:
  - 1-48 characters of `a-z 0-9 _ -`, the first one `a-z` or `0-9`;
  - the bridge adds `.csv`, and a trailing `.csv` in `to` is accepted;
  - the dialog lowercases the input, turns spaces into `_`, and shows the rule.
- The ok answer is `renamed <file> to <new file>`, with `data: {"file": "<new file>"}`.
- Refusals are shown as they are.
- Then the app sends `list_routes` again.

**B9. Charging point and docking** (4da2d88, 1d3279a). Robot side: Dharma feat/waypoint-docking, no PR. Contract: docs/briefs/s10-remote.md:67-89.
- Only when `commands` has `dock_start` (drive_controller.dart:449).
- Commands, each confirmed first: `mark_dock` (it answers `charging point set` with `data: {x, y, yaw}`), `dock_start`, `dock_stop`, `dock_cancel`.
- `state.docking` is `{state, message, charging}`. Its state is one of: idle, going, aligning, program, docked, undocking, failed.
- A banner shows while the state is not idle (notices.dart:86-92).
- No drive commands go out during `program` and `undocking` (`dockLocked`, robot_state.dart:183).
- STOP stays available, with a warning that it aborts the charging program.
- After undocking: "Dorong stik atau tekan Berdiri untuk jalan".
- Raw dock/undock are in the charge menu, with confirmation.

**B10. Driving feel** (4da2d88). Contract: docs/briefs/s10-remote.md:90-97.
- Status words for `state.field`:
  - `limited`: "Diperlambat", with the speed scale when the state carries one;
  - `stop`: "Terhalang";
  - `stale` or `blind`: "Sensor".
- Default gear 2 (app_settings.dart:161).
- An expo curve, and a snap of small vx/vy values to 0 when the yaw stick dominates. Both are in `StickFeel` (lib/input/sticks.dart:30, used at drive_input.dart:96), applied before `drive()`.

### Phase 3, only when the owner says the robot runs dharma_estop

**P3. E2, a second STOP path that does not need the session.**

What goes in:
- `lib/protocol/v2/estop_token.dart`: K_e, the 48 B token, and the check of the 36 B ack (section 8.4).
- An E2 lane class with:
  - its own socket and its own timers;
  - the id and counter store;
  - the probe and the status.
- The lane stored with the robot entry, the status line, and the A3 and A6 hooks.
- Test support:
  - an E2 listener in test/support (Dart) for the unit tests;
  - one in tool/dummy_robot (Python) for the opt-in live tests, with a configurable port (dummy_live_v2_test.dart:4 runs the dummy's teleop port on 9871).
- The shared vector file and its generator (section 8.4).

Behaviour:
- **When to use it.** Only after a welcome offered `lanes.estop` with `v` 1.
  - Store the port with the robot entry, so the lane works from app start, even when no session can open (bridge stopped, busy, denied).
  - Drop it when a welcome from that robot has no `lanes.estop`.
- **Link status.** It works whatever the link status: idle, connecting, connected, lost, unreachable, busy, denied. That is exactly when E1 is refused (teleop_client.dart:383-385).
- **Wi-Fi lock.** Hold the Wi-Fi low-latency lock while a lane is known for the selected robot. Today LinkLock holds it only while live or connecting (link_lock.dart:22-27).
- **On a press.** Send E2 together with the E1 burst, in the same handler, without an await. Pass: T15.

## 8. Wire contracts (reference)

### 8.1 Protocol v2 as used: unchanged

- **APCI**, 16 B: `0x68`, version `0x02`, format, control, session u32, counter u64.
  - The counter goes up by one per datagram.
  - The robot drops a joystick whose counter is not above the last forwarded one (Dharma core/drive.py:66). Never reorder sends.
- **Seal**: ChaCha20-Poly1305. The nonce is 4 zero bytes followed by the counter (little-endian), the AAD is the APCI, and the tag is 16 B.
- **ASDU**: type (1 B), cause (1 B), station (2 B; a handheld sends 0xFFFF), count (1 B). Then objects of address (2 B), length (2 B) and element.
- **Joystick (45)**, cause 6.
  - The element is exactly 12 B: 3 x float32 LE (vx m/s, vy m/s, wz rad/s) (Dharma core/elements.py:21-25).
  - The datagram is 53 B: 16 + 5 + 4 + 12 + 16.
- **Named command (47)**
  - Activation: `{"id": n, "name": "...", "args": {...}}`.
  - Confirmation (cause 7): `{"id": n}`.
  - Termination (cause 10): `{"id": n, "msg": "..."}`, plus `"data"` only when the command returns data (Dharma core/commands.py:46-52).
  - Cause | 0x40 means negative.
- **E1** is `{"id": n, "name": "estop", "args": {}}` [X]:
  - the element is 32 + d bytes, where d is the number of digits of the id;
  - the ASDU is 41 + d bytes, and the datagram 73 + d;
  - so 74 B for a one-digit id and 75 B for two digits;
  - the app's ids start at a random 30-bit value (teleop_client.dart:102), so its datagrams are typically 82-83 B.
- **E1 answers**: positive `{"id": n, "msg": "e-stop engaged"}`; negative "e-stop not confirmed by control/status" (Dharma utils/commands.py:205-208).
- **`estop_release`**: answers ok "e-stop was not engaged" when the mux is not latched (Dharma utils/commands.py:215-217). It needs a fresh control status; only `estop` runs without one (utils/commands.py:20, :100-108).
- **Test (104)**: 49 B. Session open (100) and stream selection (48) are unchanged.

### 8.2 Rates

| Message | When | Notes |
|---|---|---|
| Joystick (45) | On change: at once if at least 10 ms have passed since the last Joy, otherwise when the 10 ms end. Zero at once. Keepalive on every 20 ms tick while driving: due 10 ms after the last Joy, because half a tick early counts (teleop_client.dart:510-512). | At most about 100 per second |
| E1 estop (47) | Zero Joy + E1 at t = 0. Copies (zero Joy + E1, same id, new counters) at +5 and +10 ms, unless answered. Tick resends every 20 ms, due 10 ms after the last tick send or the first send (copies do not count), until cause 7; then every 1 s until cause 10. Again on a new session or when the state comes back. | Ahead of every other command. Five sends before 50 ms for every tick phase [X]. |
| Other commands (47) | At once, then every 250 ms (240-260) until cause 7, then every 1 s. Timeouts 8 s and 90 s. | Unchanged |
| Test (104) | 1 Hz while connected | Wi-Fi round trip |
| Hello | 300 ms while connecting, 1 s while lost | Unchanged |
| Stream selection (48) | On change | `camera` per A5 |
| E2 token (phase 3) | 0, +5 and +10 ms; then every 20 ms from the press for 2 s; then every 200 ms until the press is confirmed, released or superseded. Probe every 1 s while a lane is known. | Its own socket and timers, whatever the link status |

### 8.3 DSCP

| Datagrams | Marking | Who |
|---|---|---|
| Everything the app sends on the teleop socket and on the E2 socket | EF, TOS 0xB8 | App. Done for the teleop socket (`_markVoice`, teleop_client.dart:256-270); reuse it for E2. |
| WebRTC media | Unmarked | Never `enableWARP` |
| Robot → app: state, answers, pong, welcome, session U-frames, E2 acks | EF, 0xB8 | Robot, coming |
| Robot → app: segments of types 2, 3 and 4 (JPEG, LiDAR, route) | 0x00 | Robot, coming |

The Wi-Fi low-latency lock is already held while connecting or live (MainActivity.kt:30-51; link_lock.dart:22-27; WAKE_LOCK in AndroidManifest.xml:8). P3 also holds it while an E2 lane is known. The screen stays on (MainActivity.kt:104).

### 8.4 E2 STOP lane (phase 3): identical in the robot plan

**Offer.** The welcome carries `"lanes": {"estop": {"v": 1, "port": 9871}}`.
- Use it only with `v` 1 and a port in 1-65535.
- Send to that port on the robot's IPv4 address of the session (the address the app connects to).
- No key means no E2.

**Keys**
- **K_e** = HMAC-SHA256(key = the 32-byte fleet key, data = ASCII `dharma-estop-v1`).
  - The fleet key is the v2 PSK, from `TELEOP_KEY` or the admin setting (build_config.dart:6-8).
  - Derive K_e once, when the key is known. Async is fine.
- **tag(m)** = keyed BLAKE2s (RFC 7693), key K_e, 16-byte digest, no salt and no personalization.
  - In Python: `hashlib.blake2s(m, key=K_e, digest_size=16)`.
  - In Dart the call is synchronous, so it can run in the press handler: `DartBlake2s(hashLengthInBytes: 16).calculateMacSync(m, secretKeyData: SecretKeyData(kE), nonce: const [])`.
  - Source: cryptography 2.9.0, lib/src/dart/blake2s.dart:33-37 and dart_mac_algorithm.dart:66-80.

**Token**: 48 B, app → robot port 9871. All fields are little-endian, except the IPv4 address.

| Offset | Size | Field |
|---|---|---|
| 0 | 1 | 0x45 |
| 1 | 1 | Version 0x01 |
| 2 | 1 | Flags. bit0 = probe (check and ack, never engage). bit1 = hardware key (G12 key B, gamepad B, Space; 0 for the on-screen button). bits 2-7 are 0. |
| 3 | 1 | 0x00 |
| 4 | 4 | The robot's IPv4 address in network order (10.21.33.106 = 0a 15 21 6a) |
| 8 | 8 | Handheld id, u64 |
| 16 | 8 | Counter, u64 |
| 24 | 4 | Press, u32 |
| 28 | 4 | 0 |
| 32 | 16 | Tag over bytes 0..31 |

**Ack**: 36 B, robot port 9871 → the token's source address and port. It is a reply, so the router passes it.

| Offset | Size | Field |
|---|---|---|
| 0 | 1 | 0x65 |
| 1 | 1 | 0x01 |
| 2 | 1 | Status (bits below) |
| 3 | 1 | 0x00 |
| 4 | 8 | Handheld id (echo) |
| 12 | 8 | Counter (echo) |
| 20 | 16 | Tag over bytes 0..19 |

Status bits:
- bit0 = accepted: a fresh press token whose press is published, now or earlier;
- bit1 = latched: the robot's last control/status shows the e-stop;
- bit2 = stale: the counter is not above the last one for this id (a replay or an old counter); nothing was done;
- bit3 = probe: a fresh probe; its counter is taken, and nothing is published;
- bits 4-7 are 0.

**App rules**

*Identity and counters*
- The handheld id is a random u64 from `Random.secure` (two 32-bit draws). It is made once per install and stored, in SharedPreferences or its own file.
- The counter starts at 1 and strictly increases for the life of the id. Probes and press tokens share it.
- Reserve counters in blocks of 1024, in the background:
  - store R+1024 before the counter reaches R;
  - reserve when the lane becomes known, and again when fewer than 256 remain.
- Never block a press on storage. At a press, always send. If the block is exhausted (practically never), send with the next counter and persist in the background.
- The press value is the low 32 bits of the counter of that press's first token.
  - Every token of the press carries the same value.
  - A new `estop()` call is a new press. It supersedes the old press, whose tokens stop.
- Optional: keep the id and counter out of Android auto backup. AndroidManifest.xml has no allowBackup attribute, so backup is on. Use their own file plus backup rules. This is not required, because the first probe finds a restored counter (below).

*Socket*
- Its own `RawDatagramSocket` on (anyIPv4, 0), bound when the lane becomes known (at app start for a stored lane). Binding is async, so never bind at press time.
- Marked TOS 0xB8, like the teleop socket.
- Accept an ack only if all of these hold:
  - it comes from (robot, lane port);
  - it is 36 B, with byte 0 = 0x65, byte 1 = 1, byte 3 = 0, and status bits 4-7 = 0;
  - its tag is valid;
  - it carries our id;
  - it echoes a counter we sent in the last 2 s.

*Schedule*
- Press tokens go out at 0, +5 and +10 ms with E1, then every 20 ms from the press for 2 s, then every 200 ms. They stop when the press is confirmed (A3), released or superseded.
- A probe (flags bit0, press 0) goes out every 1 s while a lane is known.
- Status line, only while a lane is known. Through `t()`:
  - "2nd stop path OK" (ID: "Jalur stop ke-2 OK") if an authentic ack with bit3 or bit0 arrived in the last 3 s;
  - otherwise "2nd stop path missing" (ID: "Jalur stop ke-2 tidak ada").

*Stale counter: an ack for our id with bit2 set*
- On a probe ack: draw a new id and set the counter to 1. Store both in the background. The next probe uses them.
- On a press token's ack: do the same, and send the next token of this press at once with the new id and the same press value.
- So a counter restored from a backup is found by the first probe, within 1 s of the lane becoming known, before any press.

**Robot rules.** These are what the robot side implements; they are listed here so you know the answers.
- Datagrams that fail a check get no answer at all.
- Answers:
  - a stale token gets 0x04 | L;
  - a fresh probe gets 0x08 | L;
  - a fresh press token gets 0x01 | L.
- L = 0x02 when the robot's last control/status shows the e-stop.
- Publishing:
  - A new press value publishes the stop once.
  - The same press may publish once more within 0.2 s, if control/status does not yet show the e-stop.
  - After that it never publishes again, so a late token can never re-latch a released stop.
- The robot publishes the same reason as E1 (`handheld`), so the app's `estop_release` also releases an E2 stop.

**Vectors.** These use a dummy fleet key, 00 01 .. 1f. Never use a real key in tests.

| Item | Hex |
|---|---|
| K_e | `5690b722cbae0120783df060fd6167df543b6068f9113dbaccb859e458ff2d2c` |
| Press token: flags 0, ip 10.21.33.106, id 0x1122334455667788, counter 1025, press 7 | `450100000a15216a8877665544332211010400000000000007000000000000001e4b8bd6a056f86f10016d803ef0adcc` |
| Probe token: flags 1, counter 1026, press 0 | `450101000a15216a887766554433221102040000000000000000000000000000bed5aafe4197e7389ec08582cec79774` |
| Press token, hardware key: flags 2, counter 1027, press 1027 | `450102000a15216a887766554433221103040000000000000304000000000000297b9810b919b2aba39267303480d327` |
| Ack 0x03 (accepted, latched), counter 1025 | `6501030088776655443322110104000000000000de2a42976381a9cacf95308b26466f5c` |
| Ack 0x08 (fresh probe), counter 1026 | `6501080088776655443322110204000000000000e9120ca2056c8a7cb21fc112c7c24de3` |
| Ack 0x06 (stale, latched), counter 1025 | `6501060088776655443322110104000000000000c2387504e8eb9658bf30210297fdad9d` |
| Bad token: the press token with its last tag byte flipped (must be refused) | `450100000a15216a8877665544332211010400000000000007000000000000001e4b8bd6a056f86f10016d803ef0adcd` |

- The field values are arbitrary test values. Press 7 with counter 1025 only exercises the fields.
- Python's hashlib on the robot and on the PC gives the same K_e. The values were recomputed on 2026-12-08 [X].

**The shared vector file**
- `tool/dummy_robot/estop_v1_vectors.py` generates `test/vectors/estop_v1.json`. It writes `json.dumps(data, indent=2) + "\n"`, with the keys in the order shown below.
- The robot side copies the file byte for byte into Dharma, the same arrangement as `test/vectors/protocol_v2.json` (Dharma pins its SHA-256, test/unit/test_vectors.py:8-16). If Dharma ships first, copy theirs instead.
- Content (shown with one object per line; the file is exactly what the generator writes):

```
{
 "about": "e-stop lane E2 v1 test vectors, dummy fleet key 00..1f (never a real key)",
 "fleet_key": "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f",
 "k_e": "5690b722cbae0120783df060fd6167df543b6068f9113dbaccb859e458ff2d2c",
 "robot_ip": "10.21.33.106",
 "tokens": [
  {"flags": 0, "handheld_id": "1122334455667788", "counter": 1025, "press": 7, "hex": "450100000a15216a8877665544332211010400000000000007000000000000001e4b8bd6a056f86f10016d803ef0adcc"},
  {"flags": 1, "handheld_id": "1122334455667788", "counter": 1026, "press": 0, "hex": "450101000a15216a887766554433221102040000000000000000000000000000bed5aafe4197e7389ec08582cec79774"},
  {"flags": 2, "handheld_id": "1122334455667788", "counter": 1027, "press": 1027, "hex": "450102000a15216a887766554433221103040000000000000304000000000000297b9810b919b2aba39267303480d327"}
 ],
 "acks": [
  {"status": 3, "handheld_id": "1122334455667788", "counter": 1025, "hex": "6501030088776655443322110104000000000000de2a42976381a9cacf95308b26466f5c"},
  {"status": 8, "handheld_id": "1122334455667788", "counter": 1026, "hex": "6501080088776655443322110204000000000000e9120ca2056c8a7cb21fc112c7c24de3"},
  {"status": 6, "handheld_id": "1122334455667788", "counter": 1025, "hex": "6501060088776655443322110104000000000000c2387504e8eb9658bf30210297fdad9d"}
 ],
 "bad_tokens": [
  {"why": "last tag byte flipped", "hex": "450100000a15216a8877665544332211010400000000000007000000000000001e4b8bd6a056f86f10016d803ef0adcd"}
 ]
}
```

- `handheld_id` is the hex of the u64 value. On the wire its bytes are `88 77 66 55 44 33 22 11`.
- `docs/protocol-v2.md` gets an E2 section and the `lanes` welcome key. Place the section before "9. Left for later" (:308): it becomes section 9, "Left for later" becomes 10, and any "section N" references are fixed.

## 9. Tests

### 9.1 Yours (unit tests, `flutter test`)

The timing tests use explicit times or a fake clock (rule 6), never the wall clock.
- **A1**: the due rule.
- **A2**:
  - the schedule for every tick phase;
  - ids and counters;
  - no copy after an answer;
  - k losses;
  - seeded 30% loss: at least 98 of 100.
- **A3**:
  - the banner at 300 ms, and at once when nothing could be sent;
  - what clears it (and that cause 7 does not);
  - it shows with the warnings switch off;
  - the release button.
- **A4**:
  - the 10 ms limit and the trailing send;
  - a zero goes out at once;
  - every Joy path sets `_lastJoy`.
- **A5**: when JPEG is asked for, including the retry case.
- **A7**: the Dart poller and the log line, with a fake channel.
- **B6-B10**: the existing tests keep passing.
- **P3**:
  - K_e, the tokens and the acks equal the vectors;
  - the bad token fails;
  - an ack failing each acceptance check is ignored;
  - the counter block is reserved in the background before use, and a press never waits for storage;
  - stale recovery, from a probe ack and from a press ack;
  - the lane is stored and used at app start;
  - the timers run while idle, unreachable and busy;
  - the Wi-Fi lock is held while a lane is known.
- All existing tests keep passing.

### 9.2 Robot acceptance tests

The owner runs these. The robot side measures what needs the robot.

**T5. Joy cadence.** Works on today's robot. Build 36 already has A1, so run T5 now if build 36 is installed.
- Put the robot in REMOTE. The keepalive goes out only while driving (teleop_client.dart:171, :511).
- Phase 1: 60 s with the sticks centred. The robot does not move. On the robot:
  ```
  sudo timeout 62 tcpdump -i eth0 -nn -tt 'udp and src net 10.21.41.0/24 and dst port 9870 and udp[4:2] = 61' > /tmp/t5_still.txt
  ```
- Phase 2: 60 s with the sticks moving. The robot walks if it stands: owner present, gear 1, clear area. Run the same capture into `/tmp/t5_move.txt`.
- Then, for each file:
  ```
  python3 -c "import sys; t=[float(l.split()[0]) for l in open(sys.argv[1])]; g=sorted((b-a)*1e3 for a,b in zip(t,t[1:])); n=len(g); print(f'{len(t)/(t[-1]-t[0]):.1f} Hz p50 {g[n//2]:.1f} p95 {g[int(n*.95)]:.1f} max {g[-1]:.1f} ms n={len(t)}')" /tmp/t5_still.txt
  ```
- Pass, in each phase: at least 47 Hz; gaps p50 ≤ 22, p95 ≤ 30, max ≤ 80 ms. With A4, phase 2 may go above 50 Hz.

**T6. DSCP from the app.** Works on today's robot.
- On the robot: `sudo timeout 10 tcpdump -i eth0 -nn -v 'udp and src net 10.21.41.0/24 and (dst port 9870 or dst port 9871)' 2>/dev/null | grep -o 'tos 0x[0-9a-f]*' | sort | uniq -c`.
- Pass: only `tos 0xb8`. Build 33 passed: 316 of 316.

**T16. App timings.**
- On the Mac: `adb logcat -v epoch -s flutter | grep '\[timing\]'`.
- Pass: `to_send_us` ≤ 2000 for the on-screen button and for key B. The SDK p50/p95/p99 are reported.

**T7. STOP live.** Owner present. The robot walks at 0.1 m/s. 20 presses: 10 on-screen and 10 with key B. Hold to release between presses.
- Pass on the app side:
  - no banner;
  - `running_ms` p95 ≤ 15 with the WP3 bridge. With today's bridge, about 30 is expected [E: 10 ms drain plus the Wi-Fi round trip].
- Pass on the robot side, measured there after the robot steps ship: from the network card to the first zero velocity frame, p50 ≤ 3, p99 ≤ 10, max ≤ 30 ms. Today the chain is about 30 ms [L].

**T7c. STOP under loss.** Run by the robot side, with a PC client that follows the A2 schedule. Your A2 tests cover the app's schedule.
- The owner's OK is needed (100 engage and release cycles).
- The G12 stays disconnected meanwhile.
- Pass: at least 98 of 100 presses latch the mux within 60 ms of the press marker at the robot's network card, with 30% simulated loss. 0.24 failures are expected [X].

**T12. Soak.** 5 minutes of driving, owner present.
- Pass: no Joy gap over 300 ms at the robot's network card, no session drop, no banner.

**T14. Compatibility.**
- Build 37 with today's robot (c48e443d):
  - it drives;
  - STOP works;
  - all four cameras play over WebRTC;
  - REMOTE/AUTO, avoidance and the robot commands work.
- Repeat after each robot-side step.
- With the new bridge, build 36 still drives. After an unconfirmed STOP, reconnecting ends the hold.
- JPEG fallback: covered by the unit test with a welcome without `video`.

**T17. Video delay.**
- Film with a phone at 240 fps: a millisecond clock in front of the front camera, together with the G12 screen.
- Take at least 10 readings per build. Report the median and the max.
- Readings are quantised by the camera's 33 ms frames and the screen refresh, so compare medians.
- Baseline: the installed build (36 if installed). Then build 37.
- Target: median ≤ 150 ms.

**T15. E2 (phase 3).** Stop dharma-bridge (owner's OK) with the robot standing, then press STOP.
- Pass:
  - the mux latches;
  - the app shows the stop confirmed by an E2 ack with bit1;
  - the status line showed "2nd stop path OK" before the press;
  - bad, replayed or wrong-IP tokens publish nothing;
  - after an app restart with the bridge still stopped, E2 still works (stored lane).

**Functional checks**
- WebRTC on every camera, with the badge.
- The REMOTE switch and the sticks drive. Press "Ambil kendali" first if the driver reports that control is not held.
- Berdiri, Duduk and Gait datar answer. Dock and undock ask first.
- With warnings on: avoidance off shows the red banner, and avoidance on clears it.
- When the robot offers them:
  - RAM shows;
  - a deleted route leaves the list;
  - a renamed route shows its new name;
  - the charging banner and lock-out work.

## 10. Build, install, signing

```
zsh -ic 'cd ~/.github/robotics/controller/PashupatiController && flutter pub get && tool/skydroid_sdk.sh fetch --require && flutter analyze && flutter test'
zsh -ic 'cd ~/.github/robotics/controller/PashupatiController && flutter build apk --release --dart-define=TELEOP_TOKEN="$TELEOP_TOKEN" --dart-define=TELEOP_KEY="$TELEOP_KEY"'
zsh -ic 'cd ~/.github/robotics/controller/PashupatiController && tool/skydroid_sdk.sh check build/app/outputs/flutter-apk/app-release.apk'
zsh -ic 'adb shell dumpsys package com.darmawanrobotics.flutter_teleop | grep versionCode'
zsh -ic 'cd ~/.github/robotics/controller/PashupatiController && adb install -r build/app/outputs/flutter-apk/app-release.apk'
```

**Skydroid SDK**
- `tool/skydroid_sdk.sh fetch` puts `rcsdk-v1.9.2.aar` into android/app/libs and checks its sha256 (tool/skydroid_sdk.sh:4-23).
- With the AAR present, the build uses the G12 source set (android/app/build.gradle.kts:7-16, :74-79). The G12 build must carry the SDK; `check` verifies this.
- Without the AAR, the noskydroid stub is used. Keep it compiling (A7).

**Built-in secrets**
- `TELEOP_TOKEN` and `TELEOP_KEY` are built in with `--dart-define` (lib/app/build_config.dart:3, :8; README "Build").
- Ask the owner to set them in the environment, and never echo them.
- Without them, the owner types the key into the admin settings.

**Signing**
- With `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD` set, the release key signs (android/app/build.gradle.kts:42-58). Otherwise the debug key signs.
- Android updates an installed app only when the signing key matches and the versionCode is not lower.
- If `adb install -r` fails with INSTALL_FAILED_UPDATE_INCOMPATIBLE, ask the owner before running `adb uninstall com.darmawanrobotics.flutter_teleop`.
- Uninstalling wipes the app's data: the robot list, a key that is not built in, the E2 id and counters, and the stored lanes.

## 11. Report back to the owner (in casual Indonesian)

1. Commits (hash and subject), and the build number.
2. The `flutter analyze` and `flutter test` results.
3. The G12's versionCode before and after the install.
4. What you could check on the G12 over adb, including `[timing]` excerpts: Joy summaries, SDK answer times, STOP lines, video lines.
5. Anything you could not do, or did differently from this brief, and why.
