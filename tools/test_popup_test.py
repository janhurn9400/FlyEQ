#!/usr/bin/env python3
"""Tests for popup_test.py with simulated headphones (no Bluetooth needed). Run: python3 tools/test_popup_test.py"""

import asyncio
import os
import struct
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import popup_test as pt  # noqa: E402
import race_cli as rc  # noqa: E402
from parse_pklg import decode_race  # noqa: E402

# Read answers of a tester's Max V3 TB (AB1562E, 2026-12-11).
INFO = "0981af636305005c004f5e0000"
SETTINGS = "0a010000020102020101300001010101014b4b000100010100020005ffff01"


class FakeMax:
    """Stands in for PopupSession: answers like the headphones, goes through the same allowlist."""

    def __init__(self, info=INFO, side=1, answers=True, takes=True):
        self.info, self.answers, self.takes = bytearray.fromhex(info), answers, takes
        self.settings = bytearray.fromhex(SETTINGS)
        self.keys = {pt.KEY_SIDE: bytes([side]), pt.KEY_HOLD: b"\x00"}
        self.sent, self.log = [], lambda *a, **k: None
        self.drops = 0      # connections that fail after a colour change (restart)

    async def __aenter__(self):
        if self.drops:
            self.drops -= 1
            raise pt.Stop("No Max V3 TB found.")
        return self

    async def __aexit__(self, *exc):
        pass

    async def wait(self, _):
        pass

    async def request(self, frame, pred, timeout=3.0):
        assert pt.check_frame(frame), frame.hex()
        self.sent.append(frame)
        q = decode_race(frame)
        d = bytes(q.payload)
        if q.cmd_id == rc.ID_NVKEY_READ:
            key = struct.unpack_from("<H", d)[0]
            live = {pt.KEY_POPUP: 3, pt.KEY_COLOR: 27}
            value = bytes([self.settings[live[key]]]) if key in live else self.keys[key]
            out = struct.pack("<H", len(value)) + value
        elif d[0] == rc.SUB_INFO:
            out = bytes(self.info)
        elif d[0] == rc.SUB_SETTINGS:
            out = bytes(self.settings)
        else:
            if self.takes:
                self.settings[d[1]] = d[4]
                self.drops = 3 if d[1] == pt.SETTING_COLOR else 0
            if not self.answers:
                raise asyncio.TimeoutError
            out = bytes([rc.SUB_SET, d[1], 1, 0, 0])
        p = decode_race(rc.encode(rc.RSP, q.cmd_id, out))
        assert pred(p)
        return p

    read_info = rc.Session.read_info
    read_settings = rc.Session.read_settings

    @property
    def writes(self):
        return [f for f in self.sent if decode_race(f).payload[:1] == bytes([rc.SUB_SET])]


