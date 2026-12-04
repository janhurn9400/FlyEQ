#!/usr/bin/env python3
"""Tests for parse_pklg.py using synthetic captures.

Run: python3 -m unittest tools/test_parse_pklg.py   (or python3 tools/test_parse_pklg.py)

Replace/extend with real bytes from captures/ once we have them.
"""

import io
import os
import struct
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import parse_pklg as pp  # noqa: E402

CONN = 0x0040
T0 = 1_764_770_000  # some epoch second


# -- capture builder ---------------------------------------------------------

def record(ptype: int, payload: bytes, ts: float, endian: str) -> bytes:
    secs, usecs = int(ts), int(round((ts - int(ts)) * 1e6))
    body = struct.pack(endian + "II", secs, usecs) + bytes([ptype]) + payload
    return struct.pack(endian + "I", len(body)) + body


def acl(handle: int, pb: int, data: bytes) -> bytes:
    return struct.pack("<HH", handle | (pb << 12), len(data)) + data


def l2cap(cid: int, pdu: bytes) -> bytes:
    return struct.pack("<HH", len(pdu), cid) + pdu


def race(rtype: int, cmd_id: int, payload: bytes = b"") -> bytes:
    return bytes([0x05, rtype]) + struct.pack("<HH", 2 + len(payload), cmd_id) + payload


def uuid128_le(u: str) -> bytes:
    return bytes.fromhex(u.replace("-", ""))[::-1]


class Capture:
    def __init__(self, endian=">"):
        self.endian = endian
        self.t = float(T0)
        self.buf = bytearray()

    def add(self, ptype, payload):
        self.t += 0.010
        self.buf += record(ptype, payload, self.t, self.endian)

    def att(self, direction, pdu, handle=CONN, frag=None):
        frame = l2cap(4, pdu)
        ptype = pp.PKLG_ACL_TX if direction == "TX" else pp.PKLG_ACL_RX
        if frag is None:
            self.add(ptype, acl(handle, 0b10, frame))
        else:
            for i in range(0, len(frame), frag):
                self.add(ptype, acl(handle, 0b10 if i == 0 else 0b01, frame[i:i + frag]))

    def le_connect(self, handle=CONN, addr=b"\x11\x22\x33\x44\x55\x66"):
        p = bytes([0x01, 0x00]) + struct.pack("<H", handle) + b"\x01\x00" + addr + b"\0" * 6
        self.add(pp.PKLG_HCI_EVT, bytes([0x3E, len(p)]) + p)

    def write(self, ah, value, **kw):
        self.att("TX", bytes([pp.ATT_WRITE_CMD]) + struct.pack("<H", ah) + value, **kw)

    def notify(self, ah, value, **kw):
        self.att("RX", bytes([pp.ATT_NOTIFY]) + struct.pack("<H", ah) + value, **kw)

    def discovery(self, svc=(0x0020, 0x002F), tx_vh=0x0022, rx_vh=0x0025):
        # Primary services (Read By Group Type 0x2800)
        self.att("TX", bytes([0x10]) + struct.pack("<HHH", 1, 0xFFFF, 0x2800))
        entry = struct.pack("<HH", *svc) + uuid128_le(pp.RACE_SERVICE_UUID)
        other = struct.pack("<HH", 0x0001, 0x0005) + uuid128_le("0000180a-0000-1000-8000-00805f9b34fb")
        self.att("RX", bytes([0x11, 20]) + other + entry)
        # Characteristics (Read By Type 0x2803)
        self.att("TX", bytes([0x08]) + struct.pack("<HHH", svc[0], svc[1], 0x2803))
        tx_uuid = "43484152-2dab-3241-6972-6f6861424c45"
        rx_uuid = "43484152-2dab-3141-6972-6f6861424c45"
        e1 = struct.pack("<HBH", tx_vh - 1, 0x0C, tx_vh) + uuid128_le(tx_uuid)
        e2 = struct.pack("<HBH", rx_vh - 1, 0x10, rx_vh) + uuid128_le(rx_uuid)
        self.att("RX", bytes([0x09, 21]) + e1 + e2)

    def bytes(self):
        return bytes(self.buf)


def race_events(p):
    return [e for e in p.events if e.kind == "race"]


# -- tests -----------------------------------------------------------------

class TestContainer(unittest.TestCase):
    def test_endian_and_timestamp(self):
        for endian in (">", "<"):
            c = Capture(endian)
            c.add(pp.PKLG_NOTE, b"hello\0")
            recs = list(pp.read_records(c.bytes()))
            self.assertEqual(pp.detect_endian(c.bytes()), endian)
            self.assertEqual(len(recs), 1)
            expected = T0 + 0.010
            if endian == "<":  # iOS: stored as local wall-clock time
                from datetime import datetime, timezone
                expected = datetime.fromtimestamp(expected, timezone.utc).replace(tzinfo=None).timestamp()
            self.assertAlmostEqual(recs[0].ts, expected, places=5)
            self.assertEqual(recs[0].data, b"hello\0")


