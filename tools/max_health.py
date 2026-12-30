#!/usr/bin/env python3
"""Health check for the Max V3 TB: reads the settings of both cups and says what is not as it should be. READ ONLY.

    cd tools && .venv/bin/python max_health.py            # read and check, about 1-3 minutes
    .venv/bin/python max_health.py --quick                # only what concerns the sound
    .venv/bin/python max_health.py --report FILE.json     # check an earlier report again, no headphones needed
    .venv/bin/python max_health.py --against FILE.json    # also list what changed since that report

Every value is compared three ways: cup against cup, each cup against its own factory settings (left and right are not
identical from the factory), and, for what FlyEQ writes, against what a correct write looks like. The factory settings
come from a firmware package (`--reference`, a folder with left_nvkeys.txt and right_nvkeys.txt); they are not part of
this repository. The report goes to captures/, which git ignores.

What it cannot see: the program code itself, what a live EQ (0x0E03, RAM) really plays on the second cup, the drivers,
the microphones and the phone's own balance or spatial audio settings.
"""
from __future__ import annotations

import argparse
import asyncio
import cmath
import hashlib
import json
import math
import re
import struct
import subprocess
import sys
from datetime import datetime
from pathlib import Path

import race_cli as rc
from parse_pklg import decode_race, hexs, looks_like_race

REFERENCE = Path.home() / "Desktop/APPS/airoha-lab/dumps/h25_stock_fota"
REFERENCE_FIRMWARE = "V310.6.25.13"
CAPTURES = Path(__file__).resolve().parent.parent / "captures"

LIMITER, GROUPS, PATH = 0xE106, 0xF234, 0xF233
FACTORY_CURVES = {0xF260: "factory EQ 1", 0xF261: "factory EQ 2", 0xF262: "factory EQ 3", 0xF263: "factory EQ 4"}
SLOTS = {0xF27C + i: f"own EQ, slot {i + 1}" for i in range(4)}
LIMIT_AT, LIMIT_FACTORY, LIMIT_FIX = slice(0x44, 0x54), "0ee120c8ca2bf5b90e4e56f3f28c2f54ee1c049cd4fcbfd10aee6250aec8ec13", \
    bytes.fromhex("00000008") * 4
# Not in the package, but worth a look: firmware version, own EQs, ANC calibration and runtime gains, FlyCC settings.
EXTRA = (0xFC06, *SLOTS, 0xE1C0, 0xE1C1, 0xE1C2, 0xE1C3, 0xE1E0, 0xE1E5, 0xF203, 0xFB05)
# Names and advertising data: only a checksum goes into the report.
PRIVATE = {0xF202, 0xF203, 0x3900, 0x3901}
# Written by the headphones themselves or by a normal setting: a change is no finding.
IN_USE = PRIVATE | {0xE1E0, 0xFB05}

NAMES = {0xE106: "music limiter", 0xE107: "limiter, second path", 0xE108: "limiter, third path", 0xF233: "EQ path",
         0xF234: "EQ list", 0xE1C4: "ANC filter set", 0xE1E0: "ANC and transparency level", 0xFC06: "firmware version",
         0xF10B: "gesture map", 0xF20A: "main/second cup setting", **FACTORY_CURVES, **SLOTS}
AREAS = ((0xE010, 0xE017, "volume table"), (0xE020, 0xE027, "amplifier table"), (0xE101, 0xE108, "limiter"),
         (0xE190, 0xE1FF, "ANC and transparency"), (0xE000, 0xE18F, "audio setting"), (0xF233, 0xF234, "EQ"),
         (0xF260, 0xF27F, "EQ"), (0xF200, 0xF2FF, "buttons, lights, power"), (0xF100, 0xF1FF, "buttons, lights, power"))


# ANC and transparency filter sets: u32 gain at byte 4 (inferred: left and right are apart by exactly 2.00 or 3.00 dB).
FILTER_SETS = (*range(0xE1C0, 0xE1C8), *range(0xE1D2, 0xE1D6))
# Differ from the package and by about 1 % between the cups on healthy headphones: probably measured per unit (inferred).
PER_UNIT = range(0x2000, 0x2100)


def area(key: int) -> str:
    return next((n for a, b, n in AREAS if a <= key <= b), "general setting")


