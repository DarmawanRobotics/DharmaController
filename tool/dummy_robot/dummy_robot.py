#!/usr/bin/env python3
"""A pretend robot that speaks the teleop protocol v2 (dharma_bridge), or v1 (teleop_udp_node).

Run it on a laptop to try every screen of the app without a robot:

    tool/dummy_robot/run.sh --robot lite3        # makes its own .venv the first time
    tool/dummy_robot/run.sh --key <64 hex digits> --token <password>   # protocol v2, sealed

Put the laptop and the handheld on the same network (a phone's hotspot is fine): the app finds
the dummy by itself and connects. It walks around a simulated hall: drive it in REMOTE, record a
route, start a patrol in AUTO. Telemetry and a 5-layer lidar scan at 10 Hz, camera JPEGs at the
rate the app asks, the loaded route, inspection, people, battery and the trip meter.

In REMOTE its protective field keeps it back from the wall ahead; `remote_avoidance` turns that
off (the state's field reads `off`) until the session ends. The robot's own commands come by
their bare name or inside `robot_command`, as the Dharma bridge takes them.

It keeps three sites, as the Dharma bridge does (one per mall): mall_a, active, localized from
tags and holding the routes; mall_b, localized from its start point (no tags); office_tower, not
mapped yet. The app's Sites page uses, maps, renames and deletes them, with the bridge's answers
and refusals; while mapping the state carries `mapping` and the mapped area grows as it drives.
"""

from __future__ import annotations

import argparse
import io
import json
import math
import pathlib
import random
import re
import socket
import struct
import time
from collections.abc import Callable
from dataclasses import dataclass, field

import numpy as np
from PIL import Image, ImageDraw

import teleop_v2 as v2

# names and speed limits of the pretend robots; their cameras and actions come from the app's own
# assets/robots.json, so the dummy offers exactly what the app expects
MODELS = {
    "l1w": ("genisom-l1w-dummy", [1.2, 0.5, 1.5]),
    "go2": ("unitree-go2-dummy", [1.0, 0.5, 1.5]),
    "lite3": ("deep-lite3-dummy", [1.0, 0.4, 1.2]),
    "s10": ("lynx-s10-dummy", [2.0, 0.5, 1.8]),
}

ROBOTS_JSON = pathlib.Path(__file__).resolve().parents[2] / "assets" / "robots.json"


def profile(kind: str) -> tuple[list[dict], list[str]]:
    """The cameras and the action names of a model, from assets/robots.json."""
    try:
        data = json.loads(ROBOTS_JSON.read_text())
    except (OSError, ValueError):
        return [{"id": "front"}], ["stand_up", "sit_down"]
    for robot in data.get("robots", []):
        if robot.get("id") != kind:
            continue
        actions = robot.get("actions", {})
        names = [a if isinstance(a, str) else a.get("name", "") for a in actions.get("basic", [])]
        for group in actions.get("more", []):
            names += [a if isinstance(a, str) else a.get("name", "") for a in group.get("items", [])]
        return robot.get("cameras", []) or [{"id": "front"}], [n for n in names if n]
    return [{"id": "front"}], ["stand_up", "sit_down"]


STACK_COMMANDS = [
    "route_info",
    "set_mode", "estop", "estop_release", "nav_start", "nav_stop", "nav_pause", "nav_resume",
    "record_start", "record_stop", "mark_stop", "load_route", "get_route", "list_routes",
    "localize", "record_tags", "inspection_set", "inspection_models", "inspection_categories",
    "people_set", "nav_speed", "trip_reset", "robot_command", "remote_avoidance",
    "list_sites", "load_site", "mapping_start", "mapping_save", "mapping_stop", "rename_site",
    "delete_site",
]

# a site's name, as a route's without .csv: 1-48 of a-z 0-9 _ -, the first a-z or 0-9
SITE_NAME = re.compile(r"[a-z0-9][a-z0-9_-]{0,47}")

# navigation states in which a route runs: no site change while one does
RUNNING = {"JOINING", "FOLLOWING", "APPROACHING", "DWELLING", "PAUSED", "BLOCKED"}

# ---------------------------------------------------------------------------- the world


def build_world() -> tuple[np.ndarray, np.ndarray]:
    """Walls as rows of x0, y0, x1, y1, height: a 24 x 16 m hall with pillars, shelves, crates;
    and each wall's temperature in degrees C, for the thermal camera."""
    walls: list[tuple[float, float, float, float, float]] = []
    temps: list[float] = []

    def box(cx, cy, w, d, h, temp):
        x0, x1, y0, y1 = cx - w / 2, cx + w / 2, cy - d / 2, cy + d / 2
        walls.extend([(x0, y0, x1, y0, h), (x1, y0, x1, y1, h),
                      (x1, y1, x0, y1, h), (x0, y1, x0, y0, h)])
        temps.extend([temp] * 4)

    def pillar(cx, cy, r, temp):
        for i in range(10):
            a, b = 2 * math.pi * i / 10, 2 * math.pi * (i + 1) / 10
            walls.append((cx + r * math.cos(a), cy + r * math.sin(a),
                          cx + r * math.cos(b), cy + r * math.sin(b), 3.0))
            temps.append(temp)

    outer = [(-4, -4, 20, -4, 3), (20, -4, 20, 4, 3), (20, 6, 20, 12, 3),
             (20, 12, -4, 12, 3), (-4, 12, -4, -4, 3)]
    walls += outer
    temps += [24.5, 27.0, 26.0, 24.0, 23.5]   # the east wall in the sun
    pillar(2.0, 4, 0.35, 29.0)                # a pipe runs in the first pillar
    pillar(8.0, 4, 0.35, 25.0)
    pillar(14.0, 4, 0.35, 33.0)               # and a warm one in the last
    box(5, 9.5, 4, 0.6, 1.8, 24.0)            # shelves
    box(11, 9.5, 4, 0.6, 1.8, 26.5)           # a server rack, warm
    box(16.5, -1.5, 1.2, 1.2, 0.7, 23.0)      # crates
    box(17.8, -1.8, 0.8, 0.8, 0.45, 23.0)
    box(-1.5, 8, 1.0, 2.5, 1.1, 41.0)         # the electrical cabinet, hot
    walls.append((6, 1, 10, 1, 0.35))          # a low barrier only the low beams see
    temps.append(22.5)
    return np.array(walls, dtype=np.float64), np.array(temps, dtype=np.float32)


WORLD, WALL_TEMP = build_world()
CABINET = WALL_TEMP.max()

# the ironbow palette of thermal cameras: black, indigo, purple, red, orange, yellow, white
_IRONBOW_KEYS = np.array([
    (0.00, 0, 0, 12), (0.12, 26, 0, 78), (0.30, 110, 0, 142), (0.45, 182, 18, 120),
    (0.60, 228, 70, 40), (0.75, 250, 140, 0), (0.88, 255, 208, 50), (1.00, 255, 252, 230),
], dtype=np.float32)
IRONBOW = np.stack([np.interp(np.linspace(0, 1, 256), _IRONBOW_KEYS[:, 0], _IRONBOW_KEYS[:, c])
                    for c in (1, 2, 3)], axis=-1).astype(np.uint8)


