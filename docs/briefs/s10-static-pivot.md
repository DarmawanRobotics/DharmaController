# Brief for DharmaController: static obstacles, fast pivots and wide detours on the S10

> **Robot side.** Being built on the PC on 2026-12-10 (section 7), not on the robot yet.
> **Nothing below exists on the robot yet.** The app must show none of it until the robot
> offers it (section 1), so the app can ship first.
>
> **Builds on the Fitur tab** of `docs/briefs/s10-features.md` (DharmaController #18): the same
> `features` command, the same rules.

## 0. What and why

Tests on the S10 on 2026-12-10 found three problems.

1. **The S10 creeps forward about 0.05–0.1 m/s during any turn**, through our SDK and the vendor
   remote alike.
   - A slow turn walks a circle: at 0.3 rad/s its radius is about 0.4 m.
   - A fast turn stays in place: at 1.0 rad/s the radius is about 0.08 m.
   - In gear 1 the app's turn stick gives at most 0.3 rad/s (`speedScale` 0.3 × `limits[2]`
     1.0), so a pivot from the app always walks the big circle. The protective field then refuses
     it almost everywhere.
2. **Every obstacle is treated as a person who may walk into the robot.** The margins are
   therefore large, and the robot cannot pass narrow corridors.
3. **In AUTO the robot keeps close to its route.** It does not slide far sideways around
   something that blocks it.

The robot is getting three new features.

| Feature | What it does |
|---|---|
| `static_pass` | Obstacles that **stay still** are passed closely, with small margins. Things that **move** keep today's full protective field. Near a still obstacle the speed is capped: a person standing still counts as still, and a child can start moving. |
| `pivot` | A pure turn in REMOTE runs at least `min_rate` fast, whatever the gear, so it turns in place instead of walking a circle. |
| `detour` | In AUTO the robot may leave the route sideways up to `max_offset` to get around still obstacles, then rejoins the route further on. |

## 1. When to offer it

- These are new rows of the Fitur tab. Show a row only when the `features` answer's `data` has
  the feature with `"available": true`.
- Show the field view's `static` colouring only when the field view carries `static`. Show its
  `why` text only when it carries `why`.
- Show the fast-pivot buttons (section 5) only when `pivot` is available and enabled.
- A v1 session gets none of this.

## 2. The `features` command: new features

The `features` command, its reads, partial changes, `saved`, `reset` and refusals are exactly as
in `s10-features.md` section 2. Three keys are added to the answer's `data`:

```json
{
  "static_pass": {"available": true, "enabled": true, "margin": 0.03, "lateral_margin": 0.02,
                  "slow_distance": 0.50, "slow_speed": 0.30},
  "pivot":       {"available": true, "enabled": true, "min_rate": 0.6},
  "detour":      {"available": true, "enabled": true, "max_offset": 1.5}
}
```

| Key | Type | Range | Stepper | Meaning |
|---|---|---|---|---|
| `static_pass.enabled` | bool | | switch | pass still obstacles closely (REMOTE and AUTO) |
| `static_pass.margin` | m | 0.00–0.10 | 1 cm | gap kept to a still obstacle in front or behind |
| `static_pass.lateral_margin` | m | 0.00–0.10 | 1 cm | gap kept to a still obstacle beside the body |
| `static_pass.slow_distance` | m | 0.20–1.00 | 5 cm | within this of a still obstacle the speed is capped |
| `static_pass.slow_speed` | m/s | 0.10–0.50 | 0.05 | that cap |
| `pivot.enabled` | bool | | switch | fast pivot in REMOTE |
| `pivot.min_rate` | rad/s | 0.3–1.0 | 0.1 | slowest pure turn in REMOTE |
| `detour.enabled` | bool | | switch | wide sideways detours in AUTO |
| `detour.max_offset` | m | 0.5–3.0 | 0.1 | farthest the robot leaves its route sideways |

- **Moving obstacles are not tunable here.** They keep the field size of the Field tab
  (`field_size`).
- The robot refuses values outside the ranges in its own words. As before: after any refusal,
  send `features {}` again and show what it answers.
- Parse every number as a number, integer or not.

## 3. The field view: still and moving points

Two optional keys are added to the field view JSON (`M_FV_NA_1`, protocol-v2.md "field view"):

```json
{"t": "field", "state": "limited", "points": [[0.62, -0.31], [0.40, 0.33]],
 "static": [true, false], "why": "turn: needs 0.65 m, has 0.55 m front-right", "...": "..."}
```