class TestPopup(unittest.TestCase):
    def run_cmd(self, fake, cmd="test", inputs=("y", "")):
        async def session(_log):
            return fake
        with mock.patch.object(pt, "session", session), mock.patch("builtins.input", side_effect=list(inputs)), \
                mock.patch.object(pt, "COLOR_PAUSE", 0), mock.patch.object(pt, "run_signal", mock.AsyncMock()), \
                mock.patch.object(rc, "_open_log", lambda _: mock.MagicMock()), mock.patch("builtins.print"):
            return pt.main([cmd])

    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.state = Path(self.dir.name) / "popup-test-state.json"
        self.color_state = Path(self.dir.name) / "color-test-state.json"
        self.backup = Path(self.dir.name) / "color-starlight-backup.json"
        self.addCleanup(self.dir.cleanup)
        for name, file in (("STATE", self.state), ("COLOR_STATE", self.color_state),
                           ("STARLIGHT_BACKUP", self.backup)):
            patch = mock.patch.object(pt, name, file)
            patch.start()
            self.addCleanup(patch.stop)

    def test_frames_and_allowlist(self):
        self.assertEqual(pt.build_popup(pt.OFF).hex(), "055a070000210f03000001")
        self.assertEqual(pt.build_popup(pt.ON).hex(), "055a070000210f03000000")
        self.assertRaises(ValueError, pt.build_popup, 2)
        blocked = [rc.build_set(0x0B, 1), rc.request_nvkey(0xE106),
                   rc.encode(rc.CMD, rc.ID_VENDOR, bytes([rc.SUB_SET, 0x1B, 0, 0, 1])),
                   rc.encode(rc.CMD, rc.ID_NVKEY_WRITE, b"\x05\xfc\x00"),
                   rc.encode(rc.CMD, rc.ID_VENDOR, b"\x08popoffxxxxxx"),
                   rc.encode(rc.CMD, rc.ID_NVKEY_WRITE, b"\x03\xfb\x01")]
        self.assertEqual(pt.build_color(0).hex(), "055a070000210f1b000000")
        self.assertEqual(pt.build_color(7).hex(), "055a070000210f1b000007")
        self.assertEqual(pt.build_color(6).hex(), "055a070000210f1b000006")
        self.assertFalse(rc.check_outgoing(pt.build_color(6))[0])
        for value in (1, 4, 5, 8, 9, 10):
            self.assertRaises(ValueError, pt.build_color, value)
        self.assertFalse(rc.check_outgoing(pt.build_color(0))[0])
        for frame in blocked:
            self.assertFalse(pt.check_frame(frame), frame.hex())
        self.assertFalse(rc.check_outgoing(pt.build_popup(pt.OFF))[0])  # still blocked everywhere else

    def test_off_and_on_again(self):
        for answers in (True, False):
            fake = FakeMax(answers=answers)
            self.assertEqual(self.run_cmd(fake), 0)
            self.assertEqual(fake.writes, [pt.build_popup(pt.OFF), pt.build_popup(pt.ON)])
            self.assertEqual(fake.settings, bytearray.fromhex(SETTINGS))
            self.assertFalse(self.state.exists())

    def test_nothing_written_when_unexpected(self):
        already_off = FakeMax()
        already_off.settings[3] = 1
        other = FakeMax(info=INFO.replace("0981", "0945"))
        no_switch = FakeMax(info=INFO.replace("5c", "4c"))
        for fake in (already_off, other, no_switch, FakeMax(side=0)):
            self.assertEqual(self.run_cmd(fake), 1)
            self.assertEqual(fake.writes, [])
            self.assertFalse(self.state.exists())
        declined = FakeMax()
        self.assertEqual(self.run_cmd(declined, inputs=("n",)), 1)
        self.assertEqual(declined.writes, [])

    def test_check_only_reads(self):
        fake = FakeMax()
        self.assertEqual(self.run_cmd(fake, "check"), 0)
        self.assertIn(rc.request_nvkey(pt.KEY_HOLD), fake.sent)
        self.assertEqual(fake.writes, [])

    def test_interrupted_then_restore(self):
        fake = FakeMax()
        self.assertEqual(self.run_cmd(fake, inputs=("y", KeyboardInterrupt)), 1)
        self.assertTrue(self.state.exists())
        self.assertEqual(self.run_cmd(fake), 1)  # no second test before restoring
        self.assertEqual(len(fake.writes), 1)
        self.assertEqual(self.run_cmd(fake, "restore"), 0)
        self.assertEqual(fake.settings[3], pt.ON)
        self.assertFalse(self.state.exists())
        self.assertEqual(self.run_cmd(fake, "restore"), 1)  # nothing left to restore
        self.assertEqual(len(fake.writes), 2)

    def color_max(self, **kw):
        fake = FakeMax(**kw)
        fake.settings[27] = 7
        return fake

    def test_color_there_and_back(self):
        for answers in (True, False):
            fake = self.color_max(answers=answers)
            start = bytes(fake.settings)
            self.assertEqual(self.run_cmd(fake, "color", ("y", "", "", "", "", "", "")), 0)
            self.assertEqual(fake.writes, [pt.build_color(0), pt.build_color(7)])
            self.assertEqual(bytes(fake.settings), start)
            self.assertFalse(self.color_state.exists())

    def test_color_nothing_written_when_unexpected(self):
        off = self.color_max()
        off.settings[3] = 1
        for fake in (FakeMax(), off, self.color_max(info=INFO.replace("5c", "1c")),
                     self.color_max(info=INFO.replace("0981", "0945"))):
            self.assertEqual(self.run_cmd(fake, "color"), 1)
            self.assertEqual(fake.writes, [])
            self.assertFalse(self.color_state.exists())
        declined = self.color_max()
        self.assertEqual(self.run_cmd(declined, "color", ("n",)), 1)
        self.assertEqual(declined.writes, [])

    def test_color_interrupted_then_restore(self):
        fake = self.color_max()
        self.assertEqual(self.run_cmd(fake, "color", ("y", KeyboardInterrupt)), 1)
        self.assertTrue(self.color_state.exists())
        for cmd in ("color", "test"):   # no second test before restoring
            self.assertEqual(self.run_cmd(fake, cmd), 1)
        self.assertEqual(len(fake.writes), 1)
        self.assertEqual(self.run_cmd(fake, "color-restore"), 0)
        self.assertEqual(fake.settings[27], 7)
        self.assertFalse(self.color_state.exists())

    def test_color_not_taken_over(self):
        fake = self.color_max(takes=False)
        self.assertEqual(self.run_cmd(fake, "color"), 1)
        self.assertTrue(self.color_state.exists())
        self.assertEqual(self.run_cmd(fake, "color-restore"), 0)   # still 7: compared, not written again
        self.assertEqual(fake.writes, [pt.build_color(0)])

    def test_starlight_and_back(self):
        for answers in (True, False):
            fake = self.color_max(answers=answers)
            start = bytes(fake.settings)
            self.assertEqual(self.run_cmd(fake, "starlight", ("y",)), 0)
            self.assertEqual(fake.settings[27], 6)
            self.assertEqual(pt.json.loads(self.backup.read_text())["color"], 7)
            self.assertEqual(self.run_cmd(fake, "starlight", ()), 0)   # already done: no question, no write
            self.assertEqual(len(fake.writes), 1)
            self.assertEqual(self.run_cmd(fake, "starlight-undo", ("y",)), 0)
            self.assertEqual(bytes(fake.settings), start)
            self.assertEqual(fake.writes, [pt.build_color(6), pt.build_color(7)])

    def test_starlight_nothing_written_when_unexpected(self):
        for fake in (FakeMax(), self.color_max(info=INFO.replace("5c", "1c")),
                     self.color_max(info=INFO.replace("0981", "0945"))):
            self.assertEqual(self.run_cmd(fake, "starlight"), 1)
            self.assertEqual(fake.writes, [])
        declined = self.color_max()
        self.assertEqual(self.run_cmd(declined, "starlight", ("n",)), 1)
        self.assertEqual(declined.writes, [])
        self.assertFalse(self.backup.exists())
        ignored = self.color_max(takes=False)
        self.assertEqual(self.run_cmd(ignored, "starlight"), 1)
        self.assertEqual(ignored.writes, [pt.build_color(6)])

    def test_value_not_taken_over(self):
        fake = FakeMax(takes=False)
        self.assertEqual(self.run_cmd(fake), 1)
        self.assertEqual(len(fake.writes), 1)
        self.assertTrue(self.state.exists())

    def test_session_keeps_the_max_open_and_survives_closing_errors(self):
        closed = []

        class Client:
            is_connected = True

            def __init__(self, name):
                self.name = name

            async def disconnect(self):
                closed.append(self.name)
                raise RuntimeError("Unknown error")

        async def enter(s):
            s.client = Client(s.args.address)
            return s

        async def info(s):
            return bytes.fromhex(INFO if s.args.address == "max" else INFO.replace("0981", "0945"))

        async def devices():
            return [mock.Mock(address="other"), mock.Mock(address="max")]

        async def run():
            async with await pt.session(lambda *a, **k: None) as s:
                self.assertEqual((s.args.address, closed), ("max", ["other"]))
        with mock.patch.object(rc, "connected_race_devices", devices), \
                mock.patch.object(rc.Session, "__aenter__", enter), mock.patch.object(rc.Session, "read_info", info):
            asyncio.run(run())
        self.assertEqual(closed, ["other", "max"])

    def test_signal(self):
        max_, pro = bytes.fromhex("0719010a200209"), bytes.fromhex("070f001420020000000001353535643900")
        self.assertEqual(pt.signal_model({pt.APPLE: max_}), "MAX, first model")
        self.assertEqual(pt.signal_model({pt.APPLE: pro}), "short signal, Pro 2, from 02:00:00:00:00:01")
        self.assertEqual(pt.signal_model({pt.APPLE: bytes.fromhex("0719011f20020980815440022a2a00e9")}), "MAX, USB-C model")
        self.assertIn("02 20", pt.signal_model({pt.APPLE: bytes.fromhex("070f000220")}))
        for other in ({}, {pt.APPLE: b"\x10\x05\x01\x02\x03"}, {pt.APPLE: b"\x07"}, {0x0094: max_}):
            self.assertIsNone(pt.signal_model(other))

        class Scanner:
            def __init__(self, detection_callback):
                for data in (max_, max_, pro):
                    detection_callback(mock.Mock(address="x"), mock.Mock(manufacturer_data={pt.APPLE: data}, rssi=-40))

            async def __aenter__(self):
                return self

            async def __aexit__(self, *exc):
                pass
        log = mock.Mock()
        with mock.patch.dict(sys.modules, bleak=mock.Mock(BleakScanner=Scanner)), mock.patch("builtins.print") as out, \
                mock.patch.object(pt, "report_repeats", lambda _: True):
            asyncio.run(pt.run_signal(log, 0))
        lines = [c.args[1] for c in log.call_args_list]
        self.assertEqual(len(lines), 4)  # two different signals, then one summary line each
        self.assertIn("2 times: MAX", lines[2])
        self.assertIn("1 times: short signal, Pro 2", lines[3])
        self.assertIn("yes, received 2 times", out.call_args[0][0])


if __name__ == "__main__":
    unittest.main()
