#!/usr/bin/env python3
"""WRITE TEST, Max V3 TB only: transparency level, read back, then back to the old value.

The command is the one approved for the AB1571 (`0x0E06` sub `0F`, docs/protocol.md, "Approved write commands").
The Max's firmware (H25, AB1562E) takes the same payload, traced offline on 2026-12-29. The user approved
these levels, for this file only: -300 and back to 0 (heard and read back the same day), then -600, +300 and +600.
It has its own, narrower allowlist: reading, and these five frames.

On the Max the command changes the level of the mode that is running, so with noise cancelling on it would change
that one instead. The mode is therefore read right before every write, and nothing is sent unless it is transparency.
The level did not survive the case on 2026-12-29 (docs/protocol.md); the tests still always end at the old value.

    tools/.venv/bin/python tools/transparency_test.py check     # read only
    tools/.venv/bin/python tools/transparency_test.py test      # -3 dB, listen, back again
    tools/.venv/bin/python tools/transparency_test.py levels    # -6, +3, +6 dB one by one, back again
    tools/.venv/bin/python tools/transparency_test.py restart   # -3 dB: does it survive the case? back again
    tools/.venv/bin/python tools/transparency_test.py restore   # back again, if a test was interrupted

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
LEVELS = (-600, 300, 600)                       # quiet to loud: a loud level can whistle
KEY_GAINS = 0xE1E0                              # where the headphones keep the levels over a restart; read only
TRANSPARENCY = 3
STATE = rc.ROOT / "captures" / "transparency-test-state.json"
Stop = pt.Stop


def build_gain(gain: int) -> bytes:
    if gain not in (TEST, ORIGINAL, *LEVELS):
        raise ValueError(f"level {gain} is not approved")
    return rc.encode(rc.CMD, ID_GAIN, bytes([0, SUB_GAIN]) + struct.pack("<h", gain) + bytes([TARGET]))


def request_gain() -> bytes:
    return rc.encode(rc.CMD, ID_ENUM, MODULE_GAIN)


def check_frame(frame: bytes) -> bool:
    """Everything this test may send."""
    return frame in (rc.request_info(), rc.request_settings(), request_gain(), rc.request_nvkey(KEY_GAINS),
                     *(build_gain(g) for g in (TEST, ORIGINAL, *LEVELS)))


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


async def yes(text: str) -> bool:
    return await ask(f"{text} [y/N] ") in ("y", "yes", "j", "ja")


async def start(log) -> dict:
    """Read and check everything before the first write. Nothing is sent."""
    if STATE.exists():
        raise Stop("An earlier test was not finished. Run 'restore' first.")
    async with await session(log) as s:
        before = await read_state(s)
    show(before)
    if why := why_not(before):
        raise Stop(f"{why} Nothing was changed.")
    return before


async def write_level(log, gain: int) -> bool:
    """One level over a new connection, with the model checked again. True if it was read back."""
    async with await session(log) as s:
        if not pt.is_max(await s.read_info()):
            raise Stop("These are not Max V3 TB headphones. Nothing was sent.")
        now = await set_gain(s, gain)
    print(f"Level read back: {db(now)}   ({'taken over' if now == gain else 'NOT taken over'})")
    return now == gain


async def go_back(log, text: str = "") -> None:
    """Back to the old value, tried until it is read back. Without a text the first try comes at once."""
    while True:
        if text:
            await ask(text)
        try:
            await run_restore(log)
            return
        except Exception as e:  # noqa: BLE001
            print(f"\nNot restored yet: {e}")
            text = f"Press Return to try again to go back to {db(ORIGINAL)} … "


async def run_test(log) -> None:
    before = await start(log)
    print(f"\nWill send {hexs(build_gain(TEST))} (transparency {db(ORIGINAL)} -> {db(TEST)}).\n"
          "Pause the music and listen to the room: your surroundings should get a little quieter.")
    if not await yes("Continue?"):
        raise Stop("Cancelled, nothing was changed.")
    STATE.write_text(json.dumps(before, indent=1) + "\n")
    taken = await write_level(log, TEST)
    print("Stay in transparency and leave the headphones on.")
    await go_back(log, f"Press Return to go back to {db(ORIGINAL)} and hear the difference … ")
    heard = await ask("Were your surroundings quieter before that? [y/n/?] ")
    log("INFO", f"Heard: {heard or '?'}; {'taken over' if taken else 'not taken over'}")


async def run_levels(log) -> None:
    before = await start(log)
    print("\nPause the music and let something quiet and steady run in the room.\n"
          "Louder levels can whistle. Then answer w, or take the headphones off your head.")
    results = []
    try:
        for gain in LEVELS:
            print(f"\nNext: {db(gain)}, {hexs(build_gain(gain))}")
            if not await yes("Send?"):
                print("Stopping here.")
                break
            if not STATE.exists():
                STATE.write_text(json.dumps(before, indent=1) + "\n")
            if not await write_level(log, gain):
                results.append(f"{db(gain)}: not taken over")
                break
            heard = await ask("Compared with before: quieter, louder, same or whistling? [q/l/s/w] ")
            results.append(f"{db(gain)}: {heard or '?'}")
            if heard.startswith("w"):
                break
    except EOFError:
        raise
    except Exception as e:  # noqa: BLE001
        print(f"\nStopped: {e}")
    if STATE.exists():
        print(f"\nGoing back to {db(ORIGINAL)} …")
        await go_back(log)
    log("INFO", f"Results: {'; '.join(results) or 'nothing sent'}")


async def run_restart(log) -> None:
    before = await start(log)
    print(f"\nWill send {hexs(build_gain(TEST))} (transparency {db(ORIGINAL)} -> {db(TEST)}) and read it again after "
          "the headphones were in the case.")
    if not await yes("Continue?"):
        raise Stop("Cancelled, nothing was changed.")
    STATE.write_text(json.dumps(before, indent=1) + "\n")
    if await write_level(log, TEST):
        print("\nPut the headphones into the case and wait two minutes, so that they really switch off.\n"
              "Then take them out, connect them to this Mac and switch to transparency.")
        while True:
            await ask("Press Return when they are connected again … ")
            try:
                async with await session(log) as s:
                    after = await read_state(s)
                break
            except Exception as e:  # noqa: BLE001
                print(f"\nNot read yet: {e}")
        show(after)
        kept, stored = after["gain"] == TEST, after["stored"] != before["stored"]
        log("INFO", f"After the case: level {after['gain']}, stored {before['stored'] or '-'} -> {after['stored'] or '-'}")
        print("\n" + (f"The level is still {db(TEST)}" + (
            " and was stored: it survives switching off." if stored else
            ", but the stored value is the same as before: they probably never switched off.") if kept
            else f"The level reads {db(after['gain'])}: it did not survive."))
    print(f"\nGoing back to {db(ORIGINAL)} …")
    await go_back(log)
    print("The headphones store this the next time they switch off. Run 'check' after that: both levels should be 0.")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("cmd", choices=["check", "test", "levels", "restart", "restore"])
    args = ap.parse_args(argv)
    log = rc._open_log(Namespace(log=None))
    try:
        asyncio.run({"check": run_check, "test": run_test, "levels": run_levels, "restart": run_restart,
                     "restore": run_restore}[args.cmd](log))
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
