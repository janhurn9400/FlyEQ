"""Bluetrum PEQ coefficient generation and the `EQ0#` online-EQ frame (BT892x/BT893x, e.g. Pro 3 SE / XiaoBai).

Port of AirReps Studio (MIT, https://github.com/airpodsreplicas/airreps-studio): `src/lib/peq.ts` `designBiquad`
(RBJ Audio EQ Cookbook, matching `libnative-peq.so band_pass`) and `src/lib/bluetrum.ts` `encodeBluetrumBiquad` /
`buildBluetrumEqFrame` (verified there against `libplatform.a(audio_eq.o) bass_treble_coef_cal_ext` and `bsp_eq.c`).
Checked byte-for-byte against shared/fixtures/bluetrum-eq-vectors.json (generated from Studio's own code).

FlyEQ is licensed under the GNU General Public License v3.0 (see LICENSE).

REFERENCE / UN-ARMED: this module only *builds* the frame bytes. It is not wired to any transport, is not on any
outgoing allowlist (`race_cli.py check_outgoing`, RaceKit `Bluetrum.Guard`), and nothing here is ever sent to real
earbuds. The `EQ0#` write still needs user approval and a hardware test before it may be armed (CLAUDE.md hard rules
3/6/7; docs/protocol.md "Approved write commands"). Never send the FOT/OTA magic `CC AA 55 EE 12 19 E4`.

Frame layout (bsp_eq.c:498-531):
    [0..3]   "EQ0#"  (always 'EQ0#', even on EQ1* firmware)
    [4..5]   u16 LE size = 14 + N*20   (total frame = size + 6)
    [6]      band_num (echoed in the 4-byte ACK ['A', band_num, err, chk])
    [7]      band_cnt = N (1..12)
    [8..13]  reserved (0)
    [14..17] u32 LE total_gain in Q23 (0x00800000 = 0 dB)
    [18..]   N * 5 signed int32 LE biquad words [+b0, +b2, -a1, +b1, -a2]
    [end-2:] u16 LE CRC-16/CCITT-FALSE
"""

from __future__ import annotations

import math
import struct
from dataclasses import dataclass

SAMPLE_RATE = 44100
CLAMP = 0x7FFFFFFF


def js_round(x: float) -> int:
    """JavaScript `Math.round`: round half toward +infinity (floor(x + 0.5)).

    Not Python's banker's rounding and not Swift/Kotlin round-half-away-from-zero; the ports must all use this so
    the coefficient words match Studio bit-for-bit (e.g. Math.round(-2.5) == -2)."""
    return math.floor(x + 0.5)


@dataclass(frozen=True)
class Band:
    freq: float
    gain: float
    q: float
    type: str = "peaking"  # "peaking" | "lowshelf" | "highshelf"
    enabled: bool = True


