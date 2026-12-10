# Brief for DharmaController: switch the S10's safety features from the app

> Robot side: built separately on the PC against this contract (section 6). Robot work deployed
> on the S10 on 2026-12-10, on local branches that are not merged yet:
> - make-room and the non-pivot turn model (Dharma #90);
> - emergency retreat;
> - the LiDAR floor following the robot's live body height;
> - the side-camera obstacle node in shadow mode.
>
> **The `features` command, the state's `body_height` and `side_camera`, and the `side_camera`
> layer below do not exist on the robot yet.** Build the app so that it shows nothing of this
> until the robot offers it (section 1). Then the app can ship first.

## 0. What and why

The owner wants to switch the S10's newer safety behaviours on and off from the handheld, tune
their main distances, and see what the side cameras detect, without SSH. There are three
features. Each one is optional per robot.

| Feature | What it does | Default on the S10 |
|---|---|---|
| `make_room` | Before a turn that its own legs would hit, the robot first backs up a little (`pre_turn_distance`). When an AUTO route is blocked, it backs up out of the way (up to `max_distance`). | on, pre-turn 0.10 m, max 0.70 m |
| `retreat` | After an EMERGENCY stop in front, it backs away diagonally, without turning, when nothing is behind it (`distance`, at most `max_angle_deg` off straight back). | on, 0.30 m, 60° |
| `side_camera` | The left and right cameras look for obstacles beside the body. **Shadow mode**: it only publishes and records. It never slows or stops the robot. | on (shadow) |

The robot also reports `body_height`: how high the body stands, in m. On the S10 it is about 0.385
standing and about 0.28 resting on the dock. The LiDAR's floor follows it, so the app shows it as
information only.

## 1. When to offer it

- Offer the **Fitur** tab only when the welcome's `commands` lists `features`.
- Show a feature's row only when it appears in the answer's `data` with `"available": true`. A
  robot without side cameras has `side_camera` absent or `"available": false`.
- Draw the `side_camera` layer only when the robot lists the `side_camera` layer (the same layer
  mechanism as `field`).
- Show the state's `body_height` and `side_camera` only when a state carries them. Keep the last
  value of the session and forget it when the session ends.
- A v1 session gets none of this.

## 2. The command

Model it on `field_size` (protocol-v2.md, "Protective field size"): the same rules for reads,
partial changes, `saved`, `reset`, refusals in the robot's words, and the truth coming from the
robot, not from what the app sent.

**Read:** `{"name": "features", "args": {}}`.

**Change:** send only the features and keys that changed. For example:

```json
{"name": "features", "args": {"make_room": {"pre_turn_distance": 0.15},
                              "side_camera": {"enabled": false}}}
```

**Reset:** `{"name": "features", "args": {"reset": true}}`, alone, forgets the saved values. The
profile's values apply after Dharma restarts, as with `field_size`.

**The ok answer's `data`** always holds every available feature after the command, plus `saved`
after a change:

```json
{
  "make_room":   {"available": true, "enabled": true, "pre_turn_distance": 0.10,
                  "max_distance": 0.70},
  "retreat":     {"available": true, "enabled": true, "distance": 0.30, "max_angle_deg": 60},
  "side_camera": {"available": true, "enabled": true, "mode": "shadow"},
  "saved": true
}
```

**Keys, ranges and steps.** The robot refuses anything outside the range with its own reason.

| Key | Type | Range | Stepper |
|---|---|---|---|
| `make_room.enabled` | bool | | switch |
| `make_room.pre_turn_distance` | m | 0.00–0.30 (0: no back-up before a turn) | 1 cm |
| `make_room.max_distance` | m | 0.20–1.00 | 5 cm |
| `retreat.enabled` | bool | | switch |
| `retreat.distance` | m | 0.10–0.50 | 5 cm |
| `retreat.max_angle_deg` | deg | 0–75 | 5° |
| `side_camera.enabled` | bool | | switch |
| `side_camera.mode` | string | `"shadow"` only | read-only label |

- A `"mode": "brake"` is refused (`side camera braking is not validated`). Do not offer it.
- Parse every number as a number, integer or not: `max_angle_deg` comes back as `60.0`.
- **A refused change carries no `data`.** One feature's part may already be set when another
  refuses. After any refusal, send `features {}` again and show what it answers.
- Changes apply at once: the robot sets them live and stores them in `~/.dharma/tuning.yaml`.
- `saved: false` means they apply now but are lost at the next restart. Show it exactly as for
  the field ("Berlaku sekarang, TIDAK tersimpan").

**When the robot refuses a change.** It refuses `make_room` and `retreat` changes while a route
or a manoeuvre runs: `not while the robot drives: stop first`. Show that refusal; do not pre-check
it in the app.

## 3. State and layer

**State, about 1 Hz:** like `tags`, these are not in every state. Keep the last value you
received.

```json
"body_height": 0.385,
"side_camera": {"state": "ok", "fps": [3.0, 3.0], "obstacles": 4, "mode": "shadow"}
```

`side_camera.state` is one of:
- `ok`;
- `degraded`: a camera is below 1 fps or reconnecting;
- `down`: no frames;
- `off`: switched off;
- `learning`: no floor learned yet. It needs the LiDAR to see free floor beside the body, so it
  shows on the dock.

**Layer `side_camera`, about 2 Hz:** points in base_link, in the same frame and units as the
field view's points.

```json
{"layer": "side_camera", "points": [[0.62, -0.71], [0.64, -0.73]], "near": [false, true]}
```

`near: true` marks an obstacle that is somewhere between the body and that point (the camera saw
the floor there already blocked).

How the layer arrives:
- **Message type.** It comes on the field view's message type, `M_FV_NA_1` (type 6), in the same
  stream as the field view. Tell the two apart by the `layer` key **before** reading a frame as a
  field view. A frame without `layer` is the field view, as today.
- **Subscribing.** Ask for it with the stream selection's `side_camera` flag, like `field`.
- **Layer state.** The state's `layers.side_camera` says `off`, `ok` or `waiting`.
- **No clearing frame.** While the side camera is off, the robot sends no clearing frame. Age old
  points out after 2 s, as for the field view.

How the state fields behave:
- **`body_height`** goes out once a second, and at once when it moves by more than 1 cm.
- **`side_camera`** goes out once a second, and at once when its `state` changes. With no status
  for 3 s it says `down`.

## 4. UI

**Settings > Fitur**, after Field. The same look as the Field tab: steppers a glove's square,
Terapkan / Reset ke profil, the same "asks the robot" state.

- **Mundur dulu sebelum belok** (`make_room`): a switch, then the steppers "Jarak mundur sebelum
  belok" (pre_turn_distance) and "Mundur maksimal saat terhalang" (max_distance).
- **Mundur saat darurat** (`retreat`): a switch, then the steppers "Jarak mundur" (distance) and
  "Sudut maksimal dari lurus ke belakang" (max_angle_deg).
- **Deteksi kamera samping** (`side_camera`):
  - a switch;
  - a fixed label "Mode: Shadow — hanya merekam, tidak mengerem";
  - the state's `side_camera` as one line: status, fps per camera, number of obstacles.
- **Tinggi badan**: the state's `body_height`, in cm, read-only, with the note "lantai LiDAR
  mengikuti tinggi ini".
- When a switch is off, grey its steppers out; do not hide them.
- Opening the tab sends `features {}`.
- **Terapkan** sends only the changed keys.
- **Reset ke profil** asks first, then sends `{"reset": true}` alone.

**Drive screen**
- **Layers** gets "Kamera samping" when the robot lists the layer. It is off by default each
  session.
  - Draw its points in a colour unused by the field: purple. Draw `near` points hollow.
  - Do not draw them as field stops; they are information only.
- When `side_camera.state` is `degraded` or `down` while the feature is on, show one small
  amber chip "Kamera samping: <state>".
- Show no chip while `ok`, `off` or `learning`.

Write all strings through `t()`, in both `strings_en.dart` and `strings_id.dart`. The Indonesian
texts above are the `id` strings; write matching English ones.

## 5. Rules

The rules of `docs/briefs/s10-fast-remote.md` section 1 apply.

- **Authorship:** commits as `agus-darmawan <darmawandeveloper@gmail.com>`, with no Claude
  attribution anywhere. Check it before every push.
- **Language:** English for code, comments, commits and docs. Talk to the owner in casual
  Indonesian.
- **Before every push:** `flutter analyze` and `flutter test` pass.
- **Docs:** update `docs/protocol-v2.md` (the `features` command, the state's `body_height` and
  `side_camera`, the `side_camera` layer) and `CHANGELOG.md` `[Unreleased]` in the same commit as
  the code.
- **Version:** `pubspec.yaml` is `3.0.0+47` on main today. Take the next number above whatever
  the G12 has installed.
- **Branch:** `feat/features-tab` from `origin/main`. Open a PR to main. Do not merge it; the
  owner merges.
- **Tests:**
  - parse every answer shape above, including a missing feature and `available: false`;
  - only changed keys are sent;
  - a refusal is shown in the robot's words;
  - the layer is only drawn when listed;
  - the chip appears only for `degraded` and `down`.

## 6. The robot side (for reference; built on the PC)

- **dharma_bridge: the `features` command.**
  - It reads and sets `path_follower_node` `make_room.*` and `retreat.*` (live parameters).
  - It switches the side-camera node through its `enabled` parameter.
  - It keeps the values in `~/.dharma/tuning.yaml`, like `field_size`.
  - It lists `features` in the welcome only when at least one feature is available.
- **dharma_bridge: state and layer.**
  - `body_height` comes from the S10 driver's `/s10/height`.
  - `side_camera` comes from `/side_camera/status`.
  - The `side_camera` layer comes from `/side_camera/obstacles`, thinned to at most 200 points.
- **Until the robot side ships,** the welcome does not list `features`. The app then shows
  nothing, and that is correct.
