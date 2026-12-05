#!/usr/bin/env python3
"""RACE over BLE from the Mac via CoreBluetooth (bleak). READ-ONLY for now.

Fallback for when Web Bluetooth in Chrome refuses the buds (macOS treats a
paired headset as a classic device). CoreBluetooth is what Flycc and our
later iOS app use, so this tests the same path.

Setup (once):
    python3 -m venv tools/.venv
    tools/.venv/bin/pip install -r tools/requirements.txt

Usage:
    tools/.venv/bin/python tools/race_cli.py scan
    tools/.venv/bin/python tools/race_cli.py listen              # only listen
    tools/.venv/bin/python tools/race_cli.py listen --status     # + Flycc read sequence
    tools/.venv/bin/python tools/race_cli.py listen --status --poll 30 --duration 180

Close Flycc on the iPhone first: the control channel is exclusive.
Safety: every outgoing frame passes check_outgoing(), a mirror of
web/src/race/guard.ts. Only read requests are allowed.
"""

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
# (docs/protocol.md "Freigegebene Schreib-Befehle"). Structure-checked by check_peq_realtime.
PEQ_REALTIME_APPROVED = True
PEQ_RATE_IDS = {airoha_peq.RATE_IDS[fs] for fs in airoha_peq.DEFAULT_RATES}  # 44.1k, 48k

SUB_INFO, SUB_SETTINGS, SUB_STATUS, SUB_CHALLENGE, SUB_SET = 0x09, 0x0A, 0x0D, 0x0E, 0x0F

# Read only: Airoha SDK RACE_GET_MMI_COMMON_CONFIG (AB1568 branch). Modules: 0 touch, 1 auto power off,
# 2 in-ear/auto pause, 12 share mode. The SET counterpart 0x2C82 stays blocked.
ID_MMI_CONFIG_GET = 0x2C83
MMI_READ_MODULES = {0, 1, 2, 12}

ON_OFF = {0: "aus", 1: "an"}
# Flycc Android capture 2026-12-05: percent as one byte (75 = default, "Reset"). Only the range Flycc was seen using.
PRESS_SENSITIVITY = {v: f"{v} %" for v in range(50, 101)}
# Low nibble press speed (0 faster, 1 medium, 2 slower), high nibble long press (0 shorter, 1 medium, 2 longer).
_SPEED, _LONG = ("schneller", "mittel", "langsamer"), ("kürzer", "mittel", "länger")
PRESS_TIMING = {(lp << 4) | sp: f"Tempo {_SPEED[sp]}, lang {_LONG[lp]}" for sp in range(3) for lp in range(3)}
SETTINGS = {
    0x01: ("Ohrerkennung", ON_OFF),
    0x08: ("ANC-Filter", {1: "Traffic", 2: "Indoor", 3: "Meditation"}),
    0x09: ("Noise Control", {1: "Aus", 2: "ANC", 3: "Transparenz", 4: "Adaptiv"}),
    0x0A: ("EQ-Preset", {0: "SL EQ", 1: "Pure Voice", 2: "Electric Sound", 3: "HiFi", 4: "Ultra Bass"}),
    0x0B: ("Gaming-Modus", ON_OFF),
    0x10: ("Windgeräusch-Reduktion", ON_OFF),
    0x14: ("Head Tracking", {1: "aus", 2: "getrackt", 3: "fix"}),
    0x21: ("Conversation Awareness", {1: "an", 2: "aus (unbestätigt)"}),
    0x11: ("Tastenempfindlichkeit links", PRESS_SENSITIVITY),
    0x12: ("Tastenempfindlichkeit rechts", PRESS_SENSITIVITY),
    0x13: ("Druck-Timing", PRESS_TIMING),
    0x16: ("Windgeräusch-Empfindlichkeit", {0: "niedrig", 1: "mittel", 2: "hoch"}),
    0x1A: ("Anruf beenden", {0: "Klick", 1: "Doppelklick"}),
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
                     0x01: {0: "aus", 1: "an"}, 0x08: {1: "Traffic", 2: "Indoor", 3: "Meditation"},
                     0x0B: {0: "aus", 1: "an"}, 0x10: {0: "aus", 1: "an"},
                     0x14: {1: "aus", 2: "getrackt", 3: "fix"}, 0x21: {1: "an", 2: "aus (unbestätigt)"},
                     # approved 2026-12-05 for the CLI test (Flycc Android capture, docs/protocol.md)
                     0x11: PRESS_SENSITIVITY, 0x12: PRESS_SENSITIVITY, 0x13: PRESS_TIMING,
                     0x16: {0: "niedrig", 1: "mittel", 2: "hoch"}, 0x1A: {0: "Klick", 1: "Doppelklick"}}


def build_set(setting: int, value: int) -> bytes:
    """0x2100 / 0F <setting> 00 00 <value>, exactly as Flycc on iOS sends it."""
    if setting not in APPROVED_SETTINGS or value not in APPROVED_SETTINGS[setting]:
        raise ValueError(f"nicht freigegeben: Setting 0x{setting:02X} = {value}")
    return encode(CMD, ID_VENDOR, bytes([SUB_SET, setting, 0x00, 0x00, value]))


def build_set_noise(value: int) -> bytes:
    if value not in NOISE_VALUES:
        raise ValueError(f"ungültiger Noise-Control-Wert {value}")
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
        return f"{len(blocks)} Blöcke"
    rates = [r for r, _ in blocks]
    if len(set(rates)) != len(rates) or not set(rates) <= PEQ_RATE_IDS:
        return f"Raten {rates}"
    for _, shorts in blocks:
        n = shorts[0] if shorts else 0
        if not 1 <= n <= airoha_peq.MAX_BANDS or len(shorts) != 3 + 10 * n:
            return f"Bandzahl {n} / {len(shorts)} Shorts"
    return None


