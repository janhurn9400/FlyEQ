#!/usr/bin/env python3
"""RACE over BLE from the Mac via CoreBluetooth (bleak): test tool for the real buds.

Every new write command is tried here first, before it goes into RaceKit (CLAUDE.md,
hard rules). CoreBluetooth is what Flycc and the FlyEQ apps use, so this tests the same path.
Setup (once):
    python3 -m venv tools/.venv
    tools/.venv/bin/pip install -r tools/requirements.txt

Usage:
    tools/.venv/bin/python tools/race_cli.py scan
    tools/.venv/bin/python tools/race_cli.py listen              # only listen
    tools/.venv/bin/python tools/race_cli.py listen --status     # + Flycc read sequence
    tools/.venv/bin/python tools/race_cli.py listen --status --poll 30 --duration 180

Close Flycc on the iPhone first: the control channel is exclusive.
Safety: every outgoing frame passes check_outgoing(), mirrored by
RaceKit/Sources/RaceKit/OutgoingGuard.swift. Only read requests and approved
writes (docs/protocol.md "Approved write commands") are allowed."""

from __future__ import annotations

import argparse
import asyncio
import json
import struct
import sys
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import airoha_peq
import peq_slots  # noqa: E402
from parse_pklg import RACE_SERVICE_UUID, RaceStream, decode_race, hexs, looks_like_race  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent

CMD, RSP, CMD_NR, IND = 0x5A, 0x5B, 0x5C, 0x5D
TYPE_NAMES = {CMD: "CMD", RSP: "RSP", CMD_NR: "CMD_NR", IND: "IND"}

ID_VENDOR = 0x2100
ID_NVKEY_READ = 0x0A00
ID_TARGETS = 0x0D00
ID_PEQ_REALTIME = airoha_peq.ID_DSP_REALTIME_PEQ  # 0x0E03
# Custom EQ slots (Flycc "Save", capture 2026-12-05, peq_slots.py). Approved by the user 2026-12-05 for the CLI test.
ID_NVKEY_WRITE = 0x0A01
ID_NVKEY_PREPARE = 0x0A03      # sent by Flycc before every NVKEY write: data length u16
ID_RELAY = 0x0D01              # to the partner bud: partner address (2 bytes) + inner RACE frame
ID_PEQ_GROUP_APPLY = 0x09FD    # 00 + coefficient key, after saving
ID_EQ_SELECT = 0x0900          # 00 00 <group index, 1-based>
ID_EQ_CURRENT = 0x0901         # 00 00 -> 00 00 00 <index>
PEQ_SLOTS_APPROVED = True

# Custom EQ realtime (0x0E03): approved by the user on 2026-12-03 for the listening test
# (docs/protocol.md "Approved write commands"). Structure-checked by check_peq_realtime.
PEQ_REALTIME_APPROVED = True
PEQ_RATE_IDS = {airoha_peq.RATE_IDS[fs] for fs in airoha_peq.DEFAULT_RATES}  # 44.1k, 48k

SUB_INFO, SUB_SETTINGS, SUB_STATUS, SUB_CHALLENGE, SUB_SET = 0x09, 0x0A, 0x0D, 0x0E, 0x0F

# Read only: Airoha SDK RACE_GET_MMI_COMMON_CONFIG (AB1568 branch). Modules: 0 touch, 1 auto power off,
# 2 in-ear/auto pause, 12 share mode. The SET counterpart 0x2C82 stays blocked.
ID_MMI_CONFIG_GET = 0x2C83
MMI_READ_MODULES = {0, 1, 2, 12}
# Ear tip fit test (Airoha SDK MmiStageLeakageDetecttion, RaceId DSP_REALTIME_ANC_ADAPTIVE_CHECK): payload
# [mode 00][enable 01]; the result comes within 15 s as a 0x5D frame, per bud 0 = sealed. In the SDK for AB155x and
# AB1568, not AB157x. Tested on AB1571AM 2026-12-08 (approved for that run): no answer, so blocked again.
ID_FIT_TEST = 0x0E13
FIT_TEST_APPROVED = False
# Audio codec info (Airoha SDK MmiStageGetA2dpInfo, RACE_GET_A2DP_PARAMETER): read only, no payload. Answer 0x5B with
# 13 bytes: status, preferred rate, latency u32 LE, codec (0 SBC, 2 AAC, else vendor), min/max bitpool, bit rate u32
# LE. Approved by the maintainer 2026-12-08 for a CLI test on the buds.
ID_A2DP_INFO = 0x0CCF
CODECS = {0: "SBC", 2: "AAC"}
# Further read-only queries from the Airoha SDK (protocol.md, "Read-only SDK commands"), approved by the maintainer
# 2026-12-08 for one CLI test each: build version info (StageGetBuildInfo), key actions from RAM
# (MmiStageGetKeyActionFromRam), transparency gain (MmiStageGetPassThruGain: 0x0901 with module 7).
SDK_READS = {
    "build": (0x1E08, b""),
    "keys": (0x0A0B, b""),
    "transparency": (0x0901, b"\x07\x00"),
}

ON_OFF = {0: "off", 1: "on"}
# Flycc Android capture 2026-12-05: percent as one byte (75 = default, "Reset"). Only the range Flycc was seen using.
PRESS_SENSITIVITY = {v: f"{v} %" for v in range(50, 101)}
# Low nibble press speed (0 faster, 1 medium, 2 slower), high nibble long press (0 shorter, 1 medium, 2 longer).
_SPEED, _LONG = ("faster", "medium", "slower"), ("shorter", "medium", "longer")
PRESS_TIMING = {(lp << 4) | sp: f"speed {_SPEED[sp]}, long press {_LONG[lp]}" for sp in range(3) for lp in range(3)}
SETTINGS = {
    0x01: ("Ear detection", ON_OFF),
    0x08: ("ANC-Filter", {1: "Traffic", 2: "Indoor", 3: "Meditation"}),
    0x09: ("Noise control", {1: "Off", 2: "ANC", 3: "Transparency", 4: "Adaptive"}),
    0x0A: ("EQ preset", {0: "SL EQ", 1: "Pure Voice", 2: "Electric Sound", 3: "HiFi", 4: "Ultra Bass"}),
    0x0B: ("Gaming mode", ON_OFF),
    0x10: ("Wind noise reduction", ON_OFF),
    0x14: ("Head tracking", {1: "off", 2: "tracked", 3: "fixed"}),
    0x21: ("Conversation awareness", {1: "on", 2: "off (unconfirmed)"}),
    0x11: ("Press sensitivity left", PRESS_SENSITIVITY),
    0x12: ("Press sensitivity right", PRESS_SENSITIVITY),
    0x13: ("Press timing", PRESS_TIMING),
    0x16: ("Wind noise sensitivity", {0: "low", 1: "medium", 2: "high"}),
    0x1A: ("End call", {0: "click", 1: "double click"}),
}


# -- frames -------------------------------------------------------------------

def encode(rtype: int, cmd_id: int, payload: bytes = b"") -> bytes:
    return bytes([0x05, rtype]) + struct.pack("<HH", 2 + len(payload), cmd_id) + bytes(payload)


def request_info(prj: int = 0x45) -> bytes:
    return encode(CMD, ID_VENDOR, bytes([SUB_INFO, 0x44, prj, 0x56, 0x49, 0x43, prj]))


def request_settings() -> bytes:
    return encode(CMD, ID_VENDOR, bytes([SUB_SETTINGS]))


SETTING_NOISE = 0x09
NOISE_VALUES = {1: "off", 2: "anc", 3: "transparency", 4: "adaptive"}
NOISE_BY_NAME = {v: k for k, v in NOISE_VALUES.items()}
SETTINGS_IDX_NOISE = 9        # payload index in the 0A settings array (sonabud + verified)
SETTINGS_IDX_EQ = 10          # high nibble: EQ group count (5 + custom slots), low nibble: selected group (2026-12-05)
SETTINGS_VOLATILE: set[int] = set()  # no byte known to change on its own

SETTING_EQ = 0x0A
EQ_VALUES = {0: "sl", 1: "pure-voice", 2: "electric", 3: "hifi", 4: "ultra-bass"}
EQ_BY_NAME = {v: k for k, v in EQ_VALUES.items()}

