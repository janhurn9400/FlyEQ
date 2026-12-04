#!/usr/bin/env python3
"""Extract RACE packets from Apple PacketLogger captures (.pklg).

Reads a .pklg file, reassembles HCI ACL -> L2CAP -> ATT, finds the RACE
characteristics (via GATT discovery in the capture, via --handle, or by
recognising RACE headers) and decodes the RACE packets that are written
(TX, iPhone -> Buds) and notified (RX, Buds -> iPhone).

Read-only analysis tool, it never talks to a device. No dependencies.

Usage:
    python3 tools/parse_pklg.py captures/anc.pklg
    python3 tools/parse_pklg.py captures/anc.pklg --from 14:02:10 --to 14:02:30
    python3 tools/parse_pklg.py captures/eq.pklg --jsonl > eq.jsonl
    python3 tools/parse_pklg.py captures/x.pklg --all-att --notes

RACE frame (to be verified on our buds):
    | 0x05 | type | length u16 LE | command id u16 LE | payload |
    length = 2 + len(payload)
"""

from __future__ import annotations

import argparse
import json
import struct
import sys
from collections import Counter
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Iterator

# --------------------------------------------------------------------------
# Constants
# --------------------------------------------------------------------------

RACE_SERVICE_UUID = "5052494d-2dab-0341-6972-6f6861424c45"
RACE_CHAR_PREFIX = "43484152-"  # "CHAR" in ASCII, TX/RX characteristics

PKLG_HCI_CMD = 0x00
PKLG_HCI_EVT = 0x01
PKLG_ACL_TX = 0x02  # host (iPhone) -> controller -> remote
PKLG_ACL_RX = 0x03  # remote -> controller -> host
PKLG_NOTE = 0xFC

L2CAP_CID_ATT = 0x0004

RACE_START = 0x05
RACE_TYPES = {
    0x5A: "CMD",       # command, expects response
    0x5B: "RSP",       # response
    0x5C: "CMD_NR",    # command, no response
    0x5D: "IND",       # indication / notification
}

# Names from sonabud / CLAUDE.md. NOT verified on our buds yet.
# Extend this table as commands are confirmed (and move them to docs/protocol.md).
RACE_IDS = {
    0x0901: "anc_status?",
    0x0CC4: "role?",
    0x0CD6: "battery?",
    0x0D00: "available_targets?",
    0x0D01: "tws_relay?",
    0x0E06: "anc?",
}
RELAY_ID = 0x0D01

# ATT opcodes
ATT_ERROR_RSP = 0x01
ATT_FIND_INFO_RSP = 0x05
ATT_FIND_BY_TYPE_REQ = 0x06
ATT_FIND_BY_TYPE_RSP = 0x07
ATT_READ_BY_TYPE_REQ = 0x08
ATT_READ_BY_TYPE_RSP = 0x09
ATT_READ_RSP = 0x0B
ATT_READ_BY_GROUP_REQ = 0x10
ATT_READ_BY_GROUP_RSP = 0x11
ATT_WRITE_REQ = 0x12
ATT_PREPARE_WRITE_REQ = 0x16
ATT_EXECUTE_WRITE_REQ = 0x18
ATT_NOTIFY = 0x1B
ATT_INDICATE = 0x1D
ATT_WRITE_CMD = 0x52
ATT_SIGNED_WRITE_CMD = 0xD2

ATT_NAMES = {
    ATT_WRITE_REQ: "WriteReq",
    ATT_WRITE_CMD: "WriteCmd",
    ATT_SIGNED_WRITE_CMD: "SignedWriteCmd",
    ATT_NOTIFY: "Notify",
    ATT_INDICATE: "Indicate",
    ATT_READ_RSP: "ReadRsp",
    ATT_EXECUTE_WRITE_REQ: "ExecWrite",
}

UUID_PRIMARY_SERVICE = "2800"
UUID_CHARACTERISTIC = "2803"


# --------------------------------------------------------------------------
# PacketLogger container
# --------------------------------------------------------------------------

@dataclass
class Record:
    index: int
    ts: float  # unix epoch seconds
    ptype: int
    data: bytes