- **`static`:** booleans parallel to `points`, the same length and order. `true` means a still
  obstacle.
  - Present only while `static_pass` is on and the robot knows which points are still.
  - When absent, draw the points as today.
  - If its length differs from `points`, ignore it.
- **`why`:** a short English text, why the field stops or slows the robot now. It is present only
  with `state` `stop` or `limited`, and only on a robot that sends it.

## 4. UI: Settings > Fitur

Add these rows after the existing ones, with the same look and the same Terapkan / Reset ke
profil.

- **Lewati benda diam (mepet)** (`static_pass`):
  - a switch;
  - the steppers "Jarak depan/belakang ke benda diam" (`margin`), "Jarak samping ke benda diam"
    (`lateral_margin`), "Pelan di dekat benda diam: dalam" (`slow_distance`) and "Kecepatan
    maks dekat benda diam" (`slow_speed`);
  - a fixed note "Benda bergerak (orang) tetap memakai ukuran field penuh".
- **Putar cepat di tempat** (`pivot`): a switch, then the stepper "Kecepatan putar minimal"
  (`min_rate`, shown in rad/s and °/s), with the note "Putar pelan membuat S10 jalan melingkar;
  putar cepat tetap di tempat".
- **Belok jauh dari rute (AUTO)** (`detour`): a switch, then the stepper "Geser maksimal dari
  rute" (`max_offset`).

## 5. UI: the drive screen

- **Field layer colours.** When the field view has `static`:
  - draw still points in a calm colour (grey-blue);
  - draw moving points in the field's current colours;
  - add a two-entry legend "diam / bergerak" to the layer's legend.
- **Why it stops.** When the field view has `why` and `state` is `stop` or `limited`, show it as
  one line in the existing field notice (small, under the state).
  - Keep the robot's English text; it is a diagnostic.
  - Throttle the line to change at most once a second.
- **Fast-pivot buttons** "⟲" and "⟳". Show them only when `pivot` is available and enabled.
  - **Hold to turn:** while held, send the drive command `(0, 0, ±limits[2])`, the full turn rate,
    whatever the gear. On release send `(0, 0, 0)` at once.
  - These are ordinary drive commands: the robot's protective field still applies and may slow or
    refuse the turn.
  - Never latch a turn: a button that is not held sends nothing.
  - Disable the buttons while a stick is moved, and the stick while a button is held.
  - Place them by the turn stick. Make them a glove's square, like the steppers.

Write all strings through `t()`, in both `strings_en.dart` and `strings_id.dart`. The Indonesian
texts above are the `id` strings; write matching English ones.

## 6. Rules

The rules of `s10-features.md` section 5 apply unchanged:
- authorship `agus-darmawan <darmawandeveloper@gmail.com>` with no Claude attribution anywhere;
- English in code, comments, commits and docs;
- `flutter analyze` and `flutter test` pass before every push;
- `docs/protocol-v2.md` and `CHANGELOG.md` `[Unreleased]` updated in the same commit as the code;
- the next version number above whatever the G12 has installed;
- a PR to main that the owner merges.

Specific to this brief:
- **Branch:** `feat/static-pivot`. Branch from `feat/features-tab` while #18 is open, or from
  `origin/main` once it is merged.
- **Tests:**
  - parse each new answer shape, including a missing feature and `available: false`;
  - only changed keys are sent;
  - `static` is drawn only when its length matches `points`;
  - `why` is shown only with `stop` / `limited`;
  - a pivot button sends the full turn rate in every gear while held and zero on release;
  - pivot buttons and sticks never drive at the same time.

## 7. The robot side (for reference; built on the PC)

**Being built now**, on local branches:
- **Perception:** classifies LiDAR obstacles as still or moving.
- **Protective field (control mux):** small margins and no walking-person allowance for still
  obstacles, a speed cap near them, and the field view's `static`.
- **REMOTE pivot boost:** `field.pivot_min_rate` 0.6 rad/s on the S10.
- **Turn model:** knows a fast turn stays in place, with braking measured at about 2 rad/s².
- **AUTO:** wider sideways detours that rejoin the route, and narrow corridors for still walls.

**After those:**
- **dharma_bridge, the `features` command:** gains `static_pass`, `pivot` and `detour`, mapped to
  the control mux and path follower parameters. They are live, and kept in
  `~/.dharma/tuning.yaml` like the others.
- **The field view's `why`:** the protective field's reason as text.

**What this means for the app:**
- Until the bridge offers the new features, the Fitur tab shows only the old rows.
- The robot already raises a slow pure pivot to its `pivot` rate by itself. The app's gear
  scaling stays as it is; the buttons in section 5 are a convenience.