# WRITE allowlist: setting id -> allowed values. Each entry approved by the user.
#   0x09 Noise Control  approved 2026-12-03, verified on hardware 2026-12-03
#   0x0A EQ preset      approved 2026-12-03
#   0x01 0x08 0x0B 0x10 0x14 0x21  approved 2026-12-04 by the user without a prior CLI test
#        (from Flycc capture / sonabud; the app reads back after every write)
APPROVED_SETTINGS = {SETTING_NOISE: NOISE_VALUES, SETTING_EQ: EQ_VALUES,
                     0x01: ON_OFF, 0x08: {1: "Traffic", 2: "Indoor", 3: "Meditation"},
                     0x0B: ON_OFF, 0x10: ON_OFF,
                     0x14: {1: "off", 2: "tracked", 3: "fixed"}, 0x21: {1: "on", 2: "off (unconfirmed)"},
                     # approved 2026-12-05 for the CLI test (Flycc Android capture, docs/protocol.md)
                     0x11: PRESS_SENSITIVITY, 0x12: PRESS_SENSITIVITY, 0x13: PRESS_TIMING,
                     0x16: {0: "low", 1: "medium", 2: "high"}, 0x1A: {0: "click", 1: "double click"}}


def build_set(setting: int, value: int) -> bytes:
    """0x2100 / 0F <setting> 00 00 <value>, exactly as Flycc on iOS sends it."""
    if setting not in APPROVED_SETTINGS or value not in APPROVED_SETTINGS[setting]:
        raise ValueError(f"not approved: setting 0x{setting:02X} = {value}")
    return encode(CMD, ID_VENDOR, bytes([SUB_SET, setting, 0x00, 0x00, value]))


def build_set_noise(value: int) -> bytes:
    if value not in NOISE_VALUES:
        raise ValueError(f"invalid noise control value {value}")
    return build_set(SETTING_NOISE, value)


def settings_diff(before: bytes, after: bytes, ignore=SETTINGS_VOLATILE) -> list[tuple[int, int, int]]:
    """(index, before, after) for every changed byte, `ignore` indices excluded."""
    n = max(len(before), len(after))
    out = []
    for i in range(n):
        a = before[i] if i < len(before) else -1
        b = after[i] if i < len(after) else -1
        if a != b and i not in ignore:
            out.append((i, a, b))
    return out


def request_nvkey(key: int, max_len: int = 1000) -> bytes:
    return encode(CMD, ID_NVKEY_READ, struct.pack("<HH", key, max_len))


def check_peq_realtime(payload: bytes) -> str | None:
    """Structure check for 0x0E03 payloads; returns the reason it is refused, or None."""
    try:
        blocks = airoha_peq.parse_realtime_payload(payload)
    except ValueError as e:
        return str(e)
    if not 1 <= len(blocks) <= len(PEQ_RATE_IDS):
        return f"{len(blocks)} blocks"
    rates = [r for r, _ in blocks]
    if len(set(rates)) != len(rates) or not set(rates) <= PEQ_RATE_IDS:
        return f"rates {rates}"
    for _, shorts in blocks:
        n = shorts[0] if shorts else 0
        if not 1 <= n <= airoha_peq.MAX_BANDS or len(shorts) != 3 + 10 * n:
            return f"band count {n} / {len(shorts)} shorts"
    return None


def build_peq_realtime(bands, master_db: float = 0.0) -> bytes:
    return encode(CMD, ID_PEQ_REALTIME, airoha_peq.realtime_payload(bands, master_db))


def check_outgoing(frame: bytes) -> tuple[bool, str]:
    """Allowlist of frames that may be sent. Mirror of RaceKit/Sources/RaceKit/OutgoingGuard.swift."""
    if not looks_like_race(frame):
        return False, f"not a RACE frame: {hexs(frame)}"
    length = struct.unpack_from("<H", frame, 2)[0]
    if len(frame) != 4 + length:
        return False, "length field does not match"
    p = decode_race(frame)
    if p.rtype != CMD:
        return False, "only CMD (0x5A) allowed"
    if p.cmd_id == ID_TARGETS and not p.payload:
        return True, "read targets"
    if p.cmd_id == ID_NVKEY_READ and len(p.payload) == 4:
        return True, "read NVKEY"
    if p.cmd_id == ID_MMI_CONFIG_GET and len(p.payload) == 2 \
            and struct.unpack_from("<H", bytes(p.payload))[0] in MMI_READ_MODULES:
        return True, "read MMI configuration"
    if p.cmd_id == ID_A2DP_INFO and not p.payload:
        return True, "read codec info"
    for name, (cid, pl) in SDK_READS.items():
        if p.cmd_id == cid and bytes(p.payload) == pl:
            return True, f"read {name} (SDK query)"
    if p.cmd_id == ID_FIT_TEST:
        if FIT_TEST_APPROVED and bytes(p.payload) == b"\x00\x01":
            return True, "ear tip fit test (approved)"
        return False, f"fit test: not approved: {hexs(frame)}"
    if p.cmd_id == ID_PEQ_REALTIME:
        if not PEQ_REALTIME_APPROVED:
            return False, "custom EQ (0x0E03) not approved yet"
        why = check_peq_realtime(bytes(p.payload))
        return (True, "custom EQ live (approved)") if why is None else (False, f"custom EQ invalid: {why}")
    if p.cmd_id in (ID_NVKEY_WRITE, ID_NVKEY_PREPARE, ID_RELAY, ID_PEQ_GROUP_APPLY, ID_EQ_SELECT, ID_EQ_CURRENT):
        why = check_slot_frame(p.cmd_id, bytes(p.payload))
        return (True, f"custom slot: 0x{p.cmd_id:04X} (approved)") if why is None else (False, f"custom slot: {why}")
    if p.cmd_id == ID_VENDOR and p.payload:
        if p.payload[0] == SUB_SETTINGS and len(p.payload) == 1:
            return True, "read settings"
        if p.payload[0] == SUB_INFO and len(p.payload) == 7:
            return True, "read device info"
        # WRITE: only approved settings/values, byte layout exactly as Flycc.
        d = p.payload
        if len(d) == 5 and d[0] == SUB_SET and d[2:4] == b"\x00\x00" \
                and d[1] in APPROVED_SETTINGS and d[4] in APPROVED_SETTINGS[d[1]]:
            return True, f"set {setting_label(d[1])} (approved)"
    return False, f"not approved: {hexs(frame)}"


SLOT_UI_KEYS = {peq_slots.UI_BASE + i: i for i in range(peq_slots.SLOTS)}
SLOT_EXTRA_KEYS = {peq_slots.EXTRA_BASE + i: i for i in range(peq_slots.SLOTS)}
SLOT_COEF_KEYS = {peq_slots.COEF_BASE + i: i for i in range(peq_slots.SLOTS)}
GROUP_KEYS = {0xE410 + i for i in range(5)} | {0xE42A, 0xE42B} | set(SLOT_COEF_KEYS)


def check_slot_frame(cmd_id: int, d: bytes, relayed: bool = False) -> str | None:
    """None if this frame is one of the custom-slot frames Flycc sends, with exactly that structure."""
    if not PEQ_SLOTS_APPROVED:
        return "not approved"
    if cmd_id == ID_NVKEY_PREPARE:
        return None if len(d) == 2 and 0 < struct.unpack("<H", d)[0] <= 1024 else "invalid length"
    if cmd_id == ID_EQ_CURRENT:
        return None if d == b"\x00\x00" else "invalid"
    if cmd_id == ID_EQ_SELECT:
        return None if not relayed and len(d) == 3 and d[:2] == b"\x00\x00" and 1 <= d[2] <= 9 else "invalid"
    if cmd_id == ID_PEQ_GROUP_APPLY:
        return None if len(d) == 3 and d[0] == 0 and struct.unpack_from("<H", d, 1)[0] in SLOT_COEF_KEYS else "invalid"
    if cmd_id == ID_RELAY:
        if relayed or len(d) < 8:
            return "invalid relay"
        inner = d[2:]
        if not looks_like_race(inner) or struct.unpack_from("<H", inner, 2)[0] != len(inner) - 4:
            return "relay: not a complete RACE frame"
        q = decode_race(inner)
        if q.rtype != CMD:
            return "relay: only CMD"
        if q.cmd_id == ID_NVKEY_READ and len(q.payload) == 4:
            return None
        if q.cmd_id in (ID_NVKEY_WRITE, ID_NVKEY_PREPARE, ID_PEQ_GROUP_APPLY):
            return check_slot_frame(q.cmd_id, bytes(q.payload), relayed=True)
        return "relay: command not allowed"
    if cmd_id == ID_NVKEY_WRITE:
        if len(d) < 3:
            return "too short"
        key, data = struct.unpack_from("<H", d)[0], d[2:]
        if key in SLOT_UI_KEYS:
            bands = peq_slots.decode_ui(data)
            if bands is None or not bands or peq_slots.ui_data(bands) != data:
                return "invalid UI data"
            try:
                airoha_peq.validate(bands)
            except ValueError as e:
                return f"invalid bands: {e}"
            return None
        if key in SLOT_EXTRA_KEYS:
            ok = any(data == peq_slots.extra_data(SLOT_EXTRA_KEYS[key], n) for n in range(1, airoha_peq.MAX_BANDS + 1))
            return None if ok else "invalid extra data"
        if key in SLOT_COEF_KEYS:
            why = check_peq_realtime(b"\x00" + data)
            return None if why is None else f"invalid coefficients: {why}"
        if key == peq_slots.GROUP_LIST:
            try:
                groups = peq_slots.parse_group_list(data)
            except (ValueError, struct.error):
                return "invalid group list"
            if not 5 <= len(groups) <= 9 or any(k not in GROUP_KEYS for g in groups for _, k in g):
                return "group list: unexpected keys"
            return None
        return f"NVKEY 0x{key:04X} not allowed"
    return "unknown"