def design_biquad(band: Band, sample_rate: int = SAMPLE_RATE) -> tuple[float, float, float, float, float]:
    """RBJ cookbook biquad, normalised by a0. Returns (b0, b1, b2, a1, a2)."""
    if not band.enabled or abs(band.gain) < 0.001:
        return (1.0, 0.0, 0.0, 0.0, 0.0)
    freq = max(10.0, min(sample_rate * 0.45, band.freq))
    q = max(0.1, min(20.0, band.q))
    w0 = (2 * math.pi * freq) / sample_rate
    cos_w0 = math.cos(w0)
    sin_w0 = math.sin(w0)
    a_gain = math.pow(10, band.gain / 40)
    alpha = sin_w0 / (2 * q)

    if band.type == "lowshelf":
        t = 2 * math.sqrt(a_gain) * alpha
        b0 = a_gain * (a_gain + 1 - (a_gain - 1) * cos_w0 + t)
        b1 = 2 * a_gain * (a_gain - 1 - (a_gain + 1) * cos_w0)
        b2 = a_gain * (a_gain + 1 - (a_gain - 1) * cos_w0 - t)
        a0 = a_gain + 1 + (a_gain - 1) * cos_w0 + t
        a1 = -2 * (a_gain - 1 + (a_gain + 1) * cos_w0)
        a2 = a_gain + 1 + (a_gain - 1) * cos_w0 - t
    elif band.type == "highshelf":
        t = 2 * math.sqrt(a_gain) * alpha
        b0 = a_gain * (a_gain + 1 + (a_gain - 1) * cos_w0 + t)
        b1 = -2 * a_gain * (a_gain - 1 + (a_gain + 1) * cos_w0)
        b2 = a_gain * (a_gain + 1 + (a_gain - 1) * cos_w0 - t)
        a0 = a_gain + 1 - (a_gain - 1) * cos_w0 + t
        a1 = 2 * (a_gain - 1 - (a_gain + 1) * cos_w0)
        a2 = a_gain + 1 - (a_gain - 1) * cos_w0 - t
    else:  # peaking
        b0 = 1 + alpha * a_gain
        b1 = -2 * cos_w0
        b2 = 1 - alpha * a_gain
        a0 = 1 + alpha / a_gain
        a1 = -2 * cos_w0
        a2 = 1 - alpha / a_gain

    return (b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0)


def _clamp32(v: float) -> int:
    return max(-CLAMP, min(CLAMP, js_round(v)))


def encode_biquad(band: Band, sample_rate: int = SAMPLE_RATE, protocol_version: int = 1) -> list[int]:
    """One band as 5 int32 LE words [+b0, +b2, -a1, +b1, -a2]. Scale 2^27 (EQ1*/pv1) or 2^23 (EQ0*/pv0)."""
    shift = 27 if protocol_version == 1 else 23
    scale = float(1 << shift)
    if not band.enabled or abs(band.gain) < 0.01:
        return [int(scale), 0, 0, 0, 0]
    b0, b1, b2, a1, a2 = design_biquad(band, sample_rate)
    return [
        _clamp32(b0 * scale),
        _clamp32(b2 * scale),
        _clamp32(-a1 * scale),
        _clamp32(b1 * scale),
        _clamp32(-a2 * scale),
    ]


def _crc16(data: bytes, seed: int = 0xFFFF) -> int:
    crc = seed & 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 else (crc << 1) & 0xFFFF
    return crc


def build_eq_frame(
    bands: list[Band],
    *,
    protocol_version: int = 1,
    max_bands: int = 12,
    pre_gain_db: float | None = None,
    sample_rate: int = SAMPLE_RATE,
    band_num: int = 0,
) -> bytes:
    """Build the full `EQ0#` frame. REFERENCE ONLY — not sent, not allowlisted."""
    max_bands = max(1, min(12, max_bands))
    used = bands[:max_bands]
    n = len(used)
    if n < 1:
        raise ValueError("Bluetrum EQ requires at least 1 band.")

    max_boost = 0.0
    for b in used:
        if b.enabled and b.gain > max_boost:
            max_boost = b.gain
    if pre_gain_db is not None:
        gain_db = pre_gain_db
    else:
        gain_db = -min(12.0, max_boost) if max_boost > 0 else 0.0
    total_gain_q23 = max(1, min(0x07FFFFFF, js_round(math.pow(10, gain_db / 20) * (1 << 23))))

    size = 14 + n * 20
    body = bytearray(4 + size)
    body[0:4] = b"EQ0#"
    struct.pack_into("<H", body, 4, size)
    body[6] = band_num & 0xFF
    body[7] = n & 0xFF
    struct.pack_into("<I", body, 14, total_gain_q23 & 0xFFFFFFFF)
    off = 18
    for b in used:
        for word in encode_biquad(b, sample_rate, protocol_version):
            struct.pack_into("<i", body, off, word)
            off += 4
    crc = _crc16(bytes(body))
    return bytes(body) + bytes([crc & 0xFF, (crc >> 8) & 0xFF])
