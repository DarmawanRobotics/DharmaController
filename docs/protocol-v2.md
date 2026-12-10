# Teleop protocol v2

How a handheld and a robot talk over UDP when the link must be private and authentic: every
message is sealed with keys that only the two of them hold, and a robot obeys a handheld only
after it has shown both a **key** and a **password**.

The layering follows IEC 60870-5-104: a datagram is an **APDU**, which is a fixed header (the
**APCI**) and, once the session is up, a sealed **ASDU** that says one thing (a type, why it is
sent, and its information objects).

v1 (JSON with a token in every message) stays as it is. Which one is spoken is a setting, never
a negotiation: a handheld with a key speaks v2 only, a handheld without one speaks v1 only.

- Reference implementations: `lib/protocol/v2/` (Dart, both ends) and
  `tool/dummy_robot/teleop_v2.py` (Python, the robot's end).
- Test vectors: `test/vectors/protocol_v2.json`, a whole session byte for byte.

## 1. What it protects

| | v1 | v2 |
|---|---|---|
| Reading the traffic (camera, map, state, commands) | anyone on the network | only the two ends |
| Driving the robot | whoever sees one datagram (the token is in it) | needs the key and the password |
| Changing or replaying a datagram | works | dropped |
| Recorded traffic after the key leaks later | readable | stays unreadable (forward secrecy) |

- **Key**: 32 random bytes, the same on the robot and on every handheld allowed to drive it.
  Written as 64 hex digits. It never travels; it keys the handshake.
- **Password**: the v1 token. It travels inside the sealed session open, so the robot can refuse
  a handheld that has the key but not the password, and say so.

Not covered: discovery beacons (section 8), the WebRTC video (its own HTTP connection, see
"Video" in section 5), and denial of service by someone who can drop or flood packets.

## 2. Datagram

One UDP datagram carries exactly one APDU. All numbers are little-endian.

```
+--------------------+---------------------------------------------+
| APCI, 16 bytes     | body                                        |
+--------------------+---------------------------------------------+
```

| Offset | Size | Field | Value |
|---|---|---|---|
| 0 | 1 | start | `0x68` |
| 1 | 1 | version | `0x02` |
| 2 | 1 | format | `0x00` I (information), `0x03` U (unnumbered) |
| 3 | 1 | control | I: `0x00`. U: the function (below) |
| 4 | 4 | session | the session's number, picked at random by the handheld |
| 8 | 8 | counter | number of this sealed APDU in its direction; `0` in `STARTDT` |

A v1 datagram starts with `{` (JSON) or `P` (a stream chunk), so one port can serve both.

| Format | Control | Name | From | Body |
|---|---|---|---|---|
| U | `0x07` | `STARTDT act` | handheld | Noise message 1, 48 bytes |
| U | `0x0B` | `STARTDT con` | robot | Noise message 2, 48 bytes |
| U | `0x0F` | `STARTDT rej` | robot | one reason byte, not sealed |
| U | `0x13` | `STOPDT act` | either | sealed, nothing inside (16 bytes) |
| I | `0x00` | information | either | a sealed ASDU |

An APDU is at most one UDP datagram (65,507 bytes). Streams are cut into segments of 1,200
bytes (section 6) so that their APDUs fit one network packet.

## 3. Handshake

`Noise_NNpsk0_25519_ChaChaPoly_SHA256` (Noise Protocol Framework, revision 34): each side
makes a fresh X25519 key for the session, and the 32-byte key is mixed in before anything else.

```
handheld                                              robot
   | STARTDT act   e, tag                               |   checks the key, keeps a waiting channel
   |--------------------------------------------------->|
   |                               STARTDT con   e, tag |
   |<---------------------------------------------------|
   | I  C_SO_NA_1 act   {name, k: password, streams}    |   checks the password, takes the session
   |--------------------------------------------------->|
   |                   I  C_SO_NA_1 actcon   {welcome}  |
   |<---------------------------------------------------|
```

- Prologue: the ASCII text `pashupati-teleop-v2`, then the 16 APCI bytes of the `STARTDT act`
  (so the version and the session number are part of what is authenticated). The prologue is a
  protocol constant: it keeps this text although the app is now called Dharma Controller.
- Payloads of both handshake messages are empty: each message is a 32-byte public key and a
  16-byte tag.
- After message 2 both sides split the transport keys: the first is the handheld's sending key,
  the second the robot's.
- A shared secret of all zero bytes ends the handshake.

**Refusals.** A `STARTDT act` that does not authenticate (another key) is answered with
`STARTDT rej`, reason `1`; one of another version with reason `2`. The reject carries the
session number of the request and is not sealed: a handheld takes it only for the handshake it
is waiting on, and only to stop trying and tell its user. A wrong password is refused inside the
session (section 5).

**Taking the session.** A handshake by itself changes nothing on the robot: it makes a waiting
channel (at most 8, for 10 s). The robot takes a channel for its session when a valid
`C_SO_NA_1 act` with the right password arrives over it. So a recorded `STARTDT act` played
again gets an answer nobody can use, and never takes the robot away from the handheld that is
driving. A handheld at the driver's own address replaces its session (it reconnected); one at
another address is told `busy` while the driver was heard in the last 3 s.

**Repeating.** The handheld repeats the same `STARTDT act` every 300 ms until answered, and the
robot gives the same answer to the same request. After 2 s without an answer the handheld starts
over with a new session number and a new key pair. Once it has the answer it repeats the session
open the same way.

**Coming back.** A handheld that has not had the robot's state for 1.5 s calls the link lost
and starts a new handshake every second. Until the robot has taken the new session the old one
stays as it was at both ends: an emergency stop pressed meanwhile goes out over it at once, and
is asked again in the new session. When the old session is heard again before the robot's
answer, the handheld keeps it and drops the handshake.

## 4. Sealed APDUs

Every APDU after the handshake is sealed with ChaCha20-Poly1305 (RFC 8439):

- key: the sender's transport key;
- nonce: four zero bytes, then the counter of the APCI (8 bytes, little-endian);
- associated data: the 16 APCI bytes;
- body: the ciphertext, then the 16-byte tag.

Each direction counts its sealed APDUs from 0, one by one, I and U alike. The receiver takes
each counter once and nothing more than 1,024 behind the highest it has taken (UDP reorders and
repeats); it marks a counter only after the tag matched. An APDU that fails any check is dropped
without an answer.

A session ends with `STOPDT act`, with a new handshake, or when the robot has not heard its
handheld for 3 s. The keys go with it. A sender must end the session before its counter reaches
2^63.

## 5. ASDU

```
+------+-------+----------------+-------+---------------------------------------+
| type | cause | common address | count | count x ( address, length, element )  |
| 1    | 1     | 2              | 1     |           2        2       length     |
+------+-------+----------------+-------+---------------------------------------+
```

- **type**: what the objects are (table below).
- **cause** of transmission: bits 0..5 the cause, bit 6 (`0x40`) negative (refused or failed),
  bit 7 reserved.

  | Cause | Name | Used for |
  |---|---|---|
  | 1 | periodic | state, camera, lidar, map, field view, NeuPAN's plan |
  | 3 | spontaneous | the route, when it changed |
  | 5 | request | the route, at the start of a session |
  | 6 | activation | everything the handheld asks |
  | 7 | activation confirmation | the robot took it (negative: refused) |
  | 10 | activation termination | the command ended (negative: failed) |

- **common address**: the robot's station address, `1` unless set otherwise; a handheld sends
  `0xFFFF` (whichever robot is at this address). A robot drops an ASDU for another station.
- **count**: the number of information objects, at least 1.
- **address**: which one of its kind the object is about; `0` while a robot has one of each.
- An ASDU with bytes left over, or too few, is dropped.

| Type | Name | Direction | Element | Cause |
|---|---|---|---|---|
| 1 | `M_RS_NA_1` robot state | robot | JSON, the fields of v1 `state` | 1 |
| 2 | `M_CF_NA_1` camera frame | robot | segment of a JPEG | 1 |
| 3 | `M_LS_NA_1` lidar scan | robot | segment of the points (int16 x, y, z in cm) | 1 |
| 4 | `M_RP_NA_1` route points | robot | segment of the v1 route JSON | 3, 5 |
| 5 | `M_LM_NA_1` lidar map | robot | segment of the map's points (int16 x, y, z in cm) | 1 |
| 6 | `M_FV_NA_1` field view | robot | segment of the field view JSON | 1 |
| 7 | `M_NP_NA_1` NeuPAN's plan | robot | segment of float32 x, y pairs (m, map frame) | 1 |
| 8 | `M_SC_NA_1` side camera points (**proposed**) | robot | segment of the side camera JSON | 1 |
| 45 | `C_JS_NA_1` joystick | handheld | 3 x float32: vx m/s, vy m/s, wz rad/s | 6 |
| 46 | `C_PT_NA_1` pan-tilt-zoom | handheld | 3 x float32: pan, tilt, zoom, each -1..1 | 6 |
| 47 | `C_NC_NA_1` named command | both | JSON | 6, 7, 10 |
| 48 | `C_SS_NA_1` stream selection | handheld | JSON, the fields of v1 `streams` (and the layers' `map`, `field`) | 6 |
| 100 | `C_SO_NA_1` session open | both | JSON | 6, 7 |
| 104 | `C_TS_NA_1` test | both | uint64, milliseconds | 6, 7 |

A receiver ignores a type it does not know. Types 1..44 are for the monitor direction (robot to
handheld), 45..127 for the control direction and its confirmations.

**Session open (100).** Activation: `{"name": "<handheld>", "k": "<password>", "streams":
{...}}`. Confirmation: the fields of v1 `welcome`. Negative confirmation:
`{"reason": "denied"}` (wrong password) or `{"reason": "busy", "msg": "<who drives>"}`; the
channel is gone after it.

**Video.** The confirmation's `video` field offers the robot's camera over WebRTC (MediaMTX,
WHEP: `POST http://<host>:<port>/<path>/whep`). Every field but `port` and `path` is optional:

```json
"video": {"host": "10.21.33.103", "port": 8889, "path": "video4",
          "paths": {"front": "video4", "rear": "video0", "left": "video2", "right": "video6"},
          "user": "<video user>", "token": "<video password>"}
```

| Field | Meaning |
|---|---|
| `port` | MediaMTX's WebRTC port, 1..65535. Without a valid one there is no WebRTC video. |
| `path` | The default camera's path: segments of `A-Z a-z 0-9 _ . ~ -` joined by `/`, no `.` or `..`. Without a valid one there is no WebRTC video. |
| `host` | The address of MediaMTX: an IPv4 address or a host name (`A-Z a-z 0-9 . -`), no scheme, port or path. Absent or invalid: the address the teleop link uses. |
| `paths` | The path of each camera, by the camera ids of `cameras`, with the rules of `path`. An invalid entry is dropped. A camera with a path plays over WebRTC; the others come as JPEG frames. Without `paths` only the default camera plays over WebRTC, on `path`. |
| `user`, `token` | Video credentials of their own for MediaMTX, apart from the password. |
| `auth` | `"none"`: MediaMTX needs no credentials to read the video. Any other value counts as absent. |

The WHEP request goes over HTTP. It authenticates with Basic auth as `user` and `token` when the
robot names both; else it carries no credentials at all (no `Authorization` header) when `auth`
is `"none"`; else it authenticates as `teleop` with the password. A sealed session sends the
password only inside it, so the handheld asks for WebRTC in a sealed session only when the robot
names video credentials of its own or `"auth": "none"`; otherwise the camera comes as JPEG frames
inside the session. The video credentials travel in the clear on the robot's network and the
video itself is not sealed: they open the cameras only, never the driving. With `"auth": "none"`
anyone on the robot's network can watch the cameras; driving still takes the key and the
password.

**Layers.** The confirmation's `layers` lists what the robot draws on the handheld's map
besides the route and the trail: `lidar` (the live scan, type 3), `map` (the map of its
registered clouds, type 5) and `field` (its protective field's view, type 6), e.g.
`"layers": ["lidar", "map", "field"]`. A robot whose odometry is not FAST-LIO (`method:
external`) lists no `map`. An older bridge sends no `layers`: the handheld shows the live scan as
before, no layer switches, and asks for nothing new.

- *Asking.* The session open's `streams` and the stream selection take the booleans `map` and
  `field`; a key left out keeps its value, and a session wants neither until it asks. `lidar`
  stays the key of the live scan. The handheld sends `map` and `field` only to a robot that
  lists them: in the session open once the same robot (address and port) listed them in this run
  of the app, else in a stream selection right after the welcome. A robot that lists none gets
  exactly the keys of before. The driver switches each layer on the map: Peta (map), LiDAR (the
  live scan, also kept under the display setting for lidar points) and Field, all on by default
  and kept per robot. A layer is off while the map is not on screen: a page over the drive
  screen (a dialog does not count), or the app in the background, which ends the session.
- *Map (5).* Segments (section 6) of int16 x, y, z in cm, little-endian, 6 bytes a point, no
  header, in the map frame: at most 12,000 points, every 2 s while the map changes and every 10 s
  while it does not. Each frame is the whole map: it replaces the one before, never added to
  (also when the robot re-anchors its map), and an empty frame clears it. A frame that stays
  incomplete is lost alone: the handheld keeps the map before. No map comes while the robot is
  not localized. The handheld draws it under everything else through the view's transform, grey
  (`#9AA0A6` at 50 %, 2 px), the higher points lighter, and forgets it when the state's `site`
  changes.
- *Field view (6).* Segments of one JSON object (UTF-8) in the robot frame, metres and radians,
  2 Hz, at most 64 KB:

  ```json
  {"t": "field", "state": "limited", "speed": 0.6, "heading": 0.0, "stop": 0.3, "limited": 1.22,
   "stop_zone": [[-0.4, -0.38], [0.7, -0.38], [0.7, 0.38], [-0.4, 0.38]],
   "limited_zone": [[-0.4, -0.38], [1.62, -0.38], [1.62, 0.38], [-0.4, 0.38]],
   "points": [[1.5, 0.1, 1], [3.0, 1.0, 0]], "blind": [], "sector": 0.0175,
   "settings": {"margin": 0.07, "remote_margin": 0.05, "lateral_margin": 0.06,
                "yaw_margin": 0.15, "in_remote": true}}
  ```

  | Key | Meaning |
  |---|---|
  | `t` | `"field"` |
  | `state` | `off`, `clear`, `limited`, `stop`, `stale` or `blind` |
  | `speed` | m/s the robot moves at |
  | `heading` | rad, where it moves in its own frame; `null` while it stands |
  | `stop`, `limited` | m, how far ahead each zone reaches |
  | `stop_zone`, `limited_zone` | the zones as polygons of `[x, y]` |
  | `points` | `[x, y, level]`: level 0 seen, 1 slows the robot, 2 stops it |
  | `blind` | rad, the centres of the sectors the field cannot see |
  | `sector` | rad, the width of one sector |
  | `settings` | the field's size in use now (see "Protective field size"): `margin`, `remote_margin`, `lateral_margin` (m), `yaw_margin` (rad), and `in_remote`, true while the REMOTE margin is the one in use; absent from an older robot |

  The handheld drops a view with another `t` or a `state` it does not know. It draws the view over
  the robot at its newest pose, and around the robot while it is not localized. Zones: both green
  (`#30A46C`, fill 10 %, line 40 %) while `clear`; else the limited zone yellow (`#F6C343`, fill
  15 %, line 60 %) and the stop zone red (`#E5484D`, fill 20 %, line 70 %, stronger while `stop`);
  none while `stale` or `off`. Points: level 1 amber (4 px), level 2 red (5 px) with a halo, level
  0 left to the live scan. Blind sectors: red hatched wedges from the robot out to 1.5 m, each
  centre ± `sector`/2, neighbours as one. Order: the map, the live scan, the trail, path shift's
  lane and band, the route, the site's tags,
  the zones, the blind wedges, the points, NeuPAN's plan (7), the robot on top. For 2 s after a
  view came its `state` counts over the state's `field` (a blind field: the view says `blind`
  where the state says `stale` for older handhelds). A banner says it: `limited` "Melambat: ada
  halangan di depan", `stop` "Berhenti: halangan di zona stop", `blind` "Sensor tidak melihat
  sebagian arah" (the robot does not move into those directions in AUTO, at most 0.15 m/s in
  REMOTE), `stale` "Tidak ada data safety scan: robot berhenti", `off` "Field mati: hindari
  halangan sendiri" (in REMOTE with obstacle avoidance off its own banner says it), `clear` none.
  While the robot's own charging program runs (`docking.state` `program`) the state's `field` is
  `off`: the handheld says "Mengisi daya" (Charging) and draws no zones.
- *Still and moving points, and why* (docs/briefs/s10-static-pivot.md; **not built on the robot
  yet**). Two optional keys: `"static": [true, false]`, booleans parallel to `points` (same
  length and order), `true` a still obstacle, present only while the `static_pass` feature is on
  and the robot knows which points are still; and `"why": "turn: needs 0.65 m, has 0.55 m
  front-right"`, a short English text, present only with `state` `stop` or `limited`. A `static`
  of another length than `points`, or not all booleans, is ignored; without it the points draw
  as before. With it the still points draw grey-blue (`#8FA6BF`, `#52677F` on the light look),
  with a halo at level 2, the moving ones in the field's colours, and the big map shows a legend
  "diam / bergerak". `why` shows under the banner's state, in the robot's English, changing at
  most once a second; a `why` with another state is ignored.
- *Layer state.* The robot state carries `layers`:
  `{"lidar": {"state": "ok"}, "map": {"state": "waiting", "points": 0, "voxel": 0.25, "reason":
  "no map -> odom yet: ..."}, "field": {"state": "ok"}}`. `state` is `off` (not wanted), `ok`
  (sent lately), `waiting` (wanted, nothing to send yet) or `unavailable` (the robot has no such
  layer). The map adds `points` (voxels kept), `voxel` (m) and, while waiting or unavailable,
  `reason` (English, one line). The handheld shows `waiting` and `unavailable` of a layer
  switched on as a small chip among its notices, the reason in its own words where it knows it
  ("Peta belum tersedia: belum terlokalisasi"), never as an error.
- *Side camera (8), proposed for the robot side: not built on the robot yet.* A robot with side
  cameras lists `side_camera` in `layers`. The session open's `streams` and the stream selection
  take the boolean `side_camera`, sent only to a robot that lists it; the handheld asks for it
  only while the driver switched "Kamera samping" on, which is off at the start of every session
  and never kept per robot. Segments (section 6) of one JSON object (UTF-8), robot frame (the
  field view's frame and units), about 2 Hz, at most 200 points:
  `{"layer": "side_camera", "points": [[0.62, -0.71], [0.64, -0.73]], "near": [false, true]}`.
  `near: true` marks an obstacle somewhere between the body and that point (the camera saw the
  floor there already blocked). A frame without points clears the layer, a frame with another
  `layer` is dropped, and the handheld forgets the points 2 s after the last frame. It draws them
  purple (`#E879F9`, `#A21CAF` on the light look), the `near` ones hollow, over the field view and
  under NeuPAN's plan; they are information only, never a field stop. The handheld switches
  the layers in Settings > Tampilan (Display), "Lapisan peta".
- *v1.* v1 has no stream id for the map or the field view, and gets none: a v1 session carries
  neither, its `streams` have no `map` or `field`, and the handheld shows no layer switches.

**Named command (47).** Activation: `{"id": <int>, "name": "<command>", "args": {...}}`,
repeated until answered. Confirmation (7): `{"id": ...}`, the robot is running it. Termination
(10): `{"id": ..., "msg": "...", "data": ...}`, positive when it worked. A quick command is
answered with the termination alone. The robot remembers its answers by id for the session and
repeats the answer when the command arrives again. The handheld repeats an unanswered command
every 250 ms, and one the robot is running every second until its termination.

An emergency stop (`estop`) goes out ahead of any other command. A zero joystick and the stop go
at once; while the robot has not answered, both go again at +5 and +10 ms (the same id in new
datagrams, under new counters); then the stop goes on every 20 ms tick until the robot runs it,
then every second until its termination. That is five sends in the first 50 ms, whatever the
tick's phase. A stop not settled is asked again when the link comes back (a new session, or the
state again). The handheld counts a stop as engaged only by its positive termination
(`e-stop engaged`) or a state with `"estop": true`; the confirmation (7) alone is not enough.
Without either 300 ms after the press, or at once when nothing could be sent, it says the STOP
is not confirmed and offers the release (`estop_release`) while the link is up and the state
shows no e-stop. A stop drops an `estop_release` the robot has not answered yet: it is not
repeated after the stop, and a late answer to it releases nothing on the handheld's side.

- **Robot driver commands.** When the welcome's `commands` has `robot_command`, the handheld
  sends a command of the robot's driver (one of `robot_commands`) inside it:
  `{"name": "robot_command", "args": {"name": "<driver command>"}}`. Otherwise it sends the
  driver command by its bare name. A Dharma bridge takes both. A driver command whose name ends
  in `_gait` or starts with `gait_` is a gait: the handheld lists it in its gait menu, apart from
  the other actions, labelled by its name when it does not know it (`foo_gait` reads "Foo gait"),
  so a gait a driver adds later shows without an update of the handheld.
- **Obstacle avoidance in REMOTE.** When the welcome's `commands` has `remote_avoidance`,
  `{"name": "remote_avoidance", "args": {"on": false}}` turns the robot's obstacle avoidance off
  for driving in REMOTE (`"on": true` turns it on again); the answer says so, e.g.
  `remote obstacle avoidance off` with `"data": {"on": false}`. While it is off the state reads
  `"mode": "remote"` with `"field": "off"`; the e-stop and the speed limits stay. The bridge turns
  it on again when the session ends.
- **Deleting a route.** When the welcome's `commands` has `delete_route`,
  `{"name": "delete_route", "args": {"file": "<file from list_routes>"}}` answers ok
  `deleted <file>`: the bridge moves the file to the site's `routes/.deleted/`, where it can be
  restored by hand. It refuses while that route is being recorded or driven, and for a file it
  does not know. The handheld lists the routes again after it.
- **Renaming a route.** When the welcome's `commands` has `rename_route`,
  `{"name": "rename_route", "args": {"file": "<file from list_routes>", "to": "<new name>"}}`
  renames the route's file. A name is 1-48 of `a-z`, `0-9`, `_` and `-`, starting with a letter
  or a digit (Dharma's `^[a-z0-9][a-z0-9_-]{0,47}$`); the bridge adds `.csv`
  (a trailing `.csv` in `to` is accepted). The answer is ok `renamed <file> to <new file>` with
  `"data": {"file": "<new file>"}`; the bridge refuses a name that breaks the rule or is taken, a
  file it does not know, and a route being recorded or driven. The handheld types the name in
  lowercase with `_` for a space, shows the rule, and lists the routes again after it.
- **The charging point.** When the welcome's `commands` has `mark_dock`,
  `{"name": "mark_dock", "args": {}}` keeps the robot's pose now as the active site's charging
  point: the driver has parked it just in front of the dock, facing it. The answer is ok
  `charging point set` with `"data": {"x", "y", "yaw"}`; the bridge refuses when the robot is not
  localized or no site is loaded. The handheld asks first.
- **Sites.** A site is one place the robot works, one per mall: the robot's directory
  `<sites_dir>/<site>` with its map (`map.yaml`), tag poses, charging point
  (`charging_point.json`) and `routes/*.csv`. Exactly one site is active, the one the robot's site
  manager names; routes are recorded into, listed from and loaded from the active site only. A
  site's name is 1-48 of `a-z`, `0-9`, `_` and `-`, starting with a letter or a digit (the rule of
  a route's name without `.csv`).
  - *Offer.* A bridge with sites offers all of `list_sites`, `load_site`, `mapping_start`,
    `mapping_save`, `mapping_stop`, `rename_site` and `delete_site`; a part of the robot's stack
    that does not run makes a command fail, it never leaves the list. Such a bridge also takes
    `site` in `list_routes` and `route_info`, refuses another site in `load_route`,
    `delete_route` and `rename_route`, guards `nav_start` and `nav_resume`, and sends the state's
    `site`. The handheld shows each control only when its command is offered (`Welcome.has`): the
    grouped sites page on `list_sites`, the mapping tools of the drive screen on `mapping_stop`
    (Save also on `mapping_save`). The beacon does not change, and no site name goes out in the
    clear.
  - *Answers.* As every named command: `msg` is one line without a file system path, and a
    negative answer carries no data. While the robot's control status is missing or stale, all
    seven are refused like every command but STOP (`no control status`, `control status stale`).
    A part of the stack that does not run: `<service> is not available` (e.g. `site/load is not
    available`); no answer in time: `<service> did not answer`. `load_site` (of another site, or
    with `origin`) and `mapping_start` first answer `running` (confirmation 7) and end within 67 s,
    `mapping_save` and `mapping_stop` (`running` first too) within 65 s: the site manager may take
    seconds for each call. The handheld waits 90 s after `running`. `list_sites`, `rename_site`
    and `delete_site` end at once. The stack's own words come
    cleaned: their first line, every path cut to its last part (`saved map.yaml: 812x640,
    1234 m2`); a service name such as `mapping/stop` stays. A bad name is refused with `site must
    be a site name: a-z 0-9 _ -, 1-48, starting with a-z or 0-9` (`to` for `rename_site`'s
    target), a flag that is no JSON boolean with `<flag> must be true or false`.
  - *Busy rule.* `load_site`, `mapping_start`, `rename_site` and `delete_site` are refused, the
    first match winning: `a route is running: stop it first` (navigation `JOINING`, `FOLLOWING`,
    `APPROACHING`, `DWELLING`, `PAUSED` or `BLOCKED`; `OFF_PATH`, `GOAL_REACHED`, `FAILED`,
    `NO_PATH` and an inactive follower are not running), `a route is being recorded: stop the
    recording first`, `the robot is docking: wait for it or stop docking first` (every docking
    phase: the state's `docking` is `going`, `aligning`, `program`, `docked` or `undocking`) or
    `the robot's charge task runs (<state>)`, `mapping <site>: stop mapping first`, `a site change
    is running: wait for it` (a `load_site` or `mapping_start` of this bridge has not ended),
    `tags are being recorded: wait for record_tags`. They are refused too while a patrol from the
    dock runs (below); the handheld's own rule counts that first. A site change or `record_tags`
    whose session ended runs on without an answer and holds the rule until it ends. STOP, driving in REMOTE,
    `list_sites`, `mapping_save` and `mapping_stop` are never blocked, and not being localized
    blocks nothing.
  - `list_sites {}` answers ok `<n> sites` with `"data"` a list sorted by name, e.g.
    `[{"site": "mall_a", "active": true, "map": true, "mapped": 1765262400.123, "routes": 4,
    "dock": true}, ...]`: `active` as the site manager says (all false before it is heard), `map`
    whether `map.yaml` exists, `mapped` its time in seconds since the epoch (only with a map),
    `routes` the route files as `list_routes` counts them, `dock` whether the charging point
    exists. The robot's trash and invalid names are never listed; a list too long for one answer
    is thinned, the active site always kept.
  - `load_site {"site": s, "origin": false}` makes `s` the active site: the site manager restarts
    localization with its map, tags and charging point. Refused, in this order: the name, the
    flag, `no site status: the site manager does not run`, `no site <s>`, the busy rule. For the
    active site, `origin` false answers ok `<s> is already the active site` and `origin` true only
    localizes (`<s> localized at its start point`, or negative with the reason). Otherwise it
    answers `running`, loads the site, then with `origin` localizes at the site's start point,
    and answers ok `loaded <s>`, `loaded <s>, localized at its start point` or `loaded <s>, not
    localized: <reason>` (still loaded). `"data": {"site": s, "localized": bool}`; `localized`
    says this command set the pose at the start point, the state's `localization` stays the
    truth. `origin` true is the operator's word that the robot was switched on at the site's start
    point, where the frame of a site mapped from the boot pose begins (the S10 with
    `assume_start_origin`). The follower keeps its old route: `nav_start` and `nav_resume` refuse
    it until a route of `s` is loaded.
  - `mapping_start {"site": s, "reset": false}` maps `s`, which becomes the active site. Refused:
    the name, the flag, no site status, the busy rule, and `<s> is not the active site: load it
    first, or map it again from the start` for an existing site that is not active without
    `reset`. It answers `running`, then the site manager's answer (ok with `"data": {"site": s}`,
    or negative, e.g. a map that cannot be continued in this run). A new name maps a new site from
    where the robot stands (on the S10 its frame is where the robot was switched on); the active
    site without `reset` continues its map where the site manager can (on the S10 only in the same
    run); `reset` true archives the site's map, tag poses, charging point and all its routes, then
    maps it from the start.
  - `mapping_save {}` saves the map: ok `map of <s> saved` with `"data": {"site": s}`; refused
    with `not mapping: start mapping first`.
  - `mapping_stop {"save": false}` stops mapping; never refused by the busy rule. With `save` true
    it saves first, and a failed save ends it negative with mapping going on. Ok `map of <s>
    saved, mapping stopped`, else the site manager's answer (`mapping stopped`, `not mapping`),
    with `"data": {"site": s or "", "saved": bool}`. Without saving, the map since the last save is
    lost; `s` stays the active site (a new site then has no map).
  - `rename_site {"site": s, "to": t}` renames a site that is not active, never over another
    one. Refused: the names, no site status, `no site <s>`, `<s> is the active site: load
    another site first`, `<s> already has that name`, `<t> already exists`, the busy rule. Ok
    `renamed <s> to <t>` with `"data": {"site": t}`; `<s> could not be renamed` on a file system
    error.
  - `delete_site {"site": s}` moves a site that is not active to the robot's trash
    (`<sites_dir>/.deleted/<s>`, `-1`, `-2`... when taken): it is never listed again and can only
    be restored by hand on the robot. Refused: the name, no site status, `no site <s>`, `<s> is
    the active site: load another site first`, the busy rule. Ok `deleted <s>` with
    `"data": {"site": s}`; `<s> could not be deleted` on a file system error.
  - *Routes of a site.* `list_routes {"site": s}` and `route_info {"file": f, "site": s}` of
    another site read its routes (ok `<n> routes in <s>`, the same data as today); without
    `site`, or with the active one, as today; `no site <s>` for a missing one. `load_route`,
    `delete_route` and `rename_route` with a `site` that is not the active one are refused with
    `<s> is not the active site: load it first`. `load_route`, `delete_route`, `rename_route`,
    `record_start` and `record_tags` wait while a site change runs (`a site change is running:
    wait for it`): the robot's routes directory follows its active site, which changes before
    `load_site` answers. `nav_start` and `nav_resume` are refused with `the loaded route is not of
    <s>: load one of its routes first` after a site change (back on a site used before too) or a
    new map of the active site, until a route of the active site is loaded: the follower keeps its
    route, also one the robot gave it itself (docking, the planner). `nav_stop` and `nav_pause`
    never are.
  - The handheld lists the sites with the active one first, its routes under it, another site's
    routes when it is opened. It sends the active site's name as `site` with `load_route`,
    `delete_route` and `rename_route`, so that the robot refuses them once another site is
    active, and keeps them waiting while its own `load_site` or `mapping_start` runs. Switching
    asks whether the robot was switched on at the site's start point (`origin`), unless the robot
    localizes from tags; it forgets the route it drew, which belongs to another map. An answer
    `loaded <s>, not localized: <reason>` to `origin` true shows the reason (in the handheld's
    words) and points to setting the start point again. A new site is named, confirmed, then
    mapped with `mapping_start`; while the state carries `mapping` the drive screen shows the
    mapper's figures and Save, Finish (`mapping_stop {"save": true}`) and Discard
    (`mapping_stop {"save": false}`, after a confirmation drawn as a deletion). It shows the
    robot's refusals in its own words, and greys out what the busy rule would refuse as far as
    the state tells.
- **Tags of a site.** When the welcome's `commands` has `record_tag`, `edit_tag` or
  `delete_tag` (docs/briefs/tag-record.md), the operator records the active site's AprilTags one
  at a time from the sites page, by name, marker id and size; each site has its own. Every tag is
  `tag36h11`: the handheld never asks for a family and never sends one.
  - *State.* The state carries `"tags": [{"name": "Pintu lobby", "frame": "tag36h11:5", "id": 5,
    "family": "tag36h11", "size": 0.162, "role": "", "surveyed": true, "x": 3.214, "y": -1.07,
    "yaw": 1.571}, ...]`, the active site's tags sorted by name, at most 50, absent until the
    robot knows them; it changes when a tag is recorded, edited or deleted and when another site
    is loaded. `size` is the edge of the black square in m; `role` is `""` or `"dock"` (the
    charger's tag, at most one per site); `surveyed` says the tag has a saved map pose, and only
    then `x`, `y` (m, map frame) and `yaw` (rad, the way the printed tag faces) are there.
    `frame` is the robot's own key: the handheld shows it nowhere and never sends it. Absent, the
    handheld knows nothing of the site's tags; an empty list is none. An entry without a name,
    a whole `id` or a numeric `size` is left out. (An older robot's `tags`, rows of an id and the
    corners of a tag in the camera picture, are still read as before.)
  - `record_tag {"name": "Pintu lobby", "id": 5, "size": 0.162, "role": "dock"}`: `name` 1-48
    characters, no line break, no space at either end, unique in the site; `id` an integer
    0..586 not used by another tag of the site; `size` m, 0.01..2.0; `role` optional (`""` or
    `"dock"`; left out, a new tag has none and an old one keeps its own); `replace` optional
    (true declares an existing name anew with another id or size; the handheld does not send it).
    The robot waits up to 10 s for the tag to come into a camera's view (at most 4 m away), then
    records it for 2 s, and answers only then, without `running` first: the handheld waits 70 s
    for this answer (the client's per-command timeout, counted from the first send). Ok with a
    message such as `Pintu lobby recorded as tag36h11:5 from 18 detections (0.4 cm, 0.3 deg)`
    and `data` the saved tag (as in `tags`, plus `z`). `<name> declared but not recorded: <why>;
    record_tag again to record it`: the tag stays in the list with `surveyed: false`. Refused
    before anything: no active site, `not localized: localize first, a tag is saved as a map
    pose`, a site change or another recording running, the name or id taken, a second dock tag,
    an existing name with another id or size without `replace`, a bad arg.
  - `edit_tag {"name": "Pintu lobby", "to": "Pintu depan"}`: `name` the tag, and any of `to` (a
    new name, the pose kept), `id`, `size`, `role`. A new `id` or `size` clears the pose:
    `<name> changed, not surveyed any more: record it again`. Refused: `no tag <name>`, `<to> is
    the name of another tag`, the rules above.
  - `delete_tag {"name": "Pintu depan"}` removes the tag and its pose from the site; refused with
    `no tag <name>`. The older `record_tags` (every tag in view) stays; the handheld's page does
    not use it for this.
  - *The handheld.* Under the active site's tools, a **Tag** list (each control only when its
    command is offered): per tag its name, `ID 5 · 16.2 cm`, a "Dock" badge for the charger's,
    and "Tersimpan" (surveyed) or "Belum direkam"; "Belum ada tag" for an empty list. "Tambah tag"
    opens a form: Nama, ID (0-586), Ukuran in cm (of the black square, sent as cm / 100 m), the
    box "Tag charger (dock)", the hint "Arahkan kamera depan robot ke tag, jarak < 4 m", and
    **Rekam**, on only while the state says it is localized (`localization` neither empty nor
    `none`), else "Lokalisasi dulu" beside it. The form checks the rules above first, the name and
    id against `tags` and one dock tag per site, each error under its field; nothing goes while
    one is broken. While `record_tag` runs the form shows a spinner, "Mencari tag…", with Rekam
    and Batal off. A tapped row opens its edit sheet (the same fields, Simpan, Hapus): Simpan sends
    `edit_tag` with only what changed; Hapus asks "Hapus tag <name>?" first. Answers: a refusal
    stays in the form or sheet word for word; an ok closes it and shows the robot's message; the
    two answers above (declared but not recorded; changed, not surveyed any more) show as a warning
    with "Rekam ulang", which sends `record_tag` again (the same arguments, or the tag's name, id
    and size after the edit). The map draws each surveyed tag at `x`, `y`: a small violet square
    turned the way it faces, a tick from its middle along `yaw`, and its name (the big map only);
    above the route, below the field's zones and the robot, painted again only when `tags`
    changes.
- **Charging from the charging point.** When the welcome's `commands` has `dock_start`:
  `dock_start` (the robot walks to the charging point with its normal safety, turns to its
  heading, then starts the robot's own charging program and leaves it alone), `dock_stop` (the
  robot's own program leaves the dock; the bridge waits until it is done) and `dock_cancel`, each
  with `"args": {}`. The handheld asks before each. The state carries
  `"docking": {"state", "message", "charging"}`, `state` one of `idle`, `going`, `aligning`,
  `program`, `docked`, `undocking`, `failed`. While it is `program` or `undocking` (the bridge
  also derives it from the robot's charge state, e.g. after a raw `dock` driver command) the
  handheld sends no joystick, no `set_mode`, no `nav_start`, `dock_patrol` or `nav_resume` and no
  robot action
  but the motor stop and the robot's own `dock`, `undock`, `charge` and `exit_charge`; the e-stop
  stays, and aborts the robot's charging program, and `nav_pause`, `nav_stop`, `dock_stop` and
  `dock_cancel` still go. A stick still pushed when it ends drives only after it rested once, and
  a touch stick held through it only after the thumb lifted.
- **A patrol from the dock.** When the welcome's `commands` has `dock_patrol` (offered exactly
  when `dock_start` is): `{"name": "dock_patrol", "args": {}}` runs the whole patrol in the
  bridge. The robot's own program leaves the dock, the loaded route runs, then docking drives to
  the active site's charging point and starts the robot's charging program. It answers `running`,
  then ok `dock patrol started: leaving the dock` (it was on the dock) or `dock patrol started:
  the route runs, then docking` (it was not). A refusal comes before anything moves, in one line
  shown as it is (`no route loaded: load_route first`, `the active site has no charging point:
  mark_dock sets it`, `a dock patrol is running: nav_stop ends it`, the busy rule's words, ...);
  a failure after its first step says which (`undocking failed: <why>`, `starting the route
  failed: <why>`, or how it ended meanwhile).
  - The state carries `"dock_patrol": {"phase", "message", "route"}` once a patrol from the dock
    ran since the bridge started (absent before). `phase` is `undocking`, `starting`,
    `patrolling`, `returning` or `docking` while it runs, and `docked`, `failed` or `cancelled`
    once it ended: the last one is kept until the next, so an end phase is no running patrol, and
    neither is a phase the handheld does not know. `message` says what the phase waits for
    (`waiting to start the route: REMOTE mode`), docking's words while docking drives, or why it
    ended (`ended by nav_stop`, `the route ended OFF_PATH: ...`); `route` is the route file.
    `docking` and `nav` keep their meaning beside it.
  - `nav_stop` (End) ends it in every running phase as `cancelled`: it stops the route and cancels
    docking, and the robot stays where it is; `dock_cancel` does the same. STOP ends it as
    `failed`, `e-stop engaged`. `nav_pause` and `nav_resume` work during `patrolling` as on any
    route. While it runs `nav_start` and a second `dock_patrol` are refused with `a dock patrol is
    running: nav_stop ends it`, and so are site changes.
  - The handheld shows a toggle "Mulai & akhiri di dock" (Start & end at the dock) right before
    Start. It is on while the robot rests on the dock (`docking.state` `docked`, or
    `docking.charging` true); a tap sets it for the next start only, and a start, a new session
    or another robot forgets that. With it on, Start sends `set_mode {"mode": "auto"}` in REMOTE,
    then `dock_patrol {}` instead of `nav_start`, with the charging lock and the confirmations of
    any start. It never chains `dock_stop`, `nav_start` and `dock_start` itself. While it runs a
    banner shows the phase, `message` and `route`, the bar has End (`nav_stop`) in every phase,
    Pause and Resume only in `patrolling`, and no Start. A change from a running phase to an end
    phase shows one notice for 10 s (`failed` with its `message`), with "Kembali ke dock" (Back
    to the dock, `dock_start`, asked first) after `failed` or `cancelled` when the robot offers
    `dock_start`; an end phase a session finds at its start shows none.
  - *A lost link.* The sequence runs in the bridge: a lost link does not stop it, and the robot
    finishes the route and docks. A new session drops the command's answer, so after a reconnect
    the handheld takes the phase from the state's `dock_patrol` and never waits for the answer:
    an answer lost that way is no failure while the state shows the patrol running. A run seen
    before the link went still gets its end notice when the state shows the end.
- **Protective field.** The state's `field`: `clear`, `limited` (an obstacle slows the robot;
  `speed_scale`, 0..1, says how much of the asked speed it keeps, when the bridge sends it),
  `stop` (an obstacle stops it), `stale` or `blind` (no scan to trust), `off`. A robot that
  lists the `field` layer also sends what the field sees (the field view, "Layers").
- **Protective field size.** `{"name": "field_size", "args": {"lateral_margin": 0.06}}` changes
  the field's size, permanently. The arguments are all optional, and only the ones given
  change: `margin` (m, 0..2, the gap kept ahead of the body in AUTO), `remote_margin` (m, 0..2,
  the same in REMOTE), `lateral_margin` (m, 0..1, extra width beside the body, both sides) and
  `yaw_margin` (rad, 0..1, how far a turn stops short of a contact). `"args": {}` only reads
  them. The ok answer's `data` is always the four sizes after the command, with `saved` after a
  change: `{"margin": 0.07, "remote_margin": 0.05, "lateral_margin": 0.06, "yaw_margin": 0.15,
  "saved": true}` ("protective field size set and saved"); a refusal says why (an unknown name,
  not a number, out of range, the mux's own reason), and the handheld shows it as the robot says
  it. The sizes are permanent (Dharma #74): the robot stores them in `~/.dharma/tuning.yaml` and
  reads them at every start, so they outlast the session, the app and a restart of Dharma and of
  the robot (the robot profile's sizes are only the defaults under them). `saved: false`
  (message `protective field size set, not saved: <reason>`) means the sizes apply now but are
  lost at the next restart; `saved: true` or no `saved` means nothing more. `"args": {"reset":
  true}`, alone, removes the saved sizes: the answer is `saved sizes removed: the robot
  profile's apply after Dharma restarts`, and the sizes in use stay until Dharma restarts. The command is always in the welcome's
  `commands`; the field view's `settings` (6) say the sizes in use at any time, also after a
  change by someone else or a restart, and they are the truth, not what the handheld last sent.
  The handheld offers it only when the welcome lists `field_size` and the robot offers the
  `field` layer: a Field tab in its settings (Settings > Field, after Patroli), not on the drive
  screen. Opening the tab sends `field_size {}` and shows the sizes read then (the answer's
  `data`, or the view's `settings` when they come first; the layers are off while the settings
  cover the drive screen, so mostly the answer). Four steppers, − and + a glove's square, 1 cm
  (the turn 1°, shown in degrees, sent in radians) within the ranges, each with the size in use
  and the change; the front gap in use is marked by `in_remote` when the view says it, else by
  the state's `mode`, and metre sizes below 0.05 m are amber (the robot ignores its own legs up
  to 0.05 m beside the body). "Terapkan" (Apply) sends the changed sizes only; "Reset ke profil"
  (Reset to profile) asks first, then sends `{"reset": true}` alone, whatever the sizes; both are
  off while the robot is asked, and the tab says it asks as the path controller's switch does.
  After an answer the tab shows the answer's `data` (the view's `settings` when they come), never
  what was sent, a refusal in the robot's words, and that the robot saves the sizes ("Tersimpan
  di robot", Saved on the robot). `saved: false` shows a warning, "Berlaku sekarang, TIDAK
  tersimpan" (Applies now, NOT saved), with the robot's message; a reset that went through shows
  "Kembali ke profil robot setelah Dharma restart" (Back to the robot profile after Dharma
  restarts) with the robot's message, the sizes in use unchanged. A v1 session gets no tab (no
  field layer).
- **Features** (docs/briefs/s10-features.md; **the robot has not built this yet**). When the
  welcome's `commands` lists `features`, in a v2 session, the handheld shows a Fitur tab after
  Field. `{"name": "features", "args": {}}` reads; a change sends only the features and keys that
  changed, e.g. `{"make_room": {"pre_turn_distance": 0.15}, "side_camera": {"enabled": false}}`;
  `{"reset": true}`, alone, forgets the saved values (the profile's apply after Dharma restarts).
  The ok answer's `data` holds every available feature after the command, plus `saved` after a
  change: `{"make_room": {"available": true, "enabled": true, "pre_turn_distance": 0.10,
  "max_distance": 0.70}, "retreat": {"available": true, "enabled": true, "distance": 0.30,
  "max_angle_deg": 60, "after_sec": 2.0}, "side_camera": {"available": true, "enabled": true, "mode": "shadow"},
  "saved": true}`. A feature absent or `"available": false` has no row. Ranges and steppers:
  `make_room.pre_turn_distance` 0.00-0.30 m (1 cm), `make_room.max_distance` 0.20-1.00 m (5 cm),
  `retreat.distance` 0.10-0.50 m (5 cm), `retreat.max_angle_deg` 0-75 (5°), `retreat.after_sec`
  0.5-5.0 s (0.5 s; the S10's 2.0: how long the robot stands still in an emergency before it
  backs away, "Diam dulu sebelum mundur"), each `enabled` a switch; `side_camera.mode` is `"shadow"` only, a read-only label "Mode: Shadow — hanya
  merekam, tidak mengerem" (`brake` is refused and never offered). The rules of `field_size`
  apply: the tab shows the answer, never what was sent; `saved: false` shows "Berlaku sekarang,
  TIDAK tersimpan"; a refusal (`not while the robot drives: stop first`) shows in the robot's
  words; Reset ke profil asks first. A bridge older than `after_sec` (Dharma
  feat/live-floor-height adds it) leaves it out of `retreat`, so its row shows `–` and cannot
  step; a refusal of the key as unknown shows as the bridge wrote it. A switch that is off greys its steppers. The state may carry
  `"body_height": 0.385` (m) and `"side_camera": {"state": "ok", "fps": [3.0, 3.0], "obstacles":
  4, "mode": "shadow"}` (`state`: `ok`, `degraded`, `down`, `off`, `learning`), about 1 Hz, not
  in every state: the handheld keeps the last of the session and forgets it when the session
  ends. The tab shows the body height in cm ("lantai LiDAR mengikuti tinggi ini") and the side
  cameras' status, fps per camera and obstacles; the drive screen shows a small amber chip
  "Kamera samping: <state>" while it is `degraded` or `down`. A v1 session gets none of this.
  Three more features (docs/briefs/s10-static-pivot.md; **not built on the robot yet**), rows
  after the others with the same rules: `"static_pass": {"available": true, "enabled": true,
  "margin": 0.03, "lateral_margin": 0.02, "slow_distance": 0.50, "slow_speed": 0.30}` ("Lewati
  benda diam (mepet)": still obstacles passed closely, moving ones keep `field_size`; `margin`
  and `lateral_margin` 0.00-0.10 m (1 cm), `slow_distance` 0.20-1.00 m (5 cm), `slow_speed`
  0.10-0.50 m/s (0.05)), `"pivot": {"available": true, "enabled": true, "min_rate": 0.6}` ("Putar
  cepat di tempat": the slowest pure turn in REMOTE, 0.3-1.0 rad/s (0.1), shown in rad/s and
  °/s) and `"detour": {"available": true, "enabled": true, "max_offset": 1.5}` ("Belok jauh dari
  rute (AUTO)": 0.5-3.0 m (0.1)). Numbers parse as numbers, integer or not. The drive screen reads
  `features {}` once a session (the Fitur tab's answers update it too); while `pivot` is
  available and enabled it shows two glove-sized buttons ⟲ ⟳ by the turn stick. Held, one sends
  the ordinary drive command `(0, 0, ±limits[2])`, the full turn rate whatever the gear
  (counter-clockwise +); released, `(0, 0, 0)` at once; nothing is latched. A moved stick turns
  the buttons off, a held button keeps the sticks out, and after a release the sticks drive again
  only once they rested. The robot's protective field still applies.
- **Path controller (NeuPAN).** A robot that can drive its routes with NeuPAN, which steers
  around an obstacle on the raw LiDAR points instead of stopping at it, lists the controllers it
  has in the welcome, `"controllers": ["holonomic", "neupan"]`, with the one driving,
  `"controller": "neupan"`. The state sends the same two fields (its `controllers` narrows the
  welcome's) and, while `controller` is `neupan`,
  `"neupan": {"solve_ms": 42.0, "min_distance": 0.31, "ok": true}`: how long its last
  optimisation took in ms, the nearest obstacle in m (`null` when none is in range), and `false`
  while its solver failed and it holds the robot. `{"name": "set_controller", "args": {"name":
  "neupan"}}` (or `"holonomic"`) chooses one; the answer is ok, or a refusal with the robot's
  reason (e.g. a route is running). The handheld shows the switch "Controller: Standard /
  NeuPAN" in its patrol settings only when the robot offers both (in the welcome, and in the
  state when it sends `controllers`). It is off while a route runs (`nav` `JOINING`,
  `FOLLOWING`, `APPROACHING`, `DWELLING`, `PAUSED` or `BLOCKED`), while a patrol from the dock
  runs (any of its running phases) and while the handheld's own ask is unanswered, and it shows a refusal in the robot's words.
  The drive screen shows `solve_ms` and `min_distance` small in its line along the bottom, amber
  above 100 ms, and "NeuPAN: holding" while `ok` is `false`. A robot whose welcome does not list
  `neupan` (an older bridge) sees the handheld as before: nothing of NeuPAN is shown or sent.
  The `neupan` object also carries `lane` (m or `null`, Dharma #82): the line NeuPAN drives
  beside the route now, **+ = left** of the route's direction, - = right. While it is a number
  other than 0 the drive screen shows it next to NeuPAN's figures, "NeuPAN 0.50 m kanan"
  (NeuPAN 0.50 m right), the size with two decimals.
- **Path shift.** The standard controller's way past an obstacle on the loaded route: the robot
  slides sideways off the route, passes and comes back. The state (not the welcome) carries
  `"path_shift": {"active": true, "offset": -0.45, "target": -0.6, "limit": 0.8}` (Dharma #82):
  `active`, true while path shift passes obstacles on the route (false with no route loaded and
  under NeuPAN, which avoids by itself, see `neupan.lane`); `offset`, how far the robot is off
  the route now, m, **+ = left** of the route's direction, - = right, 0 between passes;
  `target`, the offset it slides to; `limit`, the furthest it may go (0.8 m on the S10, 1.5 m
  while it searches a way around; 0 while not active). A number the robot cannot give is
  `null`; an older robot sends no key. The handheld shows nothing without the key (or with one
  that is no object), nor while `active` is false or `offset` is 0. Otherwise, on the drive
  screen under the pill of what the route does, a chip "Geser 0.45 m kanan" (Shift 0.45 m
  right; "kiri", left, for +), the size with two decimals and "-" for a `null` offset; amber
  while `target` differs from `offset` (still sliding), plain once they match. On the map a
  dashed line parallel to the loaded route at `offset`, from the robot's place on the route 5 m
  ahead, in the route's colour at lower opacity, over a faint band out to `limit` on both sides;
  drawn with the route, above the scan and below the field's zones. The chip and the map change
  only when `path_shift` does, not with every state.
- **NeuPAN's plan (7).** While NeuPAN drives a route the robot sends the poses it plans ahead,
  about 10 times a second: 10-20 of them, float32 x, y pairs in m, little-endian, in the map
  frame, as segments (6) under cause periodic. A frame is used only whole; an empty one clears
  the plan (the route ended, NeuPAN holds or gave up), and one that is no plan (a length that is
  not a multiple of 8, a coordinate that is not a finite number) is dropped. The handheld takes
  a plan only from a robot whose welcome lists `neupan`, and draws it as a cyan line from the
  robot ahead, above the map, the route and the field view and below the robot, while it knows
  the robot's pose.
  It forgets the plan when none came for 2 s (the empty frame can be lost), when the link ends,
  and when the state's `site` changes. v1 has no stream id for the plan: a v1 robot sends none,
  and the handheld takes none over v1.
- **Site and mapping.** A bridge that offers `list_sites` always sends the state's `site`: the
  active site, `""` when there is none or before the site manager is heard; an older bridge sends
  none, and the handheld then shows no site. While the active site is being mapped the state
  carries `"mapping": {"site": "mall_b", "scans": 412, "rejected": 3, "area": 1234.5}`: the scans
  the mapper took in and refused, and the area mapped in m² (0.1), each left out until the mapper
  is heard. `rejected` counts the whole mapping, and the mapper refuses a scan whenever a map
  correction runs: the handheld warns for a few seconds after it rose, not for the count itself.
  The handheld forgets the trail, the lidar, the route, the map and NeuPAN's plan it drew when
  `site` changes (not when the first `site` of a session comes): the map frame changed.

**Test (104).** The handheld sends its clock; the robot sends the same number back. The
handheld measures the round trip with it, once a second, and the robot knows the handheld is
there.

**Joystick (45), pan-tilt-zoom (46), stream selection (48)** are not confirmed. The joystick is
sent on every 20 ms tick while driving (50 Hz; half a tick early counts as on time, as the timer
fires a little late), at once when the robot has answered `set_mode remote` (before its state
says REMOTE), and when it changes: at once when the last joystick went 10 ms ago or more, else
when the 10 ms end, with the sticks as they are then. So at most one joystick goes per 10 ms, a
change is late by less than 10 ms and never lost, and a zero always goes at once. The robot
stops when it has not heard it for a moment, as in v1.

The stream selection asks for the JPEG camera frames (`"camera": true`) only where WebRTC shows
nothing: for a camera without WebRTC (no valid `video` in the welcome, or no path for the
camera); after a WebRTC attempt failed or its picture stalled, until a frame plays again (also
while the next attempt connects); and once an attempt has gone 2 s without a first frame. While
WebRTC plays, and in the first 2 s of an attempt that follows no failure, it asks for none
(`"camera": false`). The session open asks for none: only the welcome tells whether WebRTC can
show the camera. Right after the welcome a stream selection asks for them where needed, so a
camera without WebRTC gets `"camera": true` at once; a hello repeated while the link is lost
carries the session's streams. The selection names one of the robot's `cameras`: its first when
the one named before (on another robot) is not among them. The robot confirms no selection, so
while the camera frames are asked for and none came for 2 s since the last ask, the handheld
sends the same selection again; a robot takes it as nothing new.

The handheld marks its datagrams DSCP EF (TOS byte `0xB8`), so Wi-Fi sends them in its voice
queue (WMM). A robot may mark its replies EF as well; the segments (types 2-7: camera frames,
lidar scans, the route, the map, the field view, NeuPAN's plan) stay best effort, and so does
the WebRTC video. Driving stays one UDP datagram per message, unacknowledged: there is nothing
faster on a LAN.

## 6. Segments

A camera frame, a lidar scan, the route, the map or a field view does not fit one packet. Its
element is one segment (NeuPAN's plan, which fits one, is sent the same way):

| Size | Field |
|---|---|
| 4 | frame: counts up per robot, wraps |
| 2 | index of this segment |
| 2 | number of segments of the frame |
| up to 1,200 | the bytes |

The receiver puts the segments of a frame together per type; a frame that is still incomplete
when a newer one of its type starts is dropped. This is the chunking of v1 without its magic
and stream byte: the type says which stream it is.

## 7. Choosing the version

- A handheld with a key speaks v2 and nothing else: no answer means no connection, never v1.
- A handheld without a key speaks v1 exactly as before.
- A robot with a key takes only v2 sessions. To a v1 `hello` it answers the v1 `denied`, so an
  old handheld shows a refusal instead of waiting.
- A key that is not 64 hex digits is an error on the handheld; it does not fall back to v1.

## 8. Discovery

Finding robots stays as in v1 and in the clear, on the same port: the handheld broadcasts
`{"t":"discover"}`, a robot answers `{"t":"beacon", ...}` with its name, model, battery, mode
and who drives it. A robot that wants a key adds `"protocol": 2`.

A beacon holds no secret, and nothing in it is trusted: anyone on the network can read one or
make one up. A made-up beacon can only make a handheld try an address, where the handshake then
fails.

## 9. Left for later

- The key is one for the whole fleet. A key per handheld (Noise `IK` or `XK` with static keys)
  would let one handheld be shut out without touching the others.
- Where the handheld keeps the key (Android Keystore) is the app's matter, not the protocol's.
- A robot under a flood of handshakes spends one key agreement on each that authenticates; it
  keeps no state for the others. Cookies as in WireGuard would shed that load too.
- JSON elements are sent whole. A command answer larger than a network packet relies on IP
  fragmentation, as in v1.
- The video over WebRTC is outside the session. In a sealed session it is used only with video
  credentials of its own (section 5, "Video"), which travel in the clear as HTTP Basic auth on
  the robot's network, or with none on a robot that says `"auth": "none"`, whose cameras anyone
  on that network can watch.
