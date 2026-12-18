# AirReps Studio vs. FlyEQ: what could be ported

Read-only survey of [AirReps Studio](https://github.com/airpodsreplicas/airreps-studio) (MIT, TypeScript web app,
commit `9ac261b`, 2026-12-16), made 2026-12-16 to decide what FlyEQ ports. Nothing from it was sent to the buds.
Ported code or tables keep Studio's MIT copyright notice and get a credit in the README.

**Not a merge.** Studio is a browser app (Web Serial / Web Bluetooth, a macOS bridge); FlyEQ is native
(CoreBluetooth GATT on Apple, RFCOMM on Android). Each feature is a port, rebuilt in RaceKit and android/race with
fixtures, guarded by the allowlist, and every new write goes through the CLI test and the maintainer's approval
first (CLAUDE.md hard rules 3, 6, 7).

Risk: **none** = no command to the buds; **low** = a `0x2100 0F` settings write or a RAM/runtime command from Flycc
or the SDK; **medium** = an NVKEY write the SDK shows as a setting (rule 2 needs a clear source), or a chip family
we have no hardware for; **excluded** = against hard rules 1–2.

## 1. Airoha / Flycc (AB157x, AB1562): our chip

| Feature in Studio | Command | FlyEQ today | Risk | Verdict |
|---|---|---|---|---|
| Tap / hold / triple / five-tap actions L/R | `0x2100 0F` ids 4–7, 12–15 | shown read only ("More from the Earbuds") | low | **port** after one CLI test per id. Flycc hides them on AB1571AM; Studio lists ids 4/5/12–15 as ack-only on S865 865.10, so check on S705 that the value actually changes |
| In-ear sensitivity L/R (default 40 %) | ids 31, 32 | read only | low | **port**, same pattern as press sensitivity (verified) |
| Hey Siri, pop-up off, case chime, touch while worn, adaptive ANC, vivid transparency, head gestures (+ nod/shake accept), L/R adapt | ids 2, 3, 23, 30, 28, 29, 34, 35 | read only (2, 3, 23, 30, 28, 29, 34) | low | **port** one by one; id 2 drops the link briefly (our 2026-12-05 capture) |
| Multipoint / smart switching | ids 21, 36 | read only | low | port after a CLI test; Studio warns that `0xF204` is the AAC flag, not multipoint, never write it |
| Max: digital crown, ANC button, colour | ids 24, 25, 27 | 24/25 read only | low | port with the Max V3 TB tester (function test step) |
| Gyro calibrate / sync | ids 100, 101 | – | low | later, with head tracking testers; ack-only on 865.10 |
| **Find my earbuds** (ring / blink L, R, both) | `0x2C01` `[blink, ring, target]`, reply status 0 = ringing | – | low | **tested 2026-12-16: no effect on S705 705.59** (answered status 0, no tone; see protocol.md). Only worth it on models where Flycc rings them |
| Ambient noise / wind level readout | `0x0E15` type `03` / `02` (`0x0E18` on 1562) | – | low–medium | trace the handler in the CM4 dump for writes before any test (lesson from `0x0E13`) |
| Transparency / ANC runtime gain | `0x0E06 0F` | **done** (0.9.13) | – | ours is safer: Studio sends no target byte (our firmware trace: the handler then only answers) and persists by writing `0xE1E0` directly. Worth telling them |
| Ear-tip fit test | `0x0E13` `00 01` | **blocked** | excluded | our trace: `0x0E13` writes NVKEY `0xE300` byte 0. Never port; worth telling them |
| A2DP latency (normal / game ms) | NVKEY write `0xE440` | – | medium | rule 2: needs the SDK source to show it as a setting. Possible, not first |
| Voice prompt / chime volume | NVKEY write `0xE084` | – | medium | same as above |
| Rename the earbuds | NVKEY write `0xF203` (+ `0xF202`, `0x3901`) | planned P2 (sonabud) | medium | Studio's per-record name read-back and "factory name" guard are a good template |
| Settings backup / restore as a file | settings array + NVKEYs | we back up before each write | none–medium | the export part is free; restore = the writes above |
| iPhone identity check (S865) | NVKEY reads `0xFB00–FB18` | – | none (read) | only for Pro 3 V7 TB; serials are personal, drop the bytes like Studio does |
| ANC scene names per platform | labels for id 8 | ours: traffic / indoor / meditation | none | take `ANC_7X` names ("Original" for 2 on AB157x) |
| Firmware flashing (FOTA, iOS pop-up restore, Ultra builds), Max layout check | `0x1C..`, `0x04..` | – | **excluded** | hard rule 1 |
| NVKEY inspector, firmware dumper, packet console | `0x0A00/01`, `0x0403` | CLI only | **excluded** (writes) | reads stay in `tools/` and airoha-lab |
| Serial numbers, model number, identity repair | NVKEY writes `0xFB01/02/17/18` | – | **excluded** | hard rule 2, and a unit's identity is not a setting |

