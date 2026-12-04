#!/usr/bin/env python3
"""Checks teleop_v2.py: the primitives against the RFC test vectors, then a whole session.

    tool/dummy_robot/.venv/bin/python tool/dummy_robot/test_teleop_v2.py

With the `noiseprotocol` package installed it also compares the handshake with that
implementation of Noise; without it that one check is skipped.
"""

from __future__ import annotations

import struct

import teleop_v2 as v2

KEY = bytes.fromhex("5c1e0b1f6d0a4c27a3f1e98d2b74c6509e8f7a6b5c4d3e2f1a0b9c8d7e6f5a4b")
HANDHELD = bytes.fromhex("a8abababababababababababababababababababababababababababababab6b")
ROBOT = bytes.fromhex("b0cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd4d")
SESSION = 0x1A2B3C4D


def x25519_rfc7748() -> None:
    alice = bytes.fromhex("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
    bob = bytes.fromhex("5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb")
    alice_public = v2.x25519(alice, v2.BASE_POINT)
    bob_public = v2.x25519(bob, v2.BASE_POINT)
    assert alice_public.hex() == "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a"
    assert bob_public.hex() == "de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f"
    shared = "4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742"
    assert v2.x25519(alice, bob_public).hex() == shared
    assert v2.x25519(bob, alice_public).hex() == shared


def aead_rfc8439() -> None:
    key = bytes(range(0x80, 0xA0))
    nonce = bytes.fromhex("070000004041424344454647")
    aad = bytes.fromhex("50515253c0c1c2c3c4c5c6c7")
    text = (b"Ladies and Gentlemen of the class of '99: If I could offer you only one tip for "
            b"the future, sunscreen would be it.")
    sealed = v2.seal(key, nonce, aad, text)
    assert sealed.hex() == (
        "d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d6"
        "3dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b36"
        "92ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc"
        "3ff4def08e4b7a9de576d26586cec64b6116"
        "1ae10b594f09e26a7e902ecbd0600691"), sealed.hex()
    assert v2.open_sealed(key, nonce, aad, sealed) == text
    assert v2.open_sealed(key, nonce, aad + b"x", sealed) is None
    assert v2.open_sealed(key, nonce, aad, sealed[:-1] + bytes([sealed[-1] ^ 1])) is None
    # many at once give what one at a time gives, whatever the lengths
    items = [(v2.nonce_of(i), bytes([i]) * i, bytes([i]) * n) for i, n in enumerate((0, 1, 63, 64, 65, 1200, 5000))]
    assert v2.seal_many(key, items) == [v2.seal(key, *item) for item in items]


def handshake() -> tuple[bytes, bytes, bytes, bytes]:
    head = v2.apci(v2.FORMAT_U, v2.STARTDT_ACT, SESSION, 0)
    noise, first = v2.initiate(KEY, head, HANDHELD)
    answer, robot_receives, robot_sends = v2.respond(KEY, head, first, ROBOT)
    sends, receives = v2.finish(noise, HANDHELD, answer)
    assert (sends, receives) == (robot_receives, robot_sends) and sends != receives
    assert len(first) == len(answer) == v2.HANDSHAKE_SIZE
    # another key, another session number or a changed byte: no answer
    assert v2.respond(bytes(32), head, first, ROBOT) is None
    assert v2.respond(KEY, v2.apci(v2.FORMAT_U, v2.STARTDT_ACT, SESSION + 1, 0), first, ROBOT) is None
    assert v2.respond(KEY, head, first[:-1] + bytes([first[-1] ^ 1]), ROBOT) is None
    noise, _ = v2.initiate(KEY, head, HANDHELD)
    assert v2.finish(noise, HANDHELD, answer[:-1] + bytes([answer[-1] ^ 1])) is None
    return first, answer, sends, receives


def against_noiseprotocol(first: bytes, answer: bytes, sends: bytes, receives: bytes) -> str:
    try:
        from noise.connection import Keypair, NoiseConnection
    except ImportError:
        return "skipped (no noiseprotocol package)"
    head = v2.apci(v2.FORMAT_U, v2.STARTDT_ACT, SESSION, 0)
    ends = []
    for private, starts in ((HANDHELD, True), (ROBOT, False)):
        end = NoiseConnection.from_name(v2.NOISE_NAME)
        end.set_as_initiator() if starts else end.set_as_responder()
        end.set_psks(KEY)
        end.set_prologue(v2.PROLOGUE + head)
        end.set_keypair_from_private_bytes(Keypair.EPHEMERAL, private)
        end.start_handshake()
        ends.append(end)
    handheld, robot = ends
    assert handheld.write_message(b"") == first
    assert robot.read_message(first) == b""
    assert robot.write_message(b"") == answer
    assert handheld.read_message(answer) == b""
    # its first transport messages are ours with counter 0 and no associated data
    assert handheld.encrypt(b"to the robot") == v2.seal(sends, v2.nonce_of(0), b"", b"to the robot")
    assert robot.encrypt(b"to the handheld") == v2.seal(receives, v2.nonce_of(0), b"", b"to the handheld")
    return "same as noiseprotocol"


def replay_window() -> None:
    window = v2.ReplayWindow()
    for counter in (0, 1, 5, 3):
        assert window.fresh(counter)
        window.mark(counter)
    assert not any(window.fresh(c) for c in (0, 1, 3, 5))
    assert window.fresh(2) and window.fresh(4) and window.fresh(6)
    window.mark(5 + v2.WINDOW)
    assert not window.fresh(5) and not window.fresh(4)  # older than the window, taken or not
    assert window.fresh(6) and window.fresh(5 + v2.WINDOW - 1)


def session() -> None:
    sent: list[tuple[bytes, tuple]] = []
    link = v2.RobotLink(KEY, lambda data, addr: sent.append((data, addr)), random=lambda n: ROBOT)
    addr = ("192.0.2.7", 40000)
    head = v2.apci(v2.FORMAT_U, v2.STARTDT_ACT, SESSION, 0)
    noise, first = v2.initiate(KEY, head, HANDHELD)

    # another key: told so, and nothing kept
    _, wrong = v2.initiate(bytes(32), head, HANDHELD)
    assert link.receive(head + wrong, addr, 0.0) is None
    assert sent.pop()[0] == v2.apci(v2.FORMAT_U, v2.STARTDT_REJ, SESSION, 0) + bytes([v2.REJECT_KEY])
    assert not link.waiting

    assert link.receive(head + first, addr, 0.0) is None
    answer = sent.pop()[0]
    assert link.receive(head + first, addr, 0.1) is None and sent.pop()[0] == answer  # asked again
    sends, receives = v2.finish(noise, HANDHELD, answer[v2.APCI_SIZE:])
    handheld = v2.Channel(SESSION, addr, sends, receives)

    def say(asdu: v2.Asdu) -> bytes:
        return handheld.seal_asdus([asdu])[0]

    joy = say(v2.Asdu(v2.C_JS_NA_1, v2.ACTIVATION, [(0, struct.pack("<fff", 0.5, 0, 0))], v2.ANY_STATION))
    assert link.receive(joy, addr, 0.2) is None  # the session is not open yet
    hello = say(v2.Asdu(v2.C_SO_NA_1, v2.ACTIVATION, [(0, b'{"name":"pad","k":"secret"}')], v2.ANY_STATION))
    channel, message = link.receive(hello, addr, 0.2)
    assert message == {"t": "hello", "name": "pad", "k": "secret"} and link.live is None
    link.commit(channel)
    assert link.live is channel and not link.waiting
    assert link.receive(hello, addr, 0.3) is None  # replayed
    assert link.receive(joy, addr, 0.3) is None  # it arrived once already, although too early
    joy = say(v2.Asdu(v2.C_JS_NA_1, v2.ACTIVATION, [(0, struct.pack("<fff", 0.5, 0, 0))], v2.ANY_STATION))
    assert link.receive(joy, ("192.0.2.8", 40000), 0.3) is None  # from somewhere else
    assert link.receive(joy[:-1] + bytes([joy[-1] ^ 1]), addr, 0.3) is None  # changed on the way
    assert link.receive(joy, addr, 0.3)[1] == {"t": "joy", "vx": 0.5, "vy": 0.0, "wz": 0.0}

    # the robot's answers open at the handheld, a whole camera frame in one go
    link.send(channel, [v2.asdu_from_message({"t": "welcome", "name": "dummy"})]
              + v2.stream_asdus(1, 7, bytes(3000)))
    opened = [v2.parse_asdu(handheld.open(data)) for data, _ in sent]
    assert [a.type for a in opened] == [v2.C_SO_NA_1] + [v2.M_CF_NA_1] * 3
    assert opened[0].reason == v2.ACTIVATION_CON and not opened[0].negative
    assert opened[3].objects[0][1][:8] == struct.pack("<IHH", 7, 2, 3)
    assert handheld.open(sent[0][0]) is None  # replayed

    stop = handheld.seal_stop()
    assert link.receive(stop, addr, 0.4) == (channel, {"t": "bye"})


def key_text() -> None:
    text = KEY.hex()
    assert v2.parse_key(text) == v2.parse_key(text.upper()) == KEY
    assert v2.parse_key(" ".join(text[i:i + 4] for i in range(0, 64, 4)) + "\n") == KEY
    assert v2.parse_key(":".join(text[i:i + 2] for i in range(0, 64, 2))) == KEY
    for bad in ("", text[1:], text + "0", "g" + text[1:], text[:8] + "-" + text[8:], "0x" + text):
        try:
            v2.parse_key(bad)
        except ValueError:
            continue
        raise AssertionError(f"taken for a key: {bad!r}")


if __name__ == "__main__":
    x25519_rfc7748()
    aead_rfc8439()
    keys = handshake()
    print("noise:", against_noiseprotocol(*keys))
    replay_window()
    session()
    key_text()
    print("ok")