def build_peq_realtime(bands, master_db: float = 0.0) -> bytes:
    return encode(CMD, ID_PEQ_REALTIME, airoha_peq.realtime_payload(bands, master_db))


def check_outgoing(frame: bytes) -> tuple[bool, str]:
    """Allowlist of frames that may be sent. Mirror of RaceKit/Sources/RaceKit/OutgoingGuard.swift."""
    if not looks_like_race(frame):
        return False, f"kein RACE-Frame: {hexs(frame)}"
    length = struct.unpack_from("<H", frame, 2)[0]
    if len(frame) != 4 + length:
        return False, "Längenfeld passt nicht"
    p = decode_race(frame)
    if p.rtype != CMD:
        return False, "nur CMD (0x5A) erlaubt"
    if p.cmd_id == ID_TARGETS and not p.payload:
        return True, "Ziele lesen"
    if p.cmd_id == ID_NVKEY_READ and len(p.payload) == 4:
        return True, "NVKEY lesen"
    if p.cmd_id == ID_MMI_CONFIG_GET and len(p.payload) == 2 \
            and struct.unpack_from("<H", bytes(p.payload))[0] in MMI_READ_MODULES:
        return True, "MMI-Konfiguration lesen"
    if p.cmd_id == ID_PEQ_REALTIME:
        if not PEQ_REALTIME_APPROVED:
            return False, "Custom EQ (0x0E03) noch nicht freigegeben"
        why = check_peq_realtime(bytes(p.payload))
        return (True, "Custom EQ live (freigegeben)") if why is None else (False, f"Custom EQ ungültig: {why}")
    if p.cmd_id in (ID_NVKEY_WRITE, ID_NVKEY_PREPARE, ID_RELAY, ID_PEQ_GROUP_APPLY, ID_EQ_SELECT, ID_EQ_CURRENT):
        why = check_slot_frame(p.cmd_id, bytes(p.payload))
        return (True, f"Custom-Platz: 0x{p.cmd_id:04X} (freigegeben)") if why is None else (False, f"Custom-Platz: {why}")
    if p.cmd_id == ID_VENDOR and p.payload:
        if p.payload[0] == SUB_SETTINGS and len(p.payload) == 1:
            return True, "Einstellungen lesen"
        if p.payload[0] == SUB_INFO and len(p.payload) == 7:
            return True, "Geräteinfo lesen"
        # WRITE: only approved settings/values, byte layout exactly as Flycc.
        d = p.payload
        if len(d) == 5 and d[0] == SUB_SET and d[2:4] == b"\x00\x00" \
                and d[1] in APPROVED_SETTINGS and d[4] in APPROVED_SETTINGS[d[1]]:
            return True, f"{setting_label(d[1])} setzen (freigegeben)"
    return False, f"nicht freigegeben: {hexs(frame)}"


SLOT_UI_KEYS = {peq_slots.UI_BASE + i: i for i in range(peq_slots.SLOTS)}
SLOT_EXTRA_KEYS = {peq_slots.EXTRA_BASE + i: i for i in range(peq_slots.SLOTS)}
SLOT_COEF_KEYS = {peq_slots.COEF_BASE + i: i for i in range(peq_slots.SLOTS)}
GROUP_KEYS = {0xE410 + i for i in range(5)} | {0xE42A, 0xE42B} | set(SLOT_COEF_KEYS)


