"""Teleop protocol v2 (docs/protocol-v2.md), the robot's side: sealed APDUs over UDP.

One datagram is one APDU: a 16-byte APCI, then a body. A session starts with a Noise
NNpsk0_25519_ChaChaPoly_SHA256 handshake keyed with the 32-byte key both sides hold; after it
every APDU is sealed (ChaCha20-Poly1305, the APCI as associated data, its counter as the nonce).

The primitives are written out here (X25519 and Poly1305 on Python integers, ChaCha20 on numpy),
so the dummy robot needs nothing beyond numpy. They are checked against the RFC test vectors in
test_teleop_v2.py. They do not run in constant time: fine for a pretend robot, not for a real one.
"""

from __future__ import annotations

import hashlib
import hmac
import json
import os
import struct
from dataclasses import dataclass, field

import numpy as np

# ---------------------------------------------------------------------------- APCI

START = 0x68
VERSION = 2
APCI_SIZE = 16
TAG_SIZE = 16

FORMAT_I = 0x00  # information: a sealed ASDU
FORMAT_U = 0x03  # unnumbered: the handshake and the end of a session

STARTDT_ACT = 0x07  # handheld: Noise message 1
STARTDT_CON = 0x0B  # robot: Noise message 2
STARTDT_REJ = 0x0F  # robot: no session (one reason byte, not sealed)
STOPDT_ACT = 0x13  # either side: the session ends (sealed, nothing inside)

REJECT_KEY = 1  # the handshake did not authenticate: another key
REJECT_VERSION = 2  # this robot does not speak that version


def apci(fmt: int, control: int, session: int, counter: int, version: int = VERSION) -> bytes:
    return struct.pack("<BBBBIQ", START, version, fmt, control, session, counter)


def parse_apci(data: bytes) -> tuple[int, int, int, int, int] | None:
    """(version, format, control, session, counter), or None when it is not an APDU."""
    if len(data) < APCI_SIZE or data[0] != START:
        return None
    _, version, fmt, control, session, counter = struct.unpack_from("<BBBBIQ", data)
    return version, fmt, control, session, counter


# ---------------------------------------------------------------------------- ASDU

M_RS_NA_1 = 1  # robot state (JSON)
M_CF_NA_1 = 2  # camera frame (segment)
M_LS_NA_1 = 3  # lidar scan (segment)
M_RP_NA_1 = 4  # route points (segment)
M_LM_NA_1 = 5  # map points, map frame (segment); the dummy sends none
M_FV_NA_1 = 6  # field view (segment of JSON); the dummy sends none
C_JS_NA_1 = 45  # joystick: vx, vy, wz
C_PT_NA_1 = 46  # pan-tilt-zoom speeds
C_NC_NA_1 = 47  # named command (JSON)
C_SS_NA_1 = 48  # stream selection (JSON)
C_SO_NA_1 = 100  # session open (JSON)
C_TS_NA_1 = 104  # test: a time that comes back

PERIODIC = 1
SPONTANEOUS = 3
REQUEST = 5
ACTIVATION = 6
ACTIVATION_CON = 7
ACTIVATION_TERM = 10
NEGATIVE = 0x40  # the P/N bit of the cause: refused, or failed
CAUSE_MASK = 0x3F

STATION = 1  # this robot's common address
ANY_STATION = 0xFFFF

SEGMENT = 1200  # bytes of a stream in one APDU, as in v1
STREAM_TYPES = {1: M_CF_NA_1, 2: M_LS_NA_1, 3: M_RP_NA_1}


@dataclass
class Asdu:
    type: int
    cause: int
    objects: list[tuple[int, bytes]]  # information object address, element
    station: int = STATION

    @property
    def negative(self) -> bool:
        return bool(self.cause & NEGATIVE)

    @property
    def reason(self) -> int:
        return self.cause & CAUSE_MASK

    def encode(self) -> bytes:
        out = [struct.pack("<BBHB", self.type, self.cause, self.station, len(self.objects))]
        for address, element in self.objects:
            out.append(struct.pack("<HH", address, len(element)))
            out.append(element)
        return b"".join(out)