## 2. Other chip families (no hardware here)

| Family | What Studio does | FlyEQ today | Verdict |
|---|---|---|---|
| **Huilian** (StarFun, `0xC0`, LFSR handshake, CRC-8/CRC-16; SPP or GATT `FFF0`) | info + battery, noise modes, spatial, in-ear, game mode, pop-up, voice wake, gestures, conversation awareness, loud sound reduction, presets, live custom EQ + pre-gain, flash-saved EQ (SLEQ v2), 3×3 hearing assistance, rename, OTA | detected, "not supported yet"; Android read test (`C0 03/05/09/59`) | **largest gain.** Stage 1: read only (info, battery, settings) on all three platforms from Studio's driver; stage 2: RAM/settings writes through testers' function tests; flash EQ and OTA stay out |
| **HR** (BullSuper, `AT+…` over SPP, Airoha 1562/1563) | battery, noise mode, **ANC and transparency strength 0–100**, EQ preset, key mapping + ANC cycle mask, press sensitivity, in-ear, voice wake, game mode, pop-up, head gestures, serials, OTA | Android `AT+CB` check only | stage 1 read only (`AT+CC`, `CE`, `CF`, `CG`, `CH`, …), then settings writes with testers. Android only (SPP); the Apple path needs a GATT route first. Serials and OTA stay out |
| **Bluetrum** (BT892x/893x, "Pro 3 SE / XiaoBai", ASCII over SPP) | live 12-band EQ (RAM), ANC (save flag masked), mic/AEC gains, FOTA | unknown chip | new; only if testers show up. Android only (SPP) |

## 3. App-only features (no commands, no risk)

| Studio | FlyEQ | Verdict |
|---|---|---|
| Sound check lab: L/C/R balance chime, noise profiles for ANC/seal checks, 20 Hz–20 kHz sweep, single tones, reference loop with EQ preview | hearing test tones, Find My Sound | **ported** on Apple (`RaceKit/SoundCheck.swift`, Settings › Sound › Sound Check; noise bit-exact with Studio, `shared/fixtures/sound-check.json`). Reference loop with EQ preview **deliberately not ported** (2026-12-18): FlyEQ already plays the real EQ on the buds live via `0x0E03`, so a software EQ preview would only stack on top of it, and judging an EQ works better with your own music (Find My Sound). Not yet: Android (AudioTrack) |
| QC / share card of the earbuds | preset share card | maybe, low priority |
| Curated EQ profiles, share codes | gallery, QR/link, AirReps code import (done) | done |
| Connection help per OS | setup | compare texts, take what helps |

## 4. FlyEQ has, Studio does not

Native iOS / macOS (menu bar, widgets) / Android apps without a browser; slots 1–4 with factory-tuning fit;
personal tuning (hearing test); Find My Sound; battery history; preset gallery with "Best Match"; QR presets.

## Suggested order

1. ~~Find my earbuds~~: silent on S705, dropped for AB1571AM.
2. ~~Press and hold (6/7)~~: stored on S705 but the press behaviour follows the iPhone/Mac Bluetooth settings (AACP), so no effect; dropped. Double/triple/five taps and in-ear sensitivity: no effect on S705 (no firmware case / not present).
3. ~~Sound check lab~~: done on iOS/macOS (balance, noise, sweep, tones). Reference loop deliberately not ported; Android still open.
4. ~~Huilian read only, then HR read only~~: Mac read tests over SPP (2026-12-17) with the already approved reads only; decoding from Studio (battery order, charging bit, HR `CE`). iOS can't open SPP. Next: more reads only after approval.
5. Later, each after its own approval: the toggles from §1, rename, A2DP latency / chime volume.