def check_slot_frame(cmd_id: int, d: bytes, relayed: bool = False) -> str | None:
    """None if this frame is one of the custom-slot frames Flycc sends, with exactly that structure."""
    if not PEQ_SLOTS_APPROVED:
        return "nicht freigegeben"
    if cmd_id == ID_NVKEY_PREPARE:
        return None if len(d) == 2 and 0 < struct.unpack("<H", d)[0] <= 1024 else "Länge ungültig"
    if cmd_id == ID_EQ_CURRENT:
        return None if d == b"\x00\x00" else "ungültig"
    if cmd_id == ID_EQ_SELECT:
        return None if not relayed and len(d) == 3 and d[:2] == b"\x00\x00" and 1 <= d[2] <= 9 else "ungültig"
    if cmd_id == ID_PEQ_GROUP_APPLY:
        return None if len(d) == 3 and d[0] == 0 and struct.unpack_from("<H", d, 1)[0] in SLOT_COEF_KEYS else "ungültig"
    if cmd_id == ID_RELAY:
        if relayed or len(d) < 8:
            return "Relay ungültig"
        inner = d[2:]
        if not looks_like_race(inner) or struct.unpack_from("<H", inner, 2)[0] != len(inner) - 4:
            return "Relay: kein vollständiger RACE-Frame"
        q = decode_race(inner)
        if q.rtype != CMD:
            return "Relay: nur CMD"
        if q.cmd_id == ID_NVKEY_READ and len(q.payload) == 4:
            return None
        if q.cmd_id in (ID_NVKEY_WRITE, ID_NVKEY_PREPARE, ID_PEQ_GROUP_APPLY):
            return check_slot_frame(q.cmd_id, bytes(q.payload), relayed=True)
        return "Relay: Befehl nicht erlaubt"
    if cmd_id == ID_NVKEY_WRITE:
        if len(d) < 3:
            return "zu kurz"
        key, data = struct.unpack_from("<H", d)[0], d[2:]
        if key in SLOT_UI_KEYS:
            bands = peq_slots.decode_ui(data)
            if bands is None or not bands or peq_slots.ui_data(bands) != data:
                return "UI-Daten ungültig"
            try:
                airoha_peq.validate(bands)
            except ValueError as e:
                return f"Bänder ungültig: {e}"
            return None
        if key in SLOT_EXTRA_KEYS:
            ok = any(data == peq_slots.extra_data(SLOT_EXTRA_KEYS[key], n) for n in range(1, airoha_peq.MAX_BANDS + 1))
            return None if ok else "Extra-Daten ungültig"
        if key in SLOT_COEF_KEYS:
            why = check_peq_realtime(b"\x00" + data)
            return None if why is None else f"Koeffizienten ungültig: {why}"
        if key == peq_slots.GROUP_LIST:
            try:
                groups = peq_slots.parse_group_list(data)
            except (ValueError, struct.error):
                return "Gruppenliste ungültig"
            if not 5 <= len(groups) <= 9 or any(k not in GROUP_KEYS for g in groups for _, k in g):
                return "Gruppenliste: unerwartete Schlüssel"
            return None
        return f"NVKEY 0x{key:04X} nicht erlaubt"
    return "unbekannt"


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
                ch = lambda c: " (lädt)" if c else ""  # noqa: E731
                return (f"Akku: L {bat['left']} %{ch(bat['leftCharging'])}, "
                        f"R {bat['right']} %{ch(bat['rightCharging'])}, Case {bat['case']} %{ch(bat['caseCharging'])}, "
                        f"Deckel {'offen' if bat['lidOpen'] else 'zu'}"), bat
            if ev == 0x08 and len(d) >= 3:
                return f"Status: {setting_label(0x09, d[2])}", None
            if ev == 0x07 and len(d) >= 3:
                return f"Status: {setting_label(0x0B, d[2])}", None
            return f"Status-Event 0x{ev & 0xFF:02X}", None
        if sub == SUB_SET:
            if is_cmd and len(d) >= 5:
                return f"Setzen: {setting_label(d[1], d[4])}", None
            ok = len(d) >= 3 and d[2] == 0x01
            return f"Setzen {setting_label(d[1])}: {'OK' if ok else 'Status ' + hexs(d[2:])}", None
        if sub == SUB_SETTINGS:
            if is_cmd:
                return "Einstellungen lesen", None
            parts = [f"{len(d) - 1} Byte"]
            if len(d) > 10:
                parts += [setting_label(0x09, d[9]), setting_label(0x08, d[8])]
                if d[10] & 0x0F < 5:
                    parts.append(setting_label(0x0A, d[10] & 0x0F))
                else:
                    parts.append(f"EQ Custom {(d[10] & 0x0F) - 4}")
            return "Einstellungen: " + ", ".join(parts), None
        if sub == SUB_INFO:
            return ("Geräteinfo abfragen" if is_cmd else "Geräteinfo"), None
        if sub == SUB_CHALLENGE:
            return ("Challenge" if is_cmd else "Challenge-Antwort"), None
        return f"Flycc-Sub 0x{sub:02X}", None
    if p.cmd_id == ID_NVKEY_READ:
        if is_cmd and len(d) >= 2:
            return f"NVKEY 0x{struct.unpack_from('<H', d)[0]:04X} lesen", None
        val = bytes(d[2:])
        text = val.decode("ascii") if val and all(0x20 <= c < 0x7F for c in val) else None
        return f"NVKEY-Wert ({len(val)} Byte)" + (f': "{text}"' if text else ""), None
    if p.cmd_id == ID_PEQ_REALTIME:
        if is_cmd:
            try:
                blocks = airoha_peq.parse_realtime_payload(bytes(d))
                return f"Custom EQ live: {blocks[0][1][0] if blocks else 0} Band/Bänder, Raten {[r for r, _ in blocks]}", None
            except ValueError:
                return "Custom EQ live (ungültig)", None
        return f"Custom-EQ-Antwort, Status {d[0]:02X}" if d else "Custom-EQ-Antwort", None
    if p.cmd_id == ID_TARGETS:
        return f"Ziele {TYPE_NAMES.get(p.rtype, '?')}", None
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
    print("Bereits verbundene Geräte mit RACE-Service:")
    for d in connected:
        print(f"  RACE  {d.address}  {d.name or '(ohne Namen)'}")
    if not connected:
        print("  keine")

    print(f"\nSuche {args.timeout:.0f} s nach werbenden BLE-Geräten …", flush=True)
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
                print(f"{'':>9}Hersteller 0x{cid:04X}: {data.hex(' ')}")
    if not rows:
        print("  keine" + ("" if args.all else " (--all zeigt alle Geräte)"))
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
                log("INFO", f"{len(connected)} verbundene RACE-Geräte, nehme das erste (sonst --address).")
        if device is not None:
            log("INFO", "Gerät ist bereits mit dem System verbunden (Audio), nutze diese Verbindung.")
        elif args.address:
            device = await BleakScanner.find_device_by_address(args.address, timeout=args.timeout)
        else:
            log("INFO", f"Suche werbendes Gerät mit RACE-Service ({args.timeout:.0f} s) …")
            device = await BleakScanner.find_device_by_filter(
                lambda d, adv: RACE_SERVICE_UUID in _uuids(adv), timeout=args.timeout)
        if device is None:
            raise RuntimeError("Kein Gerät gefunden. Flycc beendet? Buds aus dem Case genommen?")
        log("INFO", f"Gefunden: {device.name or '(ohne Namen)'} {device.address}. Verbinde …")

        self.client = BleakClient(device, disconnected_callback=self._on_disconnect, timeout=args.timeout)
        await self.client.connect()
        svc = self.client.services.get_service(RACE_SERVICE_UUID)
        if svc is None:
            raise RuntimeError("RACE-Service nicht gefunden.")
        for ch in svc.characteristics:
            log("INFO", f"Characteristic {ch.uuid} [{', '.join(ch.properties)}] handle {ch.handle}")
        self.rx = next((c for c in svc.characteristics if {"notify", "indicate"} & set(c.properties)), None)
        self.tx = next((c for c in svc.characteristics
                        if {"write-without-response", "write"} & set(c.properties)), None)
        if self.rx is None or self.tx is None:
            raise RuntimeError("RX- oder TX-Characteristic fehlt.")
        log("INFO", f"RX = {self.rx.uuid}, TX = {self.tx.uuid}, MTU {self.client.mtu_size}")
        await self.client.start_notify(self.rx, self._on_notify)
        log("INFO", "Notifications aktiv.")
        return self

    async def __aexit__(self, *exc):
        if self.client and self.client.is_connected:
            try:
                await self.client.stop_notify(self.rx)
            finally:
                await self.client.disconnect()

    def _on_disconnect(self, _client) -> None:
        self.log("INFO", "Verbindung getrennt.")
        self.disconnected.set()
        for _, fut in self.waiters:
            if not fut.done():
                fut.set_exception(RuntimeError("Verbindung getrennt"))

    def _on_notify(self, _char, data: bytearray) -> None:
        for kind, obj in self.stream.feed(bytes(data)):
            if kind != "race":
                self.log("RX", "Unvollständiger Frame" if kind == "incomplete" else "Kein RACE-Frame", obj)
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
            raise RuntimeError(f"Blockiert: {reason}")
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
            log("INFO", "Höre zu … (Strg+C zum Beenden)")
            if args.status:
                await s.read_info()
                await s.read_settings()
            loop = asyncio.get_running_loop()
            end = loop.time() + args.duration if args.duration else None
            next_poll = loop.time() + args.poll if args.poll else None
            while not s.disconnected.is_set():
                now = loop.time()
                if end and now >= end:
                    log("INFO", f"{args.duration:.0f} s vorbei, beende.")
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
        print(f"\nLog gespeichert: {log.path}")
    return 0