def is_sound(key: int) -> bool:
    """Belongs to what music goes through."""
    return 0xE000 <= key <= 0xE18F or key in (PATH, GROUPS) or 0xF260 <= key <= 0xF27F


def label(key: int) -> str:
    return f"0x{key:04X} ({NAMES.get(key) or area(key)})"


# -- reading ------------------------------------------------------------------

READS = {(rc.ID_TARGETS, b""), (rc.ID_EQ_CURRENT, b"\x00\x00"), (0x0901, b"\x07\x00"), (0x1E08, b""),
         (rc.ID_VENDOR, bytes([rc.SUB_SETTINGS]))}


def read_only(frame: bytes, relayed: bool = False) -> bool:
    """The only frames this tool may send, on top of the allowlist in race_cli."""
    if not looks_like_race(frame) or struct.unpack_from("<H", frame, 2)[0] != len(frame) - 4:
        return False
    p = decode_race(frame)
    d = bytes(p.payload)
    if p.rtype != rc.CMD:
        return False
    if p.cmd_id == rc.ID_NVKEY_READ:
        return len(d) == 4
    if relayed:
        return False
    if p.cmd_id == rc.ID_RELAY:
        return len(d) >= 8 and read_only(d[2:], relayed=True)
    return (p.cmd_id, d) in READS or (p.cmd_id == rc.ID_VENDOR and d[:1] == bytes([rc.SUB_INFO]) and len(d) == 7)


class Reader:
    def __init__(self, session):
        self.s, self.partner = session, None

    async def ask(self, frame: bytes, pred, timeout: float) -> bytes:
        if not read_only(frame):
            raise RuntimeError(f"Blocked, not a read: {hexs(frame)}")
        return bytes((await self.s.request(frame, pred, timeout=timeout)).payload)

    async def command(self, cid: int, payload: bytes = b"", timeout: float = 4) -> bytes:
        return await self.ask(rc.encode(rc.CMD, cid, payload), lambda p: p.cmd_id == cid and p.rtype == rc.RSP, timeout)

    async def targets(self) -> bytes:
        """The Max lists 2-byte addresses; the second cup is the second to last one."""
        d = await self.command(rc.ID_TARGETS)
        self.partner = d[-4:-2] if len(d) >= 4 and d[-4:-2] != b"\0\0" else None
        return d

    async def key(self, key: int, second: bool = False) -> bytes:
        inner = rc.request_nvkey(key)
        if second:
            def answer(p):
                d = bytes(p.payload)
                return (p.cmd_id == rc.ID_RELAY and p.rtype == rc.IND and len(d) >= 8 and looks_like_race(d[2:])
                        and decode_race(d[2:]).cmd_id == rc.ID_NVKEY_READ)
            d = await self.ask(rc.encode(rc.CMD, rc.ID_RELAY, self.partner + inner), answer, 15)
            d = bytes(decode_race(d[2:]).payload)
        else:
            d = await self.ask(inner, lambda p: p.cmd_id == rc.ID_NVKEY_READ and p.rtype == rc.RSP, 8)
        if len(d) < 2 or len(d) < 2 + struct.unpack_from("<H", d)[0]:
            raise ValueError("answer cut short")
        return d[2:2 + struct.unpack_from("<H", d)[0]]

    async def steady(self, key: int, second: bool) -> bytes | None:
        """An answer does not name its key: after a failure a late one is waited out before asking again."""
        for attempt in range(3):
            try:
                return await self.key(key, second)
            except (asyncio.TimeoutError, ValueError):
                if attempt < 2:
                    await asyncio.sleep(2)
        return None


