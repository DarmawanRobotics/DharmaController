# Brief for DharmaController: NeuPAN path controller

> Robot side: Dharma, in progress (2026-12-09). This is the contract the app builds on; the robot
> side implements it. Build it behind the robot state: show nothing NeuPAN-specific until the
> welcome lists `neupan` in `controllers`.

## What it is

NeuPAN is a path controller that drives straight off the raw LiDAR points: it finds its own way
around obstacles (sideways too, the S10 is omni) instead of stopping. The route, AUTO, dock
patrol and docking stay as they are; only who computes the velocity changes. The protective
field stays on the robot as the last brake.

## Robot state (welcome and state)

| Field         | Type            | Meaning                                                         |
| ------------- | --------------- | --------------------------------------------------------------- |
| `controllers` | list of strings | path controllers this robot offers, e.g. `["holonomic", "neupan"]` |
| `controller`  | string          | the one driving routes now                                      |
| `neupan`      | object or null  | while `controller` is `neupan`: `{"solve_ms": 42.0, "min_distance": 0.31, "ok": true}` |

- `solve_ms`: the last optimisation time (ms). Show it small; above 100 ms colour it amber.
- `min_distance`: closest obstacle point to the body (m), `null` when none in range.
- `ok`: false when the solver failed and the robot holds (show "NeuPAN: holding").
- `lane` (added 2026-12-09, Dharma #82): m beside the route NeuPAN drives now, + = left; see
  `path-shift.md` for how to show it.

## Command

`set_controller {"name": "neupan"}` (or `"holonomic"`): answered `ok` or refused with a reason
the app shows as is (a route is running, unknown name, NeuPAN not installed on the robot).
Offer it as a two-way switch "Controller: Standard / NeuPAN" in the route or settings screen,
disabled while a route runs.

## Plan stream: `M_NP_NA_1` (type 7)

- float32 little-endian `x, y` pairs, **map frame** (like `pose` and the LIO map), the poses
  NeuPAN plans to drive next (its horizon, about 10-20 poses). Segmented like every stream; a
  frame is usable only whole.
- About 10 Hz while NeuPAN drives a route; an **empty frame** clears it (route ended, holding).
- Draw it as a line from the robot ahead, in a colour distinct from the route (suggestion:
  cyan), above the LIO map and below the robot.

## Test without the robot

Fake a welcome with `controllers: ["holonomic","neupan"]`, `controller: "neupan"`, a `neupan`
object, and a plan frame bending around a point; check the switch is disabled during a route and
the empty frame clears the line.