def parse_asdu(data: bytes) -> Asdu | None:
    """None unless the bytes are exactly one well-formed ASDU."""
    if len(data) < 5:
        return None
    kind, cause, station, count = struct.unpack_from("<BBHB", data)
    at, objects = 5, []
    for _ in range(count):
        if at + 4 > len(data):
            return None
        address, size = struct.unpack_from("<HH", data, at)
        at += 4
        if at + size > len(data):
            return None
        objects.append((address, data[at:at + size]))
        at += size
    if at != len(data) or not objects:
        return None
    return Asdu(kind, cause, objects, station)


def _json(value: dict) -> bytes:
    return json.dumps(value, separators=(",", ":")).encode()


def asdu_from_message(msg: dict) -> Asdu | None:
    """A v1 message of the robot as the ASDU that carries it in v2."""
    kind = msg.get("t")
    rest = {k: v for k, v in msg.items() if k != "t"}
    if kind == "state":
        return Asdu(M_RS_NA_1, PERIODIC, [(0, _json(rest))])
    if kind == "welcome":
        return Asdu(C_SO_NA_1, ACTIVATION_CON, [(0, _json(rest))])
    if kind in ("denied", "busy"):
        return Asdu(C_SO_NA_1, ACTIVATION_CON | NEGATIVE, [(0, _json({"reason": kind, **rest}))])
    if kind == "ack":
        ok = rest.pop("ok", None)
        cause = ACTIVATION_CON if ok is None else ACTIVATION_TERM | (0 if ok else NEGATIVE)
        return Asdu(C_NC_NA_1, cause, [(0, _json(rest))])
    if kind == "pong":
        ts = msg.get("ts")
        return Asdu(C_TS_NA_1, ACTIVATION_CON, [(0, struct.pack("<Q", ts if isinstance(ts, int) else 0))])
    return None


def message_from_asdu(asdu: Asdu) -> dict | None:
    """What a handheld's ASDU says, as the v1 message the robot's logic already handles."""
    if asdu.station not in (STATION, ANY_STATION) or asdu.reason != ACTIVATION:
        return None
    element = asdu.objects[0][1]
    try:
        if asdu.type == C_JS_NA_1:
            vx, vy, wz = struct.unpack("<fff", element)
            return {"t": "joy", "vx": vx, "vy": vy, "wz": wz}
        if asdu.type == C_PT_NA_1:
            pan, tilt, zoom = struct.unpack("<fff", element)
            return {"t": "ptz", "pan": pan, "tilt": tilt, "zoom": zoom}
        if asdu.type == C_TS_NA_1:
            return {"t": "ping", "ts": struct.unpack("<Q", element)[0]}
        names = {C_SO_NA_1: "hello", C_NC_NA_1: "cmd", C_SS_NA_1: "streams"}
        if asdu.type in names:
            value = json.loads(element)
            if isinstance(value, dict):
                return {**value, "t": names[asdu.type]}
    except (struct.error, ValueError):
        pass
    return None