def blur(a: np.ndarray, r: int = 2) -> np.ndarray:
    """A soft box blur (twice), as a thermal sensor's optics smear."""
    for _ in range(2):
        for axis in (0, 1):
            pad = np.pad(a, [(r, r) if i == axis else (0, 0) for i in range(2)], mode="edge")
            c = np.cumsum(pad, axis=axis, dtype=np.float64)
            c = np.insert(c, 0, 0, axis=axis)
            n = a.shape[axis]
            a = ((np.take(c, range(2 * r + 1, 2 * r + 1 + n), axis=axis)
                  - np.take(c, range(0, n), axis=axis)) / (2 * r + 1)).astype(np.float32)
    return a


def ray_hits(x: float, y: float, angles: np.ndarray) -> np.ndarray:
    """Distance from (x, y) along each angle to each wall (rays x walls); inf where it misses."""
    dx, dy = np.cos(angles)[:, None], np.sin(angles)[:, None]
    x0, y0, x1, y1 = (WORLD[:, i][None, :] for i in range(4))
    ex, ey = x1 - x0, y1 - y0
    denom = dx * ey - dy * ex
    with np.errstate(divide="ignore", invalid="ignore"):
        t = ((x0 - x) * ey - (y0 - y) * ex) / denom
        u = ((x0 - x) * dy - (y0 - y) * dx) / denom
    ok = (np.abs(denom) > 1e-9) & (t > 0.05) & (u >= 0) & (u <= 1)
    return np.where(ok, t, np.inf)


def nearest(hits: np.ndarray, z: float) -> np.ndarray:
    """Per ray, the nearest wall at least [z] tall."""
    return np.where(WORLD[None, :, 4] >= z, hits, np.inf).min(axis=1)


def default_route() -> list[list[float]]:
    points: list[list[float]] = []

    def line(x0, y0, x1, y1):
        n = round(math.hypot(x1 - x0, y1 - y0) / 0.3)
        points.extend([[x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n, 0.0] for i in range(n)])

    line(0, 0, 17, 0)
    line(17, 0, 17, 7)
    line(17, 7, 0, 7)
    line(0, 7, 0, 0)
    points.append([0.0, 0.0, 0.0])
    points[30][2], points[60][2], points[100][2] = 8, 5, 8  # stop points, seconds
    return points


def zigzag_route() -> list[list[float]]:
    """Up and down the aisles between the pillars and the shelves, two stop points."""
    points: list[list[float]] = []
    lanes = [(0.0, 2.0), (16.0, 2.0), (16.0, 6.0), (0.0, 6.0), (0.0, 8.0), (16.0, 8.0)]
    for (x0, y0), (x1, y1) in zip(lanes, lanes[1:]):
        n = max(1, round(math.hypot(x1 - x0, y1 - y0) / 0.3))
        points.extend([[x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n, 0.0] for i in range(n)])
    points.append([16.0, 8.0, 0.0])
    points[40][2], points[120][2] = 10, 6
    return points


# the routes the dummy has, as the robot keeps them: a folder per day, a file per recording
ROUTES = {
    "/home/robot/routes/2026-11-28/081530_path.csv": ("hall_loop", default_route),
    "/home/robot/routes/2026-12-01/142205_path.csv": ("aisles", zigzag_route),
}


