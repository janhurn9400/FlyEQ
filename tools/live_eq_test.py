#!/usr/bin/env python3
"""LISTENING TEST, Max V3 TB only: does a live EQ (`0x0E03`) reach both ear cups?

FlyEQ sends it to the main cup only. On 2026-12-30 one side stayed louder until the EQ was saved on both cups, so the
firmware probably does not pass it on. This test sends one harmless curve (everything 8 dB quieter) first the way FlyEQ
does, then also to the second cup through the relay `0x0D01`, and asks what you hear. Afterwards the EQ that was chosen
before is selected again (`0x0900`), which replaces the curve on both cups.

`0x0E03` changes RAM only; nothing is stored. Through the relay it is new: it is sent only after you agree here.
The file has its own allowlist: reading, this one curve, and selecting the EQ that was playing.

    tools/.venv/bin/python tools/live_eq_test.py

Quit FlyEQ and Flycc first (Mac and iPhone) and play music at a normal volume.
"""

from __future__ import annotations

import asyncio
import sys
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import airoha_peq  # noqa: E402
import popup_test as pt  # noqa: E402
import race_cli as rc  # noqa: E402
from parse_pklg import decode_race, hexs, looks_like_race  # noqa: E402

QUIET_DB = -8.0
Stop = pt.Stop
CURVE = rc.encode(rc.CMD, rc.ID_PEQ_REALTIME, airoha_peq.realtime_payload([airoha_peq.Band(1000, 0, 1.0)], QUIET_DB))
READS = (rc.request_info(), rc.request_settings(), rc.encode(rc.CMD, rc.ID_TARGETS), rc.encode(rc.CMD, rc.ID_EQ_CURRENT, b"\0\0"))


def relayed(partner: bytes) -> bytes:
    return rc.encode(rc.CMD, rc.ID_RELAY, partner + CURVE)


def select(group: int) -> bytes:
    return rc.encode(rc.CMD, rc.ID_EQ_SELECT, bytes([0, 0, group]))


class LiveSession(pt.PopupSession):
    allowed: tuple = ()     # the relayed curve and the way back, once the headphones named cup and EQ

    async def send(self, frame: bytes) -> None:
        if frame not in (*READS, CURVE, *self.allowed):
            raise RuntimeError(f"Blocked: {hexs(frame)}")
        # In pieces like race_cli and the apps: the Max drops long frames sent at once.
        for i in range(0, len(frame), self.PIECE):
            await self.client.write_gatt_char(self.tx, frame[i:i + self.PIECE], response=len(frame) > self.PIECE)
        self.log("TX", "live EQ test", frame)


async def ask(text: str) -> str:
    return (await asyncio.to_thread(input, text)).strip().lower()


async def yes(text: str) -> bool:
    return await ask(f"{text} [y/N] ") in ("y", "yes", "j", "ja")


async def command(s, frame: bytes) -> bytes:
    cid = decode_race(frame).cmd_id
    return bytes((await s.request(frame, lambda p: p.cmd_id == cid and p.rtype == rc.RSP)).payload)


async def hear(s, step: str) -> str:
    names = {"l": "left louder", "r": "right louder", "b": "both the same", "?": "not sure"}
    while (a := await ask("What do you hear? l = left louder, r = right louder, b = both the same, ? = not sure: ")) not in names:
        pass
    s.log("INFO", f"{step}: {names[a]}")
    return a


async def restore(s, group: int) -> bool:
    for _ in range(3):
        try:
            await command(s, select(group))
            if (await command(s, READS[3]))[3] == group:
                return True
        except (asyncio.TimeoutError, IndexError):
            pass
        await s.wait(1)
    return False


async def test(s) -> str:
    if not pt.is_max(await s.read_info()):
        raise Stop("These are not Max V3 TB headphones. Nothing was sent.")
    targets = await command(s, READS[2])
    if len(targets) < 4 or targets[-4:-2] == b"\0\0":
        raise Stop("The second ear cup did not answer. Nothing was sent.")
    current = await command(s, READS[3])
    if len(current) < 4 or not 1 <= current[3] <= 9:
        raise Stop("The headphones do not say which EQ is chosen. Nothing was sent.")
    partner, group = targets[-4:-2], current[3]
    s.allowed = (relayed(partner), select(group))
    if not await yes(f"\nEQ {group} is chosen. Step 1 sends a curve that is {-QUIET_DB:.0f} dB quieter, the way FlyEQ does. Is music playing?"):
        raise Stop("Nothing was sent.")
    try:
        # A preset switch first: what plays now may be a live curve FlyEQ left on one cup.
        if not await restore(s, group):
            raise Stop("The EQ could not be selected.")
        await s.wait(1)
        ack = await command(s, CURVE)
        if ack[:1] != b"\0":
            raise Stop(f"Refused ({hexs(ack)}). The headphones take a live EQ only while music plays.")
        one = await hear(s, "main cup only")
        if not await yes("Step 2 sends the same curve to the second ear cup as well (new, RAM only). Continue?"):
            raise Stop("Step 2 was not sent.")
        try:
            rsp = await s.request(relayed(partner), lambda p: p.cmd_id == rc.ID_RELAY and p.rtype == rc.IND, timeout=8)
            d = bytes(rsp.payload)
            inner = decode_race(d[2:]) if len(d) >= 8 and looks_like_race(d[2:]) else None
            answer = f"0x{inner.cmd_id:04X} {hexs(bytes(inner.payload))}" if inner else hexs(d)
        except asyncio.TimeoutError:
            answer = "none"
        s.log("INFO", f"answer of the second cup: {answer}")
        both = await hear(s, "both cups")
    finally:
        back = await restore(s, group)
        print(f"\nEQ {group} is chosen again." if back else
              f"\nThe way back was not confirmed. Choose another EQ and then EQ {group} again in FlyEQ.")
    await hear(s, "after the test")
    if one in "lr" and both == "b":
        return "FlyEQ's way reaches one cup only, the relay reaches both: the fix works."
    if one == "b":
        return "The live EQ reached both cups this time."
    return "No clear result, the log has the details."


async def main() -> int:
    log = rc.Log(rc.ROOT / "captures" / f"live-eq-test-{datetime.now():%Y%m%d-%H%M%S}.jsonl")
    log.quiet = True
    try:
        async with await pt.session(log, LiveSession) as s:
            result = await test(s)
        log("INFO", f"result: {result}")
        print(f"\n{result}\nLog: {log.path}")
        return 0
    except (Stop, RuntimeError, asyncio.TimeoutError) as e:
        print(f"\n{e or 'No answer from the headphones.'}")
        return 1
    finally:
        log.close()


if __name__ == "__main__":
    try:
        sys.exit(asyncio.run(main()))
    except KeyboardInterrupt:
        sys.exit("\nStopped. If one side is louder now: choose another EQ in FlyEQ and then yours again.")
