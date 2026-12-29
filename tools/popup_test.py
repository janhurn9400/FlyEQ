#!/usr/bin/env python3
"""WRITE TESTS, Max V3 TB only: the iOS connection pop-up (setting 3) off and on again, and the colour (setting 27)
from 7 to 0 and back to 7. The colour decides which model the pop-up signal names: 0-4 first model, 5-9 USB-C model.
Also the lasting colour correction from 7 (blue) to 6 (starlight), and its way back.

Both use the ordinary Flycc settings write `0x2100 / 0F 03 00 00 <value>` (docs/protocol.md, "Connection
pop-up"), approved by the user on 2026-12-28 for this file only. It has its own, narrower allowlist:
reading, and these five frames. Nothing else can leave it; `race_cli.py` and the apps still refuse both settings.

    tools/.venv/bin/python tools/popup_test.py check     # read only
    tools/.venv/bin/python tools/popup_test.py signal    # only listen: who sends the pop-up signal? (60 s)
    tools/.venv/bin/python tools/popup_test.py test      # off, look at the iPhone, on again
    tools/.venv/bin/python tools/popup_test.py restore   # on again, if "test" was interrupted
    tools/.venv/bin/python tools/popup_test.py color     # colour 0, look at the iPhone, colour 7 again
    tools/.venv/bin/python tools/popup_test.py color-restore   # colour 7 again, if "color" was interrupted
    tools/.venv/bin/python tools/popup_test.py starlight       # colour 7 (blue) -> 6 (starlight), stays
    tools/.venv/bin/python tools/popup_test.py starlight-undo  # colour 6 -> 7, as delivered

Quit FlyEQ and Flycc first (Mac and iPhone): the control channel is exclusive.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import struct
import sys
import time
from argparse import Namespace
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import race_cli as rc  # noqa: E402
from parse_pklg import decode_race, hexs  # noqa: E402

SETTING_POPUP = 0x03
ON, OFF = 0, 1
MAX_PROJECT, MAX_CHIP, FLAG_POPUP = 0x81, 0x05, 0x10   # info answer: bytes 1, 5 and flags2 (byte 7) bit 4
KEY_POPUP = 0xFB03
# Turning the pop-up on also stores 1 here if it holds something else (firmware 0x2804A918). The test only starts
# when it is 1 already, so that switching back leaves everything as it was.
KEY_SIDE = 0xFC04
# Not 0 = the headphones hold the pop-up signal back (firmware 0x28052828; probably "in the case"). Read only.
KEY_HOLD = 0xFB1B
STATE = rc.ROOT / "captures" / "popup-test-state.json"

SETTING_COLOR, KEY_COLOR, FLAG_COLOR = 0x1B, 0xFC05, 0x40   # flags2 bit 6: ten colours instead of five
# Approved for one pair only: from 7 (USB-C model) to 0 (first model) and back.
COLOR_TEST, COLOR_ORIGINAL = 0, 7
COLOR_STATE = rc.ROOT / "captures" / "color-test-state.json"
# Lasting correction, approved separately: 6 = starlight, same model (USB-C) as 7 = blue, so no switch between models.
COLOR_STARLIGHT = 6
STARLIGHT_BACKUP = rc.ROOT / "captures" / "color-starlight-backup.json"
# About 1 s after a change between the two models the firmware does something else, probably a restart. The value is
# therefore read back over a new connection, tried this often with this pause (seconds).
COLOR_TRIES, COLOR_PAUSE = 15, 4.0


class Stop(Exception):
    """The test ends here, with a message for the user."""


def build_popup(value: int) -> bytes:
    if value not in (ON, OFF):
        raise ValueError(f"invalid pop-up value {value}")
    return rc.encode(rc.CMD, rc.ID_VENDOR, bytes([rc.SUB_SET, SETTING_POPUP, 0, 0, value]))


def build_color(value: int) -> bytes:
    if value not in (COLOR_TEST, COLOR_STARLIGHT, COLOR_ORIGINAL):
        raise ValueError(f"colour {value} is not approved")
    return rc.encode(rc.CMD, rc.ID_VENDOR, bytes([rc.SUB_SET, SETTING_COLOR, 0, 0, value]))


def _is_nvkey_read(frame: bytes) -> bool:
    return any(frame == rc.request_nvkey(key) for key in (KEY_POPUP, KEY_SIDE, KEY_HOLD, KEY_COLOR))


def check_frame(frame: bytes) -> bool:
    """Everything this test may send."""
    return frame in (rc.request_info(), rc.request_settings(), build_popup(ON), build_popup(OFF),
                     build_color(COLOR_TEST), build_color(COLOR_STARLIGHT), build_color(COLOR_ORIGINAL)) \
        or _is_nvkey_read(frame)


class PopupSession(rc.Session):
    async def __aenter__(self):
        """Also fine on a session `session()` has already opened."""
        return self if self.client and self.client.is_connected else await super().__aenter__()

    async def __aexit__(self, *exc):
        """Only disconnect. Turning notifications off first fails on the Max ("Unknown error"), and trouble while
        closing must never hide a result or break off the test."""
        try:
            if self.client and self.client.is_connected:
                await self.client.disconnect()
        except Exception as e:  # noqa: BLE001
            self.log("WARN", f"Closing: {type(e).__name__}: {e}")

    async def send(self, frame: bytes) -> None:
        if not check_frame(frame):
            raise RuntimeError(f"Blocked: {hexs(frame)}")
        no_resp = "write-without-response" in self.tx.properties
        await self.client.write_gatt_char(self.tx, frame, response=not no_resp)
        self.log("TX", f"CMD  {rc.describe(decode_race(frame))[0]}", frame)


def is_max(info: bytes) -> bool:
    return len(info) > 7 and info[1] == MAX_PROJECT and info[5] == MAX_CHIP


async def nvkey(s, key: int) -> bytes:
    rsp = await s.request(rc.request_nvkey(key), lambda p: p.cmd_id == rc.ID_NVKEY_READ and p.rtype == rc.RSP)
    d = bytes(rsp.payload)
    n = struct.unpack_from("<H", d)[0] if len(d) >= 2 else 0
    return d[2:2 + n]


async def read_state(s) -> dict:
    """Model check, then everything the test compares. Read only."""
    info = await s.read_info()
    if not is_max(info):
        raise Stop(f"These are not Max V3 TB headphones (info {hexs(info)}). Nothing was changed.")
    settings = await s.read_settings()
    return {"offered": bool(info[7] & FLAG_POPUP), "ten_colors": bool(info[7] & FLAG_COLOR),
            "color": settings[SETTING_COLOR] if len(settings) > SETTING_COLOR else None,
            "color_key": (await nvkey(s, KEY_COLOR)).hex(), "settings": settings.hex(),
            "popup": settings[SETTING_POPUP] if len(settings) > SETTING_POPUP else None,
            "popup_key": (await nvkey(s, KEY_POPUP)).hex(), "side_key": (await nvkey(s, KEY_SIDE)).hex()}


def why_not(state: dict) -> str | None:
    """Reason not to start the write test, None if everything is as expected."""
    if not state["offered"]:
        return "The headphones do not offer the pop-up switch."
    if state["popup"] != ON:
        return f"The pop-up setting reads {state['popup']}, expected {ON} (on)."
    if state["side_key"] != "01":
        return f"0x{KEY_SIDE:04X} reads '{state['side_key']}', expected 01: switching back on would change it."
    return None


async def set_popup(s, value: int, settle: float = 1.0) -> tuple[bool, bytes]:
    """Write and read back. A missing answer is no error by itself: only the value read back counts."""
    try:
        rsp = await s.request(build_popup(value), lambda p: p.cmd_id == rc.ID_VENDOR and p.rtype == rc.RSP
                              and p.payload[:2] == bytes([rc.SUB_SET, SETTING_POPUP]))
        s.log("INFO", f"Answer: {hexs(bytes(rsp.payload))}")
    except asyncio.TimeoutError:
        s.log("WARN", "No answer to the write, reading back.")
    await s.wait(settle)
    after = await s.read_settings()
    return len(after) > SETTING_POPUP and after[SETTING_POPUP] == value, after


async def switch_off(s, before: dict, settle: float = 1.0) -> None:
    ok, after = await set_popup(s, OFF, settle)
    s.log("INFO", f"Changed settings: {rc._fmt_diff(rc.settings_diff(bytes.fromhex(before['settings']), after))}")
    if not ok:
        raise Stop("The headphones did not take over 'off'. Run 'restore' to be safe.")


async def switch_on(s, before: dict, settle: float = 1.0) -> dict:
    ok, _ = await set_popup(s, ON, settle)
    if not ok:
        raise Stop("The pop-up does not read 'on' yet. Run 'restore' again.")
    after = await read_state(s)
    diff = rc.settings_diff(bytes.fromhex(before["settings"]), bytes.fromhex(after["settings"]))
    s.log("INFO", f"Compared with the start: {rc._fmt_diff(diff)}")
    if after["side_key"] != before["side_key"]:
        raise Stop(f"0x{KEY_SIDE:04X} changed: {before['side_key']} -> {after['side_key']}.")
    return after


def show(state: dict) -> None:
    names = {ON: "on", OFF: "off"}
    print(f"\nPop-up: {names.get(state['popup'], state['popup'])}   (setting 3 = {state['popup']}, "
          f"0x{KEY_POPUP:04X} = {state['popup_key'] or '-'}, 0x{KEY_SIDE:04X} = {state['side_key'] or '-'})\n"
          f"Colour: {state['color']}   (setting 27, 0x{KEY_COLOR:04X} = {state['color_key'] or '-'})")


async def session(log, kind=PopupSession) -> PopupSession:
    """Open session with the connected Max; other connected earbuds are only asked for their info. `kind` is the
    session class, whose allowlist applies (transparency_test.py brings its own)."""
    for d in list(await rc.connected_race_devices()):
        s = kind(Namespace(address=d.address, timeout=15), log)
        try:
            await s.__aenter__()
            if is_max(await s.read_info()):
                return s
        except Exception as e:  # noqa: BLE001
            log("WARN", f"{d.name or d.address}: {type(e).__name__}: {e}")
        await s.__aexit__()
    raise Stop("No Max V3 TB found. Connect them to this Mac, quit FlyEQ and Flycc, then try again.")


APPLE = 0x004C
# Model bytes in the pop-up signal. A Max V3 TB sends 1f 20 (USB-C model, seen 2026-12-28 on leaving the case); its
# firmware template holds 0a 20 (first model).
SIGNAL_MODELS = {b"\x0a\x20": "MAX, first model", b"\x1f\x20": "MAX, USB-C model", b"\x14\x20": "Pro 2"}


def signal_model(manufacturer: dict[int, bytes]) -> str | None:
    """Model named by a pop-up signal (Apple data type 07: length, 1 byte, model), None for anything else."""
    d = manufacturer.get(APPLE, b"")
    if len(d) < 5 or d[0] != 0x07:
        return None
    model = SIGNAL_MODELS.get(bytes(d[3:5]), f"other model ({d[3:5].hex(' ')})")
    if d[1] == 0x0F and len(d) >= 11:
        # Short form: names the sender's Bluetooth address. The Max sends it too, with the Pro 2's model bytes.
        return f"short signal, {model}, from {d[5:11].hex(':').upper()}"
    return model


def report_repeats(scanner) -> bool:
    """macOS merges repeated signals of a device unless asked not to, and bleak has no option for it: start the same
    scan again with that wish. False if this bleak version looks different inside (counts are too low then)."""
    try:
        from CoreBluetooth import CBCentralManagerScanOptionAllowDuplicatesKey as key

        scanner._backend._manager.central_manager.scanForPeripheralsWithServices_options_(None, {key: True})
        return True
    except (ImportError, AttributeError):
        return False


async def run_signal(log, seconds: float = 60) -> None:
    """Listen for pop-up signals: each different one once, then how often and how long it came. Connects to nothing,
    sends nothing to the buds."""
    from bleak import BleakScanner

    seen: dict[tuple[str, bytes], list[float]] = {}   # (model, data) -> [count, first, last]
    start = time.monotonic()

    def found(_device, adv) -> None:
        model = signal_model(adv.manufacturer_data or {})
        if model is None:
            return
        d, now = bytes(adv.manufacturer_data[APPLE]), time.monotonic() - start
        entry = seen.setdefault((model, d), [0, now, now])
        entry[0] += 1
        entry[2] = now
        if entry[0] == 1:
            log("RX", f"Pop-up signal: {model}, {adv.rssi} dBm", d)

    print(f"Listening for {seconds:.0f} s. Take the earbuds or headphones out of the case.")
    async with BleakScanner(detection_callback=found) as scanner:
        if not report_repeats(scanner):
            log("WARN", "macOS merges repeated signals: the counts and times below are too low.")
        await asyncio.sleep(seconds)
    print()
    for (model, d), (count, first, last) in sorted(seen.items(), key=lambda e: e[1][1]):
        log("INFO", f"{first:5.1f} s to {last:5.1f} s, {count:.0f} times: {model}", d)
    hits = sum(int(e[0]) for (model, _), e in seen.items() if model.startswith("MAX"))
    print(f"\nPop-up signal with the Max model: {f'yes, received {hits} times' if hits else 'not received'}")


async def ask(text: str) -> str:
    return (await asyncio.to_thread(input, text)).strip().lower()


async def run_check(log) -> None:
    async with await session(log) as s:
        state = await read_state(s)
        hold = (await nvkey(s, KEY_HOLD)).hex()
    show(state)
    print(f"Pop-up signal held back: {({'00': 'no', '01': 'yes'}).get(hold, 'unknown')}   (0x{KEY_HOLD:04X} = {hold or '-'})")
    why = why_not(state)
    print(f"Write test possible: {'yes' if why is None else 'no. ' + why}")
    why = why_no_color(state)
    print(f"Colour test possible: {'yes' if why is None else 'no. ' + why}")


def no_open_test() -> None:
    if STATE.exists():
        raise Stop("An earlier pop-up test was not finished. Run 'restore' first.")
    if COLOR_STATE.exists():
        raise Stop("An earlier colour test was not finished. Run 'color-restore' first.")


def why_no_color(state: dict) -> str | None:
    if not state["ten_colors"]:
        return "The headphones do not offer the USB-C colours."
    if state["color"] != COLOR_ORIGINAL:
        return f"The colour reads {state['color']}, this test is only approved for {COLOR_ORIGINAL}."
    if state["popup"] != ON:
        return "The pop-up is not on, the test would show nothing."
    return None


async def send_color(log, value: int) -> None:
    """Write once. No answer, or a lost connection, is no error by itself: only the value read back counts."""
    async with await session(log) as s:
        try:
            rsp = await s.request(build_color(value), lambda p: p.cmd_id == rc.ID_VENDOR and p.rtype == rc.RSP
                                  and p.payload[:2] == bytes([rc.SUB_SET, SETTING_COLOR]))
            log("INFO", f"Answer: {hexs(bytes(rsp.payload))}")
        except Exception as e:  # noqa: BLE001
            log("WARN", f"No answer to the write ({type(e).__name__}), reading back.")


async def read_back(log) -> dict:
    """State over a new connection, waiting for the headphones to come back."""
    print("Waiting for the headphones to come back. If they do not connect to this Mac by themselves, connect them.")
    for left in range(COLOR_TRIES, 0, -1):
        await asyncio.sleep(COLOR_PAUSE)
        try:
            async with await session(log) as s:
                return await read_state(s)
        except Exception as e:  # noqa: BLE001
            if left == 1:
                raise Stop(f"The headphones could not be read again: {e}") from e
    raise AssertionError


async def run_color_restore(log) -> None:
    if not COLOR_STATE.exists():
        raise Stop("No interrupted colour test found, nothing to restore.")
    before = json.loads(COLOR_STATE.read_text())
    async with await session(log) as s:
        after = await read_state(s)
    if after["color"] != COLOR_ORIGINAL:
        await send_color(log, COLOR_ORIGINAL)
        after = await read_back(log)
    if after["color"] != COLOR_ORIGINAL or after["color_key"] != before["color_key"]:
        raise Stop(f"The colour reads {after['color']} (0x{KEY_COLOR:04X} = {after['color_key']}), "
                   f"expected {COLOR_ORIGINAL} ({before['color_key']}). Run 'color-restore' again.")
    diff = rc.settings_diff(bytes.fromhex(before["settings"]), bytes.fromhex(after["settings"]))
    log("INFO", f"Compared with the start: {rc._fmt_diff(diff)}")
    COLOR_STATE.rename(COLOR_STATE.with_name(f"color-test-{datetime.now():%Y%m%d-%H%M%S}.json"))
    show(after)
    print(f"Done: the colour is {COLOR_ORIGINAL} again, as before the test.")


async def run_color(log) -> None:
    no_open_test()
    async with await session(log) as s:
        before = await read_state(s)
    show(before)
    if why := why_no_color(before):
        raise Stop(f"{why} Nothing was changed.")
    print(f"\nWill send {hexs(build_color(COLOR_TEST))} (colour {COLOR_TEST}, first model).\n"
          "The headphones will probably restart or disconnect, and may show up as another model until the test is over.")
    if await ask("Continue? [y/N] ") not in ("y", "yes", "j", "ja"):
        raise Stop("Cancelled, nothing was changed.")
    COLOR_STATE.write_text(json.dumps(before, indent=1) + "\n")
    await send_color(log, COLOR_TEST)
    after = await read_back(log)
    show(after)
    if after["color"] != COLOR_TEST:
        raise Stop(f"The headphones did not take over colour {COLOR_TEST}.")
    print("\nNow put the headphones into the case and wait until they are asleep. Keep the iPhone unlocked next to them.")
    await ask("Press Return, then take them out and watch the iPhone … ")
    try:
        await run_signal(log)
    except Exception as e:  # noqa: BLE001
        log("WARN", f"Listening failed: {type(e).__name__}: {e}")
    print("\nThen connect the headphones to this Mac again.")
    while True:
        await ask(f"Press Return to set the colour back to {COLOR_ORIGINAL} … ")
        try:
            await run_color_restore(log)
            return
        except Exception as e:  # noqa: BLE001
            print(f"\nNot restored yet: {e}")


async def change_color(log, start: int, target: int) -> None:
    """Lasting change between blue and starlight: read and back up, ask, write once, read back, compare."""
    no_open_test()
    async with await session(log) as s:
        before = await read_state(s)
    show(before)
    if before["color"] == target:
        print(f"The colour is {target} already, nothing to do.")
        return
    if not before["ten_colors"]:
        raise Stop("The headphones do not offer the USB-C colours. Nothing was changed.")
    if before["color"] != start or before["color_key"] != f"{start:02x}":
        raise Stop(f"The colour reads {before['color']} (0x{KEY_COLOR:04X} = {before['color_key'] or '-'}), "
                   f"expected {start}. Nothing was changed.")
    print(f"\nWill send {hexs(build_color(target))} (colour {start} -> {target}).")
    if await ask("Continue? [y/N] ") not in ("y", "yes", "j", "ja"):
        raise Stop("Cancelled, nothing was changed.")
    if target == COLOR_STARLIGHT:
        STARLIGHT_BACKUP.write_text(json.dumps(before, indent=1) + "\n")
    await send_color(log, target)
    after = await read_back(log)
    show(after)
    diff = rc.settings_diff(bytes.fromhex(before["settings"]), bytes.fromhex(after["settings"]))
    log("INFO", f"Compared with the start: {rc._fmt_diff(diff)}")
    if after["color"] != target or after["color_key"] != f"{target:02x}":
        raise Stop(f"The headphones did not take over colour {target}.")
    print(f"Done: the colour is {target}. iPhone and Mac may show the old picture until the next connection.")


async def run_starlight(log) -> None:
    await change_color(log, COLOR_ORIGINAL, COLOR_STARLIGHT)


async def run_starlight_undo(log) -> None:
    await change_color(log, COLOR_STARLIGHT, COLOR_ORIGINAL)


async def run_restore(log) -> None:
    if not STATE.exists():
        raise Stop("No interrupted test found, nothing to restore.")
    before = json.loads(STATE.read_text())
    async with await session(log) as s:
        after = await switch_on(s, before)
    STATE.rename(STATE.with_name(f"popup-test-{datetime.now():%Y%m%d-%H%M%S}.json"))
    show(after)
    print("Done: the pop-up is on again, as before the test.")


async def run_test(log) -> None:
    no_open_test()
    async with await session(log) as s:
        before = await read_state(s)
        show(before)
        if why := why_not(before):
            raise Stop(f"{why} Nothing was changed.")
        print(f"\nWill send {hexs(build_popup(OFF))} (pop-up off).")
        if await ask("Continue? [y/N] ") not in ("y", "yes", "j", "ja"):
            raise Stop("Cancelled, nothing was changed.")
        STATE.write_text(json.dumps(before, indent=1) + "\n")
        await switch_off(s, before)
    print("\nThe pop-up is OFF now. Do on the iPhone what normally makes it appear, and see whether it stays away.\n"
          "Then connect the headphones to this Mac again.")
    while True:
        await ask("Press Return to switch the pop-up back on … ")
        try:
            await run_restore(log)
            return
        except Exception as e:  # noqa: BLE001
            print(f"\nNot restored yet: {e}")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("cmd", choices=["check", "signal", "test", "restore", "color", "color-restore",
                                    "starlight", "starlight-undo"])
    args = ap.parse_args(argv)
    log = rc._open_log(Namespace(log=None))
    try:
        asyncio.run({"check": run_check, "signal": run_signal, "test": run_test, "restore": run_restore,
                     "color": run_color, "color-restore": run_color_restore,
                     "starlight": run_starlight, "starlight-undo": run_starlight_undo}[args.cmd](log))
        return 0
    except (KeyboardInterrupt, EOFError):
        print("\nStopped.")
    except Exception as e:  # noqa: BLE001
        print(f"\n{e if isinstance(e, Stop) else f'{type(e).__name__}: {e}'}")
    finally:
        log.close()
    if STATE.exists():
        print("The pop-up may still be off. Switch it back on with: tools/.venv/bin/python tools/popup_test.py restore")
    if COLOR_STATE.exists():
        print("The colour may still be changed. Set it back with: "
              "tools/.venv/bin/python tools/popup_test.py color-restore")
    return 1


if __name__ == "__main__":
    sys.exit(main())