def _walk(data: bytes, endian: str) -> tuple[int, bool]:
    """Count records parseable with the given byte order; True if it hits EOF exactly."""
    off, n = 0, 0
    while off + 4 <= len(data):
        (length,) = struct.unpack_from(endian + "I", data, off)
        if length < 9 or off + 4 + length > len(data):
            return n, False
        off += 4 + length
        n += 1
    return n, off == len(data)


def detect_endian(data: bytes) -> str:
    """Classic macOS logs are big endian, iOS logs are little endian."""
    be = _walk(data, ">")
    le = _walk(data, "<")
    if be[1] and not le[1]:
        return ">"
    if le[1] and not be[1]:
        return "<"
    return ">" if be[0] >= le[0] else "<"


def read_records(data: bytes, endian: str | None = None) -> Iterator[Record]:
    endian = endian or detect_endian(data)
    off, idx = 0, 0
    while off + 4 <= len(data):
        (length,) = struct.unpack_from(endian + "I", data, off)
        if length < 9 or off + 4 + length > len(data):
            print(f"warning: truncated/corrupt record at offset {off}, stopping",
                  file=sys.stderr)
            return
        # Timestamp: u32 seconds, then u32 microseconds, both in file byte order.
        secs, usecs = struct.unpack_from(endian + "II", data, off + 4)
        ts = secs + usecs / 1e6
        if endian == "<":
            # iOS captures store local wall-clock time, not UTC: reinterpret.
            ts = datetime.fromtimestamp(ts, timezone.utc).replace(tzinfo=None).timestamp()
        ptype = data[off + 12]
        payload = data[off + 13: off + 4 + length]
        yield Record(idx, ts, ptype, payload)
        off += 4 + length
        idx += 1


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

def hexs(b: bytes) -> str:
    return b.hex(" ").upper()


def uuid_str(b: bytes) -> str:
    """ATT UUIDs are little endian on the wire."""
    if len(b) == 2:
        return f"{struct.unpack('<H', b)[0]:04x}"
    if len(b) == 16:
        h = b[::-1].hex()
        return f"{h[0:8]}-{h[8:12]}-{h[12:16]}-{h[16:20]}-{h[20:32]}"
    return b.hex()


def fmt_addr(b: bytes) -> str:
    return ":".join(f"{x:02X}" for x in b[::-1])


def other(direction: str) -> str:
    return "RX" if direction == "TX" else "TX"


# --------------------------------------------------------------------------
# RACE decoding
# --------------------------------------------------------------------------

@dataclass
class RacePacket:
    raw: bytes
    rtype: int
    length: int
    cmd_id: int
    payload: bytes
    nested: "RacePacket | None" = None
    relay_header: bytes = b""

    @property
    def type_name(self) -> str:
        return RACE_TYPES.get(self.rtype, f"0x{self.rtype:02X}")

    @property
    def id_name(self) -> str:
        return RACE_IDS.get(self.cmd_id, "")

    def to_dict(self) -> dict:
        d = {
            "type": self.type_name,
            "type_raw": self.rtype,
            "id": f"0x{self.cmd_id:04X}",
            "name": self.id_name or None,
            "payload": self.payload.hex(),
            "raw": self.raw.hex(),
        }
        if self.nested:
            d["relay_header"] = self.relay_header.hex()
            d["nested"] = self.nested.to_dict()
        return d


def looks_like_race(b: bytes) -> bool:
    return len(b) >= 6 and b[0] == RACE_START and b[1] in RACE_TYPES and \
        struct.unpack_from("<H", b, 2)[0] >= 2


def decode_race(raw: bytes) -> RacePacket:
    rtype = raw[1]
    length = struct.unpack_from("<H", raw, 2)[0]
    cmd_id = struct.unpack_from("<H", raw, 4)[0]
    pkt = RacePacket(raw, rtype, length, cmd_id, raw[6:])
    if cmd_id == RELAY_ID:
        # Relay wraps a complete RACE packet for the partner bud, preceded by a
        # short routing header. Header size is unverified, so search for it.
        for off in range(0, min(5, len(pkt.payload))):
            inner = pkt.payload[off:]
            if looks_like_race(inner) and 4 + struct.unpack_from("<H", inner, 2)[0] == len(inner):
                pkt.relay_header = pkt.payload[:off]
                pkt.nested = decode_race(inner)
                break
    return pkt