def _noise_name(v: int) -> str:
    return setting_label(SETTING_NOISE, v).split(" = ")[-1]


async def _set_ok(s: Session, setting: int, value: int) -> bool:
    rsp = await s.request(build_set(setting, value), lambda p: p.cmd_id == ID_VENDOR and p.rtype == RSP
                          and p.payload[:2] == bytes([SUB_SET, setting]))
    ok = bytes(rsp.payload[2:5]) == b"\x01\x00\x00"
    extra = f", Zusatz {hexs(rsp.payload[5:])}" if len(rsp.payload) > 5 else ""
    s.log("INFO" if ok else "ERR", f"Antwort auf Setzen: {'OK' if ok else 'unerwartet ' + hexs(rsp.payload)}{extra}")
    return ok


def _fmt_diff(diff) -> str:
    return ", ".join(f"[{i}] {a:02X}→{b:02X}" for i, a, b in diff) or "keine"


async def _set_and_verify(s: Session, value: int, before: bytes) -> tuple[bool, bytes]:
    log = s.log
    rsp = await s.request(build_set_noise(value), lambda p: p.cmd_id == ID_VENDOR and p.rtype == RSP
                          and p.payload[:2] == bytes([SUB_SET, SETTING_NOISE]))
    ok = bytes(rsp.payload[2:5]) == b"\x01\x00\x00"
    log("INFO" if ok else "ERR", f"Antwort auf Setzen: {'OK' if ok else 'unerwartet ' + hexs(rsp.payload)}")
    await s.wait(1.0)
    after = await s.read_settings()
    diff = settings_diff(before, after)
    got = after[SETTINGS_IDX_NOISE] if len(after) > SETTINGS_IDX_NOISE else None
    match = got == value
    log("INFO" if match else "ERR",
        f"Zurückgelesen: Index {SETTINGS_IDX_NOISE} = {got} ({_noise_name(got) if got else '?'}), "
        f"erwartet {value} ({_noise_name(value)}) → {'stimmt' if match else 'WEICHT AB'}")
    other = [d for d in diff if d[0] != SETTINGS_IDX_NOISE]
    if other:
        log("WARN", "Weitere geänderte Bytes in den Einstellungen: "
            + ", ".join(f"[{i}] {a:02X}→{b:02X}" for i, a, b in other))
    else:
        log("INFO", "Sonst keine Änderungen in den Einstellungen.")
    return ok and match, after


