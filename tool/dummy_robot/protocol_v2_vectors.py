#!/usr/bin/env python3
"""Writes test/vectors/protocol_v2.json: one whole v2 session with fixed keys, byte for byte.

    tool/dummy_robot/.venv/bin/python tool/dummy_robot/protocol_v2_vectors.py

The app's tests (test/protocol_v2_vectors_test.dart) make the same datagrams with the Dart
implementation and open these, so the two implementations are known to agree. Run it again only
when the protocol changes.
"""

from __future__ import annotations

import json
import pathlib
import struct

import teleop_v2 as v2

KEY = bytes.fromhex("5c1e0b1f6d0a4c27a3f1e98d2b74c6509e8f7a6b5c4d3e2f1a0b9c8d7e6f5a4b")
HANDHELD = bytes.fromhex("a8abababababababababababababababababababababababababababababab6b")
ROBOT = bytes.fromhex("b0cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd4d")
SESSION = 0x1A2B3C4D
OUT = pathlib.Path(__file__).resolve().parents[2] / "test" / "vectors" / "protocol_v2.json"


def main() -> None:
    head = v2.apci(v2.FORMAT_U, v2.STARTDT_ACT, SESSION, 0)
    noise, first = v2.initiate(KEY, head, HANDHELD)
    answer, _, _ = v2.respond(KEY, head, first, ROBOT)
    to_robot, to_handheld = v2.finish(noise, HANDHELD, answer)
    addr = ("192.0.2.7", 40000)
    handheld = v2.Channel(SESSION, addr, to_robot, to_handheld)
    robot = v2.Channel(SESSION, addr, to_handheld, to_robot)

    def entry(name: str, channel: v2.Channel, asdu: v2.Asdu, **values) -> dict:
        counter = channel.counter
        return {"name": name, "counter": counter, "asdu": asdu.encode().hex(),
                "datagram": channel.seal_asdus([asdu])[0].hex(), **values}

    def said(type_id: int, element: bytes) -> v2.Asdu:
        return v2.Asdu(type_id, v2.ACTIVATION, [(0, element)], v2.ANY_STATION)

    hello = {"name": "pad", "k": "secret", "streams": {"camera": True, "lidar": False}}
    command = {"id": 41, "name": "set_mode", "args": {"mode": "remote"}}
    from_handheld = [
        entry("C_SO_NA_1 act", handheld, said(v2.C_SO_NA_1, json.dumps(hello).encode()), json=hello),
        entry("C_JS_NA_1 act", handheld, said(v2.C_JS_NA_1, struct.pack("<fff", 0.5, -0.25, 1.0)),
              values=[0.5, -0.25, 1.0]),
        entry("C_PT_NA_1 act", handheld, said(v2.C_PT_NA_1, struct.pack("<fff", -1.0, 0.5, 0.0)),
              values=[-1.0, 0.5, 0.0]),
        entry("C_TS_NA_1 act", handheld, said(v2.C_TS_NA_1, struct.pack("<Q", 1796342400123)),
              time=1796342400123),
        entry("C_NC_NA_1 act", handheld, said(v2.C_NC_NA_1, json.dumps(command).encode()), json=command),
    ]
    stop_counter = handheld.counter
    stop = handheld.seal_stop()

    welcome = {"t": "welcome", "name": "Dummy", "commands": ["estop", "set_mode"], "limits": [1.0, 0.5, 1.5]}
    state = {"t": "state", "seq": 7, "mode": "remote", "estop": False}
    picture = bytes(range(256)) * 10  # 2560 bytes: three segments
    from_robot = [
        entry("C_SO_NA_1 actcon", robot, v2.asdu_from_message(welcome)),
        entry("M_RS_NA_1 periodic", robot, v2.asdu_from_message(state)),
        entry("C_TS_NA_1 actcon", robot, v2.asdu_from_message({"t": "pong", "ts": 1796342400123}),
              time=1796342400123),
        entry("C_NC_NA_1 actcon", robot, v2.asdu_from_message({"t": "ack", "id": 41, "ok": None})),
        entry("C_NC_NA_1 actterm", robot,
              v2.asdu_from_message({"t": "ack", "id": 41, "ok": True, "msg": "", "data": {"mode": "remote"}})),
        entry("C_NC_NA_1 actterm negative", robot,
              v2.asdu_from_message({"t": "ack", "id": 42, "ok": False, "msg": "unknown command"})),
        entry("C_SO_NA_1 actcon negative", robot, v2.asdu_from_message({"t": "busy", "msg": "pad 2"})),
    ] + [
        entry(f"M_CF_NA_1 segment {i}", robot, asdu, frame=9, index=i, count=3)
        for i, asdu in enumerate(v2.stream_asdus(1, 9, picture))
    ]

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps({
        "about": "teleop protocol v2, one session with fixed keys (tool/dummy_robot/protocol_v2_vectors.py)",
        "noise": v2.NOISE_NAME.decode(),
        "key": KEY.hex(),
        "session": SESSION,
        "handheld_ephemeral": HANDHELD.hex(),
        "robot_ephemeral": ROBOT.hex(),
        "startdt_act": (head + first).hex(),
        "startdt_con": (v2.apci(v2.FORMAT_U, v2.STARTDT_CON, SESSION, 0) + answer).hex(),
        "startdt_rej": (v2.apci(v2.FORMAT_U, v2.STARTDT_REJ, SESSION, 0) + bytes([v2.REJECT_KEY])).hex(),
        "key_to_robot": to_robot.hex(),
        "key_to_handheld": to_handheld.hex(),
        "from_handheld": from_handheld,
        "stopdt_act": {"counter": stop_counter, "datagram": stop.hex()},
        "from_robot": from_robot,
        "picture": picture.hex(),
    }, indent=1) + "\n")
    print(f"wrote {OUT.relative_to(OUT.parents[2])}")


if __name__ == "__main__":
    main()
