# Brief for DharmaController: record tags per site (name, id, size)

> Robot side: Dharma PR `feat/tag-record-from-app` (in review, 2026-12-09). Names below are the
> contract; if review changes one, this brief is updated. The S10 detects tags only after its
> front camera is calibrated (owner's step): build and test the app against fake states first.

## Why

The operator puts AprilTags around a site so the robot can localize from them. In the app he
first types the tag's **name**, its **marker id** and its **size**, then presses Record; the
robot saves it in the **active site** (each site has its own tags). Every tag is AprilTag
`tag36h11`: the app never asks for or sends a family.

## Robot state field `tags`

In the robot state (`M_RS_NA_1`), absent until the robot knows the site's tags:

```json
"tags": [
  {"name": "Pintu lobby", "frame": "tag36h11:5", "id": 5, "family": "tag36h11", "size": 0.162,
   "role": "", "surveyed": true, "x": 3.214, "y": -1.07, "yaw": 1.571},
  {"name": "Charger", "frame": "tag36h11:0", "id": 0, "family": "tag36h11", "size": 0.1,
   "role": "dock", "surveyed": false}
]
```

- Sorted by name, at most 50. It changes when a tag is recorded, edited or deleted and when
  another site is loaded (the list then shows that site's tags).
- `size`: m, the edge of the black square. `role`: `""` or `"dock"` (the charger's tag, at most
  one per site).
- `surveyed`: the tag has a saved map pose. Only then `x`, `y` (m, map frame) and `yaw` (rad, the
  way the printed tag faces) are present: draw it on the map as a small square with a tick for
  its facing and its name.
- `frame` is the robot's own key: show it nowhere, never send it.

## Commands

All answered `ok` with a message, or refused with a reason: show refusals as they are.

### `record_tag`

```json
{"id": 21, "name": "record_tag", "args": {"name": "Pintu lobby", "id": 5, "size": 0.162}}
```

| Arg       | Type   | Rule                                                                     |
| --------- | ------ | ------------------------------------------------------------------------ |
| `name`    | string | 1-48 characters, no line break, no space at either end, unique in site   |
| `id`      | int    | 0..586 (tag36h11), not used by another tag of the site                   |
| `size`    | number | m, 0.01..2.0 (the app asks in cm and divides by 100)                     |
| `role`    | string | optional: `""` or `"dock"`; left out: a new tag has none, old keeps its  |
| `replace` | bool   | optional: true declares an existing name anew with another id or size    |

- It takes time: the robot waits up to 10 s for the tag to come into a camera's view (at most 4 m
  away), then records it for 2 s. Await the answer up to 70 s, show a spinner "Mencari tag…"
  and keep the button disabled meanwhile.
- OK: message like `Pintu lobby recorded as tag36h11:5 from 18 detections (0.4 cm, 0.3 deg)`,
  `data` the saved tag (as in `tags`, plus `z`).
- Not recorded but kept: `<name> declared but not recorded: <why>; record_tag again to record it`
  (for example the tag was not in view): the tag stays in the list with `surveyed: false`;
  offer "Rekam ulang" which sends the same command again.
- Refused before anything: no active site, not localized (`not localized: localize first, a tag
  is saved as a map pose`), a site change or another recording running, the name or id taken,
  a second dock tag, an existing name with another id/size without `replace`, a bad arg.

### `edit_tag`

```json
{"id": 22, "name": "edit_tag", "args": {"name": "Pintu lobby", "to": "Pintu depan"}}
```

- Args: `name` (the tag), and any of `to` (new name: keeps the saved pose), `id`, `size`, `role`.
  A new `id` or `size` clears the pose: answer `<name> changed, not surveyed any more: record it
  again`. Show that as a warning and offer "Rekam ulang".
- Refused: `no tag <name>`, `<to> is the name of another tag`, the rules above.

### `delete_tag`

```json
{"id": 23, "name": "delete_tag", "args": {"name": "Pintu depan"}}
```

- Removes the tag and its pose from the site. Ask "Hapus tag Pintu depan?" first.
- Refused: `no tag <name>`.

The older `record_tags` (record every visible tag) stays; the app does not need it.

## Screen

- Under the site screen: **Tag** list (name, id, size in cm, "Dock" badge, status "Tersimpan" or
  "Belum direkam"), tap: edit sheet (rename, size, id, dock, delete).
- **Tambah tag**: fields Nama, ID (0-586), Ukuran (cm, of the black square), checkbox "Tag charger
  (dock)"; button **Rekam**, enabled only while the state's `localization` is `localized` (else
  hint "Lokalisasi dulu"), and with a hint "Arahkan kamera depan robot ke tag, jarak < 4 m".
- Validate in the app with the same rules before sending (name unique in `tags`, id unused).

## Test without the robot

Fake states with `tags` absent, empty, one surveyed and one not; answers for record ok, record
kept-not-recorded, refusals (not localized, id taken, dock twice); check the Rekam button follows
`localization`, the cm-to-m conversion, the map markers for surveyed tags only, and the delete
confirmation.