class TestRace(unittest.TestCase):
    def test_decode(self):
        r = pp.decode_race(race(0x5B, 0x0CD6, b"\x00\x55\x60"))
        self.assertEqual((r.rtype, r.cmd_id, r.payload), (0x5B, 0x0CD6, b"\x00\x55\x60"))

    def test_relay_nested(self):
        inner = race(0x5A, 0x0CD6, b"\x01")
        r = pp.decode_race(race(0x5A, 0x0D01, b"\x05\x06" + inner))
        self.assertIsNotNone(r.nested)
        self.assertEqual(r.nested.cmd_id, 0x0CD6)
        self.assertEqual(r.relay_header, b"\x05\x06")

    def test_stream_split_and_concat(self):
        s = pp.RaceStream()
        a, b = race(0x5D, 0x0E06, bytes(range(30))), race(0x5B, 0x0901, b"\x02")
        out = s.feed(a[:10]) + s.feed(a[10:] + b)
        self.assertEqual([k for k, _ in out], ["race", "race"])
        self.assertEqual(out[0][1].raw, a)
        self.assertEqual(out[1][1].raw, b)

    def test_stream_resync(self):
        s = pp.RaceStream()
        a = race(0x5D, 0x0E06, bytes(30))
        out = s.feed(a[:10]) + s.feed(race(0x5B, 0x0901, b"\x02"))
        self.assertEqual([k for k, _ in out], ["incomplete", "race"])


class TestEndToEnd(unittest.TestCase):
    def build(self, endian=">", with_discovery=True):
        c = Capture(endian)
        c.le_connect()
        # Classic audio noise on a different handle/CID
        c.add(pp.PKLG_ACL_RX, acl(0x0081, 0b10, l2cap(0x0041, bytes(200))))
        if with_discovery:
            c.discovery()
        c.write(0x0028, b"\x01\x00")  # CCCD write, not RACE
        c.write(0x0022, race(0x5A, 0x0CD6, b"\x00"))
        # long notification, fragmented into 27-byte ACL chunks
        c.notify(0x0025, race(0x5B, 0x0CD6, bytes(range(40))), frag=27)
        # RACE packet split across two notifications
        big = race(0x5D, 0x0E06, bytes(range(60)))
        c.notify(0x0025, big[:20])
        c.notify(0x0025, big[20:])
        c.write(0x0022, race(0x5A, 0x0D01, b"\x05\x06" + race(0x5A, 0x0CD6, b"\x00")))
        return c.bytes()

    def check(self, p):
        ev = race_events(p)
        self.assertEqual([(e.direction, e.race.cmd_id) for e in ev],
                         [("TX", 0x0CD6), ("RX", 0x0CD6), ("RX", 0x0E06), ("TX", 0x0D01)])
        self.assertEqual(ev[1].race.payload, bytes(range(40)))
        self.assertEqual(ev[2].race.payload, bytes(range(60)))
        self.assertEqual(ev[3].race.nested.cmd_id, 0x0CD6)
        self.assertEqual(p.stats["junk"] + p.stats["incomplete"], 0)

    def test_with_discovery_both_endians(self):
        for endian in (">", "<"):
            p = pp.parse_bytes(self.build(endian))
            self.check(p)
            self.assertEqual(p.conns[CONN].chars[0x0022][:9], "43484152-")
            self.assertTrue(any("[discovery]" in h for h in p.race_handles()))

    def test_without_discovery_heuristic(self):
        p = pp.parse_bytes(self.build(with_discovery=False))
        self.check(p)
        self.assertTrue(all("[heuristic]" in h for h in p.race_handles()))

    def test_forced_handle(self):
        p = pp.parse_bytes(self.build(with_discovery=False), forced_handles={0x0025})
        self.assertEqual([e.direction for e in race_events(p)], ["RX", "RX"])

    def test_cli_runs(self):
        with tempfile.NamedTemporaryFile(suffix=".pklg", delete=False) as f:
            f.write(self.build("<"))
        try:
            out, err = io.StringIO(), io.StringIO()
            with redirect_stdout(out), redirect_stderr(err):
                pp.main([f.name])
                pp.main([f.name, "--jsonl", "--id", "0E06", "--no-summary"])
            self.assertIn("0x0CD6", out.getvalue())
            self.assertIn('"id": "0x0E06"', out.getvalue())
            self.assertIn("little endian", err.getvalue())
        finally:
            os.unlink(f.name)


if __name__ == "__main__":
    unittest.main()