class RaceStream:
    """Reassembles RACE packets that span several ATT values on one handle."""

    def __init__(self) -> None:
        self.buf = bytearray()

    def feed(self, data: bytes) -> list[tuple[str, object]]:
        out: list[tuple[str, object]] = []
        # A fresh RACE header while a packet is still incomplete: the old one
        # is lost (or was misframed). Flush it so we never stall.
        if self.buf and looks_like_race(data):
            out.append(("incomplete", bytes(self.buf)))
            self.buf.clear()
        self.buf += data
        while self.buf:
            if self.buf[0] != RACE_START:
                nxt = self.buf.find(bytes([RACE_START]), 1)
                cut = nxt if nxt > 0 else len(self.buf)
                out.append(("junk", bytes(self.buf[:cut])))
                del self.buf[:cut]
                continue
            if len(self.buf) < 6:
                break
            length = struct.unpack_from("<H", self.buf, 2)[0]
            if self.buf[1] not in RACE_TYPES or length < 2:
                out.append(("junk", bytes(self.buf[:1])))
                del self.buf[:1]
                continue
            total = 4 + length
            if len(self.buf) < total:
                break
            out.append(("race", decode_race(bytes(self.buf[:total]))))
            del self.buf[:total]
        return out


# --------------------------------------------------------------------------
# L2CAP + GATT state
# --------------------------------------------------------------------------

class L2capReassembler:
    def __init__(self) -> None:
        self.bufs: dict[tuple[int, str], bytearray] = {}
        self.dropped = 0

    def reset(self, handle: int) -> None:
        for key in [k for k in self.bufs if k[0] == handle]:
            del self.bufs[key]

    def feed(self, handle: int, direction: str, pb: int, data: bytes) -> tuple[int, bytes] | None:
        key = (handle, direction)
        if pb == 0b01:  # continuation
            if key not in self.bufs:
                self.dropped += 1
                return None
            self.bufs[key] += data
        else:  # start (0b00 non-flushable, 0b10 flushable)
            if key in self.bufs:
                self.dropped += 1
            self.bufs[key] = bytearray(data)
        buf = self.bufs[key]
        if len(buf) < 4:
            return None
        l2len, cid = struct.unpack_from("<HH", buf, 0)
        if len(buf) < 4 + l2len:
            return None
        del self.bufs[key]
        return cid, bytes(buf[4: 4 + l2len])


@dataclass
class Connection:
    handle: int
    addr: str = "?"
    le: bool = False
    services: list[tuple[int, int, str]] = field(default_factory=list)
    chars: dict[int, str] = field(default_factory=dict)  # value handle -> uuid
    pending: dict[str, tuple[int, str]] = field(default_factory=dict)  # dir -> (opcode, uuid)
    prepared: dict[str, list[tuple[int, int, bytes]]] = field(default_factory=dict)

    def service_of(self, att_handle: int) -> str | None:
        for start, end, uuid in self.services:
            if start <= att_handle <= end:
                return uuid
        return None


@dataclass
class Event:
    ts: float
    direction: str
    conn: int
    handle: int
    kind: str  # race | incomplete | junk | att | note
    att_op: str = ""
    race: RacePacket | None = None
    data: bytes = b""
    text: str = ""

    def to_dict(self, t0: float) -> dict:
        d = {
            "t": round(self.ts, 6),
            "time": datetime.fromtimestamp(self.ts).strftime("%H:%M:%S.%f")[:-3],
            "rel": round(self.ts - t0, 6),
            "kind": self.kind,
        }
        if self.kind == "note":
            d["text"] = self.text
            return d
        d.update({"dir": self.direction, "conn": self.conn,
                  "handle": f"0x{self.handle:04X}", "att": self.att_op})
        if self.race:
            d["race"] = self.race.to_dict()
        else:
            d["data"] = self.data.hex()
        return d


