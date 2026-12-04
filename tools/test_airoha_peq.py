"""Tests for the Airoha PEQ port and the 0x0E03 guard. Run: .venv/bin/python -m unittest test_airoha_peq"""

import json
import struct
import unittest
from pathlib import Path

import airoha_peq as P
import race_cli as R

VECTORS = Path(__file__).resolve().parent.parent / "shared" / "fixtures" / "airoha-peq-vectors.json"


class LibraryPortTests(unittest.TestCase):
    def test_matches_library_output(self):
        cases = json.loads(VECTORS.read_text())["cases"]
        self.assertGreaterEqual(len(cases), 30)
        for c in cases:
            code, shorts = P.coefficients_raw(c["fs"], [tuple(b) for b in c["bands"]], c["master"])
            self.assertEqual(c["code"], code)
            self.assertEqual(c["shorts"], shorts)

    def test_every_allowed_band_gives_coefficients(self):
        for fs in P.DEFAULT_RATES:
            for hz in (20.0, 100.0, 1000.0, 10000.0, 20000.0):
                for q in (0.1, 1.0, 10.0):
                    for gain in (-12.0, 0.0, 12.0):
                        code, shorts = P.coefficients_raw(fs, [(hz, gain, hz / q)], 0.0)
                        self.assertEqual(0, code, (fs, hz, q, gain))
                        self.assertEqual(13, len(shorts))


class PayloadTests(unittest.TestCase):
    def test_layout(self):
        pl = P.realtime_payload([P.Band(100, 9, 0.7)])
        self.assertEqual(pl[:5], bytes([0, 2, 0, 0, 0]))
        blocks = P.parse_realtime_payload(pl)
        self.assertEqual([r for r, _ in blocks], [1, 2])
        for _, shorts in blocks:
            self.assertEqual(shorts[0], 1)
            self.assertEqual(len(shorts), 13)
        self.assertEqual(struct.unpack_from("<HH", pl, 5), (1, 13))

    def test_limits(self):
        for bands, master in (([], 0), ([P.Band(100, 13, 1)], 0), ([P.Band(10, 3, 1)], 0),
                              ([P.Band(100, 3, 20)], 0), ([P.Band(100, 3, 1)] * 11, 0), ([P.Band(100, 3, 1)], 2)):
            with self.assertRaises(ValueError):
                P.realtime_payload(bands, master)

    def test_parse_rejects_garbage(self):
        good = P.realtime_payload([P.Band(1000, -3, 2)])
        for bad in (good[:-1], good + b"\x00", b"\x01" + good[1:], good[:3] + b"\x01\x00" + good[5:]):
            with self.assertRaises(ValueError):
                P.parse_realtime_payload(bad)


class GuardTests(unittest.TestCase):
    def setUp(self):
        self.approved = R.PEQ_REALTIME_APPROVED

    def tearDown(self):
        R.PEQ_REALTIME_APPROVED = self.approved

    def test_blocked_without_approval(self):
        R.PEQ_REALTIME_APPROVED = False
        self.assertFalse(R.check_outgoing(R.build_peq_realtime([P.Band(100, 9, 0.7)]))[0])

    def test_structure_checked_when_approved(self):
        R.PEQ_REALTIME_APPROVED = True
        self.assertTrue(R.check_outgoing(R.build_peq_realtime([P.Band(100, 9, 0.7)]))[0])
        self.assertTrue(R.check_outgoing(R.build_peq_realtime([P.Band(100 * (i + 1), 1, 1) for i in range(10)]))[0])
        # wrong rate id
        pl = bytearray(P.realtime_payload([P.Band(100, 9, 0.7)]))
        pl[5] = 7
        self.assertFalse(R.check_outgoing(R.encode(R.CMD, R.ID_PEQ_REALTIME, bytes(pl)))[0])
        # band count does not match the shorts
        pl = bytearray(P.realtime_payload([P.Band(100, 9, 0.7)]))
        pl[9] = 2
        self.assertFalse(R.check_outgoing(R.encode(R.CMD, R.ID_PEQ_REALTIME, bytes(pl)))[0])
        # no-response type is not allowed
        frame = bytearray(R.build_peq_realtime([P.Band(100, 9, 0.7)]))
        frame[1] = R.CMD_NR
        self.assertFalse(R.check_outgoing(bytes(frame))[0])


if __name__ == "__main__":
    unittest.main()
