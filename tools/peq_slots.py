"""Custom EQ slots on the buds ("Customize 1-4"), as Flycc Android 2.0.29 saves them (HCI capture 2026-12-05,
docs/protocol.md → "Save" in Flycc).

Per slot n (0-3) Flycc writes three NVKEYs, each first to the partner bud (relay 0x0D01) and then to the agent,
every write preceded by 0x0A03 <data length u16>:
    0xEF00+n  UI data: the bands as the editor shows them
    0xEF10+n  extra: 0x65+n, group 6+n, 44100, band count
    0xE42C+n  coefficients: the 0x0E03 payload without its leading 00 (48 kHz block first)
A slot not yet in the PEQ group list 0xE402 is appended there; then 0x09FD 00 <key> and 0x0900 00 00 <6+n>.

Slot 5 (0xE430) is left alone: it holds a flat 1-band curve for four rates and is not a free custom slot.
Nothing here writes anything else; race_cli.check_outgoing only lets these exact structures through.
"""
from __future__ import annotations

import struct

import airoha_peq

SLOTS = 4                      # Customize 1-4
UI_BASE, EXTRA_BASE, COEF_BASE = 0xEF00, 0xEF10, 0xE42C
GROUP_LIST = 0xE402
FIRST_CUSTOM_GROUP = 6         # 0x0900 index of Customize 1 (1 = first factory preset)
RATES = (48000.0, 44100.0)     # Flycc's order


def keys(slot: int) -> tuple[int, int, int]:
    if not 0 <= slot < SLOTS:
        raise ValueError(f"Slot {slot + 1} not allowed (only 1–{SLOTS})")
    return UI_BASE + slot, EXTRA_BASE + slot, COEF_BASE + slot


def ui_data(bands: list[airoha_peq.Band]) -> bytes:
    """0xEF00+n: 01 00 00 00, ten 18-byte records, one trailing 00. Unused records: type 00 00 02, rest 0."""
    out = bytearray(b"\x01\x00\x00\x00")
    for i in range(airoha_peq.MAX_BANDS):
        if i < len(bands):
            b = bands[i]
            out += b"\x00\x01\x02" + struct.pack(
                "<IiIH", round(b.hz * 100), round(b.gain_db * 100), int(b.hz / b.q * 100), round(b.q * 100)) + b"\x00"
        else:
            out += b"\x00\x00\x02" + bytes(15)
    return bytes(out + b"\x00")


def extra_data(slot: int, band_count: int) -> bytes:
    """0xEF10+n: 0x65+n | group 6+n | 44100 | band count | 00 00 (u32 LE each)."""
    return struct.pack("<IIII", 0x65 + slot, FIRST_CUSTOM_GROUP + slot, 44100, band_count) + b"\x00\x00"


def coef_data(bands: list[airoha_peq.Band]) -> bytes:
    """0xE42C+n: the realtime payload without the leading 00."""
    return airoha_peq.realtime_payload(bands, 0.0, rates=RATES)[1:]


def group_list_with(current: bytes, slot: int) -> bytes:
    """0xE402 with the slot's coefficient key appended (unchanged if already there).
    Layout: count u16, then per group: entry count u16, per entry path u16 + key u16."""
    groups = parse_group_list(current)
    key = COEF_BASE + slot
    if any(key in [k for _, k in g] for g in groups):
        return current
    groups.append([(0, key)])
    out = bytearray(struct.pack("<H", len(groups)))
    for g in groups:
        out += struct.pack("<H", len(g))
        for path, k in g:
            out += struct.pack("<HH", path, k)
    return bytes(out)


def parse_group_list(data: bytes) -> list[list[tuple[int, int]]]:
    (count,) = struct.unpack_from("<H", data, 0)
    off, groups = 2, []
    for _ in range(count):
        (n,) = struct.unpack_from("<H", data, off)
        off += 2
        entries = [struct.unpack_from("<HH", data, off + 4 * i) for i in range(n)]
        off += 4 * n
        groups.append(entries)
    if off != len(data):
        raise ValueError("Group list: length does not match")
    return groups


def group_index(group_list: bytes, slot: int) -> int | None:
    """0x0900 index (1-based) of the group holding the slot's coefficients, None if not in the list."""
    key = COEF_BASE + slot
    for i, g in enumerate(parse_group_list(group_list)):
        if any(k == key for _, k in g):
            return i + 1
    return None


def decode_ui(data: bytes) -> list[airoha_peq.Band] | None:
    """Bands from 0xEF00+n, None if the slot is empty or the layout is unknown."""
    if len(data) != 185 or data[:4] != b"\x01\x00\x00\x00":
        return None
    bands = []
    for i in range(airoha_peq.MAX_BANDS):
        r = data[4 + 18 * i: 22 + 18 * i]
        if r[:3] != b"\x00\x01\x02":
            continue
        hz, gain, _bw, q = struct.unpack_from("<IiIH", r, 3)
        bands.append(airoha_peq.Band(hz / 100, gain / 100, q / 100))
    return bands
