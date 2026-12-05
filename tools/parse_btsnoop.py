#!/usr/bin/env python3
"""Lists the RACE frames in an Android HCI snoop log (btsnoop, also the ".filtered" variant).

Flycc on Android talks RACE over a Classic connection (RFCOMM/SPP), not GATT, so the frames are found by scanning
every ACL packet for a RACE header (0x05, type 0x5A-0x5D, plausible length) instead of decoding ATT.

Get the log without root: `adb bugreport br.zip`, then FS/data/misc/bluetooth/logs/btsnoop_hci.log[.filtered].
Usage: python3 tools/parse_btsnoop.py btsnoop_hci.log [--peq]
Times are the log's own clock; on the test phone it ran 13 h behind the phone's display (compare one known event).
--peq additionally decodes every 0x0E03 payload into frequency, gain and Q per stage (48 kHz block).
"""
from __future__ import annotations

import datetime
import math
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import airoha_peq  # noqa: E402


def frames(data: bytes):
    """Yields (time, direction, l2cap cid, type, id, payload)."""
    if data[:8] != b"btsnoop\0":
        raise ValueError("no btsnoop file")
    off = 16
    while off + 24 <= len(data):
        _olen, ilen, flags, _drops, ts = struct.unpack(">IIIIq", data[off:off + 24])
        off += 24
        pkt = data[off:off + ilen]
        off += ilen
        if len(pkt) < 9 or pkt[0] != 0x02:  # H4 ACL only
            continue
        cid = struct.unpack("<H", pkt[7:9])[0]
        body = pkt[9:]
        when = datetime.datetime(1, 1, 1) + datetime.timedelta(microseconds=ts) - datetime.timedelta(days=366)
        i = 0
        while i + 6 <= len(body):
            if body[i] == 0x05 and body[i + 1] in (0x5A, 0x5B, 0x5C, 0x5D):
                (length,) = struct.unpack("<H", body[i + 2:i + 4])
                if 2 <= length <= 1000 and i + 4 + length <= len(body):
                    (rid,) = struct.unpack("<H", body[i + 4:i + 6])
                    yield when, "RX" if flags & 1 else "TX", cid, body[i + 1], rid, body[i + 6:i + 4 + length]
                    i += 4 + length
                    continue
            i += 1


def _i32(s: list[int], i: int) -> int:
    v = (s[i] & 0xFFFF) << 16 | (s[i + 1] & 0xFFFF)
    return v - (1 << 32) if v & 0x80000000 else v


def stages(shorts: list[int], fs: float) -> tuple[list[tuple[float, float, float]], float]:
    """Peaking stages back to (Hz, dB, Q), plus the master gain (linear)."""
    out = []
    scales = (2 ** 31, 2 ** 30, 2 ** 31, 2 ** 30, 2 ** 31)
    for k in range(shorts[0]):
        b0, _b1, b2, a1, a2 = (_i32(shorts, 1 + 10 * k + 2 * j) / scales[j] for j in range(5))
        w0 = math.acos(max(-1.0, min(1.0, -a1 / (1 + a2))))
        d1 = (1 - a2) / (1 + a2)
        alpha_a = (b0 - b2) / (b0 + b2)
        gain = 20 * math.log10(alpha_a / d1)
        q = math.sin(w0) / (2 * math.sqrt(alpha_a * d1))
        out.append((round(w0 * fs / (2 * math.pi), 1), round(gain, 2), round(q, 3)))
    return out, _i32(shorts, 1 + 10 * shorts[0]) / 2 ** 26


def main() -> None:
    data = Path(sys.argv[1]).read_bytes()
    peq = "--peq" in sys.argv
    for when, d, cid, typ, rid, payload in frames(data):
        print(f"{when:%H:%M:%S.%f}"[:-3], d, f"cid={cid:#x}", f"{typ:02X}", f"{rid:04X}", payload.hex())
        if peq and rid == 0x0E03 and d == "TX":
            blocks = dict(airoha_peq.parse_realtime_payload(payload))
            if 2 in blocks:
                st, master = stages(blocks[2], 48000.0)
                print("    48 kHz:", st, "master", round(master, 4))


if __name__ == "__main__":
    main()
