# Brief for DharmaController: path shift on the route screen

> Robot side: Dharma main 01a717dd (PR #82), on the S10 since 2026-12-09 12:58. Builds on
> `neupan.md` (controllers) and the route screen.

## Why

On the outdoor test the operator could not tell whether the robot was stepping aside for a
person, or how far. Path shift is the standard controller's way past an obstacle on the loaded
route: the robot slides sideways off the route (the S10 is omni), passes, and comes back. The
app should show it live.

## Robot state field `path_shift`

In the robot state (`M_RS_NA_1`), not in the welcome:

```json
"path_shift": {"active": true, "offset": -0.45, "target": -0.6, "limit": 0.8}
```

- `active` (bool): path shift is passing obstacles on the route now. False with no route loaded,
  and under NeuPAN (NeuPAN avoids by itself, see `neupan.lane` below).
- `offset` (m or null): how far the robot is off the route now. **+ = left** of the route's
  direction, **- = right**. 0 between passes.
- `target` (m or null): the offset it is sliding to, same sign.
- `limit` (m or null): the furthest it may go (0.8 on the S10; 1.5 while it searches a way
  around); 0.0 when not active.
- The key is absent from an older robot: show nothing then. A number the robot cannot give
  arrives as `null`: show "-".

## Show it

- Route screen, while `active` and `offset` is not 0: a chip "Geser 0.45 m kanan" (or "kiri"),
  amber while `target` differs from `offset` (still sliding), plain when they match.
- On the map: draw the shifted lane as a dashed line parallel to the route at `offset`
  (left = +), from the robot ahead, in the route's colour at lower opacity. Optional: a faint
  band out to `limit` on both sides.
- Hide both when `active` is false or `offset` is 0.

## NeuPAN: `neupan.lane`

The `neupan` object (present only while NeuPAN drives) gained `lane`:
`{"solve_ms": 42.0, "min_distance": 0.31, "ok": true, "lane": -0.5}`. `lane` is the line NeuPAN
drives beside the route, in m, same sign as `offset` (+ = left). Show it the same way as the
path shift chip ("NeuPAN 0.5 m kanan") next to the NeuPAN line.

## Test without the robot

Fake states with `path_shift` absent, inactive, sliding (`offset` -0.2, `target` -0.6) and
settled (-0.6, -0.6), and a NeuPAN state with `lane` 0.5: check the chip side and colour, the
dashed lane on the correct side, and that nothing shows when absent or inactive.
