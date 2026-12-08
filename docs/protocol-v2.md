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
  | 1 | periodic | state, camera, lidar |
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
| 45 | `C_JS_NA_1` joystick | handheld | 3 x float32: vx m/s, vy m/s, wz rad/s | 6 |
| 46 | `C_PT_NA_1` pan-tilt-zoom | handheld | 3 x float32: pan, tilt, zoom, each -1..1 | 6 |
| 47 | `C_NC_NA_1` named command | both | JSON | 6, 7, 10 |
| 48 | `C_SS_NA_1` stream selection | handheld | JSON, the fields of v1 `streams` | 6 |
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
- **Charging from the charging point.** When the welcome's `commands` has `dock_start`:
  `dock_start` (the robot walks to the charging point with its normal safety, turns to its
  heading, then starts the robot's own charging program and leaves it alone), `dock_stop` (the
  robot's own program leaves the dock; the bridge waits until it is done) and `dock_cancel`, each
  with `"args": {}`. The handheld asks before each. The state carries
  `"docking": {"state", "message", "charging"}`, `state` one of `idle`, `going`, `aligning`,
  `program`, `docked`, `undocking`, `failed`. While it is `program` or `undocking` (the bridge
  also derives it from the robot's charge state, e.g. after a raw `dock` driver command) the
  handheld sends no joystick, no `set_mode`, no `nav_start` or `nav_resume` and no robot action
  but the motor stop and the robot's own `dock`, `undock`, `charge` and `exit_charge`; the e-stop
  stays, and aborts the robot's charging program, and `nav_pause`, `nav_stop`, `dock_stop` and
  `dock_cancel` still go. A stick still pushed when it ends drives only after it rested once, and
  a touch stick held through it only after the thumb lifted.
- **Protective field.** The state's `field`: `clear`, `limited` (an obstacle slows the robot;
  `speed_scale`, 0..1, says how much of the asked speed it keeps, when the bridge sends it),
  `stop` (an obstacle stops it), `stale` or `blind` (no scan to trust), `off`.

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
queue (WMM). A robot may mark its replies EF as well; the segments (types 2-4: camera frames,
lidar scans, the route) stay best effort, and so does the WebRTC video. Driving stays one UDP
datagram per message, unacknowledged: there is nothing faster on a LAN.

## 6. Segments

A camera frame, a lidar scan or the route does not fit one packet. Its element is one segment:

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