def setting_label(sid: int, value: int | None = None) -> str:
    name, values = SETTINGS.get(sid, (f"Setting 0x{sid:02X}", {}))
    if value is None:
        return name
    return f"{name} = {values.get(value, value)}"


def describe(p) -> tuple[str, dict | None]:
    """Human summary + battery dict (if the frame carries one)."""
    d = p.payload
    is_cmd = p.rtype in (CMD, CMD_NR)
    if p.cmd_id == ID_VENDOR and d:
        sub = d[0]
        if sub == SUB_STATUS:
            ev = d[1] if len(d) > 1 else -1
            if ev in (0x00, 0x05) and len(d) >= 6:
                bat = {
                    "right": d[2] & 0x7F, "rightCharging": bool(d[2] & 0x80),
                    "left": d[3] & 0x7F, "leftCharging": bool(d[3] & 0x80),
                    "case": d[4] & 0x7F, "caseCharging": bool(d[4] & 0x80), "lidOpen": bool(d[5] & 0x80),
                }
                ch = lambda c: " (charging)" if c else ""  # noqa: E731
                return (f"Battery: L {bat['left']} %{ch(bat['leftCharging'])}, "
                        f"R {bat['right']} %{ch(bat['rightCharging'])}, Case {bat['case']} %{ch(bat['caseCharging'])}, "
                        f"lid {'open' if bat['lidOpen'] else 'closed'}"), bat
            if ev == 0x08 and len(d) >= 3:
                return f"Status: {setting_label(0x09, d[2])}", None
            if ev == 0x07 and len(d) >= 3:
                return f"Status: {setting_label(0x0B, d[2])}", None
            return f"Status event 0x{ev & 0xFF:02X}", None
        if sub == SUB_SET:
            if is_cmd and len(d) >= 5:
                return f"Set: {setting_label(d[1], d[4])}", None
            ok = len(d) >= 3 and d[2] == 0x01
            return f"Set {setting_label(d[1])}: {'OK' if ok else 'Status ' + hexs(d[2:])}", None
        if sub == SUB_SETTINGS:
            if is_cmd:
                return "Read settings", None
            parts = [f"{len(d) - 1} bytes"]
            if len(d) > 10:
                parts += [setting_label(0x09, d[9]), setting_label(0x08, d[8])]
                if d[10] & 0x0F < 5:
                    parts.append(setting_label(0x0A, d[10] & 0x0F))
                else:
                    parts.append(f"EQ Custom {(d[10] & 0x0F) - 4}")
            return "Settings: " + ", ".join(parts), None
        if sub == SUB_INFO:
            return ("Request device info" if is_cmd else "Device info"), None
        if sub == SUB_CHALLENGE:
            return ("Challenge" if is_cmd else "Challenge response"), None
        return f"Flycc-Sub 0x{sub:02X}", None
    if p.cmd_id == ID_NVKEY_READ:
        if is_cmd and len(d) >= 2:
            return f"Read NVKEY 0x{struct.unpack_from('<H', d)[0]:04X}", None
        val = bytes(d[2:])
        text = val.decode("ascii") if val and all(0x20 <= c < 0x7F for c in val) else None
        return f"NVKEY value ({len(val)} bytes)" + (f': "{text}"' if text else ""), None
    if p.cmd_id == ID_PEQ_REALTIME:
        if is_cmd:
            try:
                blocks = airoha_peq.parse_realtime_payload(bytes(d))
                return f"Custom EQ live: {blocks[0][1][0] if blocks else 0} band(s), rates {[r for r, _ in blocks]}", None
            except ValueError:
                return "Custom EQ live (invalid)", None
        return f"Custom EQ response, status {d[0]:02X}" if d else "Custom EQ response", None
    if p.cmd_id == ID_TARGETS:
        return f"Targets {TYPE_NAMES.get(p.rtype, '?')}", None
    return f"0x{p.cmd_id:04X} {TYPE_NAMES.get(p.rtype, '?')}", None


# -- logging ------------------------------------------------------------------

class Log:
    def __init__(self, path: Path | None):
        self.f = open(path, "a", encoding="utf-8") if path else None
        self.path = path

    def __call__(self, direction: str, summary: str, raw: bytes | None = None, **extra) -> None:
        now = datetime.now()
        line = f"{now:%H:%M:%S}.{now.microsecond // 1000:03d}  {direction:<4} {summary}"
        if raw is not None:
            line += f"\n{'':>18}{hexs(raw)}"
        print(line, flush=True)
        if self.f:
            rec = {"time": now.astimezone().isoformat(), "dir": direction, "summary": summary}
            if raw is not None:
                rec["hex"] = raw.hex()
            rec.update(extra)
            self.f.write(json.dumps(rec, ensure_ascii=False) + "\n")
            self.f.flush()

    def close(self) -> None:
        if self.f:
            self.f.close()


# -- commands -----------------------------------------------------------------

def _uuids(adv) -> list[str]:
    return [u.lower() for u in (adv.service_uuids or [])]


async def connected_race_devices():
    """Devices the system is already connected to that expose the RACE service.

    A headset connected to the Mac/iPhone for audio is not advertising to apps,
    so scanning misses it. CoreBluetooth's retrieveConnectedPeripherals finds
    it (this is very likely what Flycc does on iOS).
    """
    from bleak import BleakAdapter

    adapter = await BleakAdapter.get()
    return await adapter.get_connected_devices(service_uuids=[RACE_SERVICE_UUID])


async def cmd_scan(args) -> int:
    from bleak import BleakScanner

    connected = await connected_race_devices()
    print("Already connected devices with the RACE service:")
    for d in connected:
        print(f"  RACE  {d.address}  {d.name or '(no name)'}")
    if not connected:
        print("  none")

    print(f"\nScanning {args.timeout:.0f} s for advertising BLE devices …", flush=True)
    found = await BleakScanner.discover(timeout=args.timeout, return_adv=True)
    rows = []
    for dev, adv in found.values():
        race = RACE_SERVICE_UUID in _uuids(adv)
        name = adv.local_name or dev.name or ""
        if race or args.all or "airoha" in name.lower():
            rows.append((not race, -(adv.rssi or -999), dev, adv, name, race))
    for _, _, dev, adv, name, race in sorted(rows, key=lambda r: r[:2]):
        print(f"  {'RACE ' if race else '     '} {dev.address}  RSSI {adv.rssi:>4}  {name}")
        if args.verbose:
            if adv.service_uuids:
                print(f"{'':>9}Services: {', '.join(adv.service_uuids)}")
            for cid, data in (adv.manufacturer_data or {}).items():
                print(f"{'':>9}Manufacturer 0x{cid:04X}: {data.hex(' ')}")
    if not rows:
        print("  none" + ("" if args.all else " (--all shows every device)"))
    return 0 if connected or any(r[-1] for r in rows) else 1