async def cmd_set_noise(args) -> int:
    target = NOISE_BY_NAME[args.mode]
    print(f"Schreib-Test: Noise Control → {_noise_name(target)}")
    print(f"  Frame: {hexs(build_set_noise(target))}")
    print(f"  Ablauf: Einstellungen lesen + sichern → setzen → zurücklesen → "
          + (f"nach {args.hold:.0f} s auf Ausgangswert zurückstellen" if not args.keep else "Wert behalten"))
    if not args.yes and input("Fortfahren? [j/N] ").strip().lower() not in ("j", "ja", "y", "yes"):
        print("Abgebrochen, nichts gesendet.")
        return 1

    log = _open_log(args)
    try:
        async with Session(args, log) as s:
            await s.read_info()
            before = await s.read_settings()
            backup = ROOT / "captures" / f"settings-backup-{datetime.now():%Y%m%d-%H%M%S}.hex"
            backup.write_text(before.hex() + "\n")
            original = before[SETTINGS_IDX_NOISE]
            log("INFO", f"Gesichert: {backup.name}. Aktuell: {_noise_name(original)} ({original})")
            if original not in NOISE_VALUES:
                log("ERR", f"Unerwarteter Ausgangswert {original}, breche ab.")
                return 1
            if original == target:
                log("INFO", "Ist bereits gesetzt, setze trotzdem (Test).")

            ok, after = await _set_and_verify(s, target, before)
            if not args.keep and original != target:
                log("INFO", f"Jetzt sollte {_noise_name(target)} hörbar sein. Warte {args.hold:.0f} s …")
                await s.wait(args.hold)
                log("INFO", f"Stelle zurück auf {_noise_name(original)} …")
                ok2, _ = await _set_and_verify(s, original, after)
                ok = ok and ok2
            log("INFO" if ok else "ERR", "Test erfolgreich." if ok else "Test mit Abweichungen, siehe oben.")
            return 0 if ok else 1
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
        print(f"\nLog gespeichert: {log.path}")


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
        print(f"Abgelehnt: {e}. Erst nach Freigabe in APPROVED_SETTINGS eintragen.")
        return 1
    print(f"Schreib-Test: {name} → {setting_label(sid, target)}")
    print(f"  Frame: {hexs(frame)}")
    print("  Ablauf: Einstellungen lesen + sichern → setzen → zurücklesen (alle geänderten Bytes) → "
          + (f"nach {args.hold:.0f} s zurückstellen" if not args.keep else "Wert behalten"))
    if not args.yes and input("Fortfahren? [j/N] ").strip().lower() not in ("j", "ja", "y", "yes"):
        print("Abgebrochen, nichts gesendet.")
        return 1

    log = _open_log(args)
    try:
        async with Session(args, log) as s:
            await s.read_info()
            before = await s.read_settings()
            backup = ROOT / "captures" / f"settings-backup-{datetime.now():%Y%m%d-%H%M%S}.hex"
            backup.write_text(before.hex() + "\n")
            original = before[sid] if len(before) > sid else None
            log("INFO", f"Gesichert: {backup.name}. Index {sid} (Hypothese) = {original}")
            if original not in values:
                log("ERR", f"Unerwarteter Ausgangswert {original} an Index {sid}, breche ab.")
                return 1

            async def step(value: int, ref: bytes) -> tuple[bool, bytes]:
                ok = await _set_ok(s, sid, value)
                await s.wait(1.0)
                after = await s.read_settings()
                diff = settings_diff(ref, after)
                log("INFO", f"Geänderte Bytes: {_fmt_diff(diff)}")
                got = after[sid] if len(after) > sid else None
                match = got == value
                log("INFO" if match else "WARN",
                    f"Index {sid} = {got}, erwartet {value} → {'Hypothese bestätigt' if match else 'WEICHT AB'}")
                return ok and match, after

            ok, after = await step(target, before)
            if not args.keep and original != target:
                log("INFO", f"Warte {args.hold:.0f} s …")
                await s.wait(args.hold)
                log("INFO", f"Stelle zurück auf {setting_label(sid, original)} …")
                ok2, after2 = await step(original, after)
                rest = settings_diff(before, after2)
                log("INFO" if not rest else "WARN", f"Gegenüber dem Backup: {_fmt_diff(rest)}")
                ok = ok and ok2 and not rest
            log("INFO" if ok else "ERR", "Test erfolgreich." if ok else "Test mit Abweichungen, siehe oben.")
            return 0 if ok else 1
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
        print(f"\nLog gespeichert: {log.path}")


def _eq_name(v: int) -> str:
    return setting_label(SETTING_EQ, v).split(" = ")[-1]


async def cmd_set_eq(args) -> int:
    """EQ preset write test. The preset's position in the settings array is not
    known yet, so the restore target comes from --back, and every changed byte
    (index 10 included) is reported to locate it."""
    target = EQ_BY_NAME[args.preset]
    back = EQ_BY_NAME[args.back] if args.back else None  # default: current preset, read from index 10
    print(f"Schreib-Test: EQ-Preset → {_eq_name(target)}")
    print(f"  Frame: {hexs(build_set(SETTING_EQ, target))}")
    print("  Ablauf: Einstellungen lesen + sichern → setzen → zurücklesen (alle Änderungen melden) → "
          + ("Wert behalten" if args.keep else f"nach {args.hold:.0f} s auf "
             + (_eq_name(back) if back is not None else "das aktuelle Preset") + " zurückstellen"))
    print("  Tipp: Musik laufen lassen, um den Unterschied zu hören.")
    if not args.yes and input("Fortfahren? [j/N] ").strip().lower() not in ("j", "ja", "y", "yes"):
        print("Abgebrochen, nichts gesendet.")
        return 1

    log = _open_log(args)
    try:
        async with Session(args, log) as s:
            await s.read_info()
            before = await s.read_settings()
            backup = ROOT / "captures" / f"settings-backup-{datetime.now():%Y%m%d-%H%M%S}.hex"
            backup.write_text(before.hex() + "\n")
            cur = before[SETTINGS_IDX_EQ] & 0x0F if len(before) > SETTINGS_IDX_EQ else -1
            log("INFO", f"Gesichert: {backup.name}. Aktuell: {_eq_name(cur) if cur in EQ_VALUES else '?'}")
            if back is None:
                if cur not in EQ_VALUES:
                    log("ERR", f"Aktuelles Preset unbekannt (Index 10 = {before[SETTINGS_IDX_EQ]:02X}), bitte --back angeben.")
                    return 1
                back = cur

            ok = await _set_ok(s, SETTING_EQ, target)
            await s.wait(1.0)
            after = await s.read_settings()
            changed = settings_diff(before, after, ignore=set())
            log("INFO", f"Geänderte Bytes nach Setzen auf {_eq_name(target)}: {_fmt_diff(changed)}")
            got = after[SETTINGS_IDX_EQ] if len(after) > SETTINGS_IDX_EQ else None
            match = got is not None and got & 0x0F == target
            log("INFO" if match else "ERR", f"Zurückgelesen: Index {SETTINGS_IDX_EQ} = "
                f"{got:02X}, erwartet x{target:X} → {'stimmt' if match else 'WEICHT AB'}")
            ok = ok and match

            if not args.keep:
                log("INFO", f"Jetzt sollte {_eq_name(target)} hörbar sein. Warte {args.hold:.0f} s …")
                await s.wait(args.hold)
                log("INFO", f"Stelle zurück auf {_eq_name(back)} …")
                ok = await _set_ok(s, SETTING_EQ, back) and ok
                await s.wait(1.0)
                restored = await s.read_settings()
                log("INFO", f"Geänderte Bytes nach Zurückstellen: {_fmt_diff(settings_diff(after, restored, ignore=set()))}")
                left = settings_diff(before, restored, ignore=set())
                log("INFO" if not left else "WARN", f"Unterschied zum Ausgangszustand: {_fmt_diff(left)}")
                toggled = [i for i, a, b in changed if i not in {j for j, *_ in left}]
                if toggled:
                    log("INFO", f"Kandidat(en) für das EQ-Preset im Settings-Array: Index {toggled}")
            log("INFO" if ok else "ERR", "Test erfolgreich (Antworten OK)." if ok else "Test mit Fehlern, siehe oben.")
            return 0 if ok else 1
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
        print(f"\nLog gespeichert: {log.path}")


