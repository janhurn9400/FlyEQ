#!/usr/bin/env python3
"""Tests for max_health.py with simulated headphones. Run: python3 tools/test_max_health.py"""

import asyncio
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import max_health as mh  # noqa: E402
import race_cli as rc  # noqa: E402
from parse_pklg import decode_race  # noqa: E402


def eq(master=0.0, shift=0):
    """One stage per rate that lets everything through, with a master gain."""
    one = 0x7FFFFFFF - shift
    out = struct.pack("<HH", 2, 0)
    for rate in (1, 2):
        v = [one, 0, 0, 0, 0, round(2 ** 26 * 10 ** (master / 20))]
        out += struct.pack("<HHH", rate, 13, 1) + b"".join(struct.pack("<hH", x >> 16, x & 0xFFFF) for x in v)
    return out


def groups(*keys):
    return struct.pack("<H", len(keys)) + b"".join(struct.pack("<HHH", 1, 0, k) for k in keys)


STOCK = {0xE010: b"\x11\0\1\0", 0xE106: b"\1" * 960, 0xF233: bytes.fromhex("0100000034f2"),
         0xF234: groups(0xF260, 0xF261), 0xF260: eq(1), 0xF261: eq(3), 0xF202: b"name", 0xF210: b"\5"}
FACTORY = {"left": {**STOCK, 0xF20A: b"\xff"}, "right": {**STOCK, 0xF20A: b"\x2b"}}
KEYS = sorted(set(FACTORY["left"]) | set(mh.EXTRA))


class FakeMax:
    def __init__(self, main=None, second=None, group=1, one_cup=False, lose=()):
        version = {0xFC06: b"V310.6.25.13"}
        self.cups = [{**FACTORY["right"], **version, **(main or {})}, {**FACTORY["left"], **version, **(second or {})}]
        self.group, self.one_cup, self.lose, self.sent = group, one_cup, list(lose), []

    def answer(self, cup, key):
        v = self.cups[cup].get(key, b"")
        return struct.pack("<H", len(v)) + v

    async def request(self, frame, pred, timeout=3):
        self.sent.append(frame)
        p = decode_race(frame)
        d, kind, cid = bytes(p.payload), rc.RSP, p.cmd_id
        if cid == rc.ID_TARGETS:
            body = bytes.fromhex("0000" if self.one_cup else "0000020805070305")
        elif cid == rc.ID_NVKEY_READ:
            body = self.answer(0, struct.unpack_from("<H", d)[0])
        elif cid == rc.ID_RELAY:
            key = struct.unpack_from("<H", bytes(decode_race(d[2:]).payload))[0]
            if key in self.lose:
                self.lose.remove(key)
                raise asyncio.TimeoutError
            kind, body = rc.IND, d[:2] + rc.encode(rc.RSP, rc.ID_NVKEY_READ, self.answer(1, key))
        elif cid == rc.ID_EQ_CURRENT and d == b"\0\0":
            body = bytes([0, 0, 0, self.group])
        else:
            raise asyncio.TimeoutError
        q = decode_race(rc.encode(kind, cid, body))
        assert pred(q)
        return q


def run(**kw):
    fake = FakeMax(**kw)

    async def go():
        return await mh.collect(fake, KEYS, FACTORY, {}, say=lambda *_: None)
    real, mh.asyncio.sleep = asyncio.sleep, lambda _s: real(0)
    try:
        report = asyncio.run(go())
    finally:
        mh.asyncio.sleep = real
    return fake, report, mh.check(report, FACTORY)


def bad(findings):
    return [t for m, t in findings if m == "BAD"]