class Parser:
    def __init__(self, forced_handles: set[int] | None = None,
                 heuristic: bool = True, all_att: bool = False,
                 notes: bool = False) -> None:
        self.forced = forced_handles or set()
        self.heuristic = heuristic
        self.all_att = all_att
        self.notes = notes
        self.l2cap = L2capReassembler()
        self.conns: dict[int, Connection] = {}
        self.auto_handles: set[tuple[int, int]] = set()
        self.streams: dict[tuple[int, int, str], RaceStream] = {}
        self.events: list[Event] = []
        self.stats = Counter()
        # iOS runs ATT over dynamic L2CAP channels (EATT), not only CID 0x0004.
        # (conn handle, direction, cid) of channels recognised as ATT.
        self.att_cids: set[tuple[int, str, int]] = set()

    # -- connection bookkeeping -------------------------------------------

    def conn(self, handle: int) -> Connection:
        if handle not in self.conns:
            self.conns[handle] = Connection(handle)
        return self.conns[handle]

    def on_hci_event(self, data: bytes) -> None:
        if len(data) < 2:
            return
        code, plen = data[0], data[1]
        p = data[2: 2 + plen]
        if code == 0x3E and len(p) >= 12 and p[0] in (0x01, 0x0A) and p[1] == 0:
            h = struct.unpack_from("<H", p, 2)[0] & 0x0FFF
            self._new_conn(h, fmt_addr(p[6:12]), le=True)
        elif code == 0x03 and len(p) >= 9 and p[0] == 0:
            h = struct.unpack_from("<H", p, 1)[0] & 0x0FFF
            self._new_conn(h, fmt_addr(p[3:9]), le=False)
        elif code == 0x05 and len(p) >= 3:
            h = struct.unpack_from("<H", p, 1)[0] & 0x0FFF
            self._drop_conn(h)

    def _new_conn(self, h: int, addr: str, le: bool) -> None:
        self._drop_conn(h)
        c = self.conn(h)
        c.addr, c.le = addr, le
        self.stats[f"conn_{'le' if le else 'classic'}"] += 1

    def _drop_conn(self, h: int) -> None:
        # Handles are reused after disconnect; forget all per-link state.
        self.conns.pop(h, None)
        self.l2cap.reset(h)
        self.auto_handles = {k for k in self.auto_handles if k[0] != h}
        self.att_cids = {k for k in self.att_cids if k[0] != h}
        for key in [k for k in self.streams if k[0] == h]:
            del self.streams[key]

    # -- records -------------------------------------------------------------

    def feed(self, rec: Record) -> None:
        self.stats["records"] += 1
        if rec.ptype == PKLG_HCI_EVT:
            self.on_hci_event(rec.data)
        elif rec.ptype in (PKLG_ACL_TX, PKLG_ACL_RX):
            self.on_acl(rec, "TX" if rec.ptype == PKLG_ACL_TX else "RX")
        elif rec.ptype == PKLG_NOTE and self.notes:
            text = rec.data.rstrip(b"\0").decode("utf-8", "replace")
            self.events.append(Event(rec.ts, "", 0, 0, "note", text=text))

    def on_acl(self, rec: Record, direction: str) -> None:
        d = rec.data
        if len(d) < 4:
            return
        hf, alen = struct.unpack_from("<HH", d, 0)
        handle, pb = hf & 0x0FFF, (hf >> 12) & 0x3
        res = self.l2cap.feed(handle, direction, pb, d[4: 4 + alen])
        if res is None:
            return
        cid, pdu = res
        if not pdu:
            return
        key = (handle, direction, cid)
        if cid != L2CAP_CID_ATT and key not in self.att_cids:
            if cid < 0x0040 or not self.looks_like_att(handle, direction, pdu):
                return
            self.att_cids.add(key)
        self.stats["att_pdus"] += 1
        self.on_att(rec.ts, handle, direction, pdu)

    def looks_like_att(self, handle: int, direction: str, pdu: bytes) -> bool:
        """Recognise ATT on a dynamic L2CAP channel (classic audio etc. must not match)."""
        op = pdu[0]
        # Write/notify carrying a RACE header
        if op in (ATT_WRITE_REQ, ATT_WRITE_CMD, ATT_NOTIFY, ATT_INDICATE) \
                and looks_like_race(pdu[3:]):
            return True
        # GATT discovery requests for service / characteristic declarations
        if op in (ATT_READ_BY_GROUP_REQ, ATT_READ_BY_TYPE_REQ) and len(pdu) in (7, 21) \
                and pdu[5:7] in (b"\x00\x28", b"\x01\x28", b"\x03\x28"):
            return True
        if op == ATT_FIND_BY_TYPE_REQ and len(pdu) >= 9 and pdu[5:7] in (b"\x00\x28", b"\x01\x28"):
            return True
        # Response to a discovery request we already saw from the other side
        c = self.conns.get(handle)
        req = c.pending.get(other(direction)) if c else None
        if req and (op == req[0] + 1 or (op == ATT_ERROR_RSP and len(pdu) == 5 and pdu[1] == req[0])):
            return True
        return False

    # -- ATT / GATT ----------------------------------------------------------

    def on_att(self, ts: float, ch: int, direction: str, pdu: bytes) -> None:
        c = self.conn(ch)
        op = pdu[0]

        # Discovery requests: remember what was asked to interpret the answer.
        if op == ATT_READ_BY_TYPE_REQ and len(pdu) >= 7:
            c.pending[direction] = (op, uuid_str(pdu[5:]))
        elif op == ATT_READ_BY_GROUP_REQ and len(pdu) >= 7:
            c.pending[direction] = (op, uuid_str(pdu[5:]))
        elif op == ATT_FIND_BY_TYPE_REQ and len(pdu) >= 9:
            c.pending[direction] = (op, uuid_str(pdu[9:]))

        # Discovery responses (answer to a request from the other side).
        elif op == ATT_READ_BY_GROUP_RSP and len(pdu) >= 2:
            req = c.pending.get(other(direction))
            if req and req[1] == UUID_PRIMARY_SERVICE:
                self._parse_groups(c, pdu)
        elif op == ATT_FIND_BY_TYPE_RSP:
            req = c.pending.get(other(direction))
            if req and req[0] == ATT_FIND_BY_TYPE_REQ:
                for i in range(1, len(pdu) - 3, 4):
                    s, e = struct.unpack_from("<HH", pdu, i)
                    c.services.append((s, e, req[1]))
        elif op == ATT_READ_BY_TYPE_RSP and len(pdu) >= 2:
            req = c.pending.get(other(direction))
            if req and req[1] == UUID_CHARACTERISTIC:
                self._parse_chars(c, pdu)

        # Values.
        elif op in (ATT_WRITE_REQ, ATT_WRITE_CMD, ATT_SIGNED_WRITE_CMD,
                    ATT_NOTIFY, ATT_INDICATE) and len(pdu) >= 3:
            ah = struct.unpack_from("<H", pdu, 1)[0]
            value = pdu[3:]
            if op == ATT_SIGNED_WRITE_CMD:
                value = value[:-12]
            self.on_value(ts, c, direction, ATT_NAMES[op], ah, value)
        elif op == ATT_PREPARE_WRITE_REQ and len(pdu) >= 5:
            ah, voff = struct.unpack_from("<HH", pdu, 1)
            c.prepared.setdefault(direction, []).append((ah, voff, pdu[5:]))
        elif op == ATT_EXECUTE_WRITE_REQ and len(pdu) >= 2:
            parts = c.prepared.pop(direction, [])
            if pdu[1] == 0x01:
                by_handle: dict[int, bytearray] = {}
                for ah, voff, chunk in parts:
                    buf = by_handle.setdefault(ah, bytearray())
                    if len(buf) < voff:
                        buf += bytes(voff - len(buf))
                    buf[voff: voff + len(chunk)] = chunk
                for ah, buf in by_handle.items():
                    self.on_value(ts, c, direction, "LongWrite", ah, bytes(buf))

    def _parse_groups(self, c: Connection, pdu: bytes) -> None:
        elen = pdu[1]
        if elen < 6:
            return
        for i in range(2, len(pdu) - elen + 1, elen):
            s, e = struct.unpack_from("<HH", pdu, i)
            c.services.append((s, e, uuid_str(pdu[i + 4: i + elen])))

    def _parse_chars(self, c: Connection, pdu: bytes) -> None:
        elen = pdu[1]
        if elen not in (7, 21):
            return
        for i in range(2, len(pdu) - elen + 1, elen):
            vh = struct.unpack_from("<H", pdu, i + 3)[0]
            c.chars[vh] = uuid_str(pdu[i + 5: i + elen])

    def is_race_handle(self, c: Connection, ah: int) -> bool:
        if ah in self.forced or (c.handle, ah) in self.auto_handles:
            return True
        uuid = c.chars.get(ah)
        if uuid and (uuid.startswith(RACE_CHAR_PREFIX) or c.service_of(ah) == RACE_SERVICE_UUID):
            return True
        return False

    def on_value(self, ts: float, c: Connection, direction: str, op: str,
                 ah: int, value: bytes) -> None:
        race = self.is_race_handle(c, ah)
        if (not race and self.heuristic and not self.forced
                and ah not in c.chars  # discovery says it is some other characteristic
                and looks_like_race(value)
                and 4 + struct.unpack_from("<H", value, 2)[0] >= len(value)):
            # No discovery in the capture (iOS caches GATT): learn the handle
            # from the first value that carries a plausible RACE header.
            self.auto_handles.add((c.handle, ah))
            race = True
        if not race:
            if self.all_att:
                self.events.append(Event(ts, direction, c.handle, ah, "att", op, data=value))
            return
        stream = self.streams.setdefault((c.handle, ah, direction), RaceStream())
        for kind, obj in stream.feed(value):
            if kind == "race":
                self.stats["race"] += 1
                self.events.append(Event(ts, direction, c.handle, ah, "race", op, race=obj))
            else:
                self.stats[kind] += 1
                self.events.append(Event(ts, direction, c.handle, ah, kind, op, data=obj))

    def finish(self) -> None:
        for (ch, ah, direction), stream in self.streams.items():
            if stream.buf:
                self.stats["incomplete"] += 1
                self.events.append(Event(self.events[-1].ts if self.events else 0, direction,
                                         ch, ah, "incomplete", data=bytes(stream.buf)))
                stream.buf.clear()

    def race_handles(self) -> list[str]:
        out = set()
        for ch, c in self.conns.items():
            for ah in c.chars:
                if self.is_race_handle(c, ah):
                    out.add(f"conn 0x{ch:03X} handle 0x{ah:04X} ({c.chars[ah]}) [discovery]")
        for ch, ah in self.auto_handles:
            out.add(f"conn 0x{ch:03X} handle 0x{ah:04X} [heuristic]")
        for ah in self.forced:
            out.add(f"handle 0x{ah:04X} [--handle]")
        return sorted(out)