class Session:
    """One BLE connection to the RACE service: send (guarded), receive, await answers."""

    def __init__(self, args, log: Log):
        self.args, self.log = args, log
        self.client = None
        self.rx = self.tx = None
        self.stream = RaceStream()
        self.waiters: list[tuple[object, asyncio.Future]] = []
        self.disconnected = asyncio.Event()

    async def __aenter__(self):
        from bleak import BleakClient, BleakScanner

        args, log = self.args, self.log
        device = None
        connected = await connected_race_devices()
        if args.address:
            device = next((d for d in connected if d.address.lower() == args.address.lower()), None)
        elif connected:
            device = connected[0]
            if len(connected) > 1:
                log("INFO", f"{len(connected)} connected RACE devices, taking the first (or use --address).")
        if device is not None:
            log("INFO", "Device is already connected to the system (audio), using that connection.")
        elif args.address:
            device = await BleakScanner.find_device_by_address(args.address, timeout=args.timeout)
        else:
            log("INFO", f"Scanning for an advertising device with the RACE service ({args.timeout:.0f} s) …")
            device = await BleakScanner.find_device_by_filter(
                lambda d, adv: RACE_SERVICE_UUID in _uuids(adv), timeout=args.timeout)
        if device is None:
            raise RuntimeError("No device found. Is Flycc closed? Are the buds out of the case?")
        log("INFO", f"Found: {device.name or '(no name)'} {device.address}. Connecting …")

        self.client = BleakClient(device, disconnected_callback=self._on_disconnect, timeout=args.timeout)
        await self.client.connect()
        svc = self.client.services.get_service(RACE_SERVICE_UUID)
        if svc is None:
            raise RuntimeError("RACE service not found.")
        for ch in svc.characteristics:
            log("INFO", f"Characteristic {ch.uuid} [{', '.join(ch.properties)}] handle {ch.handle}")
        self.rx = next((c for c in svc.characteristics if {"notify", "indicate"} & set(c.properties)), None)
        self.tx = next((c for c in svc.characteristics
                        if {"write-without-response", "write"} & set(c.properties)), None)
        if self.rx is None or self.tx is None:
            raise RuntimeError("RX or TX characteristic missing.")
        log("INFO", f"RX = {self.rx.uuid}, TX = {self.tx.uuid}, MTU {self.client.mtu_size}")
        await self.client.start_notify(self.rx, self._on_notify)
        log("INFO", "Notifications on.")
        return self

    async def __aexit__(self, *exc):
        if self.client and self.client.is_connected:
            try:
                await self.client.stop_notify(self.rx)
            finally:
                await self.client.disconnect()

    def _on_disconnect(self, _client) -> None:
        self.log("INFO", "Disconnected.")
        self.disconnected.set()
        for _, fut in self.waiters:
            if not fut.done():
                fut.set_exception(RuntimeError("Disconnected"))

    def _on_notify(self, _char, data: bytearray) -> None:
        for kind, obj in self.stream.feed(bytes(data)):
            if kind != "race":
                self.log("RX", "Incomplete frame" if kind == "incomplete" else "Not a RACE frame", obj)
                continue
            summary, bat = describe(obj)
            self.log("RX", f"{TYPE_NAMES.get(obj.rtype, '?'):<4} 0x{obj.cmd_id:04X}  {summary}", obj.raw,
                     **({"battery": bat} if bat else {}))
            for pred, fut in list(self.waiters):
                if not fut.done() and pred(obj):
                    fut.set_result(obj)
                    self.waiters.remove((pred, fut))
                    break

    async def send(self, frame: bytes) -> None:
        ok, reason = check_outgoing(frame)
        if not ok:
            raise RuntimeError(f"Blocked: {reason}")
        no_resp = "write-without-response" in self.tx.properties
        await self.client.write_gatt_char(self.tx, frame, response=not no_resp)
        p = decode_race(frame)
        summary, _ = describe(p)
        self.log("TX", f"CMD  0x{p.cmd_id:04X}  {summary}", frame)

    async def request(self, frame: bytes, pred, timeout: float = 3.0):
        """Send and wait for the first received frame matching pred."""
        fut = asyncio.get_running_loop().create_future()
        entry = (pred, fut)
        self.waiters.append(entry)
        try:
            await self.send(frame)
            return await asyncio.wait_for(fut, timeout)
        finally:
            if entry in self.waiters:
                self.waiters.remove(entry)

    async def read_settings(self) -> bytes:
        rsp = await self.request(request_settings(), lambda p: p.cmd_id == ID_VENDOR and p.rtype == RSP
                                 and p.payload[:1] == bytes([SUB_SETTINGS]) and len(p.payload) > 10)
        return bytes(rsp.payload)

    async def read_info(self) -> bytes:
        rsp = await self.request(request_info(), lambda p: p.cmd_id == ID_VENDOR and p.rtype == RSP
                                 and p.payload[:1] == bytes([SUB_INFO]))
        return bytes(rsp.payload)

    async def wait(self, seconds: float) -> None:
        try:
            await asyncio.wait_for(self.disconnected.wait(), timeout=seconds)
        except asyncio.TimeoutError:
            pass


def _open_log(args) -> Log:
    log_path = Path(args.log) if args.log else ROOT / "captures" / f"live-{datetime.now():%Y%m%d-%H%M%S}.jsonl"
    log_path.parent.mkdir(parents=True, exist_ok=True)
    log = Log(log_path)
    log("INFO", f"Log: {log_path}")
    return log


async def cmd_listen(args) -> int:
    log = _open_log(args)
    try:
        async with Session(args, log) as s:
            log("INFO", "Listening … (Ctrl+C to stop)")
            if args.status:
                await s.read_info()
                await s.read_settings()
            loop = asyncio.get_running_loop()
            end = loop.time() + args.duration if args.duration else None
            next_poll = loop.time() + args.poll if args.poll else None
            while not s.disconnected.is_set():
                now = loop.time()
                if end and now >= end:
                    log("INFO", f"{args.duration:.0f} s over, stopping.")
                    break
                if next_poll and now >= next_poll:
                    await s.send(request_settings())
                    next_poll = now + args.poll
                await s.wait(0.5)
    except (asyncio.CancelledError, KeyboardInterrupt):
        pass
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
        print(f"\nLog saved: {log.path}")
    return 0


def _noise_name(v: int) -> str:
    return setting_label(SETTING_NOISE, v).split(" = ")[-1]


async def _set_ok(s: Session, setting: int, value: int) -> bool:
    rsp = await s.request(build_set(setting, value), lambda p: p.cmd_id == ID_VENDOR and p.rtype == RSP
                          and p.payload[:2] == bytes([SUB_SET, setting]))
    ok = bytes(rsp.payload[2:5]) == b"\x01\x00\x00"
    extra = f", extra {hexs(rsp.payload[5:])}" if len(rsp.payload) > 5 else ""
    s.log("INFO" if ok else "ERR", f"Response to set: {'OK' if ok else 'unexpected ' + hexs(rsp.payload)}{extra}")
    return ok


def _fmt_diff(diff) -> str:
    return ", ".join(f"[{i}] {a:02X}→{b:02X}" for i, a, b in diff) or "none"


async def _set_and_verify(s: Session, value: int, before: bytes) -> tuple[bool, bytes]:
    log = s.log
    rsp = await s.request(build_set_noise(value), lambda p: p.cmd_id == ID_VENDOR and p.rtype == RSP
                          and p.payload[:2] == bytes([SUB_SET, SETTING_NOISE]))
    ok = bytes(rsp.payload[2:5]) == b"\x01\x00\x00"
    log("INFO" if ok else "ERR", f"Response to set: {'OK' if ok else 'unexpected ' + hexs(rsp.payload)}")
    await s.wait(1.0)
    after = await s.read_settings()
    diff = settings_diff(before, after)
    got = after[SETTINGS_IDX_NOISE] if len(after) > SETTINGS_IDX_NOISE else None
    match = got == value
    log("INFO" if match else "ERR",
        f"Read back: index {SETTINGS_IDX_NOISE} = {got} ({_noise_name(got) if got else '?'}), "
        f"expected {value} ({_noise_name(value)}) → {'matches' if match else 'DIFFERS'}")
    other = [d for d in diff if d[0] != SETTINGS_IDX_NOISE]
    if other:
        log("WARN", "Further changed bytes in the settings: "
            + ", ".join(f"[{i}] {a:02X}→{b:02X}" for i, a, b in other))
    else:
        log("INFO", "No other changes in the settings.")
    return ok and match, after


