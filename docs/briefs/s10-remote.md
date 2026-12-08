# Brief: DharmaController for the S10 (app side, short)

Work on branch `feat/webrtc-sealed-video-credentials` (PR #6; GitHub Actions do not run, so run
`flutter analyze` and `flutter test` yourself). Commits as `agus-darmawan <darmawandeveloper@gmail.com>`,
**no Claude attribution** (no Co-Authored-By, no "Generated with Claude Code"). English code and
docs; update `CHANGELOG.md` and `docs/protocol-v2.md` for any protocol change; bump the build number.
The robot side (Dharma bridge, mux, s10 driver) is done separately; only use what the welcome offers.

## Robot facts

- Bridge on `10.21.33.106` UDP 9870, protocol v2. Cameras: MediaMTX `10.21.33.103`, WHEP
  `:8889/<path>/whep`, no credentials (`video.auth: "none"`); front `video4`, rear `video0`,
  left `video2`, right `video6`.
- `robot_commands`: `stand_up, sit_down, emergency_stop, control_right, flat_gait, stairs_gait, dock, undock`.

## Tasks

1. **Video = WebRTC** for every camera with a path (PR #6 has most of it). While WebRTC plays,
   do not ask the bridge for JPEG frames (no `camera` want in `C_SS_NA_1`): JPEG only as fallback.
   Show WebRTC/JPEG on the camera badge.
2. **Fast remote.** Keep protocol v2 on the wire: one UDP datagram per message, no ack, no
   retransmission is already the fastest there is on a LAN (ChaCha20-Poly1305 costs microseconds;
   do not move driving to TCP, WebSocket, QUIC or a WebRTC data channel). Cut the app's own delays:
   - today three samplers sit in series (about 40-60 ms, worst about 100 ms): the Skydroid poll
     `PERIOD_MS = 50` (`SkydroidSticks.java:40`), the 30 ms drive timer
     (`lib/screens/drive/drive_input.dart:36`) and the 25 ms change gate / 50 ms `_tick`
     (`lib/net/teleop_client.dart:76,158`);
   - send from the stick event itself, synchronously (no `await`, no timer in between); poll the
     SDK at 20 ms if it answers in time; repeat the joystick every 20 ms (50 Hz) while driving;
   - after `set_mode remote` is answered, send the joystick at once (do not wait for the next state);
   - mark the UDP socket DSCP EF: `RawSocketOption.fromInt(RawSocketOption.levelIPv4, 1 /*IP_TOS*/, 0xB8)`
     (Wi-Fi WMM voice queue);
   - while connected, hold an Android Wi-Fi lock `WIFI_MODE_FULL_LOW_LATENCY` (fallback
     `WIFI_MODE_FULL_HIGH_PERF`) and keep the screen on: Wi-Fi power save can add 100+ ms spikes;
   - e-stop (G12 B button and on screen): send at once, repeat every 20 ms until the robot
     answers (today 250 ms, `teleop_client.dart:501`), never behind another pending command.
3. **REMOTE/AUTO switch on screen**: a big toggle on the drive screen from `state.mode`, sending
   `set_mode {mode: remote|auto}`; keep START and the stick takeover. Show why the robot does not
   move: `state.field` `stop`/`limited` = "Terhalang", `stale`/`blind` = "Sensor".
4. **Robot commands**: send `{"name": "robot_command", "args": {"name": "<name>"}}` when
   `welcome.commands` has `robot_command` (the bare name otherwise; the bridge takes both).
   Confirm `dock`/`undock` (they leave navigation mode) and move them off the main rail.
5. **Obstacle avoidance toggle in REMOTE** (Dharma PR #52), only when `welcome.commands` has
   `remote_avoidance`: `{"name": "remote_avoidance", "args": {"on": false}}` answers
   `remote obstacle avoidance off` with `data: {"on": false}`. Confirm before off ("Robot tidak
   berhenti untuk rintangan di mode Remote; e-stop dan batas kecepatan tetap aktif"). Off shows as
   `state.mode == "remote" && state.field == "off"`: red banner. The bridge restores it when the
   session ends.
6. **RAM in the info strip.** The bridge now puts the robot computer's load into `state.health`
   (the keys `SystemLoad.fromJson` already reads: `cpu`, `ram` in %, `ram_used`/`ram_total` in
   GB, `temp` hottest zone in C, `gpu` in % (Mali; may be missing)). `info_strip.dart:83-91`
   shows CPU/GPU/temp only: add `RAM <ram>%` (or `<ram_used>/<ram_total> GB`), caution colour
   at 90%.
7. **Delete a route**, only when `welcome.commands` has `delete_route`: in the routes screen
   (`route_row.dart` / `route_detail.dart`), a delete action with a confirm ("Hapus rute
   <file>?"), sending `{"name": "delete_route", "args": {"file": "<file from list_routes>"}}`.
   Answer ok `deleted <file>`; refused while that route is recording or being driven, or for an
   unknown file (show the message). Then send `list_routes` again. The bridge moves the file to
   the site's `routes/.deleted/`, so it can still be restored by hand.
8. **Rename a route**, only when `welcome.commands` has `rename_route`:
   `{"name": "rename_route", "args": {"file": "<file from list_routes>", "to": "<new name>"}}`.
   A name is 1-48 of `a-z`, `0-9`, `_`, `-` (the bridge adds `.csv`; a trailing `.csv` in `to`
   is accepted). In the dialog, lowercase the input and turn spaces into `_`; show the rule.
   Answer ok `renamed <file> to <new file>` with `data: {"file": "<new file>"}`; refused for a
   bad name, a name already taken, an unknown file, or a route recording or being driven. Then
   send `list_routes` again.
9. **Charging from a charging point** (Dharma docking, every robot), only when `welcome.commands`
   has `dock_start`:
   - Site/routes screen, "Set charging point here": `{"name": "mark_dock", "args": {}}`. The
     operator first parks the robot just in front of the dock, facing it; the bridge stores the
     robot's pose in the active site. Answer ok `charging point set` with
     `data: {"x", "y", "yaw"}`; refused when not localized or no site loaded. Confirm first.
   - Drive screen, a charging menu (not the main rail), each with a confirm:
     "Dock" `{"name": "dock_start", "args": {}}`: the robot drives to the charging point (normal
     safety), turns to its heading, then starts the robot's own charging program (S10: the
     vendor auto-charge) and leaves it alone. "Undock" `{"name": "dock_stop", "args": {}}`: the
     robot's own program leaves the dock and Dharma waits until it is done. "Batal"
     `{"name": "dock_cancel", "args": {}}`.
   - Show `state.docking` = `{"state", "message", "charging"}`; state is one of `idle`, `going`
     (to the charging point), `aligning`, `program` (the robot's own docking/charging program
     runs; Dharma does not interfere), `docked`, `undocking`, `failed`. A banner with the
     message while not `idle`; during `program` and `undocking` send no drive commands (sticks
     and mode switch off, the e-stop stays).
   - Move the raw `robot_command` `dock`/`undock` to an advanced menu.
   - The vendor's own charging also runs after a raw `dock`: whenever `state.docking.state` is
     `program` or `undocking` (the bridge derives it from the robot's charge state too), grey out
     the sticks, REMOTE/AUTO, Berdiri, Duduk, the gaits and Ambil kendali; keep the e-stop and
     warn that an e-stop aborts the robot's charging program. After undock ends, show "Dorong
     stik atau tekan Berdiri untuk jalan".
10. **Driving feel.**
    - Field words: `limited` shows "Diperlambat" (with the scale when the state carries one),
      only `stop` shows "Terhalang"; `stale`/`blind` "Sensor".
    - Default speed gear 2 (60%) instead of 30%.
    - An expo curve on the sticks (fine control near the centre, full speed at the end).
    - While the yaw stick dominates, snap a small forward/side value (below about 15% of full
      stick) to 0, so a turn in place stays a pure rotation (the robot's turning check is much
      tighter for a pure rotation).

11. **Fast remote, build 37.** Follow `docs/briefs/s10-fast-remote.md`: tasks A1-A8 in its
    section 7, in that order (STOP sent before any haptic or toast, then a burst; a red "STOP
    tidak terkonfirmasi" banner after 0.3 s without confirmation; the joystick at most every
    10 ms through one sender; JPEG only as a video fallback with zero playout delay; a timing
    log; how fast the Skydroid SDK answers; docs, tests, build 37). Its tasks B6-B10 are the
    work already on this branch: verify, do not redo. Phase 3 (the E2 STOP lane) only when the
    owner says the robot runs `dharma_estop`. No wire change before phase 3.

12. **More gaits from the robot.** Today the gait menu (`robot_offer.dart:54`) takes only the
    commands the catalog (`robot_actions.dart`) knows as a gait; an unknown `*_gait` from
    `welcome.robot_commands` lands among the other actions. Change that:
    - catalog entries, each with a glyph of its own (or the nearest one with an "R" mark):
      `basic_gait` "Gait dasar" / "Basic gait" (the vendor's regular walk, S10 and M20),
      `stairs_regular_gait` "Gait tangga reguler" / "Regular stairs gait" (S10),
      `high_obstacle_gait` "Gait rintangan tinggi" / "High obstacle gait" (M20 S);
    - any other robot command whose name ends in `_gait` or starts with `gait_` goes into the
      gait menu too, with a generic gait glyph and its name as the label, so a gait the robot
      adds later shows without an app update;
    - a gait answers like every `robot_command`: show a refusal's message as it comes (the
      driver refuses a gait while the robot moves or charges, and the vendor may refuse a
      regular gait under computer control);
    - tests: the menu lists the three new names with their labels, an unknown `foo_gait` and
      `gait_bar` land in the menu, `foo` does not.
    The robot offers these only after a test on the robot shows that the S10 keeps obeying
    Dharma in a regular gait; until then the welcome lists `flat_gait` and `stairs_gait` only,
    and the menu looks as it does today.

## Build and check

```bash
flutter pub get && tool/skydroid_sdk.sh fetch && flutter analyze && flutter test
flutter build apk --release
adb install -r build/app/outputs/flutter-apk/app-release.apk   # debug-key APK: uninstall the old one first
```

On the robot: every camera smooth over WebRTC; REMOTE toggle + sticks drive (after "Ambil
kendali" if the driver says control not held); Berdiri/Duduk/Gait datar answer; avoidance off/on
shows and clears the banner; RAM shows; a deleted route leaves the list, a renamed one shows its new name; e-stop stops at once.