async def collect(session, keys: list[int], factory: dict, out: dict, say=print) -> dict:
    r = Reader(session)
    out["targets"] = (await r.targets()).hex()
    cups = ["main"] + (["second"] if r.partner else [])
    out["cups"] = {c: {} for c in cups}
    for name, cid, payload in (("info", rc.ID_VENDOR, rc.request_info()[6:]), ("settings", rc.ID_VENDOR, bytes([rc.SUB_SETTINGS])),
                               ("group", rc.ID_EQ_CURRENT, b"\0\0"), ("transparency", 0x0901, b"\7\0"), ("build", 0x1E08, b"")):
        try:
            out[name] = (await r.command(cid, payload)).hex()
        except asyncio.TimeoutError:
            out[name] = None

    def store(cup, key, value):
        out["cups"][cup][f"{key:04X}"] = (None if value is None else "sha256:" + hashlib.sha256(value).hexdigest()
                                          if key in PRIVATE and value else value.hex())
    values = {c: {} for c in cups}
    for i, key in enumerate(keys):
        for cup in cups:
            values[cup][key] = await r.steady(key, cup == "second")
            store(cup, key, values[cup][key])
        if i % 40 == 39:
            say(f"  {i + 1} of {len(keys)} settings read")
    # Whatever stands out is read a second time, so that a mixed-up answer is not taken for a damaged setting.
    doubt = [k for k in keys if any(values[c][k] is None for c in cups) or len({values[c][k] for c in cups}) > 1
             or all(k in factory[s] and values["main"][k] != factory[s][k] for s in factory)]
    say(f"  {len(doubt)} settings are read again to be sure")
    out["unsteady"] = []
    for key in doubt:
        for cup in cups:
            again = await r.steady(key, cup == "second")
            if again != values[cup][key]:
                out["unsteady"].append([cup, f"{key:04X}"])
                store(cup, key, await r.steady(key, cup == "second"))
    out["targetsAfter"] = (await r.targets()).hex()
    out["complete"] = True
    return out


# -- checking -----------------------------------------------------------------

def load_reference(folder: Path) -> dict[str, dict[int, bytes]]:
    def load(path):
        return {int(m[1], 16): bytes.fromhex(m[3]) for line in path.read_text().splitlines()
                if (m := re.match(r"0x([0-9A-Fa-f]{4})\s+(\d+)\s+([0-9A-Fa-f]+)", line))}
    return {side: load(folder / f"{side}_nvkeys.txt") for side in ("left", "right")}


FREQUENCIES = [30 * (16000 / 30) ** (i / 60) for i in range(61)]


def curves(data: bytes) -> dict[int, tuple[list[float], float]]:
    """Per rate id: gain in dB over FREQUENCIES and the master gain. Raises on anything that is not a clean EQ."""
    count, _ = struct.unpack_from("<HH", data)
    o, out = 4, {}
    for _ in range(count):
        rate, shorts, n = struct.unpack_from("<HHH", data, o)
        if shorts != 1 + 10 * n + 2 or o + 4 + 2 * shorts > len(data):
            raise ValueError("wrong length")
        s = struct.unpack_from(f"<{shorts - 1}h", data, o + 6)
        o += 4 + 2 * shorts
        v = [(hi << 16) | (lo & 0xFFFF) for hi, lo in zip(s[::2], s[1::2])]
        hz = {1: 44100, 2: 48000}.get(rate)
        if hz is None:
            continue
        if v[-1] <= 0:
            raise ValueError("no master gain")
        gains = []
        for f in FREQUENCIES:
            z, h = cmath.exp(-2j * math.pi * f / hz), v[-1] / 2 ** 26
            for i in range(n):
                b0, b1, b2, a1, a2 = (x / 2 ** 31 for x in v[5 * i:5 * i + 5])
                h *= (b0 + 2 * b1 * z + b2 * z * z) / (1 + 2 * a1 * z + a2 * z * z)
            gains.append(20 * math.log10(max(abs(h), 1e-9)))
        for i in range(n):
            a1, a2 = 2 * v[5 * i + 3] / 2 ** 31, v[5 * i + 4] / 2 ** 31
            if not (abs(a2) < 1 and abs(a1) < 1 + a2):
                raise ValueError("unstable filter")
        out[rate] = gains, 20 * math.log10(v[-1] / 2 ** 26)
    if o != len(data) or not out:
        raise ValueError("wrong length")
    return out


def level(gains: list[float]) -> float:
    """Loudness of a curve with an even spectrum (same energy per octave), in dB. Good enough to compare two cups."""
    return 10 * math.log10(sum(10 ** (g / 10) for g in gains) / len(gains))


def group_keys(data: bytes) -> list[int]:
    count, o, keys = struct.unpack_from("<H", data)[0], 2, []
    for _ in range(count):
        n = struct.unpack_from("<H", data, o)[0]
        entries = [struct.unpack_from("<HH", data, o + 2 + 4 * i) for i in range(n)]
        o += 2 + 4 * n
        keys.append(entries[0][1])
    if o != len(data) or not keys:
        raise ValueError("wrong length")
    return keys


