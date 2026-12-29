#!/usr/bin/env python3
"""Tests for transparency_test.py with simulated headphones. Run: python3 tools/test_transparency_test.py"""

import asyncio
import os
import struct
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import race_cli as rc  # noqa: E402
import transparency_test as tt  # noqa: E402
from parse_pklg import decode_race  # noqa: E402
from test_popup_test import INFO, SETTINGS  # noqa: E402


class FakeMax:
    def __init__(self, info=INFO, mode=3, gain=0, answers=True, takes=True, reports=True):
        self.info, self.gain = bytes.fromhex(info), gain
        self.stored = bytes.fromhex("000900000000000004000000")     # read from the maintainer's Max, 2026-12-29
        self.settings = bytearray.fromhex(SETTINGS)
        self.settings[rc.SETTING_NOISE] = mode
        self.answers, self.takes, self.reports = answers, takes, reports
        self.sent, self.log = [], lambda *a, **k: None

    async def __aenter__(self):
        return self

    async def __aexit__(self, *exc):
        pass

    async def wait(self, _):
        pass

    async def request(self, frame, pred, timeout=3.0):
        assert tt.check_frame(frame), frame.hex()
        self.sent.append(frame)
        q = decode_race(frame)
        d = bytes(q.payload)
        if q.cmd_id == rc.ID_NVKEY_READ:
            out = struct.pack("<H", 12) + self.stored
        elif q.cmd_id == tt.ID_ENUM:
            if not self.reports:
                raise asyncio.TimeoutError
            out = b"\x07\x00\x00" + struct.pack("<h", self.gain)
        elif q.cmd_id == tt.ID_GAIN:
            assert self.settings[rc.SETTING_NOISE] == 3, "sent outside transparency"
            if self.takes:
                self.gain = struct.unpack_from("<h", d, 2)[0]
            if not self.answers:
                raise asyncio.TimeoutError
            out = b"\x00" + d[1:] + b"\x02"
        else:
            out = self.info if d[0] == rc.SUB_INFO else bytes(self.settings)
        p = decode_race(rc.encode(rc.RSP, q.cmd_id, out))
        assert pred(p)
        return p

    def power_cycle(self, keeps=True):
        """Off and on again: noise control comes back as something else, the level from the stored value."""
        if keeps:
            self.stored = self.stored[:6] + struct.pack("<h", self.gain) + self.stored[8:]
        self.gain = struct.unpack_from("<h", self.stored, 6)[0]

    read_info = rc.Session.read_info
    read_settings = rc.Session.read_settings

    @property
    def writes(self):
        return [f for f in self.sent if decode_race(f).cmd_id == tt.ID_GAIN]