async def cmd_set_noise(args) -> int:
    target = NOISE_BY_NAME[args.mode]
    print(f"Write test: noise control → {_noise_name(target)}")
    print(f"  Frame: {hexs(build_set_noise(target))}")
    print(f"  Steps: read + back up settings → set → read back → "
          + (f"restore the original value after {args.hold:.0f} s" if not args.keep else "keep the value"))
    if not args.yes and input("Continue? [y/N] ").strip().lower() not in ("j", "ja", "y", "yes"):
        print("Cancelled, nothing sent.")
        return 1

    log = _open_log(args)
    try:
        async with Session(args, log) as s:
            await s.read_info()
            before = await s.read_settings()
            backup = ROOT / "captures" / f"settings-backup-{datetime.now():%Y%m%d-%H%M%S}.hex"
            backup.write_text(before.hex() + "\n")
            original = before[SETTINGS_IDX_NOISE]
            log("INFO", f"Backed up: {backup.name}. Current: {_noise_name(original)} ({original})")
            if original not in NOISE_VALUES:
                log("ERR", f"Unexpected original value {original}, aborting.")
                return 1
            if original == target:
                log("INFO", "Already set, setting it anyway (test).")

            ok, after = await _set_and_verify(s, target, before)
            if not args.keep and original != target:
                log("INFO", f"{_noise_name(target)} should be audible now. Waiting {args.hold:.0f} s …")
                await s.wait(args.hold)
                log("INFO", f"Restoring {_noise_name(original)} …")
                ok2, _ = await _set_and_verify(s, original, after)
                ok = ok and ok2
            log("INFO" if ok else "ERR", "Test passed." if ok else "Test with deviations, see above.")
            return 0 if ok else 1
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
        print(f"\nLog saved: {log.path}")


def describe_a2dp_info(d: bytes) -> str:
    if len(d) != 13:
        return f"unexpected length {len(d)}"
    status, rate = d[0], d[1]
    latency, codec = struct.unpack_from("<I", d, 2)[0], d[6]
    lo, hi, bitrate = d[7], d[8], struct.unpack_from("<I", d, 9)[0]
    return (f"status {status}, codec {CODECS.get(codec, f'vendor 0x{codec:02x}')}, preferred rate {rate}, "
            f"latency {latency}, bitpool {lo}-{hi}, bit rate {bitrate}")


async def cmd_codec_info(args) -> int:
    """Reads the audio codec info (0x0CCF, no payload) and compares the settings before and after."""
    log = _open_log(args)
    try:
        async with Session(args, log) as s:
            await s.read_info()
            before = await s.read_settings()
            try:
                rsp = await s.request(encode(CMD, ID_A2DP_INFO, b""), lambda p: p.cmd_id == ID_A2DP_INFO, timeout=5)
            except asyncio.TimeoutError:
                log("WARN", "No answer to 0x0CCF: the chip probably does not support it.")
                rsp = None
            if rsp is not None:
                d = bytes(rsp.payload)
                log("INFO", f"0x0CCF {TYPE_NAMES.get(rsp.rtype, '?')}: {len(d)} bytes {hexs(d)}")
                log("INFO", "  " + describe_a2dp_info(d))
            after = await s.read_settings()
            if after != before:
                log("ERR", "Settings array changed.")
                return 1
            log("INFO", "Settings array unchanged.")
            return 0 if rsp is not None else 1
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
        print(f"\nLog saved: {log.path}")


async def cmd_sdk_read(args) -> int:
    """One read-only SDK query (SDK_READS); logs the raw answer and compares the settings before and after."""
    cid, pl = SDK_READS[args.what]
    log = _open_log(args)
    try:
        async with Session(args, log) as s:
            await s.read_info()
            before = await s.read_settings()
            answers = []
            try:
                rsp = await s.request(encode(CMD, cid, pl), lambda p: p.cmd_id == cid, timeout=5)
                answers.append(rsp)
                # Some queries answer in more than one frame: collect for another second.
                loop = asyncio.get_running_loop()
                entry = (lambda p: p.cmd_id == cid and answers.append(p) and False, loop.create_future())
                s.waiters.append(entry)
                await asyncio.sleep(1)
                s.waiters.remove(entry)
            except asyncio.TimeoutError:
                log("WARN", f"No answer to 0x{cid:04X}: the chip probably does not support it.")
            for a in answers:
                d = bytes(a.payload)
                log("INFO", f"0x{cid:04X} {TYPE_NAMES.get(a.rtype, '?')}: {len(d)} bytes {hexs(d)}")
                text = "".join(chr(b) if 32 <= b < 127 else "." for b in d)
                log("INFO", f"  as text: {text}")
            after = await s.read_settings()
            if after != before:
                log("ERR", "Settings array changed.")
                return 1
            log("INFO", "Settings array unchanged.")
            return 0 if answers else 1
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
        print(f"\nLog saved: {log.path}")


async def cmd_fit_test(args) -> int:
    """Ear tip fit test (0x0E13 00 01): back up the settings, start the test, log every 0x0E13 answer for up to
    20 s, read the settings back and compare. Nothing else is sent."""
    frame = encode(CMD, ID_FIT_TEST, b"\x00\x01")
    print("Write test: ear tip fit test (0x0E13), from the Airoha SDK (AB155x/AB1568, untested on AB157x)")
    print(f"  Frame: {hexs(frame)}")
    print("  Both earbuds in your ears, music paused, sit still; you may hear a short tone.")
    if not args.yes and input("Continue? [y/N] ").strip().lower() not in ("j", "ja", "y", "yes"):
        print("Cancelled, nothing sent.")
        return 1
    log = _open_log(args)
    answers = []
    loop = asyncio.get_running_loop()
    try:
        async with Session(args, log) as s:
            await s.read_info()
            before = await s.read_settings()

            def collect(p):
                if p.cmd_id == ID_FIT_TEST:
                    answers.append(p)
                return False  # never completes: only collects

            entry = (collect, loop.create_future())
            s.waiters.append(entry)
            await s.send(frame)
            deadline = loop.time() + 20
            while loop.time() < deadline and not s.disconnected.is_set():
                # Done once a long result frame came (the SDK waits for 15 payload bytes).
                if any(a.rtype == RSP and len(a.payload) >= 15 for a in answers):
                    break
                await asyncio.sleep(0.2)
            if entry in s.waiters:
                s.waiters.remove(entry)
            for a in answers:
                d = bytes(a.payload)
                log("INFO", f"0x0E13 {TYPE_NAMES.get(a.rtype, '?')}: {len(d)} bytes {hexs(d)}")
                if len(d) >= 15:
                    log("INFO", f"  status {d[1]:02x}, sealing agent {d[13]:02x}, partner {d[14]:02x} (0 = sealed)")
            if not answers:
                log("WARN", "No answer to 0x0E13: the chip probably does not support it.")
            after = await s.read_settings()
            if after != before:
                log("ERR", "Settings array changed: " + ", ".join(
                    f"[{i}] {a:02x}→{b:02x}" for i, (a, b) in enumerate(zip(before, after)) if a != b))
                return 1
            log("INFO", "Settings array unchanged.")
            return 0 if answers else 1
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
        print(f"\nLog saved: {log.path}")


# Further settings, tested one by one with set-option (index in the 0A array = setting id, hypothesis).
OPTION_IDS = {"wear": 0x01, "anc-filter": 0x08, "gaming": 0x0B, "wind": 0x10,
              "head-tracking": 0x14, "conversation": 0x21, "press-left": 0x11, "press-right": 0x12,
              "press-timing": 0x13, "wind-sensitivity": 0x16, "end-call": 0x1A}


async def cmd_set_option(args) -> int:
    """Write test for one further setting: back up, set, read back (index = id?), report every changed byte,
    restore the original value. Sends only what APPROVED_SETTINGS allows."""
    sid = OPTION_IDS[args.option]
    name, values = SETTINGS[sid]
    target = args.value
    try:
        frame = build_set(sid, target)
    except ValueError as e:
        print(f"Refused: {e}. Add it to APPROVED_SETTINGS only after approval.")
        return 1
    print(f"Write test: {name} → {setting_label(sid, target)}")
    print(f"  Frame: {hexs(frame)}")
    print("  Steps: read + back up settings → set → read back (every changed byte) → "
          + (f"restore after {args.hold:.0f} s" if not args.keep else "keep the value"))
    if not args.yes and input("Continue? [y/N] ").strip().lower() not in ("j", "ja", "y", "yes"):
        print("Cancelled, nothing sent.")
        return 1

    log = _open_log(args)
    try:
        async with Session(args, log) as s:
            await s.read_info()
            before = await s.read_settings()
            backup = ROOT / "captures" / f"settings-backup-{datetime.now():%Y%m%d-%H%M%S}.hex"
            backup.write_text(before.hex() + "\n")
            original = before[sid] if len(before) > sid else None
            log("INFO", f"Backed up: {backup.name}. Index {sid} (hypothesis) = {original}")
            if original not in values:
                log("ERR", f"Unexpected original value {original} at index {sid}, aborting.")
                return 1

            async def step(value: int, ref: bytes) -> tuple[bool, bytes]:
                ok = await _set_ok(s, sid, value)
                await s.wait(1.0)
                after = await s.read_settings()
                diff = settings_diff(ref, after)
                log("INFO", f"Changed bytes: {_fmt_diff(diff)}")
                got = after[sid] if len(after) > sid else None
                match = got == value
                log("INFO" if match else "WARN",
                    f"Index {sid} = {got}, expected {value} → {'hypothesis confirmed' if match else 'DIFFERS'}")
                return ok and match, after

            ok, after = await step(target, before)
            if not args.keep and original != target:
                log("INFO", f"Waiting {args.hold:.0f} s …")
                await s.wait(args.hold)
                log("INFO", f"Restoring {setting_label(sid, original)} …")
                ok2, after2 = await step(original, after)
                rest = settings_diff(before, after2)
                log("INFO" if not rest else "WARN", f"Compared with the backup: {_fmt_diff(rest)}")
                ok = ok and ok2 and not rest
            log("INFO" if ok else "ERR", "Test passed." if ok else "Test with deviations, see above.")
            return 0 if ok else 1
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
        print(f"\nLog saved: {log.path}")