def limiter_state(data: bytes) -> str:
    def known(d):
        return hashlib.sha256(d).hexdigest() == LIMIT_FACTORY
    if known(data):
        return "factory value"
    # The fix changes these 16 bytes and nothing else: with the factory bytes back in, the checksum must fit again.
    if len(data) == 960 and data[LIMIT_AT] == LIMIT_FIX:
        back = bytearray(data)
        back[LIMIT_AT] = bytes.fromhex("cfac7f04e98fa40048885100cfac7f04")
        if known(bytes(back)):
            return "Bass Fix"
    return "unknown"


def check(report: dict, factory: dict[str, dict[int, bytes]], before: dict | None = None) -> list[tuple[str, str]]:
    """Findings as (mark, sentence). BAD: wrong and concerns us. LOOK: unusual. OK / INFO: as expected."""
    out: list[tuple[str, str]] = []
    add = lambda mark, text: out.append((mark, text))
    raw = report["cups"]

    def value(cup, key):
        v = raw[cup].get(f"{key:04X}")
        return None if v is None else v if v.startswith("sha256:") else bytes.fromhex(v)
    keys = sorted(int(k, 16) for k in raw["main"])
    both = "second" in raw

    if not report.get("complete"):
        add("BAD", "The report is incomplete, the connection probably broke. Run the check again.")
    if not both:
        add("BAD", "The second cup did not answer. Nothing can be said about it.")
    if report.get("targets") != report.get("targetsAfter") and report.get("complete"):
        add("LOOK", "The cups' addresses changed while reading: run the check again.")
    missing = [(c, k) for c in raw for k in keys if value(c, k) is None]
    if missing:
        add("LOOK", "No answer for " + ", ".join(f"{label(k)} on the {c} cup" for c, k in missing[:8])
            + (f" and {len(missing) - 8} more" if len(missing) > 8 else ""))
    if report.get("unsteady"):
        add("LOOK", "Read differently the second time: " + ", ".join(f"0x{k} ({c} cup)" for c, k in report["unsteady"][:10]))

    # Which cup is left and which is right: the package has a few settings that differ.
    marks = [k for k in factory["left"] if k in factory["right"] and factory["left"][k] != factory["right"][k] and k in keys]
    score = {s: sum(value("main", k) == factory[s][k] for k in marks) - (sum(value("second", k) == factory[s][k] for k in marks) if both else 0)
             for s in factory}
    main = max(score, key=score.get)
    side = {"main": main, "second": "left" if main == "right" else "right"}
    sure = score["left"] != score["right"]
    add("INFO" if sure else "LOOK", f"The main cup is the {main} one." if sure else
        "Left and right cannot be told apart, so the comparison with the factory settings may be off.")
    who = {c: f"{side[c]} cup" for c in raw}

    # Firmware
    versions = {c: value(c, 0xFC06) for c in raw}
    text = {c: v.rstrip(b"\0").decode("ascii", "replace") if v else "?" for c, v in versions.items()}
    if both and versions["main"] != versions["second"]:
        add("BAD", f"The cups have different firmware: {who['main']} {text['main']}, {who['second']} {text['second']}.")
    elif versions["main"]:
        add("OK", f"Firmware {text['main']}" + (", the same on both cups." if both else "."))
    else:
        add("INFO", "The headphones do not name their firmware version.")
    build = " ".join(bytes.fromhex(report.get("build") or "").replace(b"\0", b" ").decode("ascii", "replace").split())
    if build:
        add("INFO", f"Firmware build of the main cup: {build}.")
    fits = bool(versions["main"]) and REFERENCE_FIRMWARE in text["main"]
    if versions["main"] and not fits:
        add("LOOK", f"The factory settings used here belong to {REFERENCE_FIRMWARE}: differences from the factory may come from the version.")

    # Limiter / Bass Fix
    state = {c: limiter_state(value(c, LIMITER) or b"") for c in raw}
    if len(set(state.values())) > 1:
        add("BAD", "The Bass Fix differs between the cups: " + ", ".join(f"{who[c]} {s}" for c, s in state.items()) + ".")
    elif "unknown" in state.values():
        add("BAD", "The music limiter holds neither the factory value nor the Bass Fix.")
    else:
        add("OK", f"Music limiter: {state['main']}" + (" on both cups, all 960 bytes right." if both else "."))

    # EQ list and curves
    lists = {}
    for c in raw:
        try:
            lists[c] = group_keys(value(c, GROUPS) or b"")
        except (struct.error, ValueError, IndexError):
            add("BAD", f"The EQ list of the {who[c]} is damaged.")
    if both and len(lists) == 2:
        add(*(("OK", f"EQ list: {len(lists['main'])} entries, the same on both cups.") if lists["main"] == lists["second"]
              else ("BAD", "The EQ list differs between the cups, so they can play different EQs.")))
    group = bytes.fromhex(report["group"])[3] if report.get("group") and len(report["group"]) >= 8 else None
    playing = {c: l[group - 1] if group and group <= len(l) else None for c, l in lists.items()}
    if group:
        add("INFO", f"Chosen EQ: number {group}" + (f", {label(playing['main'])}." if playing.get("main") else "."))
        if playing.get("main") is None:
            add("BAD", "The chosen EQ is not in the list.")
    for key in (*FACTORY_CURVES, *SLOTS):
        if key not in keys:
            continue
        listed = any(key in l for l in lists.values())
        got = {}
        for c in raw:
            v = value(c, key)
            if v is None or len(v) <= 1:
                if key in lists.get(c, []):
                    add("BAD", f"{label(key)} is in the EQ list of the {who[c]} but empty.")
                continue
            try:
                got[c] = curves(v)
            except (struct.error, ValueError, IndexError, OverflowError) as e:
                add("BAD", f"{label(key)} is damaged on the {who[c]}: {e}.")
        if len(got) == 2:
            a, b = got["main"], got["second"]
            if a.keys() != b.keys():
                add("BAD", f"{label(key)} holds different sample rates on the two cups.")
                continue
            louder = max((level(a[r][0]) - level(b[r][0]) for r in a), key=abs)
            most = max(abs(x - y) for r in a for x, y in zip(a[r][0], b[r][0]))
            if value("main", key) == value("second", key):
                per_rate = [level(a[r][0]) for r in a]
                add("OK", f"{label(key)}: identical on both cups, level {per_rate[0]:+.1f} dB, highest point {max(max(a[r][0]) for r in a):+.1f} dB"
                    + (", playing now." if playing.get("main") == key else "."))
                if max(per_rate) - min(per_rate) > 1:
                    add("LOOK", f"{label(key)} is {max(per_rate) - min(per_rate):.1f} dB louder at one sample rate than at the other.")
            else:
                loud = who["main" if louder > 0 else "second"]
                add("BAD", f"{label(key)} DIFFERS between the cups: the {loud} is {abs(louder):.1f} dB louder, up to {most:.1f} dB apart.")
        elif len(got) == 1 and both:
            c = next(iter(got))
            add("BAD" if listed else "LOOK", f"{label(key)} is stored on the {who[c]} only.")

    # Everything else, cup against cup and against the factory
    handled = {LIMITER, GROUPS, 0xFC06, *FACTORY_CURVES, *SLOTS}
    fine, unit = 0, []
    for key in keys:
        v = {c: value(c, key) for c in raw}
        if None in v.values():
            continue
        f = {c: factory[side[c]].get(key) for c in raw}
        if isinstance(v["main"], str):
            if both and v["main"] != v["second"]:
                add("INFO", f"{label(key)} differs between the cups (private, only compared).")
            continue
        changed = [c for c in raw if f[c] is not None and v[c] != f[c]]
        apart = both and v["main"] != v["second"]
        by_design = f["main"] != f.get("second") if both else False
        if not changed and (not apart or f["main"] is not None):
            fine += f["main"] is not None
            continue
        if key in handled and not (key in FACTORY_CURVES and changed):
            continue
        if key in PER_UNIT:
            unit.append(key)
            continue
        if key in FILTER_SETS and apart and all(len(x) >= 8 for x in v.values()):
            a, b = (struct.unpack_from("<I", v[c], 4)[0] for c in ("main", "second"))
            if a and b and a != b:
                db = 20 * math.log10(a / b)
                rest = v["main"][:4] + v["main"][8:] == v["second"][:4] + v["second"][8:]
                add("LOOK", f"{label(key)}: the {who['main' if db > 0 else 'second']} is set {abs(db):.2f} dB stronger"
                    + (", everything else in it is the same." if rest else ", other values differ too."))
                continue
        what = "; ".join(f"{who[c]} {v[c][:24].hex() or 'empty'}{'…' if len(v[c]) > 24 else ''}" for c in raw)
        if apart and not (by_design and not changed):
            add("INFO" if key in IN_USE or f["main"] is None and not is_sound(key) else "BAD" if is_sound(key) else "LOOK",
                f"{label(key)} differs between the cups: {what}")
        elif changed:
            add("INFO" if key in IN_USE else "BAD" if is_sound(key) and fits else "LOOK",
                f"{label(key)} is not the factory value, on " + (" and ".join(who[c] for c in changed)) + f": {what}")
    add("OK", f"{fine} settings are exactly as from the factory" + (" on both cups." if both else "."))
    if unit:
        add("INFO", f"{len(unit)} settings (0x20xx) are the headphones' own, probably measured when they were made.")
    volume = [k for k in keys if 0xE010 <= k <= 0xE027 and k in factory["left"]]
    if both and volume and all(value("main", k) == value("second", k) for k in volume):
        add("OK", f"Volume and amplifier tables: {len(volume)}, identical on both cups.")

    if before:
        for c in raw:
            old = before.get("cups", {}).get(c, {})
            new = [k for k in raw[c] if k in old and old[k] != raw[c][k]]
            add("INFO", f"Changed since the earlier report, {c} cup: " + (", ".join(label(int(k, 16)) for k in new) or "nothing") + ".")
    return out