class TestTransparency(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.state = Path(folder.name) / "state.json"
        patch = mock.patch.object(tt, "STATE", self.state)
        patch.start()
        self.addCleanup(patch.stop)

    def run_cmd(self, fake, cmd="test", inputs=("y", "", "y")):
        async def session(_log):
            return fake
        replies = iter(inputs)

        def reply(_):
            r = next(replies)
            return r() or "" if callable(r) else r
        with mock.patch.object(tt, "session", session), mock.patch("builtins.input", reply), \
                mock.patch.object(rc, "_open_log", lambda _: mock.MagicMock()), mock.patch("builtins.print"):
            return tt.main([cmd])

    def test_frames_and_allowlist(self):
        self.assertEqual(tt.build_gain(-300).hex(), "055a0700060e000fd4fe02")
        self.assertEqual(tt.build_gain(0).hex(), "055a0700060e000f000002")
        self.assertEqual(tt.request_gain().hex(), "055a0400010907 00".replace(" ", ""))
        self.assertEqual(tt.build_gain(600).hex(), "055a0700060e000f580202")
        for gain in (-301, -1200, 100, 900, 601):
            self.assertRaises(ValueError, tt.build_gain, gain)
        for frame in (rc.build_set(rc.SETTING_NOISE, 3), rc.request_nvkey(0xE106),
                      rc.encode(rc.CMD, rc.ID_NVKEY_WRITE, b"\xe0\xe1" + bytes(12)),
                      rc.encode(rc.CMD, 0x0E06, b"\x00\x0f\xd4\xfe\x01"),
                      rc.encode(rc.CMD, 0x0E06, b"\x00\x0b\x00\x00\x02"),
                      rc.encode(rc.CMD, 0x0900, b"\x00\x00\x01")):
            self.assertFalse(tt.check_frame(frame), frame.hex())

    def test_there_and_back(self):
        for answers in (True, False):
            fake = FakeMax(answers=answers)
            self.assertEqual(self.run_cmd(fake), 0)
            self.assertEqual(fake.writes, [tt.build_gain(-300), tt.build_gain(0)])
            self.assertEqual(fake.gain, 0)
            self.assertFalse(self.state.exists())

    def test_nothing_written_when_unexpected(self):
        for fake in (FakeMax(mode=1), FakeMax(mode=2), FakeMax(gain=200), FakeMax(reports=False),
                     FakeMax(info=INFO.replace("0981", "0945"))):
            self.assertEqual(self.run_cmd(fake), 1)
            self.assertEqual(fake.writes, [])
            self.assertFalse(self.state.exists())
        declined = FakeMax()
        self.assertEqual(self.run_cmd(declined, inputs=("n",)), 1)
        self.assertEqual(declined.writes, [])

    def test_mode_changed_before_writing(self):
        fake = FakeMax()
        self.assertEqual(self.run_cmd(fake, inputs=(lambda: fake.settings.__setitem__(rc.SETTING_NOISE, 2) or "y",)), 1)
        self.assertEqual(fake.writes, [])

    def test_mode_changed_during_the_test(self):
        """The way back waits for transparency instead of touching the noise cancelling level."""
        fake = FakeMax()

        def mode(value):
            return lambda: fake.settings.__setitem__(rc.SETTING_NOISE, value)
        self.assertEqual(self.run_cmd(fake, inputs=("y", mode(2), mode(3), "y")), 0)
        self.assertEqual((fake.gain, len(fake.writes)), (0, 2))

    def test_not_taken_over(self):
        fake = FakeMax(takes=False)
        self.assertEqual(self.run_cmd(fake), 0)
        self.assertEqual(fake.writes, [tt.build_gain(-300)])

    def test_interrupted_then_restored(self):
        fake = FakeMax()

        def stop():
            raise EOFError
        self.assertEqual(self.run_cmd(fake, inputs=("y", stop)), 1)
        self.assertEqual(fake.gain, -300)
        self.assertTrue(self.state.exists())
        self.assertEqual(self.run_cmd(fake), 1)          # refuses a second test
        self.assertEqual(self.run_cmd(fake, "restore"), 0)
        self.assertEqual(fake.gain, 0)
        self.assertFalse(self.state.exists())

    def test_levels(self):
        fake = FakeMax()
        self.assertEqual(self.run_cmd(fake, "levels", ("y", "q", "y", "l", "y", "l")), 0)
        self.assertEqual(fake.writes, [tt.build_gain(g) for g in (-600, 300, 600, 0)])
        self.assertFalse(self.state.exists())

    def test_levels_stop_early(self):
        for inputs, sent in ((("n",), []), (("y", "q", "n"), [-600, 0]), (("y", "q", "y", "w"), [-600, 300, 0])):
            fake = FakeMax()
            self.assertEqual(self.run_cmd(fake, "levels", inputs), 0)
            self.assertEqual(fake.writes, [tt.build_gain(g) for g in sent])
            self.assertFalse(self.state.exists())

    def test_levels_mode_changed(self):
        """Noise cancelling switched on in between: nothing more is sent until transparency is back."""
        fake = FakeMax()

        def mode(value, answer):
            return lambda: fake.settings.__setitem__(rc.SETTING_NOISE, value) or answer
        self.assertEqual(self.run_cmd(fake, "levels", ("y", mode(2, "q"), "y", mode(3, ""))), 0)
        self.assertEqual(fake.writes, [tt.build_gain(-600), tt.build_gain(0)])

    def test_levels_interrupted(self):
        fake = FakeMax()

        def stop():
            raise EOFError
        self.assertEqual(self.run_cmd(fake, "levels", ("y", stop)), 1)
        self.assertTrue(self.state.exists())
        self.assertEqual(self.run_cmd(fake, "restore"), 0)
        self.assertEqual(fake.gain, 0)

    def test_restart(self):
        for keeps, sent in ((True, [-300, 0]), (False, [-300])):
            fake = FakeMax()
            self.assertEqual(self.run_cmd(fake, "restart", ("y", lambda: fake.power_cycle(keeps))), 0)
            self.assertEqual(fake.writes, [tt.build_gain(g) for g in sent])
            self.assertEqual(fake.gain, 0)
            self.assertFalse(self.state.exists())

    def test_check_only_reads(self):
        fake = FakeMax()
        self.assertEqual(self.run_cmd(fake, "check"), 0)
        self.assertEqual(fake.writes, [])


if __name__ == "__main__":
    unittest.main()
