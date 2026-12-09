# Brief for DharmaController: protective field size from the app

> Robot side: Dharma main (PR #71, dharma_bridge `field_size`, dharma_control field view
> `settings`). Builds on the field layer of `lidar-map-field.md`.

## Why

The operator tries a narrow corridor: makes the protective field smaller or larger from the app
and sees right away what it does on the field layer (zones and what blocks them).

## Command `field_size`

```json
{"id": 7, "name": "field_size", "args": {"lateral_margin": 0.06}}
```

- Arguments, all optional (metres, `yaw_margin` in radians):

  | Name             | Meaning                                         | Range | S10 now |
  | ---------------- | ----------------------------------------------- | ----- | ------- |
  | `margin`         | gap kept ahead of the body in AUTO              | 0..2  | 0.07    |
  | `remote_margin`  | gap kept ahead of the body in REMOTE            | 0..2  | 0.05    |
  | `lateral_margin` | extra width beside the body (both sides)        | 0..1  | 0.06    |
  | `yaw_margin`     | how far a turn stops short of a contact (rad)   | 0..1  | 0.15    |

- Without arguments (`"args": {}`) it only reads them: use it when the screen opens.
- Answer, ok: `{"id": 7, "msg": "protective field size set", "data": {"margin": 0.07,
  "remote_margin": 0.05, "lateral_margin": 0.06, "yaw_margin": 0.15}}`, always the four sizes
  after the command. Refused: the message says why (unknown name, not a number, out of range, the
  mux's own reason); show it as it is.
- Session scope: the robot sets the sizes back to what they were before this session's first
  change when the session ends (app closed, link lost for 3 s). Tell the operator in the UI
  ("berlaku sampai aplikasi ditutup"). The permanent setting is the robot profile.
- Always offered in the welcome's command list.

## Field view `settings`

The field layer's JSON (stream type 6) has a new object `settings`:
`{"margin": 0.07, "remote_margin": 0.05, "lateral_margin": 0.06, "yaw_margin": 0.15,
"in_remote": true}`, the sizes in use right now (also after a change by someone else or a
restart). Show them next to the field layer; they are the truth, not what the app last sent.

## UI suggestion

In the field layer panel: four steppers or sliders (step 0.01 m; `yaw_margin` in degrees on
screen, radians on the wire), "Terapkan" sends `field_size` with the changed ones only, "Reset"
sends the values read when the screen opened. Mark values below 0.05 m in amber (the robot's own
legs are filtered up to 0.05 m beside the body). The zones on the map update within 0.5 s (the
field view is 2 Hz).

## Test without the robot

Fake an answer with the four sizes and a field view with `settings`; check refusals are shown
and the panel reads from `settings`, not from what was sent.