def show(findings) -> bool:
    order = {"BAD": 0, "LOOK": 1, "INFO": 2, "OK": 3}
    print()
    for mark, text in sorted(findings, key=lambda f: order[f[0]]):
        print(f"  {mark:<4} {text}")
    bad, look = (sum(m == x for m, _ in findings) for x in ("BAD", "LOOK"))
    print("\n" + (f"{bad} problem(s) and {look} thing(s) to look at." if bad or look else "Nothing wrong found."))
    return not bad


async def read(args, factory) -> Path:
    if subprocess.run(["pgrep", "-x", "FlyEQ"], capture_output=True).returncode == 0:
        sys.exit("FlyEQ is running and uses the same channel. Quit it first (and Flycc on the phone).")
    keys = sorted(set(factory["left"]) | set(factory["right"]) | set(EXTRA))
    if args.quick:
        keys = [k for k in keys if is_sound(k) or 0xE190 <= k <= 0xE1FF or k in (0xFC06, 0xF10B, 0xF20A)]
    stamp = datetime.now()
    path = CAPTURES / f"max-health-{stamp:%Y%m%d-%H%M%S}.json"
    log = rc.Log(None)  # no raw log: it would hold the names in plain text, the report has all that is needed
    log.quiet = True
    out = {"tool": "max_health 1", "time": stamp.astimezone().isoformat(timespec="seconds"), "complete": False, "cups": {"main": {}}}
    try:
        async with rc.Session(args, log) as s:
            print(f"Reading {len(keys)} settings from each cup …")
            await collect(s, keys, factory, out)
    finally:
        if out["cups"]["main"]:
            path.write_text(json.dumps(out, indent=1))
            print(f"\nReport: {path}")
    return path


def main() -> int:
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("--quick", action="store_true", help="only what concerns the sound")
    a.add_argument("--report", type=Path, help="check an earlier report again")
    a.add_argument("--against", type=Path, help="list what changed since this report")
    a.add_argument("--reference", type=Path, default=REFERENCE, help="folder with left_nvkeys.txt and right_nvkeys.txt")
    a.add_argument("--address")
    a.add_argument("--timeout", type=float, default=20)
    args = a.parse_args()
    if not (args.reference / "left_nvkeys.txt").exists():
        sys.exit(f"Factory settings not found in {args.reference} (see --reference).")
    factory = load_reference(args.reference)
    try:
        path = args.report or asyncio.run(read(args, factory))
    except (RuntimeError, asyncio.TimeoutError) as e:
        sys.exit(f"Not finished: {e or 'no answer'}")
    before = json.loads(args.against.read_text()) if args.against else None
    return 0 if show(check(json.loads(path.read_text()), factory, before)) else 1


if __name__ == "__main__":
    sys.exit(main())