class HealthTest(unittest.TestCase):
    def setUp(self):
        import hashlib
        self.known, mh.LIMIT_FACTORY = mh.LIMIT_FACTORY, hashlib.sha256(STOCK[0xE106]).hexdigest()

    def tearDown(self):
        mh.LIMIT_FACTORY = self.known

    def test_healthy(self):
        fake, report, f = run()
        self.assertEqual(bad(f), [])
        self.assertIn(("INFO", "The main cup is the right one."), f)
        self.assertTrue(all(mh.read_only(x) and rc.check_outgoing(x)[0] for x in fake.sent))
        self.assertTrue(report["cups"]["main"]["F202"].startswith("sha256:"))

    def test_slot_on_one_cup_only(self):
        five = groups(0xF260, 0xF261, 0xF27C)
        _, _, f = run(main={0xF27C: eq(0), 0xF234: five}, second={0xF27C: b"\0"}, group=3)
        self.assertTrue(any("own EQ, slot 1) is stored on the right cup only" in t for t in bad(f)))
        self.assertTrue(any("EQ list differs" in t for t in bad(f)))

    def test_louder_cup_is_named(self):
        five = groups(0xF260, 0xF261, 0xF27C)
        _, _, f = run(main={0xF27C: eq(0), 0xF234: five}, second={0xF27C: eq(-4), 0xF234: five}, group=3)
        self.assertTrue(any("the right cup is 4.0 dB louder" in t for t in bad(f)), bad(f))

    def test_damaged_curve_and_volume_table(self):
        _, _, f = run(second={0xF261: eq(3)[:-2], 0xE010: b"\x11\0\2\0"})
        self.assertTrue(any("damaged on the left cup" in t for t in bad(f)))
        self.assertTrue(any("volume table) differs between the cups" in t for t in bad(f)))

    def test_half_a_bass_fix(self):
        fixed = bytearray(STOCK[0xE106])
        fixed[mh.LIMIT_AT] = mh.LIMIT_FIX
        _, _, f = run(main={0xE106: bytes(fixed)})
        self.assertTrue(any("Bass Fix differs" in t for t in bad(f)))
        _, _, f = run(main={0xE106: bytes(fixed)}, second={0xE106: bytes(fixed)})
        self.assertTrue(any("holds neither" in t for t in bad(f)))  # the simulated value has no real factory bytes

    def test_same_change_on_both_cups(self):
        _, _, f = run(main={0xF210: b"\6"}, second={0xF210: b"\6"})
        self.assertEqual(bad(f), [])
        self.assertTrue(any(m == "LOOK" and "0xF210" in t for m, t in f))

    def test_filter_gain_and_own_values(self):
        def filters(gain):
            return struct.pack("<II", 0x00051111, gain) + b"\7" * 8
        f = run(main={0xE1C2: filters(170909)}, second={0xE1C2: filters(120995)})[2]
        self.assertTrue(any("the right cup is set 3.00 dB stronger, everything else" in t for m, t in f if m == "LOOK"))
        self.assertEqual(bad(f), [])

    def test_firmware_second_cup_and_lost_answers(self):
        self.assertTrue(any("different firmware" in t for t in bad(run(second={0xFC06: b"V310.6.25.9"})[2])))
        self.assertTrue(any("second cup did not answer" in t for t in bad(run(one_cup=True)[2])))
        self.assertEqual(bad(run(lose=(0xF260,))[2]), [])

    def test_only_reads_leave(self):
        self.assertFalse(mh.read_only(rc.encode(rc.CMD, rc.ID_NVKEY_WRITE, b"\x10\xe0\0\0")))
        self.assertFalse(mh.read_only(rc.encode(rc.CMD, rc.ID_EQ_SELECT, b"\0\0\1")))
        self.assertFalse(mh.read_only(rc.encode(rc.CMD, rc.ID_RELAY, b"\5\7" + rc.encode(rc.CMD, rc.ID_NVKEY_WRITE, b"\x10\xe0\0\0"))))
        self.assertFalse(mh.read_only(rc.encode(rc.CMD, rc.ID_VENDOR, bytes([rc.SUB_SET, 1, 0, 0, 1]))))

    def test_curve_level(self):
        self.assertAlmostEqual(mh.level(mh.curves(eq(-4))[2][0]), -4, places=2)
        with self.assertRaises(ValueError):
            mh.curves(eq(0) + b"\0")


if __name__ == "__main__":
    unittest.main()