def parse_bytes(data: bytes, **kwargs) -> Parser:
    p = Parser(**kwargs)
    for rec in read_records(data):
        p.feed(rec)
    p.finish()
    return p


# --------------------------------------------------------------------------
# Output
# --------------------------------------------------------------------------

def fmt_race(r: RacePacket) -> str:
    name = f" {r.id_name}" if r.id_name else ""
    return f"{r.type_name:<6} 0x{r.cmd_id:04X}{name:<20} [{len(r.payload):>3}] {hexs(r.payload)}"


def print_text(p: Parser, events: list[Event], t0: float, out=None) -> None:
    out = out or sys.stdout
    for e in events:
        tstr = datetime.fromtimestamp(e.ts).strftime("%H:%M:%S.%f")[:-3]
        prefix = f"{tstr} +{e.ts - t0:9.3f}s"
        if e.kind == "note":
            print(f"{prefix}  NOTE  {e.text}", file=out)
            continue
        loc = f"{e.direction} h=0x{e.handle:04X}"
        if e.kind == "race":
            print(f"{prefix}  {loc}  {fmt_race(e.race)}", file=out)
            if e.race.nested:
                print(f"{'':>25}  -> relay [{hexs(e.race.relay_header)}] {fmt_race(e.race.nested)}",
                      file=out)
        elif e.kind == "att":
            print(f"{prefix}  {loc}  ATT {e.att_op:<10} {hexs(e.data)}", file=out)
        else:
            print(f"{prefix}  {loc}  !{e.kind.upper()} {hexs(e.data)}", file=out)