async def cmd_peq_realtime(args) -> int:
    """Custom EQ listening test via 0x0E03 (DSP realtime only, no NVKEY/flash).
    Restores by re-selecting the current Flycc preset (approved 0F 0A) via a neighbour preset."""
    band = airoha_peq.Band(args.hz, args.gain, args.q)
    try:
        frame = build_peq_realtime([band], args.master)
    except ValueError as e:
        print(f"Ungültig: {e}")
        return 1
    print(f"Schreib-Test: Custom EQ live (0x0E03), 1 Band: {band.hz:g} Hz, {band.gain_db:+g} dB, Q {band.q:g}, "
          f"Master {args.master:g} dB, Raten 44,1k + 48k")
    print(f"  Frame ({len(frame)} Byte): {hexs(frame)}")
    print("  Ablauf: Einstellungen lesen + sichern → Custom EQ senden → Antwort prüfen → Einstellungen vergleichen → "
          + ("Wert behalten" if args.keep else f"nach {args.hold:.0f} s Preset neu wählen (Rückstellung) → vergleichen"))
    print("  Musik laufen lassen, beide Buds im Ohr. Achte auf: Bass deutlich lauter? Auf beiden Seiten?")
    ok, why = check_outgoing(frame)
    if not ok:
        print(f"Blockiert: {why}. Nichts gesendet.")
        return 1
    if not args.yes and input("Fortfahren? [j/N] ").strip().lower() not in ("j", "ja", "y", "yes"):
        print("Abgebrochen, nichts gesendet.")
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
                log("ERR", f"Aktuelles Preset unbekannt (Index 10 = {before[SETTINGS_IDX_EQ]:02X}), breche ab.")
                return 1
            log("INFO", f"Gesichert: {backup.name}. Aktuelles Preset: {_eq_name(cur)}")

            rsp = await s.request(frame, lambda p: p.cmd_id == ID_PEQ_REALTIME and p.rtype == RSP, timeout=4)
            status = rsp.payload[0] if rsp.payload else None
            ok = status == 0
            log("INFO" if ok else "ERR", f"Antwort auf Custom EQ: Status {status if status is not None else '?'} "
                f"({'OK' if ok else 'abgelehnt'}), Payload {hexs(rsp.payload)}")
            await s.wait(1.0)
            after = await s.read_settings()
            log("INFO", f"Geänderte Bytes in den Einstellungen: {_fmt_diff(settings_diff(before, after, ignore=set()))}")

            if not args.keep:
                log("INFO", f"Jetzt sollte der Custom EQ hörbar sein. Warte {args.hold:.0f} s …")
                await s.wait(args.hold)
                other = (cur + 1) % len(EQ_VALUES)
                log("INFO", f"Rückstellung: kurz {_eq_name(other)}, dann wieder {_eq_name(cur)} …")
                ok = await _set_ok(s, SETTING_EQ, other) and ok
                await s.wait(1.0)
                ok = await _set_ok(s, SETTING_EQ, cur) and ok
                await s.wait(1.0)
                restored = await s.read_settings()
                left = settings_diff(before, restored, ignore=set())
                log("INFO" if not left else "WARN", f"Unterschied zum Ausgangszustand: {_fmt_diff(left)}")
                log("INFO", "Klingt es wieder wie vorher? Falls nicht: Buds kurz ins Case legen (Echtzeit-EQ liegt nur im RAM).")
            log("INFO" if ok else "ERR", "Test erfolgreich (Antworten OK)." if ok else "Test mit Fehlern, siehe oben.")
            return 0 if ok else 1
    except asyncio.TimeoutError:
        log("ERR", "Keine Antwort auf 0x0E03.")
        return 1
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
        print(f"\nLog gespeichert: {log.path}")


