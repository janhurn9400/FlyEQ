"""Test tones for checking the custom EQ by ear: 100 Hz, 1 kHz and 6 kHz in turn, each 1.5 s with a short pause.

A band at one of these frequencies must change only that tone. Quiet on purpose (-24 dBFS), so a +12 dB boost
stays comfortable. Usage: .venv/bin/python make_test_tones.py  →  captures/testtoene.wav (90 s), play with afplay.
"""

import math
import struct
import wave
from pathlib import Path

RATE = 48000
LEVEL = 10 ** (-24 / 20)
TONES = (100, 1000, 6000)
TONE_S, GAP_S, TOTAL_S = 1.5, 0.5, 90
FADE_S = 0.02

out = Path(__file__).resolve().parent.parent / "captures" / "testtoene.wav"
frames = bytearray()
t_total = 0.0
while t_total < TOTAL_S:
    for f in TONES:
        n = int(TONE_S * RATE)
        fade = int(FADE_S * RATE)
        for i in range(n):
            env = min(1.0, i / fade, (n - 1 - i) / fade)
            v = int(32767 * LEVEL * env * math.sin(2 * math.pi * f * i / RATE))
            frames += struct.pack("<hh", v, v)
        frames += b"\x00\x00\x00\x00" * int(GAP_S * RATE)
        t_total += TONE_S + GAP_S

with wave.open(str(out), "wb") as w:
    w.setnchannels(2)
    w.setsampwidth(2)
    w.setframerate(RATE)
    w.writeframes(bytes(frames))
print(f"{out} ({t_total:.0f} s)")