def print_summary(p: Parser, events: list[Event], endian: str, out=None) -> None:
    out = out or sys.stderr
    print("", file=out)
    print("== Summary ==", file=out)
    print(f"byte order: {'big endian (macOS)' if endian == '>' else 'little endian (iOS)'}",
          file=out)
    print(f"records: {p.stats['records']}, ATT PDUs: {p.stats['att_pdus']}, "
          f"RACE packets: {p.stats['race']}, incomplete: {p.stats['incomplete']}, "
          f"junk: {p.stats['junk']}, dropped L2CAP fragments: {p.l2cap.dropped}", file=out)
    if p.att_cids:
        chans = ", ".join(f"conn 0x{h:03X} {d} cid 0x{c:04X}" for h, d, c in sorted(p.att_cids))
        print(f"ATT on dynamic L2CAP channels: {chans}", file=out)
    for ch, c in sorted(p.conns.items()):
        if c.addr != "?":
            print(f"connection 0x{ch:03X}: {c.addr} ({'LE' if c.le else 'Classic'})", file=out)
    handles = p.race_handles()
    if handles:
        print("RACE handles:", file=out)
        for h in handles:
            print(f"  {h}", file=out)
    else:
        print("RACE handles: none found (try --handle or --all-att)", file=out)
    counts = Counter()
    for e in events:
        if e.kind == "race":
            counts[(e.direction, e.race.type_name, e.race.cmd_id)] += 1
            if e.race.nested:
                n = e.race.nested
                counts[(e.direction, "relay:" + n.type_name, n.cmd_id)] += 1
    if counts:
        print("RACE ids (dir type id: count):", file=out)
        for (d, t, i), n in sorted(counts.items(), key=lambda x: (x[0][2], x[0][0], x[0][1])):
            name = RACE_IDS.get(i, "")
            print(f"  {d} {t:<12} 0x{i:04X} {name:<20} {n}", file=out)