def route_entry(file: str, points: list[list[float]], created: float | None = None) -> dict:
    """How list_routes and route_info describe a route: its points thinned to about 200."""
    step = max(1, len(points) // 200)
    thin = points[::step]
    if thin[-1] is not points[-1]:
        thin.append(points[-1])
    # keep every stop point
    thin = sorted({id(p): p for p in thin + [p for p in points if p[2] > 0]}.values(),
                  key=points.index)
    entry = {"file": file, "points": [[round(x, 2), round(y, 2), d] for x, y, d in thin]}
    if created:
        entry["created"] = created
    return entry


# ---------------------------------------------------------------------------- the robot


@dataclass
class Session:
    addr: tuple[str, int]
    name: str
    heard: float = field(default_factory=time.monotonic)
    camera: bool = True
    lidar: bool = True
    video: bool = False
    fps: float = 12
    camera_name: str = ""
    results: dict[int, dict] = field(default_factory=dict)
    channel: v2.Channel | None = None  # protocol v2: the sealed channel of this session


class DummyRobot:
    def __init__(self, kind: str, port: int, token: str, name: str, camera: bool, key: bytes | None = None):
        self.kind, self.port, self.token, self.camera = kind, port, token, camera
        self.name = name or MODELS[kind][0]
        self.limits = MODELS[kind][1]
        self.cameras, self.actions = profile(kind)
        self.camera_ids = [c["id"] for c in self.cameras]
        self.has_ptz = any(c.get("ptz") for c in self.cameras)
        self.ptz_pan = self.ptz_tilt = 0.0  # degrees
        self.ptz_zoom = 1.0
        self.ptz_speed = (0.0, 0.0, 0.0)
        self.ptz_at = 0.0
        self.ptz_poses: list[dict] = []
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        self.sock.bind(("0.0.0.0", port))
        self.sock.setblocking(False)
        # with a key the robot takes sealed sessions only (protocol v2)
        self.link = v2.RobotLink(key, self.sendto) if key else None
        self.session: Session | None = None
        self.rng = random.Random(7)
        # slow commands: due, session, id, and what then (a name, or the end of a site change)
        self.pending: list[tuple[float, Session, int, str | Callable[[], tuple[bool, str, dict]]]] = []

        self.x = self.y = self.yaw = 0.0
        self.vx = self.vy = self.wz = 0.0
        self.jx = self.jy = self.jz = 0.0
        self.joy_at = 0.0
        self.mode, self.estop = "auto", False
        self.avoidance = True  # obstacle avoidance in REMOTE: off for a session by remote_avoidance
        self.nav, self.nav_msg = "NAV_INACTIVE", ""
        self.lap = self.target = 0
        self.dwell_left = 0.0
        self.patrol_speed = 0.6
        self.recording, self.recorded = False, []
        self.route = default_route()
        # the sites: a map, tags or not, a charging point, routes (file -> make points, recorded)
        now = time.time()
        self.sites: dict[str, dict] = {
            "mall_a": {"map": True, "mapped": now - 3 * 86400, "tags": True, "dock": True,
                       "routes": {f: (make, None) for f, (_, make) in ROUTES.items()}},
            "mall_b": {"map": True, "mapped": now - 9 * 86400, "tags": False, "dock": False,
                       "routes": {"/home/robot/sites/mall_b/routes/2026-11-20/101500_path.csv":
                                  (zigzag_route, None)}},
            "office_tower": {"map": False, "tags": False, "dock": False, "routes": {}},
        }
        self.site = "mall_a"
        self.route_site = "mall_a"  # whose route the follower holds: nav_start refuses another's
        self.mapping: dict | None = None  # the site mapped now, when, and the mapper's figures
        self.site_changing = False  # a load_site or mapping_start is under way
        self.tags_until = 0.0  # record_tags runs until then
        self.localization = 'apriltag "base_map" (auto start)'
        self.battery = 87.0
        self.trip_m = self.trip_s = self.trip_top = 0.0
        self.trip_since = time.time()
        self.inspection_on, self.inspection_interval = True, 2.0
        self.model = "qwen3-vl:2b-instruct"
        self.inspections = self.reports = 0
        self.last_finding, self.last_inspection = "none", time.monotonic()
        self.people_on = True
        self.categories = [
            {"name": "trash", "desc": "any loose item lying on the floor", "report": True, "builtin": True},
            {"name": "spill", "desc": "liquid, a wet patch or a puddle", "report": True, "builtin": True},
            {"name": "stain", "desc": "a dry dirty mark or smear", "report": False, "builtin": True},
        ]
        self.seq = 0
        self.frame = 0

    # ------------------------------------------------------------------ network

    def sendto(self, data: bytes, addr) -> None:
        try:
            self.sock.sendto(data, addr)
        except OSError:
            pass

    def send(self, msg: dict, addr, channel: v2.Channel | None = None) -> None:
        """One message to a handheld: JSON in v1, a sealed ASDU over [channel] in v2."""
        if channel is not None:
            asdu = v2.asdu_from_message(msg)
            if asdu is not None:
                self.link.send(channel, [asdu])
            return
        self.sendto(json.dumps(msg, separators=(",", ":")).encode(), addr)

    def to_app(self, msg: dict) -> None:
        if self.session:
            self.send(msg, self.session.addr, self.session.channel)

    def on_datagram(self, data: bytes, addr) -> None:
        if self.link is not None and data[:1] != b"{":
            got = self.link.receive(data, addr, time.monotonic())
            if got:
                self.on_message(got[1], addr, got[0])
            return
        try:
            msg = json.loads(data)
        except ValueError:
            return
        if not isinstance(msg, dict):
            return
        kind = msg.get("t")
        if kind == "discover":
            # in the clear in both versions: nothing in it is a secret
            self.send({"t": "beacon", "name": self.name, "secured": bool(self.token),
                       "in_use_by": self.session.name if self.session else "",
                       "mode": self.mode, "battery": round(self.battery), "robot": self.kind,
                       **({"protocol": 2} if self.link else {})}, addr)
        elif self.link is None:
            self.on_message(msg, addr, None)
        elif kind == "hello":
            self.send({"t": "denied"}, addr)  # a handheld without the key: told no, in its own protocol

    def on_message(self, msg: dict, addr, channel: v2.Channel | None) -> None:
        """What a handheld said: a v1 message, or a v2 one that came sealed over [channel]."""
        kind = msg.get("t")
        # the token: in every message of v1; in v2 the password of the session open
        if self.token and (channel is None or kind == "hello") and msg.get("k") != self.token:
            self.send({"t": "denied"}, addr, channel)
            if channel is not None:
                self.link.drop(channel)
            return
        s = self.session
        same = s is not None and s.addr == addr
        if kind == "hello":
            if s and not same and time.monotonic() - s.heard < 3:
                self.send({"t": "busy", "msg": s.name}, addr, channel)
                if channel is not None:
                    self.link.drop(channel)
                return
            if not same:
                s = self.session = Session(addr, str(msg.get("name", "handheld")))
                print(f"{s.name} connected from {addr[0]}" + (" (protocol v2)" if channel else ""))
            fresh = not same or s.channel is not channel
            if channel is not None and s.channel is not channel:
                s.channel = channel  # the handheld's new handshake replaces its old one
                self.link.commit(channel)
            s.heard = time.monotonic()
            self.streams(s, msg.get("streams"))
            self.send({"t": "welcome", "name": self.name, "robot": self.kind,
                       "commands": STACK_COMMANDS + self.actions
                       + (["ptz_home", "ptz_add_pose"] if self.has_ptz else []),
                       "robot_commands": self.actions, "limits": self.limits,
                       "cameras": self.camera_ids,
                       "serial": f"{self.kind.upper()}-2026-{abs(hash(self.kind)) % 9000 + 1000}",
                       "version": "dharma 3.0 (dummy)"}, addr, channel)
            if fresh:
                self.avoidance = True  # a new session starts with obstacle avoidance on
                self.send_route(v2.REQUEST)
            return
        if not same or s.channel is not channel:
            return
        s.heard = time.monotonic()
        if kind == "joy":
            self.jx, self.jy, self.jz = (float(msg.get(k) or 0) for k in ("vx", "vy", "wz"))
            self.joy_at = time.monotonic()
        elif kind == "ptz" and self.has_ptz:
            self.ptz_speed = tuple(max(-1.0, min(1.0, float(msg.get(k) or 0))) for k in ("pan", "tilt", "zoom"))
            self.ptz_at = time.monotonic()
        elif kind == "ping":
            self.to_app({"t": "pong", "ts": msg.get("ts")})
        elif kind == "streams":
            self.streams(s, msg)
        elif kind == "cmd":
            self.on_command(s, msg)
        elif kind == "bye":
            print(f"{s.name} left")
            self.drop_session()

    def drop_session(self) -> None:
        s, self.session = self.session, None
        self.jx = self.jy = self.jz = 0.0
        self.avoidance = True  # obstacle avoidance comes back on when the session ends
        if s and s.channel is not None:
            self.link.drop(s.channel)

    @staticmethod
    def streams(s: Session, j) -> None:
        if not isinstance(j, dict):
            return
        s.camera = j.get("camera") is not False
        s.lidar = j.get("lidar") is not False
        s.video = j.get("video") is True
        fps = j.get("camera_fps")
        if isinstance(fps, (int, float)) and fps > 0:
            s.fps = max(1.0, min(30.0, float(fps)))
        if isinstance(j.get("camera_name"), str):
            s.camera_name = j["camera_name"]

    def send_stream(self, stream: int, payload: bytes, cause: int = v2.PERIODIC) -> None:
        """v1: `PSH1`, u8 stream, u32 frame, u16 chunk, u16 count, then up to 1200 bytes.

        v2: the same pieces as sealed segments, the whole frame sealed in one go.
        """
        if not self.session:
            return
        self.frame = (self.frame + 1) & 0xFFFFFFFF
        if self.session.channel is not None:
            self.link.send(self.session.channel, v2.stream_asdus(stream, self.frame, payload, cause))
            return
        chunk = 1200
        count = max(1, -(-len(payload) // chunk))
        for i in range(count):
            head = b"PSH1" + struct.pack("<BIHH", stream, self.frame, i, count)
            try:
                self.sock.sendto(head + payload[i * chunk:(i + 1) * chunk], self.session.addr)
            except OSError:
                return

    def send_route(self, cause: int = v2.SPONTANEOUS) -> None:
        self.send_stream(3, json.dumps({"t": "route", "points": self.route}).encode(), cause)

    # ------------------------------------------------------------------ commands

    def on_command(self, s: Session, msg: dict) -> None:
        cid = msg.get("id")
        if not isinstance(cid, int):
            return
        if cid in s.results:
            self.to_app(s.results[cid])
            return
        name = str(msg.get("name"))
        args = msg.get("args") if isinstance(msg.get("args"), dict) else {}
        print("cmd", name, json.dumps(args) if args else "")

        def answer(ok: bool, text: str = "", data=None):
            ack = {"t": "ack", "id": cid, "ok": ok, "msg": text}
            if data is not None:
                ack["data"] = data
            s.results[cid] = ack
            if len(s.results) > 200:
                s.results.pop(next(iter(s.results)))
            self.to_app(ack)

        def later(seconds: float, action: str | Callable[[], tuple[bool, str, dict]]):
            self.to_app({"t": "ack", "id": cid, "ok": None})  # running
            self.pending.append((time.monotonic() + seconds, s, cid, action))

        busy_site = "a site change is running: wait for it"

        if name == "set_mode":
            if args.get("mode") not in ("auto", "remote"):
                return answer(False, "unknown mode")
            self.mode = args["mode"]
            answer(True)
        elif name == "remote_avoidance":
            if not isinstance(args.get("on"), bool):
                return answer(False, "remote_avoidance needs args.on, true or false")
            self.avoidance = args["on"]
            word = "on" if self.avoidance else "off"
            answer(True, f"remote obstacle avoidance {word}", {"on": self.avoidance})
        elif name == "estop":
            self.estop = True
            if self.nav != "NAV_INACTIVE":
                self.nav = "PAUSED"
            answer(True)
        elif name == "estop_release":
            self.estop = False
            answer(True)
        elif name == "nav_start":
            if len(self.route) < 2:
                return answer(False, "no route loaded")
            if self.route_site != self.site:
                return answer(False, self.not_of_site())
            self.nav, self.target = "JOINING", self.nearest_point()
            answer(True)
        elif name == "nav_pause":
            self.nav = "PAUSED"
            answer(True)
        elif name == "nav_resume":
            if self.route_site != self.site:
                return answer(False, self.not_of_site())
            self.nav = "FOLLOWING"
            answer(True)
        elif name == "nav_stop":
            self.nav, self.nav_msg = "NAV_INACTIVE", ""
            answer(True)
        elif name == "nav_speed":
            self.patrol_speed = max(0.2, min(1.2, float(args.get("speed") or 0.6)))
            answer(True)
        elif name == "record_start":
            if self.site_changing:
                return answer(False, busy_site)
            self.recording, self.recorded = True, [[self.x, self.y, 0.0]]
            self.ptz_poses = []
            answer(True)
        elif name == "mark_stop":
            if not self.recording:
                return answer(False, "not recording")
            self.recorded.append([self.x, self.y, float(args.get("dwell") or 10)])
            answer(True)
        elif name == "record_stop":
            self.recording = False
            if len(self.recorded) > 1:
                points = list(self.recorded)
                self.route, self.route_site = points, self.site
                # into the active site's routes, a folder per day
                file = time.strftime(f"/home/robot/sites/{self.site}/routes/%Y-%m-%d/%H%M%S_path.csv")
                self.sites[self.site]["routes"][file] = (lambda: [list(p) for p in points], time.time())
                self.send_route()
            answer(True, f"saved {len(self.recorded)} points")
        elif name == "list_routes":
            site, why = self.site_asked(args)
            if site is None:
                return answer(False, why)
            entries = [route_entry(f, make(), created)
                       for f, (make, created) in self.sites[site]["routes"].items()]
            answer(True, "" if site == self.site else f"{len(entries)} routes in {site}", entries)
        elif name == "route_info":
            site, why = self.site_asked(args)
            if site is None:
                return answer(False, why)
            file = str(args.get("file"))
            route = self.sites[site]["routes"].get(file)
            if route is None:
                return answer(False, "no such route")
            answer(True, "", route_entry(file, route[0](), route[1]))
        elif name == "load_route":
            site = args.get("site")
            if isinstance(site, str) and site and site != self.site:
                return answer(False, f"{site} is not the active site: load it first")
            if self.site_changing:
                return answer(False, busy_site)
            route = self.sites[self.site]["routes"].get(str(args.get("file")))
            if route is None:
                return answer(False, "no such route")
            self.route, self.route_site = route[0](), self.site
            self.send_route()
            answer(True)
        elif name == "get_route":
            self.send_route()
            answer(True)
        elif name == "localize":
            later(1.2, "localize")
        elif name == "record_tags":
            if self.site_changing:
                return answer(False, busy_site)
            self.tags_until = time.monotonic() + 1.5
            later(1.5, "")
        elif name == "trip_reset":
            self.trip_m = self.trip_s = self.trip_top = 0.0
            self.trip_since = time.time()
            answer(True)
        elif name == "inspection_set":
            if "enabled" in args:
                self.inspection_on = args["enabled"] is True
            if "interval" in args:
                self.inspection_interval = float(args["interval"] or 0)
            if isinstance(args.get("model"), str):
                self.model = args["model"]
            if isinstance(args.get("categories"), list):
                self.categories = [{**c, "builtin": False} for c in args["categories"] if isinstance(c, dict)]
            answer(True)
        elif name == "inspection_models":
            answer(True, "", [{"name": m, "installed": True, "active": m == self.model}
                              for m in ("qwen3-vl:2b-instruct", "moondream:latest")])
        elif name == "inspection_categories":
            answer(True, "", self.categories)
        elif name == "people_set":
            self.people_on = args.get("enabled") is True
            answer(True)
        elif name == "ptz_home" and self.has_ptz:
            self.ptz_pan = self.ptz_tilt = 0.0
            self.ptz_zoom = 1.0
            answer(True)
        elif name == "ptz_add_pose" and self.has_ptz:
            if not self.recording:
                return answer(False, "not recording a route")
            self.ptz_poses.append({"x": self.x, "y": self.y, "pan": self.ptz_pan,
                                   "tilt": self.ptz_tilt, "zoom": self.ptz_zoom})
            answer(True, f"pose {len(self.ptz_poses)}")
        elif name == "robot_command":
            # one of the robot's own actions inside it, as the Dharma bridge takes them: it runs as
            # by its bare name; the bridge's words when the name is missing or not the robot's
            action = args.get("name")
            if not isinstance(action, str) or not action:
                return answer(False, "robot_command needs args.name")
            if action not in self.actions:
                return answer(False, f"not a robot command: {action}")
            later(0.9, "")
        elif name in self.actions:
            later(0.9, "")  # the robot's own actions take a moment
        elif name in ("list_sites", "load_site", "mapping_start", "mapping_save", "mapping_stop",
                      "rename_site", "delete_site"):
            self.on_site_command(name, args, answer, later)
        else:
            answer(False, "unknown command")

    # ------------------------------------------------------------------ sites

    def on_site_command(self, name: str, args: dict, answer, later) -> None:
        """The seven site commands, with the Dharma bridge's answers and refusals (one line, no
        path; the first refusal that applies)."""
        if name == "list_sites":
            sites = [{"site": n, "active": n == self.site, "map": site["map"],
                      **({"mapped": round(site["mapped"], 3)} if site["map"] else {}),
                      "routes": len(site["routes"]), "dock": site["dock"]}
                     for n, site in sorted(self.sites.items())]
            answer(True, f"{len(sites)} sites", sites)
        elif name == "load_site":
            site, origin = args.get("site"), args.get("origin", False)
            why = (self.name_refusal(site, "site") or self.flag_refusal(origin, "origin")
                   or (None if site in self.sites else f"no site {site}") or self.site_busy())
            if why:
                return answer(False, why)
            if site == self.site:
                if not origin:
                    return answer(True, f"{site} is already the active site",
                                  {"site": site, "localized": False})
                self.at_start_point(site)
                return answer(True, f"{site} localized at its start point",
                              {"site": site, "localized": True})
            self.site_changing = True

            def loaded() -> tuple[bool, str, dict]:
                self.site_changing = False
                self.site = site  # the follower keeps its route, of the site before
                if origin:
                    self.at_start_point(site)
                    return True, f"loaded {site}, localized at its start point", {"site": site, "localized": True}
                if self.sites[site]["tags"]:
                    self.localization = f'apriltag "{site}" (auto start)'
                    return True, f"loaded {site}", {"site": site, "localized": False}
                self.localization = "none"
                return True, f"loaded {site}, not localized: no tag of {site} in view", {"site": site, "localized": False}

            later(3.0, loaded)  # the site manager restarts localization with the site's map
        elif name == "mapping_start":
            site, reset = args.get("site"), args.get("reset", False)
            why = (self.name_refusal(site, "site") or self.flag_refusal(reset, "reset") or self.site_busy()
                   or (f"{site} is not the active site: load it first, or map it again from the start"
                       if site in self.sites and site != self.site and not reset else None))
            if why:
                return answer(False, why)
            self.site_changing = True

            def started() -> tuple[bool, str, dict]:
                self.site_changing = False
                if reset or site not in self.sites:
                    # a new site, or one mapped again: its map, tags, charging point and routes go
                    self.sites[site] = {"map": False, "tags": False, "dock": False, "routes": {}}
                self.site = site
                self.mapping = {"site": site, "since": time.monotonic(), "rejected": 0, "area": 0.0}
                return True, f"mapping {site}", {"site": site}

            later(2.0, started)
        elif name == "mapping_save":
            if not self.mapping:
                return answer(False, "not mapping: start mapping first")
            site = self.mapping["site"]
            self.sites[site].update(map=True, mapped=time.time())
            answer(True, f"map of {site} saved", {"site": site})
        elif name == "mapping_stop":
            save = args.get("save", False)
            why = self.flag_refusal(save, "save")
            if why:
                return answer(False, why)
            if not self.mapping:
                return answer(True, "not mapping", {"site": self.site, "saved": False})
            site, self.mapping = self.mapping["site"], None
            if save:
                self.sites[site].update(map=True, mapped=time.time())
                return answer(True, f"map of {site} saved, mapping stopped", {"site": site, "saved": True})
            answer(True, "mapping stopped", {"site": site, "saved": False})
        elif name == "rename_site":
            site, to = args.get("site"), args.get("to")
            why = (self.name_refusal(site, "site") or self.name_refusal(to, "to")
                   or (None if site in self.sites else f"no site {site}")
                   or (f"{site} is the active site: load another site first" if site == self.site else None)
                   or (f"{site} already has that name" if site == to else None)
                   or (f"{to} already exists" if to in self.sites else None)
                   or self.site_busy())
            if why:
                return answer(False, why)
            moved = self.sites.pop(site)
            moved["routes"] = {f.replace(f"/sites/{site}/", f"/sites/{to}/"): r
                               for f, r in moved["routes"].items()}
            self.sites[to] = moved
            answer(True, f"renamed {site} to {to}", {"site": to})
        elif name == "delete_site":
            site = args.get("site")
            why = (self.name_refusal(site, "site")
                   or (None if site in self.sites else f"no site {site}")
                   or (f"{site} is the active site: load another site first" if site == self.site else None)
                   or self.site_busy())
            if why:
                return answer(False, why)
            del self.sites[site]  # into the robot's trash, never listed again
            answer(True, f"deleted {site}", {"site": site})

    @staticmethod
    def name_refusal(name, word: str) -> str | None:
        """The refusal of a name that breaks the site name rule; [word] is site, or rename's to."""
        if isinstance(name, str) and SITE_NAME.fullmatch(name):
            return None
        return f"{word} must be a site name: a-z 0-9 _ -, 1-48, starting with a-z or 0-9"

    @staticmethod
    def flag_refusal(value, word: str) -> str | None:
        return None if isinstance(value, bool) else f"{word} must be true or false"

    def site_busy(self) -> str | None:
        """The bridge's busy rule: why a site change waits now (the first that applies), or None."""
        if self.nav in RUNNING:
            return "a route is running: stop it first"
        if self.recording:
            return "a route is being recorded: stop the recording first"
        if self.mapping:
            return f"mapping {self.mapping['site']}: stop mapping first"
        if self.site_changing:
            return "a site change is running: wait for it"
        if time.monotonic() < self.tags_until:
            return "tags are being recorded: wait for record_tags"
        return None

    def site_asked(self, args: dict) -> tuple[str | None, str]:
        """The site list_routes or route_info ask about (the active one without `site`), or None and
        the refusal."""
        site = args.get("site")
        if site is None or site == "":
            return self.site, ""
        why = self.name_refusal(site, "site") or (None if site in self.sites else f"no site {site}")
        return (None, why) if why else (site, "")

    def not_of_site(self) -> str:
        return f"the loaded route is not of {self.site}: load one of its routes first"

    def at_start_point(self, site: str) -> None:
        """The operator says the robot was switched on at [site]'s start point: it is there now."""
        self.x = self.y = self.yaw = 0.0
        self.vx = self.vy = self.wz = 0.0
        self.localization = f"start {site} (origin)"

    def mapping_state(self) -> dict:
        """The state's `mapping`: the site, and the mapper's figures once heard (after 2 s)."""
        m = self.mapping
        heard = time.monotonic() - m["since"]
        if heard < 2:
            return {"site": m["site"]}
        return {"site": m["site"], "scans": int(heard * 4), "rejected": m["rejected"],
                "area": round(m["area"], 1)}

    def finish_pending(self, now: float) -> None:
        for item in [p for p in self.pending if p[0] <= now]:
            self.pending.remove(item)
            _, s, cid, action = item
            ok, text, data = True, "", None
            if action == "localize":
                self.localization = 'apriltag "base_map" (manual)'
            elif callable(action):
                ok, text, data = action()  # a site change: what it did, said at its end
            ack = {"t": "ack", "id": cid, "ok": ok, "msg": text}
            if data is not None:
                ack["data"] = data
            s.results[cid] = ack
            if self.session is s:
                self.to_app(ack)

    def nearest_point(self) -> int:
        return min(range(len(self.route)),
                   key=lambda i: (self.route[i][0] - self.x) ** 2 + (self.route[i][1] - self.y) ** 2)

    # ------------------------------------------------------------------ motion

    def protective_field(self) -> str:
        """The protective field, from the nearest wall straight ahead: `stop` under 0.6 m,
        `limited` under 1.2 m, else `clear`; `off` in REMOTE while obstacle avoidance is off."""
        if self.mode == "remote" and not self.avoidance:
            return "off"
        ahead = nearest(ray_hits(self.x, self.y, np.array([self.yaw])), 0.2)[0]
        return "stop" if ahead < 0.6 else ("limited" if ahead < 1.2 else "clear")

    def step(self, dt: float, now: float) -> None:
        cx = cy = cz = 0.0
        if self.estop:
            pass
        elif self.mode == "remote":
            if now - self.joy_at < 0.5:
                cx, cy, cz = self.jx, self.jy, self.jz
                # its protective field holds it back from the wall ahead: forward at a creep
                # (0.3 m/s) where the field is limited, not at all where it stops; backing off,
                # sideways and turning stay free. Off (avoidance off in REMOTE): only the walls
                # themselves stop it
                cx = min(cx, {"stop": 0.0, "limited": 0.3}.get(self.protective_field(), cx))
        elif self.nav in ("JOINING", "FOLLOWING", "APPROACHING"):
            cx, cy, cz = self.follow()
        elif self.nav == "DWELLING":
            self.dwell_left -= dt
            self.nav_msg = f"inspecting {math.ceil(self.dwell_left)} s"
            if self.dwell_left <= 0:
                self.nav, self.nav_msg = "FOLLOWING", f"lap {self.lap}"
                self.target = (self.target + 1) % len(self.route)
        if self.has_ptz:
            if now - self.ptz_at > 0.6:
                self.ptz_speed = (0.0, 0.0, 0.0)  # the handheld stopped holding
            pan, tilt, zoom = self.ptz_speed
            self.ptz_pan = (self.ptz_pan + pan * 60 * dt + 180) % 360 - 180
            self.ptz_tilt = max(-30.0, min(60.0, self.ptz_tilt + tilt * 30 * dt))
            self.ptz_zoom = max(1.0, min(10.0, self.ptz_zoom * (1.8 ** (zoom * dt))))
        k = min(1.0, dt * 8)  # a little inertia
        self.vx += (cx - self.vx) * k
        self.vy += (cy - self.vy) * k
        self.wz += (cz - self.wz) * k
        c, s = math.cos(self.yaw), math.sin(self.yaw)
        nx = self.x + (self.vx * c - self.vy * s) * dt
        ny = self.y + (self.vx * s + self.vy * c) * dt
        dist = math.hypot(nx - self.x, ny - self.y)
        if dist > 0:
            free = nearest(ray_hits(self.x, self.y, np.array([math.atan2(ny - self.y, nx - self.x)])), 0.2)[0]
            if free < 0.35 + dist:  # walls stop it
                self.vx = self.vy = 0.0
                dist = 0.0
            else:
                self.x, self.y = nx, ny
                self.trip_m += dist
                self.trip_s += dt if dist > 0.001 else 0
        self.yaw = math.atan2(math.sin(self.yaw + self.wz * dt), math.cos(self.yaw + self.wz * dt))
        speed = dist / dt if dt > 0 else 0
        self.trip_top = max(self.trip_top, speed)
        if self.mapping and dist > 0:
            # the mapper covers a swath about 3 m wide; a scan taken fast is refused now and then
            self.mapping["area"] = min(384.0, self.mapping["area"] + dist * 3.0)
            if speed > 0.9 and self.rng.random() < 0.02:
                self.mapping["rejected"] += 1
        self.battery = max(5.0, self.battery - dt * (0.002 + speed * 0.01))
        if self.recording and self.recorded:
            lx, ly, _ = self.recorded[-1]
            if math.hypot(lx - self.x, ly - self.y) > 0.3:
                self.recorded.append([self.x, self.y, 0.0])

    def follow(self) -> tuple[float, float, float]:
        """Pure pursuit along the route; stops at the stop points."""
        if len(self.route) < 2:
            return 0.0, 0.0, 0.0
        goal = self.route[self.target]
        while math.hypot(goal[0] - self.x, goal[1] - self.y) < 0.4:
            if goal[2] > 0 and self.nav != "JOINING":
                self.nav, self.dwell_left = "DWELLING", goal[2]
                return 0.0, 0.0, 0.0
            self.target += 1
            if self.target >= len(self.route):
                self.target, self.lap = 0, self.lap + 1
            if self.nav == "JOINING":
                self.nav = "FOLLOWING"
            self.nav_msg = f"lap {self.lap}"
            goal = self.route[self.target]
        ahead_stop = any(p[2] > 0 for p in self.route[self.target:self.target + 12])
        if self.nav in ("FOLLOWING", "APPROACHING"):
            self.nav = "APPROACHING" if ahead_stop else "FOLLOWING"
        bearing = math.atan2(goal[1] - self.y, goal[0] - self.x)
        err = math.atan2(math.sin(bearing - self.yaw), math.cos(bearing - self.yaw))
        return self.patrol_speed * max(0.0, math.cos(err)), 0.0, max(-1.2, min(1.2, err * 2.2))

    # ------------------------------------------------------------------ telemetry

    def state(self) -> dict:
        now = time.time()
        speed = math.hypot(self.vx, self.vy)
        sec = int(now)
        people = (1 + sec % 3) if self.people_on and (sec // 10) % 2 == 0 else 0
        self.seq += 1
        last_age = int(time.monotonic() - self.last_inspection)
        return {
            "t": "state", "seq": self.seq, "pose": [self.x, self.y, self.yaw],
            "mode": self.mode, "nav": self.nav, "nav_msg": self.nav_msg,
            "mission": "" if self.nav == "NAV_INACTIVE" else "hall_loop",
            "localization": self.localization, "recording": self.recording,
            "site": self.site, **({"mapping": self.mapping_state()} if self.mapping else {}),
            "camera": self.current_camera(),
            **({"ptz": {"pan": self.ptz_pan, "tilt": self.ptz_tilt, "zoom": self.ptz_zoom,
                        "poses": len(self.ptz_poses)}} if self.has_ptz else {}),
            "battery": {"pct": self.battery, "v": 44 + self.battery / 25,
                        "a": -2.5 - speed * 6, "temp": 34.5,
                        "min": round(self.battery / (0.12 + speed * 0.6))},
            "driver": {"level": 0, "msg": ""},
            "cmd": [self.vx, self.vy, self.wz],
            "health": {"ok": self.battery > 15, "issues": [] if self.battery > 15 else ["battery low"],
                       "cpu": 28 + 10 * math.sin(now / 4), "gpu": 40 + 15 * math.sin(now / 2.5),
                       "ram": 47, "ram_used": 7.3, "ram_total": 15.3, "temp": 52 + 4 * math.sin(now / 9)},
            "estop": self.estop,
            "field": self.protective_field(),
            "tags": [[3, 0.42, 0.36, 0.55, 0.37, 0.55, 0.55, 0.42, 0.54]] if sec % 20 < 6 else [],
            "inspection": {
                "on": self.inspection_on, "state": "running" if self.inspection_on else "off",
                "model": self.model, "interval": self.inspection_interval,
                "count": self.inspections, "reports": self.reports,
                "queue": self.inspections % 4 if self.inspection_interval > 0 else 0, "queue_max": 8,
                "last": {"cat": self.last_finding, "reported": self.last_finding != "none", "ms": 820,
                         "age": last_age, "source": "periodic",
                         "desc": "clean floor" if self.last_finding == "none" else f"a {self.last_finding} by the shelf"},
            },
            "people": {"on": self.people_on, "state": "running" if self.people_on else "off",
                       "count": people, "ms": 45, "age": 0, "backend": "dummy",
                       "boxes": [[0.12 + i * 0.25, 0.3, 0.24 + i * 0.25, 0.9, 0.8 + i * 0.05]
                                 for i in range(people)]},
            "speed": {"target": self.patrol_speed, "min": 0.2, "max": 1.2},
            "trip": {"m": self.trip_m, "s": self.trip_s, "v": speed,
                     "avg": self.trip_m / self.trip_s if self.trip_s else 0,
                     "max": self.trip_top, "since": self.trip_since},
            "net": {"online": True, "ms": 38 + self.rng.randint(0, 25), "loss": 0, "target": "1.1.1.1"},
        }

    def current_camera(self) -> str:
        s = self.session
        name = s.camera_name if s else ""
        return name if name in self.camera_ids else self.camera_ids[0]

    def inspect(self) -> None:
        if not self.inspection_on:
            return
        every = 1.5 if self.inspection_interval <= 0 else self.inspection_interval
        if time.monotonic() - self.last_inspection < every:
            return
        self.last_inspection = time.monotonic()
        self.inspections += 1
        roll = self.rng.random()
        self.last_finding = "trash" if roll < 0.08 else ("spill" if roll < 0.12 else "none")
        if self.last_finding != "none":
            self.reports += 1

    def scan(self) -> bytes:
        """Rays every 0.5 degrees at five heights: int16 cm (x, y, z) in the robot frame."""
        angles = np.linspace(0, 2 * np.pi, 720, endpoint=False)
        hits = ray_hits(self.x, self.y, angles + self.yaw)
        rows = []
        for z in (-0.12, 0.15, 0.45, 0.9, 1.35):
            r = nearest(hits, z + 0.3)
            keep = np.isfinite(r) & (r < 30)
            rr = r[keep] + np.random.uniform(-0.015, 0.015, keep.sum())
            a = angles[keep]
            rows.append(np.stack([rr * np.cos(a), rr * np.sin(a), np.full_like(rr, z)], axis=1))
        return (np.concatenate(rows) * 100).round().astype("<i2").tobytes()

    # where each camera sits: (yaw offset, sideways offset m, field of view, width, height)
    VIEWS = {
        "camera": (0.0, 0.0, 1.4, 320, 180),
        "realsense": (0.0, 0.03, 1.5, 320, 180),
        "front": (0.0, 0.0, 1.6, 320, 180),
        "rear": (math.pi, 0.0, 1.6, 320, 180),
        "left": (math.pi / 2, 0.0, 1.6, 320, 180),
        "right": (-math.pi / 2, 0.0, 1.6, 320, 180),
        "360": (0.0, 0.0, 2 * math.pi, 720, 150),
    }

    def thermal(self, cx, cy, angles, heading, w, h, horizon, lens, fov) -> Image.Image:
        """The PTZ's thermal view: each thing at its temperature, a person walking, the sensor's
        blur and noise, an automatic range in the ironbow palette, a scale and the spot reading."""
        hits = np.where(WORLD[None, :, 4] >= 1.0, ray_hits(cx, cy, angles), np.inf)
        idx = hits.argmin(axis=1)
        dist = hits[np.arange(w), idx]
        seen = np.isfinite(dist)
        dist = np.where(seen, dist, 30.0)
        wall_t = np.where(seen, WALL_TEMP[idx], 22.0)
        wall_h = h * 0.9 * lens / np.maximum(0.3, dist)
        top, bottom = horizon - wall_h / 2, horizon + wall_h / 2
        rows = np.arange(h, dtype=np.float32)[:, None]
        ambient = 22.5
        temp = np.full((h, w), ambient - 1.2, dtype=np.float32)          # ceiling, cool
        temp -= np.clip((horizon - rows) / h, 0, 1) * 1.5
        floor = rows > bottom[None, :]
        fd = 0.55 * lens / np.maximum(0.01, (rows - horizon) / (h / 2))
        fx = cx + np.cos(angles)[None, :] * fd
        fy = cy + np.sin(angles)[None, :] * fd
        tiles = ((np.floor(fx * 2) + np.floor(fy * 2)) % 2) * 0.25          # floor tiles, faint
        temp = np.where(floor, 21.0 + tiles + 0.8 * np.exp(-fd / 2.5), temp)
        wall = (rows >= top[None, :]) & ~floor
        # objects cool towards the air with distance (the atmosphere in between)
        fade = np.exp(-dist / 30.0)
        surface = ambient + (wall_t - ambient) * fade
        # warmer at the top of a pillar's pipe, a hot breaker in the cabinet
        up = np.clip((bottom[None, :] - rows) / np.maximum(1, wall_h[None, :]), 0, 1)
        wall_temp = surface[None, :] + up * (wall_t[None, :] > 28) * 3.0
        hot = (wall_t[None, :] >= CABINET) & (up > 0.45) & (up < 0.62)
        hot &= (np.arange(w)[None, :] % 40) < 22
        wall_temp = np.where(hot, ambient + (68.0 - ambient) * fade[None, :], wall_temp)
        temp = np.where(wall, wall_temp, temp)
        # a person walking up and down by the shelves
        px = 9.0 + 3.0 * math.sin(time.time() / 6)
        py, body = 7.6, 0.24
        bearing = math.atan2(py - cy, px - cx)
        pd = math.hypot(px - cx, py - cy)
        off = np.arctan2(np.sin(angles - bearing), np.cos(angles - bearing))
        cols = (np.abs(off) < body / pd) & (pd < dist)
        if cols.any() and abs(math.atan2(math.sin(bearing - heading), math.cos(bearing - heading))) < fov:
            ppm = h * 0.9 * lens / pd / 2.4                  # pixels per metre at its distance
            feet, head = horizon + 1.0 * ppm, horizon - 0.75 * ppm
            shape = 1 - (off / (body / pd)) ** 2
            person = (rows >= head) & (rows <= feet) & cols[None, :] & (shape[None, :] > 0)
            skin = np.where(rows < head + 0.25 * ppm, 34.8, 31.5 + 1.5 * shape[None, :])
            temp = np.where(person, ambient + (skin - ambient) * math.exp(-pd / 30), temp)
        temp = blur(temp) + np.random.normal(0, 0.12, temp.shape).astype(np.float32)
        # automatic range, as the camera's AGC: at least 8 degrees across
        low, high = np.percentile(temp, 1), np.percentile(temp, 99.7)
        if high - low < 8:
            mid = (high + low) / 2
            low, high = mid - 4, mid + 4
        level = np.clip((temp - low) / (high - low) * 255, 0, 255).astype(np.uint8)
        picture = Image.fromarray(IRONBOW[level])
        draw = ImageDraw.Draw(picture)
        # the scale on the right edge, hottest on top
        bar_x, bar_top, bar_h = w - 14, 18, h - 44
        for y in range(bar_h):
            draw.line([(bar_x, bar_top + y), (bar_x + 6, bar_top + y)],
                      fill=tuple(int(v) for v in IRONBOW[255 - int(y / bar_h * 255)]))
        draw.text((w - 46, 4), f"{high:.1f}", fill=(255, 255, 255))
        draw.text((w - 46, bar_top + bar_h + 2), f"{low:.1f}", fill=(255, 255, 255))
        # the spot reading at the crosshair, and the hottest point marked
        spot = float(temp[h // 2, w // 2])
        draw.line([(w / 2 - 9, h / 2), (w / 2 + 9, h / 2)], fill=(255, 255, 255))
        draw.line([(w / 2, h / 2 - 9), (w / 2, h / 2 + 9)], fill=(255, 255, 255))
        draw.text((w / 2 + 8, h / 2 + 4), f"{spot:.1f}C", fill=(255, 255, 255))
        hy, hx = np.unravel_index(np.argmax(temp), temp.shape)
        draw.polygon([(hx, hy - 6), (hx - 5, hy - 13), (hx + 5, hy - 13)], fill=(255, 255, 255))
        draw.text((6, 4), f"MAX {temp.max():.1f}C", fill=(255, 255, 255))
        return picture

    def camera_frame(self) -> bytes:
        """The chosen camera's picture as JPEG; the PTZ's two side by side, visible | thermal."""
        cam = self.current_camera()
        if cam == "ptz":
            left, right = self.render("ptz_visible"), self.render("ptz_thermal")
            picture = Image.new("RGB", (left.width + right.width, left.height))
            picture.paste(left, (0, 0))
            picture.paste(right, (left.width, 0))
        else:
            picture = self.render(cam)
        out = io.BytesIO()
        picture.save(out, "JPEG", quality=72)
        return out.getvalue()

    def render(self, cam: str) -> Image.Image:
        """What a camera sees of the hall: sky, walls by distance, a tiled floor."""
        turn, side, fov, w, h = self.VIEWS.get(cam, self.VIEWS["front"])
        horizon = h / 2
        if cam.startswith("ptz"):
            turn, fov = math.radians(self.ptz_pan), 1.1 / self.ptz_zoom
            # tilting up lowers the horizon in the picture
            horizon = h / 2 + math.radians(self.ptz_tilt) / fov * w * (h / w)
        cx = self.x - math.sin(self.yaw) * side
        cy = self.y + math.cos(self.yaw) * side
        heading = self.yaw + turn
        angles = heading + fov / 2 - fov * np.arange(w) / w
        dist = nearest(ray_hits(cx, cy, angles), 1.0)
        dist = np.where(np.isfinite(dist), dist, 30)
        if fov < math.pi:
            dist = dist * np.cos(angles - heading)  # flat lens: no fisheye
        lens = 1.4 / fov if fov < math.pi else 1.0  # a narrow (zoomed) view makes things bigger
        wall_h = h * 0.9 * lens / np.maximum(0.3, dist)
        top, bottom = horizon - wall_h / 2, horizon + wall_h / 2
        rows = np.arange(h)[:, None]
        img = np.zeros((h, w, 3), dtype=np.float32)
        t = np.clip(rows / max(1.0, horizon), 0, 1)
        img[:] = np.stack([40 + 30 * t, 60 + 40 * t, 90 + 50 * t], axis=-1)  # sky
        floor_row = np.maximum(0.01, (rows - horizon) / (h / 2))
        fd = 0.55 * lens / floor_row
        fx = cx + np.cos(angles)[None, :] * fd
        fy = cy + np.sin(angles)[None, :] * fd
        tile = ((np.floor(fx) + np.floor(fy)) % 2 == 0)
        fv = np.where(tile, 95, 70) / (1 + fd * 0.15)
        floor = rows > bottom[None, :]
        img[floor] = np.stack([fv, fv + 6, fv + 4], axis=-1)[floor]
        shade = 220 / (1 + dist * 0.25)
        wall = (rows >= top[None, :]) & (rows <= bottom[None, :])
        wall_rgb = np.stack([shade * 0.75, shade * 0.8, shade], axis=-1)[None, :, :].repeat(h, 0)
        img[wall] = wall_rgb[wall]
        if cam == "ptz_thermal":
            return self.thermal(cx, cy, angles, heading, w, h, horizon, lens, fov)
        if cam == "realsense":
            # a depth picture: near red to far blue, no depth (the sky) black
            depth = np.full((h, w), np.nan, dtype=np.float32)
            depth[floor] = np.broadcast_to(fd, (h, w))[floor]
            depth[wall] = np.broadcast_to(dist[None, :], (h, w))[wall]
            t = np.clip(depth / 8.0, 0, 1)
            ramp = np.stack([
                np.clip(1.6 - 2.4 * t, 0, 1),
                np.clip(1.0 - np.abs(t - 0.45) * 2.4, 0, 1),
                np.clip(2.2 * t - 0.6, 0, 1),
            ], axis=-1) * 235
            img = np.where(np.isnan(depth)[..., None], 0, ramp)
        picture = Image.fromarray(np.clip(np.nan_to_num(img), 0, 255).astype(np.uint8))
        draw = ImageDraw.Draw(picture)
        if cam == "360":  # where the robot faces, on the panorama
            for label, at in (("F", 0.5), ("L", 0.25), ("R", 0.75), ("B", 0.0)):
                x = int(at * w) % w
                draw.line([(x, 0), (x, 10)], fill=(255, 200, 80))
                draw.text((x + 3, 1), label, fill=(255, 200, 80))
        if cam.startswith("ptz"):  # a crosshair and the pose, as a PTZ camera's picture has
            draw.line([(w / 2 - 10, h / 2), (w / 2 + 10, h / 2)], fill=(255, 255, 255))
            draw.line([(w / 2, h / 2 - 10), (w / 2, h / 2 + 10)], fill=(255, 255, 255))
            draw.text((w - 118, 4), f"P{self.ptz_pan:+.0f} T{self.ptz_tilt:+.0f} {self.ptz_zoom:.1f}x",
                      fill=(255, 220, 120))
        draw.text((6, h - 14), f"{cam.upper()}  {time.strftime('%H:%M:%S')}  {self.mode.upper()}",
                  fill=(255, 255, 255))
        return picture

    # ------------------------------------------------------------------ main loop

    def run(self) -> None:
        last = time.monotonic()
        next_state = next_frame = last
        while True:
            now = time.monotonic()
            while True:
                try:
                    data, addr = self.sock.recvfrom(65535)
                except BlockingIOError:
                    break
                except OSError:
                    break
                self.on_datagram(data, addr)
            self.step(now - last, now)
            last = now
            self.finish_pending(now)
            s = self.session
            if s and now - s.heard > 3:
                print(f"{s.name} went silent")
                self.drop_session()
                s = None
            if s and now >= next_state:
                next_state = now + 0.1
                self.to_app(self.state())
                if s.lidar:
                    self.send_stream(2, self.scan())
                self.inspect()
            if s and self.camera and s.camera and not s.video and now >= next_frame:
                next_frame = now + 1 / s.fps
                self.send_stream(1, self.camera_frame())
            time.sleep(0.01)


def addresses() -> list[str]:
    found = set()
    try:
        probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        probe.connect(("1.1.1.1", 80))  # no packet is sent: only picks the outgoing interface
        found.add(probe.getsockname()[0])
        probe.close()
    except OSError:
        pass
    try:
        found.update(a for a in socket.gethostbyname_ex(socket.gethostname())[2] if not a.startswith("127."))
    except OSError:
        pass
    return sorted(found)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--robot", choices=sorted(MODELS), default="lite3", help="the model it plays")
    parser.add_argument("--port", type=int, default=9870)
    parser.add_argument("--token", default="", help="the token the app must send (default: any)")
    parser.add_argument("--key", default="", help="the key of protocol v2, 64 hex digits: with it the "
                        "robot takes sealed sessions only, and the token is their password")
    parser.add_argument("--name", default="", help="the robot's name in the app")
    parser.add_argument("--no-camera", action="store_true")
    args = parser.parse_args()
    try:
        key = v2.parse_key(args.key) if args.key else None
    except ValueError as error:
        parser.error(f"--key: {error}")
    robot = DummyRobot(args.robot, args.port, args.token, args.name, not args.no_camera, key)
    print(f'Dummy {args.robot} "{robot.name}" on UDP {args.port} '
          f'({"token set" if args.token else "any token"}'
          f'{", protocol v2 with a key" if key else ""})')
    print(f"  this computer: {', '.join(addresses()) or 'no network'}  (and 127.0.0.1)")
    print("  The app finds it on the same network by itself. Ctrl-C to stop.")
    try:
        robot.run()
    except KeyboardInterrupt:
        print("\nbye")


if __name__ == "__main__":
    main()
