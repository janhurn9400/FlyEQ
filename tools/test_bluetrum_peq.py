"""Tests for the Bluetrum PEQ port against the golden vectors. Run: .venv/bin/python -m unittest test_bluetrum_peq

Vectors (shared/fixtures/bluetrum-eq-vectors.json) are generated verbatim from AirReps Studio's own code, so these
tests assert byte-for-byte parity with the reference. The module is reference/un-armed: it only builds frame bytes.
"""

import json
import unittest
from pathlib import Path

import bluetrum_peq as P

VECTORS = Path(__file__).resolve().parent.parent / "shared" / "fixtures" / "bluetrum-eq-vectors.json"


class BluetrumPeqTests(unittest.TestCase):
    data = json.loads(VECTORS.read_text())

    def _band(self, c) -> P.Band:
        return P.Band(freq=c["freq"], gain=c["gain"], q=c["q"], type=c["type"], enabled=c["enabled"])

    def test_biquads_match_studio(self):
        cases = self.data["biquads"]
        self.assertGreaterEqual(len(cases), 20)
        for c in cases:
            words = P.encode_biquad(self._band(c), self.data["sampleRate"], c["protocolVersion"])
            self.assertEqual(c["words"], words, f"{c['type']} {c['freq']}Hz {c['gain']}dB pv{c['protocolVersion']}")

    def test_frames_match_studio(self):
        for f in self.data["frames"]:
            bands = [self._band(b) for b in f["bands"]]
            opts = f["opts"]
            frame = P.build_eq_frame(
                bands,
                protocol_version=opts.get("protocolVersion", 1),
                max_bands=opts.get("maxBands", 12),
                pre_gain_db=opts.get("preGainDb"),
                sample_rate=opts.get("sampleRate", P.SAMPLE_RATE),
                band_num=opts.get("bandNum", 0),
            )
            self.assertEqual(f["frame"], frame.hex(), f["name"])

    def test_js_round_semantics(self):
        # floor(x + 0.5): half rounds toward +infinity, unlike Python's banker's rounding.
        self.assertEqual(P.js_round(-2.5), -2)
        self.assertEqual(P.js_round(2.5), 3)
        self.assertEqual(P.js_round(0.5), 1)
        self.assertEqual(P.js_round(-0.5), 0)

    def test_header_and_size(self):
        frame = P.build_eq_frame([P.Band(1000, 6, 1.41)], protocol_version=1)
        self.assertEqual(frame[:4], b"EQ0#")
        size = frame[4] | (frame[5] << 8)
        self.assertEqual(size, 14 + 1 * 20)
        self.assertEqual(len(frame), size + 6)
        self.assertEqual(frame[7], 1)  # band count
        self.assertTrue(P._crc16(frame[:-2]) == (frame[-2] | (frame[-1] << 8)))

    def test_disabled_band_is_passthrough(self):
        for pv, scale in ((1, 1 << 27), (0, 1 << 23)):
            self.assertEqual(P.encode_biquad(P.Band(1000, 6, 1.41, enabled=False), P.SAMPLE_RATE, pv),
                             [scale, 0, 0, 0, 0])


if __name__ == "__main__":
    unittest.main()
