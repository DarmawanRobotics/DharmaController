# Changelog

All notable changes to this app are written down here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the app uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Tags in view and localizing from a tag (the state's `tags_seen`, `localize`, Dharma #87;
  docs/briefs/tag-record.md): while a camera sees tags of the site, the drive screen shows a
  chip "Tag: Test" under the route's pill, the names only (never an id, frame or family), cut
  short when long; the map rings each surveyed tag in view, fills it stronger and names it, on
  the small map too. Beside the chip, and on the sites page's tag list, **Lokalisasi tag** sends
  `localize` without arguments: the robot localizes once from the most precise known tag in view
  and its answer shows as it says it (ok, or a refusal such as `no usable tag: ...`). Offered only
  while a tag is in view and the robot offers `localize`; nothing localizes from a tag by the app
  otherwise.
- Tag localization mode in Settings > Patrol (`tag_localization`, on a robot that offers it):
  **Manual** (tags localize the robot only on Lokalisasi tag) or **Auto** (any tag in view
  localizes and corrects the robot by itself), read with `tag_localization {}` when the tab
  opens and sent as `{"mode": "manual"}` / `{"mode": "auto"}`; neither is marked while the robot
  says `mixed`, with a note. Refusals show word for word; the robot keeps the mode.
- Tag rows (Dharma #86): "Terekam" with the tag's x, y in m, or "Belum direkam"; a **Rekam
  ulang** per row sends `record_tag` with the tag's name, id and size and `"replace": true`,
  after "Posisi lama dihapus, lalu tag direkam ulang?" for a surveyed tag. An entry of an older
  tags file (id -1, size 0) shows "-" for its id and size and **Rekam tag**, the form with its
  name and the id in its frame; its edit sheet changes only the name and the dock role. A name
  declared otherwise (`... : replace declares it anew`) asks "Ganti tag ini?" and sends the
  same tag again with `"replace": true`. The localization source names the tag the robot is
  localized from ("Tag Lobby door" for `tag:tag36h11:5`) in the status bar and over the tag list.

- Tags per site from the app (the state's `tags`, `record_tag`, `edit_tag`, `delete_tag`;
  docs/briefs/tag-record.md): under the active site on the sites page, a **Tag** list with each
  tag's name, ID, size in cm, a "Dock" badge and "Tersimpan" or "Belum direkam". "Tambah tag"
  asks for Nama, ID (0-586), Ukuran in cm of the black square and "Tag charger (dock)", checks
  the robot's rules first (each error under its field), and records with **Rekam**, on only
  while the robot is localized ("Lokalisasi dulu"); "Mencari tag…" spins while the robot looks,
  up to 70 s. A row opens its edit sheet: rename, size, ID, dock (only what changed is sent) and
  Hapus after "Hapus tag <name>?". Refusals show word for word; a tag declared but not recorded,
  or no longer surveyed after an edit, shows a warning with "Rekam ulang". The map draws each
  surveyed tag as a small square with a tick for its facing and its name. Every tag is
  tag36h11: no family is asked for or sent.
- A command may wait longer than the client's own timeouts for its answer (`record_tag`: 70 s).

- Path shift on the route (the state's `path_shift`, Dharma #82): while the standard controller
  slides the robot beside its route to pass an obstacle, the drive screen shows a chip under the
  route's pill, "Geser 0.45 m kanan" (Shift 0.45 m right; "kiri", left, for +), amber while
  the robot still slides to its target and plain once there, "-" for a size the robot cannot
  give. The map draws the lane as a dashed line beside the route from the robot 5 m ahead, in
  the route's colour, fainter, over a faint band out to the limit on both sides. Nothing shows
  from an older robot (no key), while path shift is not active, or on the route (offset 0).
- NeuPAN's lane (`neupan.lane`): next to NeuPAN's figures, "NeuPAN 0.50 m kanan" (NeuPAN 0.50 m
  right) while it drives beside the route; nothing while it is on it or the robot does not say.

- The map's layers, on a robot whose welcome lists them in `layers` (protocol v2 only):
  - **Peta**: the map the robot builds from its registered clouds (`M_LM_NA_1`, type 5), grey
    under everything else, the higher points lighter. Each frame is the whole map: it replaces the
    one before (also when the robot re-anchors it), an empty one clears it, and one that comes
    incomplete leaves the map before. No map comes while the robot is not localized.
  - **LiDAR**: the live scan as before, now switched per robot too.
  - **Field**: the protective field's view (`M_FV_NA_1`, type 6), robot frame, over the robot as
    it stands now (around it when not localized): the zones (green while the way is clear, else
    the limited zone yellow and the stop zone red), the obstacles that slow (amber) and stop (red)
    the robot, and the directions its sensors miss as red hatched wedges. A banner says what the
    field does: slowing down, stopping, sensors that miss some directions (and what the robot
    does about it in AUTO and in REMOTE), no safety scan, field off; "Charging", and no zones,
    while the robot's own charging program runs. The view's word counts over the state's for 2 s
    after a view came (`blind` where the state says `stale`).
  - Three toggles under the map's buttons, all on by default and kept per robot; a robot that
    does not list a layer gets no toggle of it (no Peta without FAST-LIO). A layer switched on
    that the robot says waits or is unavailable (the state's `layers`) gets a small note under
    them, e.g. "Peta belum tersedia: belum terlokalisasi".
  - The layers are asked for with the stream keys `map` and `field`, and are off while a page
    covers the drive screen. The session open asks for them once the same robot offered them in
    this run of the app; else a stream selection asks right after the welcome.
  - An older bridge (no `layers`) and a v1 session get exactly the streams of before and show
    no toggles: v1 has no stream for the map or the field view.
- Sites (one per mall: its map, its tags, its charging point and its routes), when the robot
  offers `list_sites` (the Dharma bridge from DarmawanRobotics/Dharma#63 on). The routes page
  becomes "Situs & rute" (Sites & routes):
  - The routes grouped by site, the active site first and open. Another site's routes are listed
    when it is opened (`list_routes {"site": ...}`, once per visit) and only shown: its route
    says to use its site first, with a button for that. The active site's routes are loaded,
    renamed and deleted with their site named (`site`), so the robot refuses them once another
    site is active, and they wait while a site is being used or mapped. A route picked under a
    site that is closed, or whose routes could not be listed, gives way to the site's detail.
  - Using a site (`load_site`) asks whether the robot was switched on at the site's start point
    (`origin`), unless the robot localizes from tags; loading takes up to a minute and the button
    says so. The route drawn on the map goes with the old site. A site loaded but not localized
    at its start point says the robot's reason (`not localized: ...`), on the page and in the
    site's detail, and points to "Set di titik awal" to try again.
  - A new site is named (the route name rule, a name taken is refused), confirmed and mapped from
    where the robot stands (`mapping_start`); the page closes to the drive screen, which says to
    drive slowly in REMOTE.
  - The active site's detail holds its tools: the charging point (`mark_dock`, no longer in the
    page's header), localizing from a tag, recording tags, setting the robot at the start point,
    continuing the map, and mapping it again (after a warning: its routes go to the robot's
    archive).
  - A site that is not the active one is renamed (`rename_site`) or deleted (`delete_site`, after
    a warning: the robot moves it to its archive). The active one is neither, and says why.
  - While a route runs, a route is recorded, the robot docks or charges, or a site is mapped, the
    site changes are off with the reason above them. The robot's refusals of the site commands
    show in the handheld's words, one line, without paths.
  - A robot without `list_sites` keeps the routes page as it was.
  - The pretend robot (`tool/dummy_robot`) has three sites to try it with, and answers and
    refuses the site commands as the Dharma bridge does.
- Mapping on the drive screen, when the robot offers `mapping_stop`: while the state carries
  `mapping`, the pill shows the site and the mapper's figures (`PETA mall_b · 1234 m² · 412
  scan`; a robot not in REMOTE turns it to a warning, and so do refused scans for a few seconds
  after their count rose: the mapper refuses some whenever a map correction runs), and the bar
  has Save (`mapping_save`), Finish (`mapping_stop {"save": true}`) and Discard (Buang,
  `mapping_stop {"save": false}`, after a confirmation drawn red like the app's deletions, its
  Batal apart from the tool's name) instead of its usual tools. A patrol or a recording under way
  keeps its own tools. The status bar shows the active site (SITUS), the bar's Routes is Sites,
  and when the active site changes the map forgets the trail, the scans and the route it drew.
- A red *STOP not confirmed* banner ("STOP NOT CONFIRMED - use the robot's hardware stop", in
  Indonesian "STOP BELUM TERKONFIRMASI - pakai stop darurat di robot") when the robot has not
  confirmed a STOP 300 ms after the press, or at once when nothing could be sent. A STOP counts as
  confirmed only when the robot says the stop is engaged or a state shows the e-stop; "running"
  alone is not enough. The banner adds the robot's words when it refused the stop, carries *Hold
  to release* while the link is up and the robot shows no e-stop, and shows with the warnings off
  too. It stays across a lost link and a reconnect to the same robot, and clears when the stop is
  confirmed, a state shows the e-stop, or the release is answered ok; a new STOP replaces it, and
  connecting to another robot ends it. While it shows, the regular e-stop banner does not (a state
  from before the press said nothing about it). In busy, refused and unreachable it shows above
  the blur of the link's card, where it can be read.
- Timing lines in the Android log, for the tests on the robot
  (`adb logcat -v epoch -s flutter | grep '\[timing\]'`; README "Timing log"):
  - per STOP, when it went out and when it settled:
    `[timing] estop press=… id=… src=… link=… to_send_us=…`, then
    `[timing] estop press=… running_ms=… engaged_ms=… state_ms=… e2_ms=- banner=… released=…`;
  - every 10 s while driving, the joystick's rate and gaps:
    `[timing] joy 10s sent=… hz=… gap_ms_p50=… gap_ms_p95=… gap_ms_max=…`;
  - per WebRTC attempt, the ICE gathering and the first frame:
    `[timing] video cam=… path=… ice_ms=… first_frame_ms=… jpeg=…` (`-` where the attempt
    failed before it; `jpeg=1` when JPEG frames were asked for during the attempt);
  - every 10 s while a G12's sticks are read, how fast Skydroid's SDK answers:
    `[timing] sdk 10s n=… p50_ms=… p95_ms=… p99_ms=… max_ms=… skipped=…` (`n` is 0 on an H16,
    which pushes its channels; a build without the SDK logs nothing).
- More gaits from the robot in the gait menu, each with its own glyph: `basic_gait` (Gait dasar,
  the vendor's regular walk: the walk on the flat with an R), `stairs_regular_gait` (Gait tangga
  reguler: the stairs with an R) and `high_obstacle_gait` (Gait rintangan tinggi: the front feet
  up on a tall block). The S10 offers them once a test shows it keeps obeying Dharma in them;
  until then it offers `flat_gait` and `stairs_gait` only, and the menu stays as it is.
- Any other robot command named like a gait (`*_gait`, `gait_*`) goes to the gait menu too, with a
  generic glyph (the walk on a row of dots) and its name as the label (`foo_gait` reads "Foo
  gait"), so a gait the robot adds later shows without an app update. It goes out like every
  robot command: a refusal shows the robot's own words, or the handheld's for a reason the app
  knows, and it is locked while the robot's own charging program has the robot.

- A gait menu: the robot's gaits and speed gears are behind the rail's Gait button, apart from its
  actions, each with its own drawn glyph (flat, stairs, slope, rough ground, silent, crawl, the
  three speed gears); the one switched to last is lit, and the rail's button shows it. The actions
  drawer has no gaits any more. With a gait menu the rail keeps three basic actions (the fourth is
  in the drawer).
- The robot computer's memory in the info strip: `RAM 47%`, or `RAM 7.3/7.6 GB` when the robot
  sends only gigabytes (`state.health`: `ram`, `ram_used`, `ram_total`). The line turns to the
  caution colour when the CPU or the RAM reaches 90 % (or the hottest zone 80 °C, as before).
- Deleting a route on the routes page, when the robot offers `delete_route`: it asks first, sends
  `delete_route {"file": ...}`, and lists the routes again. The robot keeps the file in the site's
  `routes/.deleted/`; a refusal (the route is being recorded or driven, an unknown file) shows the
  robot's own words.
- Renaming a route on the routes page, when the robot offers `rename_route`
  (`{"file": ..., "to": ...}`): the name is typed in lowercase with `_` for a space, the rule
  (1-48 of a-z, 0-9, `_`, `-`) shows under it, and the route stays picked under its new file.
- Charging from the site's charging point, when the robot offers `dock_start`:
  - The routes page sets the charging point at the robot's place now (`mark_dock`), after asking
    to park the robot just in front of the dock, facing it.
  - The actions drawer's Charging menu sends Dock (`dock_start`), Undock (`dock_stop`) and Cancel
    (`dock_cancel`), each after a confirmation. The raw driver commands `dock` and `undock` move
    to an Advanced menu.
  - A banner shows `state.docking` while it is not idle: the state, whether the robot charges and
    the robot's own words, with Cancel on the way to the dock and Undock on it.
  - While the robot's own charging program has the robot (`program`, `undocking`, also after a
    raw `dock`), the sticks, AUTO / REMOTE, Berdiri, Duduk, the gaits and Ambil kendali are
    locked; the e-stop stays, and the banner warns that it aborts the charging program. After
    undocking: "Dorong stik atau tekan Berdiri untuk jalan".
- A patrol from the dock, when the robot offers `dock_patrol` (the Dharma bridge runs it: leave
  the dock, run the loaded route, dock again at the site's charging point):
  - A toggle "Mulai & akhiri di dock" (Start & end at the dock; "Dari dock" on the bar) right
    before Start, lit when on. It is on while the robot rests on the dock or charges; a tap sets
    it for the next start only, and a start, a new session or another robot forgets that.
  - With it on, Start switches to AUTO when needed and sends `dock_patrol` instead of
    `nav_start`, with the charging lock, the confirmations and the refusals of any start; the
    app never chains undock, start and dock itself.
  - While it runs a banner shows its phase (Keluar dari dock, Menyiapkan patroli, Patroli,
    Kembali ke dock, Docking), what it waits for and the route; the bar's End (`nav_stop`) ends
    it in every phase, Pause and Resume show only while it patrols, and Start is off. The site
    changes are off too, with the reason.
  - Its end (Selesai di dock, Gagal with why, Dibatalkan) shows once, for 10 s, also when the
    link was lost meanwhile; after Gagal or Dibatalkan it offers "Kembali ke dock" (`dock_start`).
    An end found when a session starts shows nothing.
  - After a lost link the app follows the robot's state and does not wait for the answer of
    `dock_patrol`, which went with the old session.
  - A robot without `dock_patrol` starts patrols as before.
- The routes page shows the robot's answers itself (a load, delete or rename that failed); before,
  they only showed on the drive screen under it.

- A big AUTO / REMOTE switch on the drive screen, from the robot's `state.mode`, sending
  `set_mode`; START, the H12's A key, M on a keyboard and the stick takeover still work. In REMOTE
  a chip over the picture says why the robot does not move as asked: "Terhalang" (Blocked) when
  its protective field reads `stop`, "Diperlambat" (Slowed) for `limited`, "Sensor" for `stale` or
  `blind`.
- Obstacle avoidance in REMOTE can be turned off and on from the drive screen, when the robot
  offers `remote_avoidance` (`{"on": false}` / `{"on": true}`). Turning it off asks first ("the
  robot does not stop for obstacles in Remote mode; the e-stop and the speed limits stay on").
  While it is off (`mode` remote with `field` off) a red banner says so, with a button to turn it
  on again. The bridge turns it on again when the session ends.
- The camera badge says how the picture comes: WebRTC; `WebRTC…` while it starts; JPEG for a
  camera without WebRTC or after WebRTC failed; `JPEG · WebRTC…` while the JPEG frames show and
  WebRTC connects (after a failure, or once an attempt has taken 2 s).
- The S10 driver's commands have their labels: `flat_gait` (Gait datar), `stairs_gait` (Gait
  tangga), `dock` (Dock bawaan), `undock` (Undock bawaan). The S10 rail shows Berdiri, Duduk,
  Ambil kendali and the gait menu; the motor stop and the charging are behind More, the robot's
  own dock and undock under Advanced.
- While a robot is connected the app holds an Android Wi-Fi lock (`WIFI_MODE_FULL_LOW_LATENCY`,
  else `WIFI_MODE_FULL_HIGH_PERF`), so Wi-Fi power save cannot hold a datagram back; the screen
  stays on as before. The app asks for the `WAKE_LOCK` permission for it.

- WebRTC video in a sealed (protocol v2) session, when the robot names video credentials of its
  own in `welcome.video` (`user`, `token`): the WHEP request authenticates with them, never with
  the teleop password. Without them a sealed session keeps the camera as JPEG frames, unless the
  robot says its MediaMTX needs no credentials.
- `"auth": "none"` in `welcome.video`: the robot's MediaMTX lets anyone on its network read the
  video. The WHEP request then carries no credentials at all (no `Authorization` header), in v1
  as well, and a sealed session plays WebRTC with it. Video credentials of the robot's own win
  over it; any other `auth` value is ignored.
- `welcome.video` may name the MediaMTX `host` and a path per camera (`paths`): every camera with
  a path plays over WebRTC, and switching the camera switches the WHEP endpoint. A camera without
  a path comes as JPEG frames. An invalid host or path is ignored; the offer stays. Robots that
  send neither work as before.

- A vendor brand in the System settings, behind the admin PIN: the vendor's own name (trimmed, at
  most 24 characters; empty is Dharma) and logo. The logo is picked from the gallery through the
  Android photo picker, scaled down to 512 px, checked that it decodes, and kept in the app's
  support folder under a new name each time; the one before it is deleted, and so are the
  picker's own copies in the app's cache. "Kembali ke Dharma" (Back to Dharma) forgets both. A
  logo whose file is gone shows Dharma's. A pick that is cancelled, does not decode or is too
  large (over 2 MB or 4096 px) changes nothing and says why.
- The System settings show the language, the vendor brand, this handheld (the controller,
  detected or chosen, the device model, the Skydroid SDK and its state, the Wi-Fi address, the
  app version) and a reset.
- A reset of the display and controls in the System settings ("Atur ulang", Reset), after asking:
  the look, the panels, the camera and its rate, the lidar and its colours and trail, the main
  view, the dead-man key, the figures and warnings on screen, the speed level and the G12's stick
  channels and their reversal go back to their defaults, so a G12 has the 3/4/1 sticks again. The
  connection, the controller, the admin PIN, the handheld's name, the vendor brand, the language
  and the patrol settings stay.
- NeuPAN, the path controller that steers around an obstacle on the raw LiDAR points instead of
  stopping at it, when the robot's welcome lists `neupan` in its `controllers`:
  - A switch "Pengendali: Standar / NeuPAN" (Controller: Standard / NeuPAN) in the patrol
    settings, under the patrol speed, when the robot offers both. It sends
    `set_controller {"name": "neupan"}` (or `"holonomic"`), shows the choice while the robot
    answers, and a refusal in the robot's own words. It is off while a route runs (also paused,
    dwelling or blocked) or a patrol from the dock runs, and says so; the state's `controller` says which one drives.
  - The drive screen shows NeuPAN's figures small in the line along the bottom: the time of its
    last optimisation and the nearest obstacle (`NeuPAN 42 ms · halangan 0.31 m`), amber above
    100 ms, and "NeuPAN: robot ditahan" (NeuPAN: holding) while its solver failed.
  - NeuPAN's plan (protocol v2 type 7, `M_NP_NA_1`: float32 x, y pairs in the map frame, about
    10 Hz while it drives a route) as a cyan line from the robot ahead, above the map, the route
    and the field view and below the robot. An empty frame clears it, a frame that is no plan is
    dropped, and a plan not sent again for 2 s goes, as it does when the link ends or the site
    changes. v1 has no stream for it.
  - A robot without `neupan` in its welcome's `controllers` sees the app as before: nothing of
    NeuPAN is shown or sent.
- The protective field's size from the app, when the robot's welcome lists `field_size` and it
  offers the Field layer (protocol v2 only): Settings > Field, a tab after Patroli ("Ukuran field
  pengaman", Protective field size), drawn as the other settings. Opening it reads the sizes
  (`field_size {}`). Four steppers with − and + at glove size: the front gap in AUTO and in
  REMOTE (0..2 m), the side gap (0..1 m), each by 0.01 m, and the turn gap in degrees (sent in
  radians, 0..1 rad). Each shows the size in use and the change, the front gap in use is marked
  (the field view's `in_remote`, else the robot's mode), and metre sizes below 0.05 m are amber
  with a hint. "Terapkan" (Apply) sends the changed sizes only, "Reset ke profil" (Reset to
  profile) the robot profile's sizes back (see Changed); while the robot is asked the tab says
  so, and a refusal shows in the robot's words. The tab shows what the robot says it uses (the answer's `data`, the field view's new
  `settings` when they come), never what was sent, and that the robot saves the sizes
  permanently (in its `~/.dharma/tuning.yaml`, read at every start). Nothing of it shows on the drive screen. With the Field tab the settings' tabs are a
  finger high where a glove's height does not fit (a G12); where even that does not fit (a
  Retroid) they scroll, and "Leave the robot" stays at the column's foot.

### Changed

- Tags (docs/briefs/tag-record.md, Dharma #86): `tags` no longer comes with every state, so the
  client keeps the session's last list (a state with `tags` replaces it, one without leaves it)
  and forgets it when the session ends; until the first one the list reads "Tag belum
  tersedia". The tag page shows only when the robot offers `record_tag`, `edit_tag` and
  `delete_tag`. `record_tag` waits up to 90 s (was 70 s); the form shows the family as the fixed
  label `tag36h11`, "ukur sisi kotak hitam, bukan kertasnya" under Ukuran, that the robot must
  see the tag (at most 4 m, not too oblique) and stand still, "Mencari tag... maks 10 detik"
  while it waits, and enables Rekam only with an active site and a localized robot. A name may
  not look like a frame (`tag36h11:9`) or be another tag's frame. The edit sheet warns that
  another id or size clears the survey. "Tersimpan" is now "Terekam". A kept-not-recorded
  answer for a tag surveyed before (`not recorded again, its previous pose stays: ...`) offers
  Rekam ulang too, with `"replace": true` when the robot is localized from that tag.

- Settings > Field follows the robot's saved field size (docs/briefs/field-size.md, Dharma
  #74): the note reads "Tersimpan di robot" (Saved on the robot). An answer whose `data` says
  `saved: false` shows "Berlaku sekarang, TIDAK tersimpan" (Applies now, NOT saved) with the
  robot's message, the sizes still from the data; `saved: true` or none shows nothing more.
  "Reset" is now "Reset ke profil" (Reset to profile): it asks first, then sends
  `field_size {"reset": true}` alone, on whenever the robot is not asked instead of only when
  the sizes differ from the ones read at the opening. Its answer shows "Kembali ke profil robot
  setelah Dharma restart" (Back to the robot profile after Dharma restarts) with the robot's
  message, the sizes in use unchanged; a refusal shows word for word.
- A command the robot refuses for a reason the app knows (a route running, a recording, docking,
  a mapping, an unknown or the active site, a missing service) says so in the handheld's words, on
  the drive screen and on the routes page; any other refusal stays as the robot said it. The
  question before deleting a route names the route, not the robot's file path.
- The joystick goes out at most once per 10 ms. A change within 10 ms of the last joystick goes
  when the 10 ms end, with the sticks as they are then, so it is late by less than 10 ms and never
  lost; a zero goes at once. A gamepad no longer pushes hundreds of joysticks a second to the
  robot.
- The JPEG camera frames are only a fallback for WebRTC. They are asked for a camera without
  WebRTC (no valid `welcome.video`, or no path for the camera), after a WebRTC attempt failed or
  its picture stalled until a frame plays again (also while the next attempt connects), and once
  an attempt has gone 2 s without a first frame. They no longer come while WebRTC starts: each
  start costs the robot's encoder about 20 s of half a core, and each frame costs the bridge its
  sealing. The session open asks for none either: the stream selection right after the welcome
  asks for them where needed, and goes again every 2 s while the frames it asked for stay away
  (the robot confirms no selection, and a lost one left a JPEG camera black). Switching the
  camera sends one stream selection, with the streams the new camera needs.
- The WebRTC video has no playout delay: each frame shows as soon as it is decoded
  (`zeroPlayoutDelay`, the field trial `WebRTC-ForcePlayoutDelay/min_ms:0,max_ms:0/`).
  `flutter_webrtc` is now `^1.7.0`, and `fake_async` a dev dependency for the timing tests.
- A robot command named like a gait that the app does not know no longer shows among the other
  actions (the rail, the drawer, "Other"): it is in the gait menu.
- Driving feel: the sticks have an expo curve (fine control near the centre, full speed at the
  end), and while the turn stick dominates a forward or sideways push below 15 % is dropped, so a
  turn in place stays a pure rotation (the robot checks a pure rotation much tighter). The speed
  level starts at 2 (60 %) instead of 1 (30 %).
- The protective field's words: `limited` reads "Diperlambat" (with the share kept when the robot
  sends `speed_scale`), only `stop` reads "Terhalang"; `stale` and `blind` read "Sensor".
- `delete_route`, `rename_route`, `robot_command` and `remote_avoidance` count as the bridge's own
  commands: a robot that sends no `robot_commands` never shows them as robot actions.
- Driving is faster: a stick reading goes out from the stick's own event, at once (no timer and
  no 25 ms gate in between), and every 20 ms (50 Hz, was 20 Hz) while driving; the drive screen
  reads the sticks every 20 ms (was 30 ms) and the H12's SDK is asked every 20 ms (was 50 ms).
  After the robot answers `set_mode remote` the joystick goes out at once, not with the next
  state. The UDP datagrams are marked DSCP EF (the Wi-Fi voice queue).
- An emergency stop goes out first, before the buzz and the toast (one buzz per press, after the
  send), ahead of any other command waiting for an answer. While the robot has not answered, it
  goes again with a zero joystick at +5 and +10 ms, then on every 20 ms tick until the robot runs
  it (was every 250 ms): five sends in the first 50 ms, whatever the tick's phase. A STOP drops
  an `estop_release` the robot has not answered yet: it is not sent again after the STOP, where it
  could have released the stop just made, and its late answer ends nothing.
- A robot driver command goes out as `robot_command {"name": ...}` when the robot offers
  `robot_command`, else by its bare name as before.
- `dock` and `undock` ask first (they take the robot out of navigation mode) and are never on the
  rail: they are behind More.
- The app is now called Dharma Controller: the Android launcher label, the window title, the
  About page and the start screen header (`DHARMA`) say so, and the repository is
  `DarmawanRobotics/DharmaController`. The Android application ID stays
  `com.darmawanrobotics.flutter_teleop`, so an installed app updates in place, and the protocol
  v2 prologue stays `pashupati-teleop-v2`.
- Releases publish `dharma-controller-<version>.apk` with its `.sha256` under the title
  `Dharma Controller <version>`, and the CI artifact is `dharma-controller-apk`.
- The hints for a missing inspection, missing person detection and an unsupported patrol speed
  no longer name Pashupati or `pashupati.env`: they point at the robot configuration and the
  robot software, because they show for every robot.
- The names left from the rename now say Dharma: the stack's own commands are `stackCommands`
  (`STACK_COMMANDS` in the pretend robot, which reports the version `dharma 3.0 (dummy)`), the
  unused `note` fields are gone from `assets/robots.json`, and the screenshots for the user manual
  point at the Dharma repository with neutral route paths. The protocol v2 prologue stays
  `pashupati-teleop-v2`.
- The start screen header, the About page and the app's title (the task switcher) wear the
  vendor's brand: `EZRA` and `Ezra Controller` for the vendor Ezra, its logo beside the name.
  The Android launcher label stays "Dharma Controller", fixed in the manifest when the app is
  built. New dependencies: `image_picker` (with `image_picker_android`, for the photo picker) and
  `path_provider`.
- Less work per state of the robot (ten a second), nothing new to see:
  - The drive screen builds only what a state changes: the map and the camera follow every state,
    the status bar and the bottom bar only what they show, the layout only the link, the session,
    the charging lock and the sticks. The rail with STOP follows every state as before.
  - The connect page under the drive screen, and the inspection and patrol page, are built only
    when what they show changes.
  - The gait menu and the actions drawer are built only while open or sliding shut.
  - The map keeps its trail as one path in metres and its labels between paints, and no longer
    copies its scans per build.
  - The panel opacity and stop time sliders save once a drag, as the camera rate did.
  - Route lists sort by when each route was recorded read once, and keep each route's line;
    text styles are built once a look.
- Larger touch targets, readable banners and status bar for bright sites and gloves:
  - Theme: spacing (`Gap`) and target (`Hit`: 48 for a finger, 56 for a glove) tokens; small
    text 13 and micro 11.5; buttons at least 48 high in 15 w700 words; padded tap targets; words
    on orange in `onRemote` (4.90:1 light, 8.85:1 dark, was white at 3.68:1 in light), on yellow
    in `onCaution`, the deep red `stopStrong` under white (6.54:1). A test checks every pair in
    both looks (text 4.5:1, disabled 3:1). One `StatusBanner` (info, caution, danger, ok) and one
    `confirmAction` (Batal on the left, the action on the right, both 56) for the whole app.
  - Drive screen: the status bar drops whole cells, least needed first (health, field, site,
    localization, internet, signal; the battery stays), instead of shrinking all its words; it
    is 48 high, labels 11, values 14. The bottom bar is 56 high, its tools 56x48. With sites
    the idle bar shows Lokasi only while the robot is not localized, and Tag is in the active
    site's detail (both stay in the Situs page). The rail's tiles grow to 56 where there is
    room; STOP keeps its size and place. The view buttons are 48 high. Obstacle avoidance off
    and charging are solid banners with 44 high buttons; the figures over the picture sit on a
    see-through plate. Dock, undock, avoidance off and leaving ask through `confirmAction`;
    STOP never asks.
  - Situs & rute page, inspection & patrol page: a 56 header with a 48 back button
    (`PageScaffold`). A route's "Ganti nama" and red "Hapus" are apart, 48 high; "Muat rute" is
    56 high. Route rows 56, site rows 64.
  - Start screen: the message under the steps has three lines, so the longest refusal is whole;
    the connect button is 56 high; the version (three taps for the admin settings) is a finger
    high.
  - Settings: tabs 52 high (48 on a Retroid, so that leaving the robot stays in view), rows 56,
    the panels over the picture at least 60 % solid (an older, thinner setting reads as 60 %).
  - Patrol: switches, finding types, models and adding a type are 56 high; a type's dialog
    answers Batal left and Simpan right, deleting beside its title.
  - Tests measure every touch target of every screen at 667x375 (Retroid Pocket) and 960x600
    (Skydroid G12) with the app's own letters, and check that nothing overflows.

### Fixed

- The link card's Disconnect and Retry (busy, refused, unreachable) stand one above the other
  when the glove-sized buttons do not fit side by side, instead of running off the card.
- The bottom bar between the touch sticks, on a screen just wide enough to have them low (about
  750 dp), ran off its end: with the glove-sized tools the AUTO / REMOTE switch and the settings
  did not fit. The switch now shrinks as far as needed; where they fit, nothing changes.
- The link's timing runs on a steady clock (the wall time once, then a stopwatch): setting the
  handheld's clock, by network time or by hand, stalled the STOP resends, the joystick's
  keepalive, the ping, the command timeouts and the lost check until the clock caught up. The
  test message still carries the wall clock.
- After a switch to another robot, a camera picked on the robot before, which the new one does
  not have, is replaced by the new robot's first camera: its WebRTC was never tried, and it was
  asked for JPEG frames of a camera it does not have.
- The G12's stick poller times a request without an answer on the monotonic clock: when the wall
  clock was set back while a request was stuck, the next request waited for the SDK's own 2 s
  timeout instead of 400 ms.
- While the robot's own charging program has the robot (`program` or `undocking`), Start and
  Resume on the bottom bar are off and refused (they sent `set_mode auto` and `nav_start`), also
  when the lock begins while the hand-over to AUTO is answered. Every robot action but the motor
  stop and the robot's own dock, undock and charge commands is off too: other robots' take-control,
  stand and balance actions went out. A move confirmed after the lock began stays home.
- A thumb held on a touch stick through the charging lock does not drive when the lock ends; the
  stick lives again once the thumb lifts.
- The docking banner's warning wraps on a small screen, and says what holds: the robot cannot be
  moved, STOP aborts its charging program (Undock and Cancel still go, so "only STOP works" was
  wrong). The drawer's Dock is off while a docking already runs.
- A renamed route is titled by its new name, its day under it: Dharma lists every route with the
  time its file was made, so a renamed one kept showing its date. A route Dharma recorded
  (`2026-10-15_09-30-12`) starts the rename dialog empty, as the dummy's do. A name starts with a
  letter or a digit, as Dharma's rule asks, and a pasted name ending in `.csv` drops it and fits
  the 48 letters.
- The joystick repeats at 50 Hz and an unanswered STOP goes out every 20 ms, as meant: half a tick
  early now counts as on time (the timer fires a little late, so they went every other tick, about
  30 Hz).
- The bottom bar keeps AUTO / REMOTE and Settings in view; only the tools between them scroll (on
  the Retroid the switch pushed Settings out).
- Why the robot does not move (Terhalang, Diperlambat, Sensor) shows over the picture in REMOTE,
  so the bar's buttons no longer jump when the protective field changes.
- The camera badge (WebRTC / JPEG) sits above the bottom bar, not under it.
- A STOP is no longer dropped when the robot does not answer it in time. Only an answer of the
  robot (or its report of the stop) settles the STOP; until then the sticks send nothing but zero,
  and the STOP goes out again: when the telemetry comes back, not only when a new session starts,
  and every command timeout while the link is connected.
- A stick still pushed when the STOP is released no longer drives the robot at once at the held
  speed: after a STOP the sticks send zero until they rest once.
- Leaving the drive screen zeroes the velocity the client repeats while driving in REMOTE, whatever
  way the screen goes, not only through the exit that disconnects.

## [2.7.0] - 2026-11-14

### Added

- The robot's trip meter on the drive screen; holding it resets it.

## [2.6.1] - 2026-11-14

### Added

- A version tag publishes a signed APK as a GitHub Release.

### Changed

- Android Gradle Plugin 9.1.1, the minimum of the current Flutter stable.

[Unreleased]: https://github.com/DarmawanRobotics/DharmaController/compare/v2.7.0...HEAD
[2.7.0]: https://github.com/DarmawanRobotics/DharmaController/releases/tag/v2.7.0
[2.6.1]: https://github.com/DarmawanRobotics/DharmaController/releases/tag/v2.6.1