def _eq_name(v: int) -> str:
    return setting_label(SETTING_EQ, v).split(" = ")[-1]


async def cmd_set_eq(args) -> int:
    """EQ preset write test. The preset's position in the settings array is not
    known yet, so the restore target comes from --back, and every changed byte
    (index 10 included) is reported to locate it."""
    target = EQ_BY_NAME[args.preset]
    back = EQ_BY_NAME[args.back] if args.back else None  # default: current preset, read from index 10
    print(f"Write test: EQ preset → {_eq_name(target)}")
    print(f"  Frame: {hexs(build_set(SETTING_EQ, target))}")
    print("  Steps: read + back up settings → set → read back (report every change) → "
          + ("keep the value" if args.keep else f"after {args.hold:.0f} s restore "
             + (_eq_name(back) if back is not None else "the current preset")))
    print("  Tip: play music to hear the difference.")
    if not args.yes and input("Continue? [y/N] ").strip().lower() not in ("j", "ja", "y", "yes"):
        print("Cancelled, nothing sent.")
        return 1

    log = _open_log(args)
    try:
        async with Session(args, log) as s:
            await s.read_info()
            before = await s.read_settings()
            backup = ROOT / "captures" / f"settings-backup-{datetime.now():%Y%m%d-%H%M%S}.hex"
            backup.write_text(before.hex() + "\n")
            cur = before[SETTINGS_IDX_EQ] & 0x0F if len(before) > SETTINGS_IDX_EQ else -1
            log("INFO", f"Backed up: {backup.name}. Current: {_eq_name(cur) if cur in EQ_VALUES else '?'}")
            if back is None:
                if cur not in EQ_VALUES:
                    log("ERR", f"Current preset unknown (index 10 = {before[SETTINGS_IDX_EQ]:02X}), please pass --back.")
                    return 1
                back = cur

            ok = await _set_ok(s, SETTING_EQ, target)
            await s.wait(1.0)
            after = await s.read_settings()
            changed = settings_diff(before, after, ignore=set())
            log("INFO", f"Changed bytes after setting {_eq_name(target)}: {_fmt_diff(changed)}")
            got = after[SETTINGS_IDX_EQ] if len(after) > SETTINGS_IDX_EQ else None
            match = got is not None and got & 0x0F == target
            log("INFO" if match else "ERR", f"Read back: index {SETTINGS_IDX_EQ} = "
                f"{got:02X}, expected x{target:X} → {'matches' if match else 'DIFFERS'}")
            ok = ok and match

            if not args.keep:
                log("INFO", f"{_eq_name(target)} should be audible now. Waiting {args.hold:.0f} s …")
                await s.wait(args.hold)
                log("INFO", f"Restoring {_eq_name(back)} …")
                ok = await _set_ok(s, SETTING_EQ, back) and ok
                await s.wait(1.0)
                restored = await s.read_settings()
                log("INFO", f"Changed bytes after restoring: {_fmt_diff(settings_diff(after, restored, ignore=set()))}")
                left = settings_diff(before, restored, ignore=set())
                log("INFO" if not left else "WARN", f"Unterschied zum Ausgangszustand: {_fmt_diff(left)}")
                toggled = [i for i, a, b in changed if i not in {j for j, *_ in left}]
                if toggled:
                    log("INFO", f"Candidate(s) for the EQ preset in the settings array: index {toggled}")
            log("INFO" if ok else "ERR", "Test passed (responses OK)." if ok else "Test with errors, see above.")
            return 0 if ok else 1
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
        print(f"\nLog saved: {log.path}")


async def cmd_peq_realtime(args) -> int:
    """Custom EQ listening test via 0x0E03 (DSP realtime only, no NVKEY/flash).
    Restores by re-selecting the current Flycc preset (approved 0F 0A) via a neighbour preset."""
    band = airoha_peq.Band(args.hz, args.gain, args.q)
    try:
        frame = build_peq_realtime([band], args.master)
    except ValueError as e:
        print(f"Invalid: {e}")
        return 1
    print(f"Write test: custom EQ live (0x0E03), 1 band: {band.hz:g} Hz, {band.gain_db:+g} dB, Q {band.q:g}, "
          f"master {args.master:g} dB, rates 44.1k + 48k")
    print(f"  Frame ({len(frame)} bytes): {hexs(frame)}")
    print("  Steps: read + back up settings → send custom EQ → check the response → compare settings → "
          + ("keep the value" if args.keep else f"after {args.hold:.0f} s select the preset again (restore) → compare"))
    print("  Play music, both buds in. Listen for: clearly louder bass? On both sides?")
    ok, why = check_outgoing(frame)
    if not ok:
        print(f"Blocked: {why}. Nothing sent.")
        return 1
    if not args.yes and input("Continue? [y/N] ").strip().lower() not in ("j", "ja", "y", "yes"):
        print("Cancelled, nothing sent.")
        return 1

    log = _open_log(args)
    try:
        async with Session(args, log) as s:
            await s.read_info()
            before = await s.read_settings()
            backup = ROOT / "captures" / f"settings-backup-{datetime.now():%Y%m%d-%H%M%S}.hex"
            backup.write_text(before.hex() + "\n")
            cur = before[SETTINGS_IDX_EQ] & 0x0F if len(before) > SETTINGS_IDX_EQ else -1
            if cur not in EQ_VALUES:
                log("ERR", f"Current preset unknown (index 10 = {before[SETTINGS_IDX_EQ]:02X}), aborting.")
                return 1
            log("INFO", f"Backed up: {backup.name}. Current preset: {_eq_name(cur)}")

            rsp = await s.request(frame, lambda p: p.cmd_id == ID_PEQ_REALTIME and p.rtype == RSP, timeout=4)
            status = rsp.payload[0] if rsp.payload else None
            ok = status == 0
            log("INFO" if ok else "ERR", f"Response to custom EQ: status {status if status is not None else '?'} "
                f"({'OK' if ok else 'refused'}), payload {hexs(rsp.payload)}")
            await s.wait(1.0)
            after = await s.read_settings()
            log("INFO", f"Changed bytes in the settings: {_fmt_diff(settings_diff(before, after, ignore=set()))}")

            if not args.keep:
                log("INFO", f"The custom EQ should be audible now. Waiting {args.hold:.0f} s …")
                await s.wait(args.hold)
                other = (cur + 1) % len(EQ_VALUES)
                log("INFO", f"Restoring: briefly {_eq_name(other)}, then {_eq_name(cur)} again …")
                ok = await _set_ok(s, SETTING_EQ, other) and ok
                await s.wait(1.0)
                ok = await _set_ok(s, SETTING_EQ, cur) and ok
                await s.wait(1.0)
                restored = await s.read_settings()
                left = settings_diff(before, restored, ignore=set())
                log("INFO" if not left else "WARN", f"Unterschied zum Ausgangszustand: {_fmt_diff(left)}")
                log("INFO", "Does it sound like before again? If not: put the buds in the case briefly (the realtime EQ lives only in RAM).")
            log("INFO" if ok else "ERR", "Test passed (responses OK)." if ok else "Test with errors, see above.")
            return 0 if ok else 1
    except asyncio.TimeoutError:
        log("ERR", "No response to 0x0E03.")
        return 1
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
        print(f"\nLog saved: {log.path}")