def parse_clock(s: str, ref: float) -> float:
    """HH:MM[:SS[.fff]] on the capture's first day -> epoch seconds."""
    parts = s.split(":")
    h, m = int(parts[0]), int(parts[1])
    sec = float(parts[2]) if len(parts) > 2 else 0.0
    day = datetime.fromtimestamp(ref).replace(hour=0, minute=0, second=0, microsecond=0)
    return day.timestamp() + h * 3600 + m * 60 + sec


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("file", help=".pklg capture")
    ap.add_argument("--handle", action="append", default=[],
                    help="ATT handle carrying RACE (hex or dec), repeatable. Disables heuristic.")
    ap.add_argument("--no-heuristic", action="store_true",
                    help="only use GATT discovery / --handle to find RACE handles")
    ap.add_argument("--all-att", action="store_true",
                    help="also show ATT writes/notifications on non-RACE handles")
    ap.add_argument("--notes", action="store_true", help="include PacketLogger notes")
    ap.add_argument("--id", action="append", default=[],
                    help="only show these RACE command ids (hex), repeatable")
    ap.add_argument("--from", dest="t_from", help="start time HH:MM[:SS] (local)")
    ap.add_argument("--to", dest="t_to", help="end time HH:MM[:SS] (local)")
    ap.add_argument("--jsonl", action="store_true", help="one JSON object per event on stdout")
    ap.add_argument("--no-summary", action="store_true")
    args = ap.parse_args(argv)

    with open(args.file, "rb") as f:
        data = f.read()
    endian = detect_endian(data)
    p = parse_bytes(
        data,
        forced_handles={int(h, 0) if h.lower().startswith("0x") else int(h) for h in args.handle},
        heuristic=not args.no_heuristic,
        all_att=args.all_att,
        notes=args.notes,
    )

    events = p.events
    t0 = events[0].ts if events else 0.0
    if args.t_from:
        lo = parse_clock(args.t_from, t0)
        events = [e for e in events if e.ts >= lo]
    if args.t_to:
        hi = parse_clock(args.t_to, t0)
        events = [e for e in events if e.ts <= hi]
    if args.id:
        ids = {int(i, 16) for i in args.id}
        events = [e for e in events if e.kind == "race" and
                  (e.race.cmd_id in ids or (e.race.nested and e.race.nested.cmd_id in ids))]

    if args.jsonl:
        for e in events:
            print(json.dumps(e.to_dict(t0)))
    else:
        print_text(p, events, t0)
    if not args.no_summary:
        print_summary(p, events, endian)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except BrokenPipeError:
        sys.exit(0)