# PEQ-NVKEYs laut PairFree (docs/jbl/PROTOCOL.md §11.2), ungeprüft für AB1571AM.
# Nur LESEN (0x0A00): klärt, welche Schlüssel es auf den Buds gibt, bevor irgendein Schreib-Test geplant wird.
PEQ_NVKEYS = {
    0xF233: "Audio-Pfad (alt)",
    0xE401: "Audio-Pfad (v3, AB158x/157x)",
    0xF234: "PEQ-Gruppen-Basis (alt)",
    0xE402: "PEQ-Gruppen-Basis (v3)",
    0xF260: "Koeffizienten-Basis (alt)",
    0xE410: "Koeffizienten-Basis (v3)",
    **{0xF260 + i: f"Koeffizienten Preset {i} (alt, vermutet)" for i in range(1, 10)},
    **{0xE410 + i: f"Koeffizienten Preset {i} (v3, vermutet)" for i in range(1, 10)},
    0xF260 + 28: "Custom-Koeffizienten Slot 0 (alt)",
    0xE42A: "Koeffizienten Pfad 1, Gruppe 0 (SL EQ)",
    0xE42B: "Koeffizienten Pfad 1, Gruppe 1 (Pure Voice)",
    0xEF20: "Custom-Peak Slot 0",
    # Custom-Plätze 1–5 (Flycc „Customize 1–5“, Mitschnitt Flycc Android 2026-12-05, docs/protocol.md).
    **{0xEF00 + i: f"Custom-UI-Daten Platz {i + 1}" for i in range(5)},
    **{0xEF10 + i: f"Custom-Extra Platz {i + 1}" for i in range(5)},
    **{0xE42C + i: f"Custom-Koeffizienten Platz {i + 1}" for i in range(5)},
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
                    print(f"0x{key:04X} {name:36} {len(d):4} Byte  {d[:24].hex(' ')}{' …' if len(d) > 24 else ''}")
                except asyncio.TimeoutError:
                    results[f"0x{key:04X}"] = {"name": name, "payload": None}
                    print(f"0x{key:04X} {name:36} keine Antwort")
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
    out = ROOT / "captures" / f"peq-nvkeys-{datetime.now():%Y%m%d-%H%M%S}{'-partner' if args.partner else ''}.json"
    out.write_text(json.dumps(results, indent=2))
    print(f"\nGesichert: {out}\nLog: {log.path}")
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
        self.log("INFO", f"Partner-Bud: {hexs(self.partner) if self.partner else 'keiner'}")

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
        self.log("INFO" if ok else "ERR", f"NVKEY 0x{key:04X} geschrieben ({len(data)} Byte): {'OK' if ok else 'FEHLER'}")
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
        self.log("INFO" if cur == index else "WARN", f"EQ-Auswahl {index}, zurückgelesen {cur}")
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
        print("--hz muss eine der 10 Flycc-Frequenzen sein")
        return 1
    new = {ui_key: peq_slots.ui_data(bands), extra_key: peq_slots.extra_data(slot, len(bands)),
           coef_key: peq_slots.coef_data(bands)}
    print(f"Schreib-Test Custom-Platz {args.slot}: {args.hz:.0f} Hz {args.gain:+.1f} dB Q {args.q}, Rest flach")
    print("  Ablauf: aktuelle Auswahl + Platz sichern → schreiben (Partner, dann Agent) → aktivieren → "
          "auf beiden Buds zurücklesen → hören → Sicherung zurückschreiben → zurücklesen")
    if not args.yes and input("Fortfahren? [j/N] ").strip().lower() not in ("j", "ja", "y", "yes"):
        print("Abgebrochen, nichts gesendet.")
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
                log("ERR", f"Platz {args.slot} ist frei (nicht in der Gruppenliste). Zum Anlegen --new angeben.")
                return 1
            before_index = await w.current()
            backup = {k: await w.nvkey(k) for k in new}
            if fresh:
                # Free slot: nothing to back up; afterwards the slot gets a flat curve (FlyEQ shows that as free).
                if backup[ui_key] or backup[coef_key]:  # the extra key has factory defaults on free slots
                    log("ERR", "Platz steht nicht in der Gruppenliste, hat aber Daten. Breche ab.")
                    return 1
                flat = [airoha_peq.Band(b.hz, 0.0, 2.0) for b in bands]
                backup = {ui_key: peq_slots.ui_data(flat), extra_key: peq_slots.extra_data(slot, len(flat)),
                          coef_key: peq_slots.coef_data(flat)}
            out = ROOT / "captures" / f"slot{args.slot}-backup-{datetime.now():%Y%m%d-%H%M%S}.json"
            out.write_text(json.dumps({"slot": args.slot, "eqIndex": before_index, "groupList": groups.hex(),
                                       **{f"0x{k:04X}": v.hex() for k, v in backup.items()}}, indent=2))
            log("INFO", f"Gesichert: {out.name} (aktuelle Auswahl {before_index}, Gruppe des Platzes {index})")
            if any(not v for v in backup.values()):
                log("ERR", "Sicherung unvollständig, breche ab.")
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
                    log("INFO" if same else "ERR", f"Gruppenliste erweitert: {len(peq_slots.parse_group_list(after))} "
                                                   f"Gruppen, Platz {args.slot} = Auswahl {index}")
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
            log("INFO" if ok else "ERR", f"Testkurve aktiv auf Platz {args.slot}. Hör rein, {args.hold:.0f} s …")
            await s.wait(args.hold)
            ok2 = await write_all(backup, "Wiederhergestellt")
            if before_index:
                ok2 &= await w.select(before_index)
            if fresh:
                log("INFO", f"Platz {args.slot} bleibt mit flacher Kurve in der Gruppenliste (FlyEQ zeigt ihn als frei).")
            log("INFO" if ok and ok2 else "ERR", "Test erfolgreich." if ok and ok2 else "Test mit Fehlern, siehe oben.")
            return 0 if ok and ok2 else 1
    except asyncio.TimeoutError:
        log("ERR", "Keine Antwort.")
        return 1
    except Exception as e:  # noqa: BLE001
        log("ERR", f"{type(e).__name__}: {e}")
        return 1
    finally:
        log.close()
        print(f"\nLog gespeichert: {log.path}")


def _add_conn_args(p) -> None:
    p.add_argument("--address", help="Geräte-ID aus 'scan' (macOS: UUID)")
    p.add_argument("--timeout", type=float, default=15)
    p.add_argument("--log", help="JSONL-Logdatei (Standard: captures/live-<zeit>.jsonl)")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="RACE über BLE (CoreBluetooth). Nur freigegebene Befehle.")
    sub = ap.add_subparsers(dest="cmd", required=True)

    s = sub.add_parser("scan", help="BLE-Geräte mit RACE-Service suchen")
    s.add_argument("--timeout", type=float, default=8)
    s.add_argument("--all", action="store_true", help="alle BLE-Geräte zeigen")
    s.add_argument("-v", "--verbose", action="store_true", help="beworbene Services/Herstellerdaten zeigen")

    l = sub.add_parser("listen", help="verbinden, zuhören, optional Status lesen")  # noqa: E741
    _add_conn_args(l)
    l.add_argument("--status", action="store_true",
                   help="Lese-Sequenz wie Flycc senden (Geräteinfo + Einstellungen)")
    l.add_argument("--poll", type=float, default=0,
                   help="Einstellungen alle N Sekunden erneut lesen (hält die Verbindung aktiv)")
    l.add_argument("--duration", type=float, default=0, help="nach N Sekunden beenden (0 = bis Strg+C)")

    n = sub.add_parser("set-noise", help="SCHREIB-TEST: Noise Control setzen, prüfen, zurückstellen")
    _add_conn_args(n)
    n.add_argument("mode", choices=list(NOISE_BY_NAME))
    n.add_argument("--hold", type=float, default=10, help="Sekunden bis zum Zurückstellen (Standard 10)")
    n.add_argument("--keep", action="store_true", help="nicht zurückstellen")
    n.add_argument("--yes", action="store_true", help="ohne Rückfrage")

    e = sub.add_parser("set-eq", help="SCHREIB-TEST: EQ-Preset setzen, Änderungen melden, zurückstellen")
    _add_conn_args(e)
    e.add_argument("preset", choices=list(EQ_BY_NAME))
    e.add_argument("--back", choices=list(EQ_BY_NAME),
                   help="Preset, auf das danach zurückgestellt wird (Standard: aktuelles Preset)")
    e.add_argument("--hold", type=float, default=15, help="Sekunden bis zum Zurückstellen (Standard 15)")
    e.add_argument("--keep", action="store_true", help="nicht zurückstellen")
    e.add_argument("--yes", action="store_true", help="ohne Rückfrage")

    o = sub.add_parser("set-option", help="SCHREIB-TEST: weitere Einstellung setzen, prüfen, zurückstellen "
                                          "(nur freigegebene)")
    _add_conn_args(o)
    o.add_argument("option", choices=list(OPTION_IDS))
    o.add_argument("value", type=int, help="Wert, z. B. 0/1 oder 1–3")
    o.add_argument("--hold", type=float, default=10, help="Sekunden bis zum Zurückstellen (Standard 10)")
    o.add_argument("--keep", action="store_true", help="nicht zurückstellen")
    o.add_argument("--yes", action="store_true", help="ohne Rückfrage")

    c = sub.add_parser("peq-realtime", help="SCHREIB-TEST: Custom EQ live (0x0E03), 1 Band, danach zurückstellen")
    _add_conn_args(c)
    c.add_argument("--hz", type=float, default=100, help="Frequenz in Hz (Standard 100)")
    c.add_argument("--gain", type=float, default=9, help="Gain in dB, -12..12 (Standard +9)")
    c.add_argument("--q", type=float, default=0.7, help="Güte Q, 0.1..10 (Standard 0.7)")
    c.add_argument("--master", type=float, default=0, help="Master-Gain in dB, -12..0 (Standard 0)")
    c.add_argument("--hold", type=float, default=15, help="Sekunden bis zum Zurückstellen (Standard 15)")
    c.add_argument("--keep", action="store_true", help="nicht zurückstellen")
    c.add_argument("--yes", action="store_true", help="ohne Rückfrage")

    r = sub.add_parser("peq-read", help="NUR LESEN: PEQ-NVKEYs abfragen und sichern (Custom-EQ-Vorbereitung)")
    _add_conn_args(r)
    r.add_argument("--keys", nargs="+", metavar="HEX",
                   help="nur diese Schlüssel aus der Liste lesen, z. B. E42A E42B")
    r.add_argument("--partner", action="store_true", help="vom Partner-Bud lesen (über 0x0D01)")

    ps = sub.add_parser("peq-save", help="SCHREIB-TEST: Testkurve auf Custom-Platz 1–4 speichern, zurücklesen, "
                                         "Sicherung (bzw. flache Kurve) zurückschreiben")
    _add_conn_args(ps)
    ps.add_argument("--slot", type=int, required=True, choices=range(1, peq_slots.SLOTS + 1))
    ps.add_argument("--hz", type=float, default=1000)
    ps.add_argument("--gain", type=float, default=8)
    ps.add_argument("--q", type=float, default=1.4)
    ps.add_argument("--hold", type=float, default=20, help="Sekunden zum Hören (Standard 20)")
    ps.add_argument("--new", action="store_true", help="freien Platz anlegen (Gruppenliste erweitern, wie Flycc)")
    ps.add_argument("--yes", action="store_true", help="ohne Rückfrage")

    args = ap.parse_args(argv)
    fn = {"scan": cmd_scan, "listen": cmd_listen, "set-noise": cmd_set_noise, "set-eq": cmd_set_eq, "set-option": cmd_set_option,
          "peq-read": cmd_peq_read, "peq-save": cmd_peq_save,
          "peq-realtime": cmd_peq_realtime}[args.cmd]
    try:
        return asyncio.run(fn(args))
    except KeyboardInterrupt:
        print("\nBeendet.")
        return 0


if __name__ == "__main__":
    sys.exit(main())
