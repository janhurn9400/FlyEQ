#!/usr/bin/env python3
"""Tests for live_eq_test.py with simulated headphones. Run: python3 tools/test_live_eq_test.py"""

import asyncio
import os
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import live_eq_test as lt  # noqa: E402
import race_cli as rc  # noqa: E402
from parse_pklg import decode_race  # noqa: E402
from test_popup_test import INFO  # noqa: E402

PARTNER = b"\5\7"


class FakeMax:
    def __init__(self, info=INFO, targets="000005070305", group=5, plays=True, relay=True):
        self.info, self.targets = bytes.fromhex(info), bytes.fromhex(targets)
        self.group, self.plays, self.relay = group, plays, relay
        self.live, self.sent, self.allowed, self.log = [False, False], [], (), lambda *a, **k: None

    async def wait(self, _seconds):
        pass

    async def request(self, frame, pred, timeout=3):
        assert frame in (*lt.READS, lt.CURVE, *self.allowed), "not on the allowlist"
        self.sent.append(frame)
        q = decode_race(frame)
        d, kind = bytes(q.payload), rc.RSP
        if q.cmd_id == rc.ID_TARGETS:
            out = self.targets
        elif q.cmd_id == rc.ID_EQ_CURRENT:
            out = bytes([0, 0, 0, self.group])
        elif q.cmd_id == rc.ID_EQ_SELECT:
            self.group, self.live, out = d[2], [False, False], b"\0"
        elif q.cmd_id == rc.ID_PEQ_REALTIME:
            self.live[0], out = self.plays, b"\0" if self.plays else b"\1"
        elif q.cmd_id == rc.ID_RELAY:
            if not self.relay:
                raise asyncio.TimeoutError
            self.live[1], kind = True, rc.IND
            out = d[:2] + rc.encode(rc.RSP, rc.ID_PEQ_REALTIME, b"\0")
        else:
            out = self.info
        p = decode_race(rc.encode(kind, q.cmd_id, out))
        assert pred(p)
        return p

    read_info = rc.Session.read_info


def run(fake, *answers):
    replies = iter(answers)
    with mock.patch("builtins.input", lambda _: next(replies)), mock.patch("builtins.print"):
        return asyncio.run(lt.test(fake))


class LiveEQTest(unittest.TestCase):
    def test_there_and_back(self):
        fake = FakeMax()
        self.assertIn("the fix works", run(fake, "y", "l", "y", "b", "b"))
        self.assertEqual((fake.group, fake.live), (5, [False, False]))
        self.assertEqual(fake.sent.count(lt.relayed(PARTNER)), 1)

    def test_without_consent_nothing_new_is_sent(self):
        fake = FakeMax()
        with self.assertRaises(lt.Stop):
            run(fake, "n")
        self.assertNotIn(lt.CURVE, fake.sent)
        with self.assertRaises(lt.Stop):
            run(fake, "y", "l", "n")
        self.assertNotIn(lt.relayed(PARTNER), fake.sent)
        self.assertEqual(fake.live, [False, False])

    def test_other_headphones_missing_cup_no_music_no_answer(self):
        for fake in (FakeMax(info=INFO.replace("0981", "0945")), FakeMax(targets="0000"), FakeMax(plays=False)):
            with self.assertRaises(lt.Stop):
                run(fake, "y")
            self.assertEqual(fake.live, [False, False])
        fake = FakeMax(relay=False)
        self.assertIn("No clear result", run(fake, "y", "l", "y", "l", "b"))
        self.assertEqual(fake.live, [False, False])

    def test_curve_is_only_quieter(self):
        import max_health
        for gains, _ in max_health.curves(bytes(decode_race(lt.CURVE).payload)[1:]).values():
            self.assertTrue(all(abs(g - lt.QUIET_DB) < 0.1 for g in gains))
        self.assertTrue(rc.check_outgoing(lt.CURVE)[0])
        self.assertFalse(rc.check_outgoing(lt.relayed(PARTNER))[0])    # stays blocked everywhere else


if __name__ == "__main__":
    unittest.main()