# PEQ NVKEYs according to PairFree (docs/jbl/PROTOCOL.md §11.2), unchecked for AB1571AM.
# READ only (0x0A00): finds out which keys exist on the buds before any write test is planned.
PEQ_NVKEYS = {
    0xF233: "Audio path (old)",
    0xE401: "Audio path (v3, AB158x/157x)",
    0xF234: "PEQ group base (old)",
    0xE402: "PEQ group base (v3)",
    0xF260: "Coefficient base (old)",
    0xE410: "Coefficient base (v3)",
    **{0xF260 + i: f"Coefficients preset {i} (old, assumed)" for i in range(1, 10)},
    **{0xE410 + i: f"Coefficients preset {i} (v3, assumed)" for i in range(1, 10)},
    0xF260 + 28: "Custom coefficients slot 0 (old)",
    0xE42A: "Coefficients path 1, group 0 (SL EQ)",
    0xE42B: "Coefficients path 1, group 1 (Pure Voice)",
    0xEF20: "Custom peak slot 0",
    # Custom slots 1–5 (Flycc "Customize 1–5", Flycc Android capture 2026-12-05, docs/protocol.md).
    **{0xEF00 + i: f"Custom UI data slot {i + 1}" for i in range(5)},
    **{0xEF10 + i: f"Custom extra slot {i + 1}" for i in range(5)},
    **{0xE42C + i: f"Custom coefficients slot {i + 1}" for i in range(5)},
}


async def cmd_peq_read(args) -> int:
    log = _open_log(args)
    results = {}
    try:
        async with Session(args, log) as s:
            wanted = {int(k, 16) for k in args.keys} if args.keys else None
            w = None
            for key, name in PEQ_NVKEYS.items():
                if wanted is not None and key not in wanted:
                    continue
                try:
                    if args.partner:
                        if w is None:
                            w = SlotWriter(s, log)
                            await w.find_partner()
                        d = await w._relay(request_nvkey(key), ID_NVKEY_READ)
                    else:
                        rsp = await s.request(request_nvkey(key),
                                              lambda p: p.cmd_id == ID_NVKEY_READ and p.rtype == RSP, timeout=3)
                        d = bytes(rsp.payload)
                    results[f"0x{key:04X}"] = {"name": name, "payload": d.hex()}
                    print(f"0x{key:04X} {name:36} {len(d):4} bytes {d[:24].hex(' ')}{' …' if len(d) > 24 else ''}")
                except asyncio.TimeoutError:
                    results[f"0x{key:04X}"] = {"name": name, "payload": None}
                    print(f"0x{key:04X} {name:36} no response")
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
    out = ROOT / "captures" / f"peq-nvkeys-{datetime.now():%Y%m%d-%H%M%S}{'-partner' if args.partner else ''}.json"
    out.write_text(json.dumps(results, indent=2))
    print(f"\nBacked up: {out}\nLog: {log.path}")
    return 0


# -- custom EQ slots -----------------------------------------------------------------------------------------------

class SlotWriter:
    """Writes custom-slot NVKEYs the way Flycc does: partner first (relay), then the agent, 0x0A03 before each."""

    def __init__(self, s: Session, log):
        self.s, self.log = s, log
        self.partner: bytes | None = None

    async def nvkey(self, key: int, relayed: bool = False) -> bytes:
        frame = request_nvkey(key)
        if not relayed:
            rsp = await self.s.request(frame, lambda p: p.cmd_id == ID_NVKEY_READ and p.rtype == RSP, timeout=3)
            d = bytes(rsp.payload)
        else:
            d = await self._relay(frame, ID_NVKEY_READ)
        (n,) = struct.unpack_from("<H", d)
        return d[2:2 + n] if len(d) >= 2 + n and n > 1 else b""

    async def find_partner(self) -> None:
        rsp = await self.s.request(encode(CMD, ID_TARGETS), lambda p: p.cmd_id == ID_TARGETS and p.rtype == RSP)
        self.partner = bytes(rsp.payload[:2]) if len(rsp.payload) >= 2 else None
        self.log("INFO", f"Partner bud: {hexs(self.partner) if self.partner else 'none'}")

    async def _relay(self, inner: bytes, inner_id: int) -> bytes:
        """Inner answer from the partner (arrives as 0x0D01 indication: address + inner response frame)."""
        def pred(p):
            if p.cmd_id != ID_RELAY or p.rtype != IND or len(p.payload) < 8:
                return False
            q = decode_race(bytes(p.payload[2:]))
            return q.cmd_id == inner_id
        rsp = await self.s.request(encode(CMD, ID_RELAY, self.partner + inner), pred, timeout=4)
        return bytes(decode_race(bytes(rsp.payload[2:])).payload)

    async def _local(self, frame: bytes, cmd_id: int) -> bytes:
        rsp = await self.s.request(frame, lambda p: p.cmd_id == cmd_id and p.rtype == RSP, timeout=4)
        return bytes(rsp.payload)

    async def write(self, key: int, data: bytes) -> bool:
        prep = encode(CMD, ID_NVKEY_PREPARE, struct.pack("<H", len(data)))
        write = encode(CMD, ID_NVKEY_WRITE, struct.pack("<H", key) + data)
        ok = True
        if self.partner:
            ok &= await self._relay(prep, ID_NVKEY_PREPARE) == b"\x01"
            ok &= await self._relay(write, ID_NVKEY_WRITE) == b"\x00"
        ok &= await self._local(prep, ID_NVKEY_PREPARE) == b"\x01"
        ok &= await self._local(write, ID_NVKEY_WRITE) == b"\x00"
        self.log("INFO" if ok else "ERR", f"NVKEY 0x{key:04X} written ({len(data)} bytes): {'OK' if ok else 'ERROR'}")
        return ok

    async def apply(self, slot: int, index: int) -> bool:
        key = peq_slots.COEF_BASE + slot
        prep = encode(CMD, ID_NVKEY_PREPARE, struct.pack("<H", 6))
        apply_ = encode(CMD, ID_PEQ_GROUP_APPLY, b"\x00" + struct.pack("<H", key))
        ok = await self._local(prep, ID_NVKEY_PREPARE) == b"\x01"
        if self.partner:
            ok &= await self._relay(apply_, ID_PEQ_GROUP_APPLY) == b"\x00"
        ok &= await self._local(apply_, ID_PEQ_GROUP_APPLY) == b"\x00"
        ok &= await self.select(index)
        return ok

    async def select(self, index: int) -> bool:
        await self._local(encode(CMD, ID_EQ_SELECT, bytes([0, 0, index])), ID_EQ_SELECT)
        cur = await self.current()
        self.log("INFO" if cur == index else "WARN", f"EQ selection {index}, read back {cur}")
        return cur == index

    async def current(self) -> int | None:
        d = await self._local(encode(CMD, ID_EQ_CURRENT, b"\x00\x00"), ID_EQ_CURRENT)
        return d[3] if len(d) >= 4 else None


