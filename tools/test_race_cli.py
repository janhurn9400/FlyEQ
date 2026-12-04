#!/usr/bin/env python3
"""Tests for race_cli.py against the shared fixtures (no bleak needed).

Run: python3 tools/test_race_cli.py
"""

import json
import os
import sys
import unittest
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import race_cli as rc  # noqa: E402
from parse_pklg import decode_race  # noqa: E402

FIXTURE = json.loads((Path(__file__).resolve().parent.parent / "shared/fixtures/flycc-ios-2026-12-03.json")
                     .read_text())


class TestRaceCli(unittest.TestCase):
    def test_read_requests_match_flycc(self):
        info, settings, nvkey = FIXTURE["readRequests"]
        self.assertEqual(rc.request_info().hex(), info["hex"])
        self.assertEqual(rc.request_settings().hex(), settings["hex"])
        self.assertEqual(rc.request_nvkey(0x1002).hex(), nvkey["hex"])

    def test_guard_allows_reads(self):
        for r in FIXTURE["readRequests"]:
            self.assertTrue(rc.check_outgoing(bytes.fromhex(r["hex"]))[0], r["command"])

    def test_guard_allows_only_approved_writes(self):
        for c in FIXTURE["setSetting"]:
            self.assertEqual(rc.check_outgoing(bytes.fromhex(c["hex"]))[0], c["setting"] in rc.APPROVED_SETTINGS, c["time"])
        self.assertFalse(rc.check_outgoing(rc.encode(rc.CMD, rc.ID_VENDOR, b"\x0f\x0a\x00\x00\x05"))[0])

    def test_build_set_eq_matches_flycc(self):
        for c in FIXTURE["setSetting"]:
            if c["setting"] == 0x0A:
                self.assertEqual(rc.build_set(0x0A, c["value"]).hex(), c["hex"], c["time"])
        with self.assertRaises(ValueError):
            rc.build_set(0x01, 2)  # wear detection: value outside the approved list
        with self.assertRaises(ValueError):
            rc.build_set(0x30, 1)  # unknown setting id
        self.assertFalse(rc.check_outgoing(rc.encode(rc.CMD, rc.ID_VENDOR, b"\x0f\x09\x00\x00\x05"))[0])
        self.assertFalse(rc.check_outgoing(rc.encode(rc.CMD, rc.ID_VENDOR, b"\x0f\x09\x00\x00\x02\x00"))[0])

    def test_build_set_noise_matches_flycc(self):
        for c in FIXTURE["setSetting"]:
            if c["setting"] == 0x09:
                self.assertEqual(rc.build_set_noise(c["value"]).hex(), c["hex"], c["time"])
        with self.assertRaises(ValueError):
            rc.build_set_noise(0)

    def test_settings_diff(self):
        a = bytes.fromhex("0a01000002010202010352")
        b = bytes.fromhex("0a01000002010202010254")
        self.assertEqual(rc.settings_diff(a, b), [(9, 3, 2), (10, 0x52, 0x54)])
        self.assertEqual(rc.settings_diff(a, b, ignore={10}), [(9, 3, 2)])

    def test_settings_show_eq_preset(self):
        # live 2026-12-03: index 10 = 0x54 (Ultra Bass), 0x51 after setting Pure Voice
        live = "055b290000210a0100000201020201025400010101010164642001000100000000ffffff01ffff0100ffff00ff"
        summary, _ = rc.describe(decode_race(bytes.fromhex(live)))
        self.assertIn("EQ-Preset = Ultra Bass", summary)
        summary, _ = rc.describe(decode_race(bytes.fromhex(live.replace("0254000101", "0251000101"))))
        self.assertIn("EQ-Preset = Pure Voice", summary)

    def test_guard_blocks_writes(self):
        self.assertFalse(rc.check_outgoing(rc.encode(rc.CMD, 0x0A01, b"\x03\xf2A"))[0])  # NVKEY write
        self.assertFalse(rc.check_outgoing(b"\x01\x02\x03")[0])
        self.assertFalse(rc.check_outgoing(rc.request_settings() + b"\x00")[0])  # bad length

    def test_battery_decode(self):
        for s in FIXTURE["statusPush"]:
            _, bat = rc.describe(decode_race(bytes.fromhex(s["hex"])))
            self.assertEqual(bat["left"], s["expect"]["leftPercent"])
            self.assertEqual(bat["right"], s["expect"]["rightPercent"])
            self.assertEqual(bat["case"], s["expect"]["caseRaw"] & 0x7F)
            self.assertEqual(bat["lidOpen"], s["expect"]["lidOpen"])
            self.assertEqual(bat["caseCharging"], bool(s["expect"]["caseRaw"] & 0x80))

    def test_describe_all_frames(self):
        for f in FIXTURE["frames"]:
            summary, _ = rc.describe(decode_race(bytes.fromhex(f["hex"])))
            self.assertTrue(summary)


if __name__ == "__main__":
    unittest.main()