def stream_asdus(stream: int, frame: int, payload: bytes, cause: int = PERIODIC) -> list[Asdu]:
    """A camera frame, a lidar scan or the route, cut into segments of [SEGMENT] bytes."""
    count = max(1, -(-len(payload) // SEGMENT))
    return [
        Asdu(STREAM_TYPES[stream], cause,
             [(0, struct.pack("<IHH", frame, i, count) + payload[i * SEGMENT:(i + 1) * SEGMENT])])
        for i in range(count)
    ]


# ---------------------------------------------------------------------------- X25519 (RFC 7748)

_P = 2**255 - 19
BASE_POINT = (9).to_bytes(32, "little")


def x25519(scalar: bytes, point: bytes) -> bytes:
    k = int.from_bytes(scalar, "little")
    k = (k & ~7 & ((1 << 255) - 1)) | (1 << 254)
    u = int.from_bytes(point, "little") & ((1 << 255) - 1)
    x1, x2, z2, x3, z3, swap = u, 1, 0, u, 1, 0
    for t in reversed(range(255)):
        bit = (k >> t) & 1
        if swap ^ bit:
            x2, x3, z2, z3 = x3, x2, z3, z2
        swap = bit
        a, b = (x2 + z2) % _P, (x2 - z2) % _P
        aa, bb = a * a % _P, b * b % _P
        e = (aa - bb) % _P
        c, d = (x3 + z3) % _P, (x3 - z3) % _P
        da, cb = d * a % _P, c * b % _P
        x3 = (da + cb) ** 2 % _P
        z3 = x1 * (da - cb) ** 2 % _P
        x2 = aa * bb % _P
        z2 = e * (aa + 121665 * e) % _P
    if swap:
        x2, z2 = x3, z3
    return (x2 * pow(z2, _P - 2, _P) % _P).to_bytes(32, "little")


# ---------------------------------------------------------------------------- ChaCha20-Poly1305 (RFC 8439)

_SIGMA = np.frombuffer(b"expand 32-byte k", dtype="<u4")
_ROUNDS = ((0, 4, 8, 12), (1, 5, 9, 13), (2, 6, 10, 14), (3, 7, 11, 15),
           (0, 5, 10, 15), (1, 6, 11, 12), (2, 7, 8, 13), (3, 4, 9, 14))


def _key_stream(key: bytes, counters: np.ndarray, nonces: np.ndarray) -> np.ndarray:
    """One 64-byte block per row: block [counters][i] of the nonce [nonces][i] (three words)."""
    state = np.empty((16, len(counters)), dtype=np.uint32)
    state[0:4] = _SIGMA[:, None]
    state[4:12] = np.frombuffer(key, dtype="<u4")[:, None]
    state[12] = counters
    state[13:16] = nonces.T
    x = state.copy()
    for _ in range(10):
        for a, b, c, d in _ROUNDS:
            x[a] += x[b]
            x[d] ^= x[a]
            x[d] = (x[d] << 16) | (x[d] >> 16)
            x[c] += x[d]
            x[b] ^= x[c]
            x[b] = (x[b] << 12) | (x[b] >> 20)
            x[a] += x[b]
            x[d] ^= x[a]
            x[d] = (x[d] << 8) | (x[d] >> 24)
            x[c] += x[d]
            x[b] ^= x[c]
            x[b] = (x[b] << 7) | (x[b] >> 25)
    x += state
    return np.ascontiguousarray(x.T).astype("<u4", copy=False).view(np.uint8).reshape(-1, 64)


_R_MASK = 0x0FFFFFFC0FFFFFFC0FFFFFFC0FFFFFFF
_P1305 = (1 << 130) - 5


def _poly1305(message: bytes, key: bytes) -> bytes:
    r = int.from_bytes(key[:16], "little") & _R_MASK
    s = int.from_bytes(key[16:32], "little")
    acc = 0
    for i in range(0, len(message), 16):
        block = message[i:i + 16]
        acc = (acc + int.from_bytes(block, "little") + (1 << (8 * len(block)))) * r % _P1305
    return ((acc + s) & ((1 << 128) - 1)).to_bytes(16, "little")


def _tag(poly_key: bytes, aad: bytes, ciphertext: bytes) -> bytes:
    def pad(b: bytes) -> bytes:
        return b"\x00" * (-len(b) % 16)

    return _poly1305(aad + pad(aad) + ciphertext + pad(ciphertext)
                     + struct.pack("<QQ", len(aad), len(ciphertext)), poly_key)


def _crypt_many(key: bytes, items: list[tuple[bytes, bytes]]) -> list[tuple[bytes, bytes]]:
    """For each (nonce, text): the Poly1305 key of that nonce and the text XOR its key stream.

    Every block of every item in one numpy pass (a camera frame is some thirty APDUs).
    """
    counters, nonces, spans, at = [], [], [], 0
    for nonce, text in items:
        blocks = 1 + -(-len(text) // 64)
        counters.extend(range(blocks))
        nonces.extend([nonce] * blocks)
        spans.append((at, blocks))
        at += blocks
    stream = _key_stream(key, np.array(counters, dtype=np.uint32),
                         np.frombuffer(b"".join(nonces), dtype="<u4").reshape(-1, 3))
    out = []
    for (nonce, text), (first, blocks) in zip(items, spans):
        poly_key = stream[first, :32].tobytes()
        pad = stream[first + 1:first + blocks].reshape(-1)[:len(text)]
        out.append((poly_key, (np.frombuffer(text, dtype=np.uint8) ^ pad).tobytes()))
    return out


def seal_many(key: bytes, items: list[tuple[bytes, bytes, bytes]]) -> list[bytes]:
    """AEAD-seals each (nonce, associated data, plaintext): ciphertext then the 16-byte tag."""
    crypted = _crypt_many(key, [(nonce, text) for nonce, _, text in items])
    return [ct + _tag(poly_key, aad, ct) for (_, aad, _), (poly_key, ct) in zip(items, crypted)]


def seal(key: bytes, nonce: bytes, aad: bytes, plaintext: bytes) -> bytes:
    return seal_many(key, [(nonce, aad, plaintext)])[0]


def open_sealed(key: bytes, nonce: bytes, aad: bytes, sealed: bytes) -> bytes | None:
    """The plaintext, or None when the tag does not match."""
    if len(sealed) < TAG_SIZE:
        return None
    ciphertext, tag = sealed[:-TAG_SIZE], sealed[-TAG_SIZE:]
    poly_key, plaintext = _crypt_many(key, [(nonce, ciphertext)])[0]
    if not hmac.compare_digest(_tag(poly_key, aad, ciphertext), tag):
        return None
    return plaintext


def nonce_of(counter: int) -> bytes:
    """Noise's ChaChaPoly nonce: four zero bytes, then the counter, little-endian."""
    return b"\x00\x00\x00\x00" + struct.pack("<Q", counter)


# ---------------------------------------------------------------------------- Noise NNpsk0

NOISE_NAME = b"Noise_NNpsk0_25519_ChaChaPoly_SHA256"
PROLOGUE = b"pashupati-teleop-v2"
HANDSHAKE_SIZE = 32 + TAG_SIZE  # an ephemeral public key and the tag of an empty payload


def _hmac(key: bytes, data: bytes) -> bytes:
    return hmac.new(key, data, hashlib.sha256).digest()


def _hkdf(chaining_key: bytes, material: bytes, outputs: int) -> list[bytes]:
    temp = _hmac(chaining_key, material)
    out, last = [], b""
    for i in range(1, outputs + 1):
        last = _hmac(temp, last + bytes([i]))
        out.append(last)
    return out


class Noise:
    """The symmetric state of one handshake. [prologue]: what both sides already agree on."""

    def __init__(self, psk: bytes, prologue: bytes):
        self.h = hashlib.sha256(NOISE_NAME).digest()
        self.ck = self.h
        self.k = b""
        self.n = 0
        self.mix_hash(prologue)
        # psk0: the key goes in before anything else
        self.ck, temp, self.k = _hkdf(self.ck, psk, 3)
        self.mix_hash(temp)

    def mix_hash(self, data: bytes) -> None:
        self.h = hashlib.sha256(self.h + data).digest()

    def mix_key(self, material: bytes) -> None:
        self.ck, self.k = _hkdf(self.ck, material, 2)
        self.n = 0

    def ephemeral(self, public: bytes) -> None:
        """An `e` token; with a pre-shared key it also goes into the chaining key."""
        self.mix_hash(public)
        self.mix_key(public)

    def encrypt_and_hash(self, plaintext: bytes) -> bytes:
        sealed = seal(self.k, nonce_of(self.n), self.h, plaintext)
        self.n += 1
        self.mix_hash(sealed)
        return sealed

    def decrypt_and_hash(self, sealed: bytes) -> bytes | None:
        plaintext = open_sealed(self.k, nonce_of(self.n), self.h, sealed)
        if plaintext is None:
            return None
        self.n += 1
        self.mix_hash(sealed)
        return plaintext

    def split(self) -> tuple[bytes, bytes]:
        """The transport keys: the initiator's sending key, then the responder's."""
        first, second = _hkdf(self.ck, b"", 2)
        return first, second


def _shared(private: bytes, public: bytes) -> bytes | None:
    secret = x25519(private, public)
    return None if secret == bytes(32) else secret  # a point of low order: no secret at all


def initiate(psk: bytes, init_apci: bytes, ephemeral: bytes) -> tuple[Noise, bytes]:
    """The handheld's first message (for the test vectors; the robot never starts)."""
    noise = Noise(psk, PROLOGUE + init_apci)
    public = x25519(ephemeral, BASE_POINT)
    noise.ephemeral(public)
    return noise, public + noise.encrypt_and_hash(b"")


def finish(noise: Noise, ephemeral: bytes, message: bytes) -> tuple[bytes, bytes] | None:
    """The handheld reads the robot's answer: (its sending key, its receiving key) or None."""
    if len(message) != HANDSHAKE_SIZE:
        return None
    theirs = message[:32]
    noise.ephemeral(theirs)
    secret = _shared(ephemeral, theirs)
    if secret is None:
        return None
    noise.mix_key(secret)
    if noise.decrypt_and_hash(message[32:]) is None:
        return None
    return noise.split()


def respond(psk: bytes, init_apci: bytes, message: bytes, ephemeral: bytes) -> tuple[bytes, bytes, bytes] | None:
    """The robot's answer to a first message: (answer, its receiving key, its sending key).

    None when the message was not made with [psk].
    """
    if len(message) != HANDSHAKE_SIZE:
        return None
    noise = Noise(psk, PROLOGUE + init_apci)
    theirs = message[:32]
    noise.ephemeral(theirs)
    if noise.decrypt_and_hash(message[32:]) is None:
        return None
    public = x25519(ephemeral, BASE_POINT)
    noise.ephemeral(public)
    secret = _shared(ephemeral, theirs)
    if secret is None:
        return None
    noise.mix_key(secret)
    answer = public + noise.encrypt_and_hash(b"")
    from_handheld, to_handheld = noise.split()
    return answer, from_handheld, to_handheld


# ---------------------------------------------------------------------------- sealed transport

WINDOW = 1024  # how far behind the newest counter an APDU may still arrive


class ReplayWindow:
    """Remembers which counters arrived: each is taken once, and none older than the window."""

    def __init__(self) -> None:
        self.top = -1
        self.seen = 0  # bit i: counter top - i arrived

    def fresh(self, counter: int) -> bool:
        if counter > self.top:
            return True
        behind = self.top - counter
        return behind < WINDOW and not (self.seen >> behind) & 1

    def mark(self, counter: int) -> None:
        if counter > self.top:
            self.seen = ((self.seen << (counter - self.top)) | 1) & ((1 << WINDOW) - 1)
            self.top = counter
        else:
            self.seen |= 1 << (self.top - counter)


@dataclass(eq=False)
class Channel:
    """One session's keys and counters, at one end."""

    session: int
    addr: tuple[str, int]
    send_key: bytes
    receive_key: bytes
    counter: int = 0
    window: ReplayWindow = field(default_factory=ReplayWindow)

    def _headers(self, fmt: int, control: int, count: int) -> list[bytes]:
        first = self.counter
        self.counter += count
        return [apci(fmt, control, self.session, first + i) for i in range(count)]

    def seal_asdus(self, asdus: list[Asdu]) -> list[bytes]:
        headers = self._headers(FORMAT_I, 0, len(asdus))
        sealed = seal_many(self.send_key, [
            (nonce_of(struct.unpack_from("<Q", head, 8)[0]), head, asdu.encode())
            for head, asdu in zip(headers, asdus)
        ])
        return [head + body for head, body in zip(headers, sealed)]

    def seal_stop(self) -> bytes:
        head = self._headers(FORMAT_U, STOPDT_ACT, 1)[0]
        return head + seal(self.send_key, nonce_of(self.counter - 1), head, b"")

    def open(self, datagram: bytes) -> bytes | None:
        """The body of a sealed APDU of this session; None when it is forged, replayed or old."""
        counter = struct.unpack_from("<Q", datagram, 8)[0]
        if not self.window.fresh(counter):
            return None
        body = open_sealed(self.receive_key, nonce_of(counter), datagram[:APCI_SIZE], datagram[APCI_SIZE:])
        if body is None:
            return None
        self.window.mark(counter)
        return body


class RobotLink:
    """The robot's end of v2: answers handshakes and opens what the sessions send.

    A handshake only makes a waiting channel. The robot's logic takes it for the session
    ([commit]) once the handheld has opened the session over it with the right password, so a
    replayed handshake never replaces the handheld that is driving.
    """

    WAITING = 8  # handshakes kept at once
    PATIENCE = 10.0  # seconds a handshake waits for its session open

    def __init__(self, key: bytes, sendto, random=os.urandom):
        self.key, self.sendto, self.random = key, sendto, random
        self.live: Channel | None = None
        self.waiting: dict[tuple, tuple[Channel, bytes, bytes, float]] = {}

    def commit(self, channel: Channel) -> None:
        self.live = channel
        self.waiting = {k: v for k, v in self.waiting.items() if v[0] is not channel}

    def drop(self, channel: Channel) -> None:
        if self.live is channel:
            self.live = None
        self.waiting = {k: v for k, v in self.waiting.items() if v[0] is not channel}

    def send(self, channel: Channel, asdus: list[Asdu]) -> None:
        for datagram in channel.seal_asdus(asdus):
            try:
                self.sendto(datagram, channel.addr)
            except OSError:
                return

    def receive(self, data: bytes, addr, now: float) -> tuple[Channel, dict] | None:
        """A handheld's message and the channel it came over; handshakes are answered here."""
        head = parse_apci(data)
        if head is None:
            return None
        version, fmt, control, session, _ = head
        if fmt == FORMAT_U and control == STARTDT_ACT:
            self._handshake(data, addr, version, session, now)
            return None
        if version != VERSION:
            return None
        channel = self.live if self.live and (self.live.session, self.live.addr) == (session, addr) else None
        if channel is None:
            waiting = self.waiting.get((addr, session))
            channel = waiting[0] if waiting else None
        if channel is None:
            return None
        body = channel.open(data)
        if body is None:
            return None
        if fmt == FORMAT_U:
            return (channel, {"t": "bye"}) if control == STOPDT_ACT and body == b"" else None
        asdu = parse_asdu(body) if fmt == FORMAT_I else None
        message = message_from_asdu(asdu) if asdu else None
        if message is None:
            return None
        if channel is not self.live and message["t"] != "hello":
            return None  # nothing but the session open over a channel that is still waiting
        return channel, message

    def _handshake(self, data: bytes, addr, version: int, session: int, now: float) -> None:
        def reject(reason: int) -> None:
            self.sendto(apci(FORMAT_U, STARTDT_REJ, session, 0) + bytes([reason]), addr)

        if version != VERSION:
            reject(REJECT_VERSION)
            return
        self.waiting = {k: v for k, v in self.waiting.items() if now - v[3] < self.PATIENCE}
        known = self.waiting.get((addr, session))
        if known and known[1] == data:
            self.sendto(known[2], addr)  # the same request again: the same answer
            return
        answer = respond(self.key, data[:APCI_SIZE], data[APCI_SIZE:], self.random(32))
        if answer is None:
            reject(REJECT_KEY)
            return
        message, receive_key, send_key = answer
        while len(self.waiting) >= self.WAITING:
            del self.waiting[min(self.waiting, key=lambda k: self.waiting[k][3])]
        reply = apci(FORMAT_U, STARTDT_CON, session, 0) + message
        self.waiting[(addr, session)] = (Channel(session, addr, send_key, receive_key), data, reply, now)
        self.sendto(reply, addr)


def parse_key(text: str) -> bytes:
    """A key as people write it: 64 hex digits, spaces and colons between them allowed."""
    digits = "".join(text.split()).replace(":", "")
    if len(digits) != 64 or any(c not in "0123456789abcdefABCDEF" for c in digits):
        raise ValueError("the key is 32 bytes, written as 64 hex digits")
    return bytes.fromhex(digits)