async def cmd_peq_save(args) -> int:
    """Write test: back up a custom slot, save a test curve there (like Flycc), read back on both buds,
    let the user listen, restore the backup and read back again."""
    slot = args.slot - 1
    ui_key, extra_key, coef_key = peq_slots.keys(slot)
    bands = [airoha_peq.Band(f, args.gain if f == args.hz else 0.0, args.q if f == args.hz else 2.0)
             for f in (32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000)]
    if args.hz not in [b.hz for b in bands]:
        print("--hz must be one of the 10 Flycc frequencies")
        return 1
    new = {ui_key: peq_slots.ui_data(bands), extra_key: peq_slots.extra_data(slot, len(bands)),
           coef_key: peq_slots.coef_data(bands)}
    print(f"Write test custom slot {args.slot}: {args.hz:.0f} Hz {args.gain:+.1f} dB Q {args.q}, rest flat")
    print("  Steps: back up current selection + slot → write (partner, then agent) → activate → "
          "read back on both buds → listen → write the backup back → read back")
    if not args.yes and input("Continue? [y/N] ").strip().lower() not in ("j", "ja", "y", "yes"):
        print("Cancelled, nothing sent.")
        return 1
    log = _open_log(args)
    try:
        async with Session(args, log) as s:
            w = SlotWriter(s, log)
            await w.find_partner()
            groups = await w.nvkey(peq_slots.GROUP_LIST)
            index = peq_slots.group_index(groups, slot)
            fresh = index is None
            if fresh and not args.new:
                log("ERR", f"Slot {args.slot} is free (not in the group list). Pass --new to create it.")
                return 1
            before_index = await w.current()
            backup = {k: await w.nvkey(k) for k in new}
            if fresh:
                # Free slot: nothing to back up; afterwards the slot gets a flat curve (FlyEQ shows that as free).
                if backup[ui_key] or backup[coef_key]:  # the extra key has factory defaults on free slots
                    log("ERR", "Slot is not in the group list but has data. Aborting.")
                    return 1
                flat = [airoha_peq.Band(b.hz, 0.0, 2.0) for b in bands]
                backup = {ui_key: peq_slots.ui_data(flat), extra_key: peq_slots.extra_data(slot, len(flat)),
                          coef_key: peq_slots.coef_data(flat)}
            out = ROOT / "captures" / f"slot{args.slot}-backup-{datetime.now():%Y%m%d-%H%M%S}.json"
            out.write_text(json.dumps({"slot": args.slot, "eqIndex": before_index, "groupList": groups.hex(),
                                       **{f"0x{k:04X}": v.hex() for k, v in backup.items()}}, indent=2))
            log("INFO", f"Backed up: {out.name} (current selection {before_index}, slot's group {index})")
            if any(not v for v in backup.values()):
                log("ERR", "Backup incomplete, aborting.")
                return 1

            async def write_all(data: dict[int, bytes], what: str) -> bool:
                nonlocal index
                ok = True
                for k, v in data.items():
                    ok &= await w.write(k, v)
                if index is None:
                    extended = peq_slots.group_list_with(groups, slot)
                    ok &= await w.write(peq_slots.GROUP_LIST, extended)
                    after = await w.nvkey(peq_slots.GROUP_LIST)
                    partner = await w.nvkey(peq_slots.GROUP_LIST, relayed=True) if w.partner else after
                    index = peq_slots.group_index(after, slot)
                    same = after == extended and partner == extended
                    ok &= same and index is not None
                    log("INFO" if same else "ERR", f"Group list extended: {len(peq_slots.parse_group_list(after))} "
                                                   f"groups, slot {args.slot} = selection {index}")
                    if index is None:
                        return False
                ok &= await w.apply(slot, index)
                for k, v in data.items():
                    agent = await w.nvkey(k)
                    partner = await w.nvkey(k, relayed=True) if w.partner else v
                    same = agent == v and partner == v
                    ok &= same
                    log("INFO" if same else "ERR", f"{what}: 0x{k:04X} Agent {'=' if agent == v else '≠'}, "
                                                   f"Partner {'=' if partner == v else '≠'}")
                return ok

            ok = await write_all(new, "Test")
            log("INFO" if ok else "ERR", f"Test curve active on slot {args.slot}. Listen, {args.hold:.0f} s …")
            await s.wait(args.hold)
            ok2 = await write_all(backup, "Restored")
            if before_index:
                ok2 &= await w.select(before_index)
            if fresh:
                log("INFO", f"Slot {args.slot} stays in the group list with a flat curve (FlyEQ shows it as free).")
            log("INFO" if ok and ok2 else "ERR", "Test passed." if ok and ok2 else "Test with errors, see above.")
            return 0 if ok and ok2 else 1
    except asyncio.TimeoutError:
        log("ERR", "No response.")
        return 1
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
        print(f"\nLog saved: {log.path}")


def _add_conn_args(p) -> None:
    p.add_argument("--address", help="device ID from 'scan' (macOS: UUID)")
    p.add_argument("--timeout", type=float, default=15)
    p.add_argument("--log", help="JSONL log file (default: captures/live-<time>.jsonl)")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="RACE over BLE (CoreBluetooth). Approved commands only.")
    sub = ap.add_subparsers(dest="cmd", required=True)

    s = sub.add_parser("scan", help="find BLE devices with the RACE service")
    s.add_argument("--timeout", type=float, default=8)
    s.add_argument("--all", action="store_true", help="show every BLE device")
    s.add_argument("-v", "--verbose", action="store_true", help="show advertised services/manufacturer data")

    l = sub.add_parser("listen", help="connect, listen, optionally read the status")  # noqa: E741
    _add_conn_args(l)
    l.add_argument("--status", action="store_true",
                   help="send Flycc's read sequence (device info + settings)")
    l.add_argument("--poll", type=float, default=0,
                   help="read the settings again every N seconds (keeps the connection active)")
    l.add_argument("--duration", type=float, default=0, help="stop after N seconds (0 = until Ctrl+C)")

    n = sub.add_parser("set-noise", help="WRITE TEST: set noise control, check, restore")
    _add_conn_args(n)
    n.add_argument("mode", choices=list(NOISE_BY_NAME))
    n.add_argument("--hold", type=float, default=10, help="seconds until restoring (default 10)")
    n.add_argument("--keep", action="store_true", help="do not restore")
    n.add_argument("--yes", action="store_true", help="do not ask")

    e = sub.add_parser("set-eq", help="WRITE TEST: set an EQ preset, report changes, restore")
    _add_conn_args(e)
    e.add_argument("preset", choices=list(EQ_BY_NAME))
    e.add_argument("--back", choices=list(EQ_BY_NAME),
                   help="preset to restore afterwards (default: current preset)")
    e.add_argument("--hold", type=float, default=15, help="seconds until restoring (default 15)")
    e.add_argument("--keep", action="store_true", help="do not restore")
    e.add_argument("--yes", action="store_true", help="do not ask")

    o = sub.add_parser("set-option", help="WRITE TEST: set a further setting, check, restore "
                                          "(approved ones only)")
    _add_conn_args(o)
    o.add_argument("option", choices=list(OPTION_IDS))
    o.add_argument("value", type=int, help="value, e.g. 0/1 or 1–3")
    o.add_argument("--hold", type=float, default=10, help="seconds until restoring (default 10)")
    o.add_argument("--keep", action="store_true", help="do not restore")
    o.add_argument("--yes", action="store_true", help="do not ask")

    c = sub.add_parser("peq-realtime", help="WRITE TEST: custom EQ live (0x0E03), 1 band, restore afterwards")
    _add_conn_args(c)
    c.add_argument("--hz", type=float, default=100, help="frequency in Hz (default 100)")
    c.add_argument("--gain", type=float, default=9, help="gain in dB, -12..12 (default +9)")
    c.add_argument("--q", type=float, default=0.7, help="Q, 0.1..10 (default 0.7)")
    c.add_argument("--master", type=float, default=0, help="master gain in dB, -12..0 (default 0)")
    c.add_argument("--hold", type=float, default=15, help="seconds until restoring (default 15)")
    c.add_argument("--keep", action="store_true", help="do not restore")
    c.add_argument("--yes", action="store_true", help="do not ask")

    r = sub.add_parser("peq-read", help="READ ONLY: query and back up the PEQ NVKEYs (custom EQ groundwork)")
    _add_conn_args(r)
    r.add_argument("--keys", nargs="+", metavar="HEX",
                   help="read only these keys from the list, e.g. E42A E42B")
    r.add_argument("--partner", action="store_true", help="read from the partner bud (via 0x0D01)")

    ps = sub.add_parser("peq-save", help="WRITE TEST: save a test curve to custom slot 1–4, read back, "
                                         "write the backup (or a flat curve) back")
    _add_conn_args(ps)
    ps.add_argument("--slot", type=int, required=True, choices=range(1, peq_slots.SLOTS + 1))
    ps.add_argument("--hz", type=float, default=1000)
    ps.add_argument("--gain", type=float, default=8)
    ps.add_argument("--q", type=float, default=1.4)
    ps.add_argument("--hold", type=float, default=20, help="seconds to listen (default 20)")
    ps.add_argument("--new", action="store_true", help="create a free slot (extend the group list, like Flycc)")
    ps.add_argument("--yes", action="store_true", help="do not ask")

    ci = sub.add_parser("codec-info", help="READ ONLY: audio codec, bit rate and latency (0x0CCF)")
    _add_conn_args(ci)

    sr = sub.add_parser("sdk-read", help="READ ONLY: one Airoha SDK query (build, keys, transparency)")
    _add_conn_args(sr)
    sr.add_argument("what", choices=list(SDK_READS))

    ft = sub.add_parser("fit-test", help="WRITE TEST: ear tip fit test (0x0E13), log the answer")
    _add_conn_args(ft)
    ft.add_argument("--yes", action="store_true", help="do not ask")

    args = ap.parse_args(argv)
    fn = {"scan": cmd_scan, "listen": cmd_listen, "set-noise": cmd_set_noise, "set-eq": cmd_set_eq, "set-option": cmd_set_option,
          "peq-read": cmd_peq_read, "peq-save": cmd_peq_save,
          "peq-realtime": cmd_peq_realtime, "fit-test": cmd_fit_test, "codec-info": cmd_codec_info, "sdk-read": cmd_sdk_read}[args.cmd]
    try:
        return asyncio.run(fn(args))
    except KeyboardInterrupt:
        print("\nStopped.")
        return 0


if __name__ == "__main__":
    sys.exit(main())
