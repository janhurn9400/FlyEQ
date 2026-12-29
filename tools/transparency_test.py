#!/usr/bin/env python3
"""WRITE TEST, Max V3 TB only: transparency level to -3 dB, read back, then back to the old value.

The command is the one approved for the AB1571 (`0x0E06` sub `0F`, docs/protocol.md, "Approved write commands").
The Max's firmware (H25, AB1562E) takes the same payload, traced offline on 2026-12-29. The user approved this
test, for this file only: -300 and back to 0. It has its own, narrower allowlist: reading, and these two frames.

On the Max the command changes the level of the mode that is running, so with noise cancelling on it would change
that one instead. The mode is therefore read right before every write, and nothing is sent unless it is transparency.
The headphones store the level when they switch off, so the test must end at the old value.

    tools/.venv/bin/python tools/transparency_test.py check     # read only
    tools/.venv/bin/python tools/transparency_test.py test      # -3 dB, listen, back again
    tools/.venv/bin/python tools/transparency_test.py restore   # back again, if "test" was interrupted

Quit FlyEQ and Flycc first (Mac and iPhone), and switch the headphones to transparency yourself.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import struct
import sys
from argparse import Namespace
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import popup_test as pt  # noqa: E402
import race_cli as rc  # noqa: E402
from parse_pklg import decode_race, hexs  # noqa: E402

ID_GAIN, SUB_GAIN, TARGET = 0x0E06, 0x0F, 2     # target 2 = the value used on the AB1571
ID_ENUM, MODULE_GAIN = 0x0901, b"\x07\x00"
TEST, ORIGINAL = -300, 0                        # hundredths of a dB
KEY_GAINS = 0xE1E0                              # where the headphones keep the levels over a restart; read only
TRANSPARENCY = 3
STATE = rc.ROOT / "captures" / "transparency-test-state.json"
Stop = pt.Stop


def build_gain(gain: int) -> bytes:
    if gain not in (TEST, ORIGINAL):
        raise ValueError(f"level {gain} is not approved")
    return rc.encode(rc.CMD, ID_GAIN, bytes([0, SUB_GAIN]) + struct.pack("<h", gain) + bytes([TARGET]))


def request_gain() -> bytes:
    return rc.encode(rc.CMD, ID_ENUM, MODULE_GAIN)


def check_frame(frame: bytes) -> bool:
    """Everything this test may send."""
    return frame in (rc.request_info(), rc.request_settings(), request_gain(), rc.request_nvkey(KEY_GAINS),
                     build_gain(TEST), build_gain(ORIGINAL))


class GainSession(pt.PopupSession):
    async def send(self, frame: bytes) -> None:
        if not check_frame(frame):
            raise RuntimeError(f"Blocked: {hexs(frame)}")
        no_resp = "write-without-response" in self.tx.properties
        await self.client.write_gatt_char(self.tx, frame, response=not no_resp)
        self.log("TX", f"CMD  {rc.describe(decode_race(frame))[0]}", frame)


async def session(log):
    return await pt.session(log, GainSession)


def db(gain: int | None) -> str:
    return "unknown" if gain is None else f"{gain / 100:+.0f} dB" if gain else "0 dB"


async def read_gain(s) -> int | None:
    """Level of transparency, None if the headphones do not answer or answer something else."""
    try:
        rsp = await s.request(request_gain(), lambda p: p.cmd_id == ID_ENUM and p.rtype == rc.RSP)
    except asyncio.TimeoutError:
        return None
    d = bytes(rsp.payload)
    return struct.unpack_from("<h", d, 3)[0] if len(d) == 5 and d[:2] == MODULE_GAIN and d[2] == 0 else None


def mode_of(settings: bytes) -> int | None:
    return settings[rc.SETTING_NOISE] if len(settings) > rc.SETTING_NOISE else None


async def read_state(s) -> dict:
    """Model check, then everything the test compares. Read only."""
    info = await s.read_info()
    if not pt.is_max(info):
        raise Stop(f"These are not Max V3 TB headphones (info {hexs(info)}). Nothing was changed.")
    settings = await s.read_settings()
    try:
        stored = (await pt.nvkey(s, KEY_GAINS)).hex()
    except asyncio.TimeoutError:
        stored = ""
    return {"mode": mode_of(settings), "gain": await read_gain(s), "stored": stored, "settings": settings.hex()}


def why_not(state: dict) -> str | None:
    """Reason not to start the write test, None if everything is as expected."""
    if state["gain"] is None:
        return "The headphones do not report a transparency level."
    if state["gain"] != ORIGINAL:
        return f"The level reads {state['gain']}, this test is only approved for a start at {ORIGINAL}."
    if state["mode"] != TRANSPARENCY:
        return "Transparency is not on. Switch to it on the headphones, wait a few seconds, then try again."
    return None


def show(state: dict) -> None:
    mode = rc.NOISE_VALUES.get(state["mode"], state["mode"])
    print(f"\nMode: {mode}\nTransparency level: {db(state['gain'])}   (raw {state['gain']})\n"
          f"Stored levels, 0x{KEY_GAINS:04X}: {state['stored'] or 'none yet'}")


async def set_gain(s, gain: int, settle: float = 1.0) -> int | None:
    """Mode check, write, read back. A missing answer is no error by itself: only the value read back counts."""
    if mode_of(await s.read_settings()) != TRANSPARENCY:
        raise Stop("Transparency is not on, so nothing was sent. Switch to it on the headphones first.")
    try:
        rsp = await s.request(build_gain(gain), lambda p: p.cmd_id == ID_GAIN and p.rtype in (rc.RSP, 0x5D))
        s.log("INFO", f"Answer: {hexs(bytes(rsp.payload))}")
    except asyncio.TimeoutError:
        s.log("WARN", "No answer to the write, reading back.")
    await s.wait(settle)
    return await read_gain(s)


async def ask(text: str) -> str:
    return (await asyncio.to_thread(input, text)).strip().lower()


async def run_check(log) -> None:
    async with await session(log) as s:
        state = await read_state(s)
    show(state)
    why = why_not(state)
    print(f"Write test possible: {'yes' if why is None else 'no. ' + why}")


async def run_restore(log) -> None:
    if not STATE.exists():
        raise Stop("No interrupted test found, nothing to restore.")
    before = json.loads(STATE.read_text())
    async with await session(log) as s:
        if not pt.is_max(await s.read_info()):
            raise Stop("These are not Max V3 TB headphones. Nothing was sent.")
        gain = await read_gain(s)
        if gain != ORIGINAL:
            gain = await set_gain(s, ORIGINAL)
        if gain != ORIGINAL:
            raise Stop(f"The level reads {gain}, expected {ORIGINAL}. Run 'restore' again.")
        after = await read_state(s)
    diff = rc.settings_diff(bytes.fromhex(before["settings"]), bytes.fromhex(after["settings"]))
    log("INFO", f"Settings compared with the start: {rc._fmt_diff(diff)}")
    if after["stored"] != before["stored"]:
        log("WARN", f"0x{KEY_GAINS:04X} changed: {before['stored'] or '-'} -> {after['stored'] or '-'}")
    STATE.rename(STATE.with_name(f"transparency-test-{datetime.now():%Y%m%d-%H%M%S}.json"))
    show(after)
    print(f"Done: the level is {db(ORIGINAL)} again, as before the test.")


async def run_test(log) -> None:
    if STATE.exists():
        raise Stop("An earlier test was not finished. Run 'restore' first.")
    async with await session(log) as s:
        before = await read_state(s)
        show(before)
        if why := why_not(before):
            raise Stop(f"{why} Nothing was changed.")
        print(f"\nWill send {hexs(build_gain(TEST))} (transparency {db(ORIGINAL)} -> {db(TEST)}).\n"
              "Pause the music and listen to the room: your surroundings should get a little quieter.")
        if await ask("Continue? [y/N] ") not in ("y", "yes", "j", "ja"):
            raise Stop("Cancelled, nothing was changed.")
        STATE.write_text(json.dumps(before, indent=1) + "\n")
        gain = await set_gain(s, TEST)
    print(f"\nLevel read back: {db(gain)}   ({'taken over' if gain == TEST else 'NOT taken over'})\n"
          "Stay in transparency and leave the headphones on.")
    while True:
        await ask(f"Press Return to go back to {db(ORIGINAL)} and hear the difference … ")
        try:
            await run_restore(log)
            break
        except Exception as e:  # noqa: BLE001
            print(f"\nNot restored yet: {e}")
    heard = await ask("Were your surroundings quieter before that? [y/n/?] ")
    log("INFO", f"Heard: {heard or '?'}; read back {gain}")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("cmd", choices=["check", "test", "restore"])
    args = ap.parse_args(argv)
    log = rc._open_log(Namespace(log=None))
    try:
        asyncio.run({"check": run_check, "test": run_test, "restore": run_restore}[args.cmd](log))
        return 0
    except (KeyboardInterrupt, EOFError):
        print("\nStopped.")
    except Exception as e:  # noqa: BLE001
        print(f"\n{e if isinstance(e, Stop) else f'{type(e).__name__}: {e}'}")
    finally:
        log.close()
    if STATE.exists():
        print("The level may still be changed. Set it back with: "
              "tools/.venv/bin/python tools/transparency_test.py restore")
    return 1


if __name__ == "__main__":
    sys.exit(main())
