# RACE protocol – FlyEQ (AB1571AM)

Status legend: **observed** = seen once in the Flycc capture, **hypothesis** = assumed, not confirmed yet.
At first we sent **only read commands** (`0x2100` `09` and `0A`), with `tools/race_cli.py` on 2026-12-03. Log: `captures/live-20261203-212938.jsonl`.

Sources:
- **Capture** `captures/mitschnitt.pklg` (iOS/Flycc), notes in `captures/NOTES.md`
- **sonabud** `PROTOCOL.md` section 11 (github.com/cherifad/sonabud, as of 2026-12-02): Flycc 2.0.35 (Android) decompiled, tested on AB1571AM buds. Where it contradicts the iOS capture, the capture wins.

Capture details: 2026-12-03, iPhone17,1 / iOS, buds firmware `V310.1.705.59`, notes in `captures/NOTES.md`.

**How to read this.** This is the working reference for Airoha's RACE protocol as used by these earbuds — what is confirmed, what is still a guess, and every byte FlyEQ is allowed to send. Entries are dated and tagged **observed** / **hypothesis** / **verified**; where sources disagree, the on-device capture wins. The implementations live in [`RaceKit/`](../RaceKit) (Swift) and [`android/race/`](../android/race) (Kotlin), both tested against the shared vectors in [`shared/fixtures/`](../shared/fixtures), with [`tools/race_cli.py`](../tools) for on-device tests. If you only read one section, read **[Approved write commands](#approved-write-commands)** — it is the allowlist; nothing outside it is ever sent.

### Contents

**Start here**
- [Approved write commands](#approved-write-commands) — the allowlist: every write, its frame, approval date and how it was verified

**Transport & framing**
- [Connecting from the Mac](#connecting-from-the-mac-verified-2026-12-03) · [iOS transport](#ios-transport-observed) · [RACE framing](#race-framing-observed-matches-ernw) · [RACE IDs in use](#race-ids-in-use) · [Connection sequence](#connection-sequence-flycc-observed)

**The `0x2100` sub-protocol** (settings, battery, presets)
- [Overview](#sub-protocol-in-0x2100) · [`0x0F` set a setting](#0x0f-set-a-setting-observed--sonabud) · [`0x0D` status push / battery](#0x0d-status-push-battery-among-others-sonabud-matches-the-capture) · [`0x09` device info](#0x09-device-info-observed) · [`0x0A` read all settings](#0x0a-read-all-settings-hypothesis)

**Custom EQ**
- [Research status & SDK analysis](#custom-eq--research-status-2026-12-03) · [Listening tests](#listening-test-1-2026-12-03-2246) · [Factory tuning](#factory-tuning-peq-read-2026-12-04) · [Flycc "Save" comparison](#comparison-with-flycc-android-hci-snoop-2026-12-05) · [Further settings](#further-settings-from-flycc-android-capture-2026-12-05) · [Engineering mode](#flycc-engineering-mode-resources--airoha-sdk-2026-12-08) · [Ear tip fit test](#ear-tip-fit-test-0x0e13-not-supported-on-ab1571am-tested-2026-12-08) · [Read-only SDK commands](#read-only-sdk-commands-candidates-for-ab157x-sdk-review-2026-12-08-nothing-sent) · [EQ level](#custom-eq-level-2026-12-04)

**Chips & other earbuds**
- [Chip detection](#chip-detection-and-other-earbuds-2026-12-04) · [Chip tiers & diagnostics](#chip-tiers-diagnostics-export-and-sdk-commands-of-other-chips-2026-12-04) · [Recognising the model on one chip](#recognising-the-model-on-one-chip-2026-12-13-from-airreps-studio-mit) · [Chip landscape](#chip-landscape-of-the-clones-airreps-community-as-of-2026-12-05) · [HR builds](#hr-builds-bullsuper-app-airoha-with-at-commands-apk-analysis-2026-12-05) · [Huilian / StarFun](#huilian-earbuds-starfun-no-race-research-2026-12-05) · [Unsupported headphones](#reports-about-headphones-flyeq-cant-support-2026-12-13)

**[Open questions](#open-questions)**

## Approved write commands

Every write command is approved by the maintainer one by one and added to both allowlists: `RaceKit/Sources/RaceKit/OutgoingGuard.swift` and `tools/race_cli.py` (`check_outgoing`). Everything else is blocked.

| Command | Frame | Approved | Tested on the buds |
|---|---|---|---|
| Set noise control | `05 5A 07 00 00 21 0F 09 00 00 <1–4>` | 2026-12-03 | **verified 2026-12-03**: ANC→transparency→ANC audible, each OK and index 9 read back correctly, no other changes (`captures/live-20261203-215359.jsonl`) |
| Set EQ preset | `05 5A 07 00 00 21 0F 0A 00 00 <0–4>` | 2026-12-03 | **verified 2026-12-03**: Ultra Bass→Pure Voice→Ultra Bass audible, OK, index 10 correct, then back to the initial state (`captures/live-20261203-215642.jsonl`) |
| Custom EQ live (`0x0E03` DSP_REALTIME_PEQ, real time only, no NVKEY/flash) | `05 5A <len> 0E 03 \| 00 \| blocks u16 \| 00 00 \| per block: rate ID (1/2) u16, short count u16, shorts` – built only by `airoha_peq.py`, the guard checks the structure | 2026-12-03 | **verified 2026-12-03**: 100 Hz +9 dB Q 0.7 accepted (`05 5B 03 00 03 0E 00`, status 00, after 42 ms), audible. Settings array unchanged. Reset via preset change OK, works on **both sides** (`captures/live-20261203-224610.jsonl`) |
| Wear detection, ANC filter, low latency, wind, head tracking, conversation awareness | `05 5A 07 00 00 21 0F <01/08/0B/10/14/21> 00 00 <value>`, values: 01/0B/10 `00`/`01`, 08 `01–03`, 14 `01–03`, 21 `01` on / `02` off | 2026-12-04 | **Approved by the maintainer without a prior CLI test** (commands from the Flycc capture or sonabud). The app reads back after every set (index = setting ID, hypothesis) and reports differences. Off value `02` for 0x21 unconfirmed (was in the array in the capture before switching on). CLI: `race_cli.py set-option` |

| Button sensitivity L/R, press timing, wind sensitivity, end call | `05 5A 07 00 00 21 0F <11/12/13/16/1A> 00 00 <value>`, values: 11/12 `50–100` (%), 13 `(long << 4) \| speed` with 0–2 each, 16 `0–2`, 1A `0/1` | 2026-12-05 | **verified 2026-12-05** in the CLI (`tools/test_new_settings.sh`): one byte each changed at index = ID (17, 18, 19, 22, 26), reset without difference to the backup. Commands from the Flycc Android capture |

| Press and hold left / right (not for the apps on AB1571AM; Flycc `PressSensor_Control_Pro2`, value = index) | `05 5A 07 00 00 21 0F <06/07> 00 00 <0–11>`: 0 voice control, 1 ANC/Transparency, 2 ANC/Off/Transparency, 3 Off/Transparency/Adaptive, 4 Off/Adaptive/ANC, 5 Transparency/Adaptive/ANC, 6 Off/Transparency, 7 Off/Adaptive, 8 Off/ANC, 9 Transparency/Adaptive, 10 Adaptive/ANC, 11 Off/Transparency/Adaptive/ANC. CLI: `race_cli.py set-option hold-left/hold-right` | 2026-12-16 | **stored, but no effect on what a press does (S705, connected to a Mac)** (`captures/live-20261216-203829.jsonl`, `live-20261216-204007.jsonl`): left 2 → 1 answered OK, read back index 6 = 1 **and index 7 = 1** (the cycle is shared by both sides); right 2 → 0 changed only index 7. In both waits long presses kept switching ANC ↔ Transparency only (pushes `0D 08` 02/03): with cycle 2 no Off appeared, and with right = 0 the maintainer got no Siri, only the same ANC/Transparency switch. So the press behaviour follows the Apple side (AACP `0x16` ClickHoldMode, `0x1A` ListeningModeConfigs, `0x34` allow Off, set from the iPhone's / Mac's Bluetooth settings), and the Flycc bytes are only stored. Each run: restored to 2, settings equal to the backup, NVKEY `0xFB05` byte-identical before and after (`0A 00 4B 4B 01 01 01 01 07 05 05 00`). Firmware (S705 SET_SETTING case 6/7 → `FUN_08257fc8`, read-only trace): 0 sets that side to voice control; 1–11 set that side to noise control and the shared cycle; stored like every Flycc setting in `0xFB05` (`FUN_08257a48`). **Double tap (4/5) and triple/five taps (12–15) have no case in this firmware's handler** (answered, ignored), in-ear sensitivity (31/32) reads FF on S705 |
| Save custom EQ to slot 1–4 (like Flycc "Save"): `0x0D00`, `0x0D01` relay, `0x0A03 <len>`, `0x0A01` only `0xEF00–03`, `0xEF10–13`, `0xE42C–2F`, `0xE402` (group list), `0x09FD 00 <0xE42C–2F>`, `0x0900 00 00 <1–9>`, `0x0901 00 00` | Structure checked per key (`tools/peq_slots.py`, `check_slot_frame`), data built only from parameters. `0xE430` blocked | 2026-12-05 | **verified 2026-12-05** (`race_cli.py peq-save --slot 1`): slot 1 backed up, test curve 1 kHz +8 dB written, read back identically on agent and partner, backup written back and read back identically, selection restored. Group list not written (slot already in use). Free slot 3 (`--new`): group list extended to 8 entries (agent and partner equal, 60 bytes), test curve audible, then a flat curve, the slot stays in the list |
| Save trial on the old PEQ layout (Max V3 TB, function test only): `0x0A03 <len>`, `0x0A01` only `0xF27C–7F` (valid `0x0E03` coefficients without the leading 00, or the empty marker `00`) and `0xF234` (1–8 groups of one path-0 entry each, keys `0xF260–65` or `0xF27C–7F`), `0x09FD 00 <0xF27C–7F>`, `0x0900 00 00 <1–9>`, `0x0901 00 00`; no relay | `OldLayoutSlots` + `PEQSlots.check` (RaceKit, android/race); the session writes only slot 1 when `0xF233` points to `0xF234`, the slot reads `00` and is not in the list, after backing up the list, slot and group, and undoes everything at the end of the test (`prepareOldLayoutTrial` / `oldLayoutTrialSave` / `undoOldLayoutTrial`). Not in `tools/race_cli.py` (it has uncommitted local changes); the function test is the test on the real headphones | 2026-12-15 | not yet: tester's function test on 0.9.13 or later |
| Save custom EQ to slot 1–4 on the old PEQ layout (Max V3 TB): the same frames as the save trial above on `0xF27C–7F` and `0xF234`, on both cups: the second one through the `0x0D01` relay | `OldLayoutSlots` + `PEQSlots.check` (RaceKit); `saveOldLayoutSlot` / `resetOldLayoutSlot` / `selectOldLayoutSlot` check that `0xF233` points to `0xF234`, write, and read every key back on both cups | 2026-12-26 | **verified 2026-12-26** on the maintainer's Max V3 TB: a 10-band curve (424 bytes) to `0xF27C` and the 5-group list to `0xF234` read back identically on agent and partner, group 5 selected and read back, then the empty marker, the old list and group 1 restored. Then saved from the Mac app. **Android: approved 2026-12-29**, same frames and checks (`OldLayoutSlots.kt`), so far only tested on simulated headphones. Details: Max V3 TB → "Slots in the app" |
| Bass fix, Max V3 TB only: NVKEY `0xE106` with `0x44–0x53` set to `00 00 00 08` ×4 (limit −5 → 0 dB), and the way back | `0x0A03 C0 03`, `0x0A01 06 E1 <960 bytes>`, second cup first through the `0x0D01` relay. The guard (`MusicLimiterFix.checkWrite`) recognises exactly two values by SHA-256: the known factory value and that value with the 16 bytes changed; byte 0 = `00` or any other value is refused. `BudsSession.setMusicLimiter` reads both cups, keeps a backup, writes, reads back, and undoes a failure; only with the old layout, on a chip the Max V3 TB is built with (AB1562E/AE), and not when the headphones report another model than the picked one, both checked again right before writing (the Max V3P holds the same 960 bytes). Unreadable data is replaced by the backup only after a write of ours broke off, on the same link id or while one cup still holds known data. Exception to the NVKEY rule, given by the maintainer for this key and this change alone | 2026-12-26 | the value itself **verified 2026-12-26** with a local script (not in the repo) on the maintainer's Max V3 TB: both cups read back identically. The write from the app and the way back: tested on simulated headphones only, not yet on real ones. No release before that and before one or two other testers. Since 2026-12-29 also in the Android app (same guard, order and backup, `MusicLimiterFix.kt`), asked for by the maintainer; simulated headphones only |
| Connection pop-up, Max V3 TB only (CLI test `tools/popup_test.py`, not in `race_cli.py` or the apps) | `05 5A 07 00 00 21 0F 03 00 00 <0/1>`: 0 on, 1 off. The script's own allowlist holds these two frames, the three colour frames below and reads only. It starts only on the Max V3 TB (project `0x81`, chip `05`) when flags2 bit 4 is set, setting 3 reads 0 and NVKEY `0xFC04` reads 1, because switching on also stores 1 there; setting back is a separate step (`restore`) if the test breaks off. Source: AirReps Studio (citing Flycc's `SettingFragment`) and the firmware, where setting 3 ends at the pop-up flag (NVKEY `0xFB03`) | 2026-12-28, for this CLI test only | write not yet, tested on simulated headphones only. Read on the maintainer's Max: setting 3 = 0 (on). Heard 2026-12-28 (`popup_test.py signal`): the pop-up signal goes out when the headphones leave the case, not when they are just switched on |
| Headset colour, lasting correction, Max V3 TB only (CLI `tools/popup_test.py starlight`, not in `race_cli.py` or the apps) | `05 5A 07 00 00 21 0F 1B 00 00 06`: only from 7 (blue) to 6 (starlight); `starlight-undo` goes back to 7. Both name the USB-C model, so the extra action below does not apply. Starts only when setting 27 and NVKEY `0xFC05` read the expected value, saves the state before, reads back over a new connection. Names: AirReps Studio, citing Flycc's `max2_color_select` | 2026-12-28 for this CLI only | **verified 2026-12-28** on the maintainer's Max: answer `0F 1B 01 00 00`, setting 27 and `0xFC05` read back 6 over a new connection, no other setting changed, no restart. `starlight-undo` not tried on the headphones |
| Headset colour in the app, Max V3 TB only (iPhone and Mac, since 2026-12-29 Android; Settings › Experimental Settings › Headphone Color, `BudsSession.setHeadsetColor`) | `05 5A 07 00 00 21 0F 1B 00 00 <05-09>` (midnight, starlight, blue, orange, purple), only while setting 27 already reads 5-9, project `0x81` and flags2 bit 6 set, so the model never changes and the extra action does not run. The old value is kept in the profile, setting 27 is read back | 2026-12-28, asked for by the maintainer | the same command with 6 is verified (row above); 5, 8 and 9 come from the same firmware table and were not tried on headphones yet |
| Headset colour, Max V3 TB only (CLI test `tools/popup_test.py color`, not in `race_cli.py` or the apps) | `05 5A 07 00 00 21 0F 1B 00 00 <00/07>`: only from 7 to 0 and back to 7. Firmware: the value goes to NVKEY `0xFC05` and decides which model the pop-up signal names, 0-4 = `0x200A` (first model), 5-9 = `0x201F` (USB-C). Crossing between the two triggers one more action after about 1 s: the headphones send a RACE command `0x0206` without data to a stored channel (static analysis; who receives it is not known, a restart is not visible there), so the value is read back over a new connection. Starts only when the colour reads 7, flags2 bit 6 is set and the pop-up is on; `color-restore` sets it back if the test breaks off. Source: AirReps Studio (Flycc's `max2_color_select`) and the firmware | 2026-12-28, for this CLI test only | not yet, tested on simulated headphones only |
| Ear tip fit / leakage test (`0x0E13`, DSP real time, CLI discovery run only, not in RaceKit) | only `05 5A 04 00 13 0E 0B 01` (start), `… 0C 00` (read state), `… 0B 00` (stop); corrected modes from the CM4 firmware decompile, the 2026-12-08 `00 01` stays blocked | 2026-12-16 (one run, blocked again afterwards) | **answered 2026-12-16** (`captures/live-20261216-104922.jsonl`): `0B 01` → `5B` status 00 echo `0B 01`, 1 ms later `5D` `00 0B 00 00 00 00 00 01 00 00 00 01 00 00` (immediate start indication, no measurement result yet). The control link dropped 4.4 s after the start, so `0C 00` and `0B 00` were not sent; a read-only check 85 s later found the settings array byte-identical (`live-20261216-105047.jsonl`). The maintainer heard **no probe tone**, only the buds' disconnect and reconnect prompts: the whole Bluetooth link (audio too) dropped, most likely a reset or crash of the buds, not a measurement. **Run 2 the same day** (`live-20261216-105418.jsonl`) with a 3 s quiet pause before the start went through cleanly: `0B 01` → `00 0B 01`; `0C 00` 10 s later → `00 0C 01` (state byte 1 = process active, matches `*(state+1)`); `0B 00` → `00 0B 00`; no drop, settings byte-identical afterwards. So run 1's drop most likely came from sending the start 1 ms after the previous answer: keep a pause before `0B 01`. The 14-byte `0x5D` is a fixed template in the firmware (bytes 7 and 11 always 1), not a result; no measurement result frame arrived within 10 s. The maintainer heard nothing in run 2: no probe tone, no audible ANC change. So `0B 01` starts something silent (likely on the adaptive ANC side), not a user-facing fit test; where a seal result would come from is open | **Correction 2026-12-16, after the runs:** the firmware path behind `0B <x>` (FUN_08237954) reads the active ANC mode's NVKEY (`0xE300`/`E306`/`E307`/`E30A`, mode 0/1/2/5) and **writes byte 0 = x back with nvkey_write**. The runs therefore were NVKEY writes, which the static analysis before them had missed. A read-only check (`live-20261216-105914.jsonl`) against the 2026-12-15 flash dump found exactly one changed byte: `0xE300` byte 0 `01` → `00` (from run 2's stop). `0x0E13` must never go into the apps. **Restored the same day** with `race_cli.py fit-restore` (one `0B 01` after a quiet pause, no stop; `live-20261216-110044.jsonl`): `0xE300` reads back byte-identical to the 2026-12-15 factory value. Blocked again |
| Find me (`0x2C01`, RACE_FIND_ME, Airoha SDK `MmiStageFindMe`, sonabud; CLI `race_cli.py find-me`, not in the apps) | `05 5A 05 00 01 2C <blink> <ring> <target>`, only `01 01 t` (ring) and `00 00 t` (stop), target 0 left, 1 right, 2 both; state query `0x2C00` without payload | 2026-12-08 | **accepted, but no effect on S705 705.59** (2026-12-16, `captures/live-20261216-203128.jsonl` both, `live-20261216-203435.jsonl` left with 15 s): ring and stop answered status `00`, followed by a `0x5D` indication `00 <target>`; `0x2C00` answered `00 01` (the partner-link flag, not a ringing state); settings array byte-identical afterwards. The maintainer heard **no tone** either time (buds out of the case, no audio playing). Firmware (handler `0x081F7824`, read-only trace): checks the target against its own side, relays to the partner when needed, then only posts event `0x1A` `[blink, ring]` to the app queue (`0x081F46FC` → `0x081F459C`), so status `00` means "queued", not "ringing"; no `nvkey_write` within depth 12. Who consumes event `0x1A` was not found (indirect callbacks); this build most likely leaves it unhandled (finding the buds runs over Apple's own protocol here). Not for the apps on AB1571AM |
| Transparency level (`0x0E06` sub `0F`, RACE_ANC runtime gain; apps: `TransparencyGain` in RaceKit and android/race, slider −600…+600 in steps of 100, approved 2026-12-16; on the Max V3 TB see the next row) | `05 5A 07 00 06 0E 00 0F <gain s16 LE> 02`, gain only `-1200`, `-600`, `-300`, `0`, `100`, `200`, `300`, `600`, `900`, `1200`; read back with `0x0901 07 00` (answer `07 00 <status> <gain s16 LE>`) | 2026-12-16 | **verified 2026-12-16** (`captures/live-20261216-111310.jsonl`): in transparency, `-300` answered `00 0F D4 FE 02 02`, read back `-300`, the maintainer heard the hiss/ambient get quieter; back to `0` answered and read back `0`, NVKEY `0xE1E0` unchanged, settings equal to the backup. Firmware trace (CM4 decompile): without target byte `1`/`2` the firmware only answers; the command path has no `nvkey_write`, but the power-off/reboot handlers store the RAM gain in NVKEY `0xE1E0` (passthrough half while a passthrough filter 9–11 is active; factory copy `0xE1E6`). Sweep 2026-12-16 (`captures/live-20261216-111738.jsonl`, approved the same day): −600 → −1200 → 0 → +100 → +200 → +300 → 0, every step answered and read back exactly, 0xE1E0 unchanged, settings equal to the backup. Heard: −600 clearly quieter, −1200 quieter again (typing much quieter), +100/+200 no audible change, +300 maybe a little louder, no howling. The last answer byte varied (`02`/`03`/`04`), meaning unknown. Blind A/B 0 ↔ +300 (`captures/live-20261216-112203.jsonl`, 4 pairs in random order): all four B judgements right (louder for +300, quieter for 0; chance 1/16), so +300 (≈ +3 dB) is audible but small. Upper range (`captures/live-20261216-112531.jsonl`, approved the same day): +300 → +600 → +900 → +1200, every step read back exactly, 0xE1E0 unchanged; heard: +300 noticeably louder, +600 louder again, +900 hardly louder, +1200 the same as +900, no howling reported. So the gain saturates around +600 to +900 (likely a limit in the DSP); a useful range is −1200 to +600. Hiss check in a quiet room (`captures/live-20261216-112940.jsonl`, switching freely between 0/+300/+600): +600 makes the self-noise (hiss) clearly louder but speech and sounds clearer, +300 a good middle between hiss and clarity, 0 the standard. So a gain left set survives a restart; always end at the wanted value. Unit most likely 0.01 dB (−300 ≈ −3 dB, unconfirmed); positive values not tested (feedback risk). |
| Transparency level on the Max V3 TB (AB1562 with info byte 1 = `0x81` only; `tools/transparency_test.py`; approved for the apps on 2026-12-29, −600…+600 in steps of 100. The apps read the settings right before each write and send nothing unless transparency runs. They keep the level per profile and set it again when the headphones report another one) | `05 5A 07 00 06 0E 00 0F D4 FE 02` (-300) and `… 00 00 02` (back to 0), read back with `0x0901 07 00` | 2026-12-29 | **verified 2026-12-29** on the maintainer's Max V3 TB (`captures/live-20261229-120343.jsonl`): in transparency, `-300` answered `00 0F D4 FE 02 C5` and read back `-300`, the maintainer heard the surroundings get quieter; back to `0` answered and read back `0`, settings and NVKEY `0xE1E0` unchanged. `-600`, `300` and `600` approved and verified the same day (`captures/live-20261229-120933.jsonl`): each answered and read back exactly; heard: -600 quieter, 300 louder, 600 louder again, no whistling; back to `0`, settings and `0xE1E0` unchanged. **A level does not survive the case** (`captures/live-20261229-121101.jsonl`): `-300` read back, headphones in the case for less than a minute, then level `0`. `0xE1E0` had been written meanwhile (first byte 0 -> 1, passthrough level still 0), so the level was back at 0 before the headphones stored it. Not known: whether changing the mode or taking them off already resets it. Traced offline in the H25 firmware (AB1562E): same payload as on the AB1571AM. The command changes the level of the mode that is running, so with noise cancelling on it would change that one: only send it while the settings confirm transparency. The firmware also stores both levels in NVKEY `0xE1E0`. |
| Rename the earbuds (CLI `race_cli.py rename`; in the Android app since 2026-12-30, Settings › About › Device name) | `0x0D00`, `0x0A03 <len>` and `0x0A01` only on `0xF203` / `0xF202` (≤ 30 bytes) and `0x3901` (≤ 33 bytes): plain UTF-8, no NUL, no control characters, no surrounding spaces; the same frames relayed to the partner via `0x0D01`. `0xF202` / `0x3901` only where a bud already holds a name. Every copy on both buds backed up (`captures/name-backup-*.json`) and read back; `--restore` writes a backup back | 2026-12-17 | **verified 2026-12-17** (`captures/live-20261217-093118.jsonl`, backup `name-backup-20261217-093121.json`): all three keys held "AirPods Pro" on both buds; "FlyEQ Test" written to all three (partner via relay, then agent), every write answered OK and every copy read back identically. **On Apple devices the name does not stick:** the Mac first showed its cached "AirPods Pro", and when the buds were paired again it named them "Jan’s AirPods Pro" itself and the buds stored that in `0xF203` (the firmware's own AACP `0x1A` path; `0xF202` and `0x3901` kept "FlyEQ Test"). So on iPhone and Mac renaming belongs to the system's Bluetooth settings, and a name written over RACE is what Android and Windows see until an Apple device renames the buds. Afterwards all three keys were set to the Mac's name on both buds and read back identically (`live-20261217-093359.jsonl`) |

| Bluetrum noise control (Pro 3 SE / XiaoBai, classic SPP, **not** Airoha/RACE; app: `Bluetrum.ancFrame` in RaceKit, guided test in `ClassicReadSection` on macOS) | `41 4E 43 00 0B 03 <ctl> 00 00 00 00 00 00 00 <crc16 LE>`, `ctl` only `00` off / `01` ANC / `21` transparency, both channels (byte 5 = 3), no FF/FB gain trim; CRC-16/CCITT-FALSE on wire: off `4A 29`, ANC `99 6E`, transparency `F1 15`. The FOT/OTA magic `CC AA 55 EE 12 19 E4` is never built or sent | 2026-12-21 | yes, by ear: 2026-12-29 on a real Pro 3 SE with the guided macOS test in 0.9.24, the tester reported that switching to ANC and to transparency works (ported from AirReps Studio, first Bluetrum write). The report said "no ACK" for all three modes; our parser looked for the ACK at offset 0 only while these earbuds stream log lines, fixed the same day; with 0.9.25-test1 ANC and transparency both answered ACK 0. RAM/live only, no reboot, and there is **no mode read-back opcode**, so the change is confirmed by ear, not read back. ACK is 4 bytes `59 00 <err> <chk>` ('Y', `chk = -(0x59+err) & 0xFF`), err 0 = OK (1 = CRC, 2 = bad channel). The aec write stays unimplemented (see `docs/bluetrum-control-roadmap.md`) |
| Bluetrum EQ test (Pro 3 SE / XiaoBai, classic SPP, **not** Airoha/RACE; app: `Bluetrum.EQTest` in RaceKit, guided test below the noise-control test on macOS) | exactly three 40-byte `EQ0#` frames (`shared/fixtures/bluetrum-reads.json` → `allowedEQTest`): one low shelf at 150 Hz, Q 0.71, +6 dB or -6 dB with -6 dB overall gain, and a flat band at 0 dB. Sent only after the earbuds reported `EQ1*` (Q27) on the same connection. Every other `EQ0#` stays blocked by `Bluetrum.Guard` | 2026-12-29 | yes: 2026-12-29 on a real Pro 3 SE with the guided Mac test (0.9.25-test1), all three frames answered ACK 0 and the tester heard the bass change. **The EQ outlasts the case:** "More Bass" still played after about ten seconds in the closed case. AirReps Studio describes it as RAM only and reset on reboot; either ten seconds in the case is no reboot, or this firmware keeps the EQ. Open. The playing curve **can't be read**, so there is no backup and no read-back, and no confirmed way back to the original sound (whether the flat "Neutral" frame equals it is open too). ACK `41 00 <err> <chk>` ('A', `chk = -(0x41+err) & 0xFF`), err 0 = OK (1 = CRC) |
| Huilian noise control (StarFun app, classic SPP, **not** Airoha/RACE; app: `Huilian.NoiseSet` / `handshakeFrame` in RaceKit, guided test in `ClassicReadSection` on macOS) | `C0 69 01 <code>`, `code` only `00` wind-noise / `01` ANC / `02` transparency / `03` adaptive; optional anti-clone handshake frame `C0 01 3D` + 61 random bytes sent first (blind — StarFun's `encryptData` verify is native and app-side, the app authenticating the buds, not needed to send). Read-back `C0 59` (set codes differ from the `C0 59` read mapping) | 2026-12-21 | not yet: the guided macOS noise test is the on-hardware test (no Huilian buds here; ported from AirReps Studio / StarFun). RAM/live. Whether the buds require the handshake is open; if a tester reports the set is rejected, the native `encryptData` cipher must be reversed first (Ghidra/Codex). The EQ writes (`C0 A3`/`C0 A4`) stay unimplemented |
| HR noise control (BullSuper app, classic SPP, Airoha 1562/1563, AT text; app: `HRBuild.NoiseSet` in RaceKit, guided test in `HRCheckRow` on macOS) | `AT+CE=<code>` + CRLF (`41 54 2B 43 45 3D 3x 0D 0A`), `code` only `0` ANC / `1` off / `2` transparency / `3` adaptive; read-back `AT+CE` → `CE=<code>` | 2026-12-21 | not yet: the guided macOS noise test is the on-hardware test (no HR buds here; ported from AirReps Studio / BullSuper). The 8-band EQ runs through the Airoha SDK over the Airoha SPP connector (same UUID as Flycc), so its exact bytes need a capture and it stays unimplemented, as do the sound presets (`AT+CH`) |
| BES2600 custom EQ, **written back unchanged only** (HBluetooth, BLE GATT, **not** Airoha/RACE; now the way back in the EQ test below) | `A5 00 <len> 33 01 15 <payload length u16 BE> <payload> <CRC-8/MAXIM>`, the payload copied byte for byte from the `A5 00 06 32 01 10 00 00 1C` reply just read. `BES.Guard.checkWriteBack` refuses every other value | 2026-12-27, for this one test | **verified 2026-12-27** on the tester's pair (issue #13, iPhone): write acknowledged, answer `A5 00 07 33 02 15 00 00 00 FB`, the EQ read back identically, music sounded the same. Order: read twice (must match) → back up → write once → read back and compare. The noise setter is **not** approved |
| BES2600 bass test (finished, its code was replaced by the EQ test below) | the same command with only the gains of the 60 and 100 Hz bands set to -11 dB, for about 10 s; then the backup is written back. Its guard refused everything else | 2026-12-27, for this one test | **verified 2026-12-27** on the tester's pair (issue #13, iPhone): the earbuds reported exactly the lowered values, the tester heard the bass go away and come back, the backup reads back identically. Read twice → back up on the device → lower → read → wait 10 s → write the backup → read and compare; one more try on a new connection, then a "Restore EQ" button that stays until the earbuds report the backup. Restoring writes only when nothing but the two test bands differs. |
| BES2600 custom EQ (`BESEQ` in RaceKit; first as an EQ test in test builds, since 2026-12-28 in the normal iPhone and Mac app) | the same command with freely chosen values within `BES.Guard.checkEQ`: exactly 10 bands of type 1 (peak), gain -12 to +12 dB, 20 to 20,000 Hz, Q 0.3 to 5, total gain never below -5 dB and never above the original, both sides lowered alike, and no frequency louder than the loudest one of the original EQ | 2026-12-27, for test builds only | **live changes verified 2026-12-28** on the tester's pair (issue #13, iPhone): boosts up to +11.4 dB taken exactly and heard as set. **Survives a restart** (second run 2026-12-28, without the normal EQ command): held and heard as set before FlyEQ connects, after reading and after sending again. Read twice → back up on the device → write → read back and compare after every change. Other values than sent are undone at once. An EQ that is not from the test is replaced only when the user asks for it. May go out masked in test builds (2026-12-27, see "Masked connection"). Normal builds and the noise setter stay **not** approved **2026-12-28: approved for the normal app on iPhone and Mac**, same limits, backup before, read-back after; a release waits for the tester and the maintainer.. App build confirmed by the tester 2026-12-28 (iPhone, iOS 27.0.1, 0.9.21 build 53): custom EQ applied without trouble, sent and read-back payload identical, battery values the same as in HBluetooth. **Android: approved 2026-12-29**, same limits, never masked; not tried on real earbuds yet |
| BES2600 noise control (`BES.Setting.noise`), in the normal iPhone and Mac app since 2026-12-28 | `A5 00 07 12 01 39 00 01 <value> <CRC>`, value `00` off / `01` ANC / `02` transparency; read back with the getter `05 01` (byte 13) | 2026-12-28 | **All three modes confirmed by the tester on real earbuds** in a test build (2026-12-28, reported in words, no log); then approved by the maintainer for the normal app, 2026-12-29 also on Android (not tried there on real earbuds yet). Same bytes in HBluetooth and Phoenix Nirvana |

Test procedure (`race_cli.py set-noise` / `set-eq`): read the settings and back them up to `captures/settings-backup-*.hex` → set → read back (index 9) → compare with the state before → reset after 10 s and check again. `set-eq` reports all changed bytes (index 10 too) to find the position of the preset in the settings array. The preset to return to is passed with `--back`.
Deviation from CLAUDE.md rule 3: the first test ran in the CLI instead of the web app, because Chrome on the Mac cannot connect (see below).

Approved read commands outside RACE (own guards, only on the user's tap): Huilian `C0 03/05/09/59` (see "Huilian earbuds"), HR `AT+CB` (see "HR builds"), BES four getters (see "BES2600 earbuds"), Bluetrum `EQ?#`/`ANC?`/`DR?#`/`aec?` (see "Bluetrum earbuds").

## Connecting from the Mac (verified 2026-12-03)

- **CoreBluetooth (bleak) works**, even while the buds are connected to the Mac as headphones.
- The buds are then **not visible in a BLE scan**. They are only found via `retrieveConnectedPeripherals(withServices: [RACE service])`. The iOS app has to do the same, and Flycc probably does too.
- BLE name (GAP): `cc ultimate`. The name `JantschigPods` belongs to the classic/audio part.
- **Chrome (Web Bluetooth) on the Mac fails** with "Unsupported device". Cause according to the Chromium source (main, 2026-12):
  - `BluetoothClassicDeviceMac::CreateGattConnectionImpl` always returns `ERROR_UNSUPPORTED_DEVICE`. Chrome cannot do GATT over classic/BR/EDR on the Mac.
  - Paired classic devices enter the list via `IOBluetoothDevice pairedDevices`, their UUIDs come from SDP. That is why `JantschigPods` matches the service filter.
  - The device chooser does **not** call `retrieveConnectedPeripherals` (`BluetoothDeviceChooserController::PopulateConnectedDevices`, TODO crbug.com/41322850). It only shows advertising devices or those Chrome itself has connected.
  - Result: Chrome only works if the buds **advertise over BLE** and the LE entry is picked. While they are connected to the Mac they do not advertise (bleak scan: no RACE advertising).
  - Open: do the buds advertise over BLE when they are connected only to the iPhone (or not at all)? Test: disconnect on the Mac, then `race_cli.py scan -v`.
- Characteristics in the RACE service:
  - `43484152-2dab-3241-6972-6f6861424c45`: **TX** (write, write without response), handle 82
  - `43484152-2dab-3141-6972-6f6861424c45`: **RX** (notify), handle 84
  - `43484152-2dab-3041-6972-6f6861424c45`: notify + read, handle 87, **purpose unknown**
- MTU 515.
- Without the `0E` challenge the buds answer `09` and `0A`, and the status push starts. **The challenge is not needed.**

## iOS transport (observed)

- BLE, connection handle `0x026`. The buds advertise the service `5052494D-2DAB-0341-6972-6F6861424C45` (name there: `AirohaBLE`).
- iOS uses ATT over **dynamic L2CAP channels** (TX CID `0x0047`, RX CID `0x140B`), not CID `0x0004`. The whole capture has no LE connection event. Most likely explanation: **GATT over BR/EDR** (ATT over the classic audio connection, PSM 31). The buds do not need to advertise over BLE for this. For Web Bluetooth and CoreBluetooth this does not matter, only the parser had to handle it.
- ATT handles in this capture:
  - `0x0053`: RACE TX (iPhone → buds), **Write Command** (without response)
  - `0x0055`: RACE RX (buds → iPhone), notification
  - `0x0056`: CCCD of `0x0055`. Flycc writes `00 00`, then `01 00`.
- Handles can change, so address characteristics by UUID, not by handle.

## RACE framing (observed, matches ERNW)

```
05 | type | len u16 LE | id u16 LE | payload        len = 2 + len(payload)
```
Flycc sends `0x5A` (CMD), the buds answer with `0x5B` (RSP). The unsolicited status messages also arrive as `0x5B`, not as `0x5D`.

## RACE IDs in use

| ID | Meaning | Status |
|---|---|---|
| `0x0D00` | Query available targets/role. CMD without payload, RSP `05 06` | observed |
| `0x0A00` | Read NVKEY. Payload `key u16 LE, maxlen u16 LE` (`E8 03` = 1000). RSP `len u16 LE + data` | observed, **read** only |
| `0x0E30` | unknown. CMD `00 01 00 00 00 00` → RSP `00 01 01 04 00 00 01 00 00 02` | observed |
| `0x2100` | **Flycc/customer commands** with their own sub-protocol, see below | observed |

Flycc does **not** use the sonabud IDs (`0x0CD6` battery, `0x0E06` ANC, `0x0901`) on these buds.

### NVKEYs read (init)

| Key | Answer |
|---|---|
| `0x1002` | `"AB1571AM_Earbuds"` |
| `0x183D` | 48 bytes of binary data, contains `0D 20 B6 12 33 11` among others (looks like a BD address) |
| `0xFB14` | `25 03 19 AA` |
| `0xFC06` | `"V310.1.705.59"` (firmware version) |

## Sub-protocol in `0x2100`

The first payload byte is a sub-command.

sonabud also documents the order: first `09`, then `0A`. The `0D` status stream only starts **after** the settings were read (`0A`).

### `0x0F`: set a setting (observed + sonabud)

```
CMD: 0F <setting> 00 00 <value>        (sonabud: value as u16 LE, Flycc/iOS sends only 1 byte)
RSP: 0F <setting> 01 00 00 [extra]
```

| Setting | Function | Values | Time in the capture |
|---|---|---|---|
| `0x09` | Noise control | `01` off, `02` ANC, `03` transparency, `04` adaptive | 20:56:55 / 20:57:13 / 20:57:30 / 20:57:44 |
| `0x08` | ANC filter | `01` traffic, `02` indoor, `03` meditation (names as in Flycc; sonabud calls `02` "original") | 20:58:08 / 20:58:27 / 20:58:50 |
| `0x21` | Conversation awareness | `01` on (off probably `00`) | 20:59:06 |
| `0x0A` | EQ preset | `00` SL EQ, `01` Pure Voice, `02` Electric Sound, `03` HiFi, `04` Ultra Bass | 20:59:35 – 21:00:53 |
| `0x01` | Wearing detection (ear detection) | `00` off, `01` on | 21:01:15 |
| `0x0B` | Gaming mode | `00` / `01` | sonabud only |
| `0x10` | Wind noise reduction | `00` / `01` | sonabud only |
| `0x14` | Head tracking | `01` off, `02` tracked, `03` fixed | sonabud only |

For the EQ, the answer contains an extra byte (capture `52`, `51`, `51`, `52`, `53`; live twice `51`). It is **not** the new or the old preset. Meaning unknown.

**Four "More from the Earbuds" feature toggles (Android app, 2026-12-30; not yet verified with FlyEQ's own CLI):**
setting `0x02` Hey Siri (1 = on, 0 = off), `0x03` connection pop-up (inverted, Flycc's id is "popup off":
0 = on, 1 = off), `0x17` (23) case chime (1/0) and `0x22` (34) head gestures (bit `0x10` toggles, the low
nibble keeps the nod/shake choice). Basis: AirReps Studio's Flycc reverse engineering (Flycc's
`SettingFragment`; its yfy library ships all four as working toggles), its parity harvest flipped the case
chime on real buds and read it back (2026-12-29), and none of the four is ACK-only in the 865.10
SET_SETTING jump table. They are in the Android outgoing guard with exactly these values; a FlyEQ CLI
verification on real buds is still owed, like every other write here had before it shipped.

### `0x0D`: status push, battery among others (sonabud, matches the capture)

```
0D <event> <right> <left> <case> <flags>
```
- Observed live: `0D 04 00` right after the settings read, `0D 08 01` (noise control → off) when switching on the bud.
- Events: `00` status, `05` battery, `06` lid/case, `07` gaming mode, `08` ANC mode (then `payload[2]` = mode 1–4)
- Battery byte: bit 7 = charging, bits 0–6 = percent
- `case`: like the bud bytes, bit 7 = charging, bits 0–6 = percent. Live: `E3` = 99 %, charging
- `flags`: bit 7 follows the lid. `05` = closed, `85` = open (both observed)
- Verified live: `0D 00 5E 5F E3 85` → right 94 %, left 95 %, case 99 % (charging), lid open. Matches the macOS display.
- Capture: `0D 00 5B 5E 01 05` → right 91 %, left 94 %, case 1 %, lid closed. Case = battery in % (macOS showed case 1 %, L 95 %, R 94 % at the same time). About every 60 s, values fall slowly.
- Ear detection (bud in the ear) is **not** reported here according to sonabud.
- Important: the pushes arrive as type `0x5B` (response), not as `0x5D`.
At init: CMD answer `0D 04 00`.

**AB1562E (Max V3 TB over-ear, diagnostics from a tester on macOS, 2026-12-11):**
- `0D 01 <R> <L> <case> <flags> <mode> 00`, e.g. `0D 01 4F 5E 00 00 02 00`: pushed when the noise mode changes, from the
  headphones' button or from the Mac's Control Center. `mode` uses the Flycc values (`01` off, `02` ANC, `03`
  transparency). A switch to Off was never pushed in the tester's logs (the button cycles ANC ↔ transparency; Off from
  Control Center only showed in the settings array). AB1571AM never sends `0D 01` (247× `0D 04`, 5× `0D 08`, 16× `0D 00`
  across our captures). Decoded as `noiseControlChanged`; an unknown mode stays a status event.
- Battery: the headphones' one battery is the byte in the **right** slot (`4F` = 79 %, same as macOS showed and as
  `0x0CD6` reports). The left slot (`5E`) has an unknown meaning; case `00` (the Smart Case has no battery). FlyEQ shows
  one "Headphones" gauge when the user picked a model marked `headphones` in `clone-models.json`.
- `0D 04` follows every settings read, like on AB1571AM.
- Settings answer: 31 bytes, EQ byte `0x30` (3 groups). Read-only until 2026-12-11; since then experimental (the maintainer approved relaxing the layout rule, see the tiers below), without custom EQ.
- Device info (`0x2100/09`): `09 81 AF 63 63 05 00 5C 00 | 4F 5E 00 00` vs AB1571AM `09 91 AD 63 63 21 00 1B 00 | 5C 5E 01 05`.
  Bytes 1–2 or 5–8 may be a model code (Flycc picks its preset names somehow); not confirmed.
- Test vectors: `shared/fixtures/status-pushes.json`.
- **First writes (tester's function test, FlyEQ 0.9.6, 2026-12-11):** `0F 09` noise control ANC/transparency/off applied and
  heard; adaptive (`04`) acked but not applied (the Max has three modes). `0F 0A 00 00 01` preset applied and heard, ack
  `0F 0A 01 00 00 30` with the same extra byte as on AB1571AM. Options applied and read back: wear detection `0x01`, ANC
  filter `0x08`, low latency `0x0B`, wind noise `0x10`, head tracking `0x14` (accepted although Flycc shows none), wind
  sensitivity `0x16`, end call `0x1A`. Stem sensitivity `0x11`/`0x12` and press timing `0x13` acked but not applied. All
  restored. Since then the model table limits the Max to Flycc's six settings.
- **EQ keys (old layout, read 2026-12-11):** `0xE4xx` all empty; `0xF233` = `01 00 00 00 34 F2` (audio path → group list
  `0xF234`), `0xF234` = 4 groups → `0xF260`–`0xF263`. Each holds `block count u16 | 00 00 | blocks`, blocks exactly as in
  the `0x0E03` payload: rate 1 (44.1k) and rate 2 (48k), shorts `[n, b0 b1 b2 a1 a2 …, master gain]` (no length prefix,
  unlike AB1571AM's `0xE410+n`). Stages: `F260` 10, `F261` 10, `F262` 5, `F263` 10. Decoded at 48k: `F261` lifts the low
  end most (+12.8 dB at 32 Hz), `F262` lifts 1–4 kHz, which fits Flycc's order Z EQ, Ultra Bass, Pure Voice for groups
  0–2; `F263` is a fourth set the settings byte (3 groups) does not announce. Same coefficient format as the `0x0E03`
  encoder, so a live custom EQ is likely to work; untested.
- **Live EQ trial (approved by the maintainer 2026-12-11):** the model table marks the Max V3 TB `eqTrial`, so the function
  test's custom EQ step sends its one bass boost (`0x0E03`, +9 dB at 80 Hz, master −6 dB, RAM only, the user's EQ
  restored after). The app's own custom EQs stay off on this model until the tester confirms the boost by ear. The table
  also lists its noise modes (off, ANC, transparency; no adaptive), and the apps show only those.
- **Live EQ confirmed by ear (tester's report, FlyEQ 0.9.7, 2026-12-11):** the function test's `0x0E03` (1 band, 44.1k
  and 48k blocks) was answered `00` and the tester heard clearly more bass. As on AB1571AM the settings EQ byte stays at
  the preset (`0x31`) while the custom curve plays; setting a preset afterwards replaces it. Preset acks this time:
  index 1 → extra byte `31`, index 0 → `30`. Build info `0x1E08`: `AB1562E_SDK_`, `2026/06/11 14:12:56`. Device name
  NVKEYs hold a factory name, not the model. `StockCurve(nvkeyValue:)` parses `0xF260`–`0xF263` as they are (same block
  layout as `0xE410 + n`), so the factory tunings can come from the keys `0xF233` → `0xF234` list.
- **Music limiter and "Clean Bass" (2026-12-26):** NVKEY `0xE106` (960 bytes) holds the music
  compressor. Levels are u32 LE, 2^27 = 0 dB; stage 0 has its last threshold at `0x44` and the output level at `0x50`,
  both -5 dB from the factory, so everything above is turned down, the whole mix with it (loud 808s sound blurred).
  Reads as `MusicLimiter` (`0x0A00`; anything that is not 960 bytes, switched on and plausible is ignored). With the
  switch on, FlyEQ lowers the master gain of the curves it sends (own EQs, Find My Sound, Personal Tuning) until their
  bass (25-160 Hz) stays 0.5 dB below the limit and nothing exceeds full scale (`MusicHeadroom`), at most to -12 dB.
  Plain factory presets are left alone. Heard on one pair (the maintainer's). Writing the raised limit: "Bass fix"
  under Approved write commands.
  The whole analysis, wrong turns included: [max-v3-bass.md](max-v3-bass.md).
- **Custom EQs live (approved by the maintainer 2026-12-11):** the table marks the Max V3 TB `liveEQ` (was `eqTrial`).
  With that model picked, custom EQs, Find My Sound and Personal Tuning play live through `0x0E03` on top of the
  factory tunings from `0xF260`–`0xF262` (fixture `shared/fixtures/stock-presets-ab1562e.json`). Nothing is stored on
  the headphones; the app sends the curve again on connect and when playback starts. Saving to slots came later (2026-12-26, below).
- **Report 7 (FlyEQ 0.9.8, macOS, 2026-12-12):** factory tunings read; a flat custom EQ sounded the same as Z EQ, but
  every 10-band `0x0E03` (frame 433 bytes, two rates) went **unanswered**, while the 1-band test frame (73 bytes) was
  acked. The buds kept answering other requests. CoreBluetooth sent the long frame as one write with response (long
  write, prepare/execute); the Airoha SDK instead cuts frames into MTU − 3 pieces (`H4Transport`) and the firmware
  reassembles them. Since 2026-12-12 `CoreBluetoothLink` does the same for frames longer than one packet and reports
  packet size, split frames and the last write error in the diagnostics (`queries.Link`). Same bytes, no new command.
  Untested on the Max so far. New read-only keys: `0xF2B0` = `40 00 00 CE …` (22 bytes; the SDK's byte 8 = `0x40`, so
  "earbuds", not usable to recognise headphones), `0xF500` = 32 zero bytes (no model name), `0xEF01`–`0xEF03` hold
  default UI data, `0xF27D`–`0xF27F` = `00`, and `0xF280` holds unrelated data (not an EQ curve). **Correction
  2026-12-13:** these were the wrong keys. The SDK's slots are `0xF27C`–`0xF27F` and `0xEF00`–`0xEF03` (see below), so
  `0xF280` is not a slot and says nothing about whether the slots are free. Since then the diagnostics read the right
  keys. Slot writes stay blocked all the same (rules 1, 2, 3, 6).
- **Report 8 (FlyEQ 0.9.9, macOS, 2026-12-12):** still no answer to the 10-band `0x0E03`. The link info shows why
  0.9.9 changed nothing: the Max allows **512-byte writes**, so the 433-byte frame still went out in one write without
  response (no split, no write error). The earlier guess (CoreBluetooth long write) was wrong. What is known: 73 bytes
  acked, 433 bytes dropped, both as single writes. Since 2026-12-12 `CoreBluetoothLink` cuts every frame longer than
  160 bytes into pieces of at most 160 bytes, written with response one at a time, like the SDK's writes
  (`WRITE_TYPE_DEFAULT`); the firmware reassembles RACE frames by length (the SDK relies on that at the default MTU).
  Same bytes, no new command. **Confirmed on AB1571AM (2026-12-12):** `racekit-demo peq-long` sent the 10-band frame
  in three pieces, the buds acked it (`0x0E03` → `00`) and the bass boost was heard. Still to be confirmed on the Max.
- **The Airoha SDK's save path matches these keys exactly** (AirReps156X `libpeq`, read 2026-12-11, nothing sent):
  `PeqStageReadAudiPath` reads `0xF233` (`count u16 | type u16 | 00 00 | key`, takes the entry with type 0 = A2DP, falls
  back to `0xF234`), `PeqStageReadPeqSubset` reads that key (`count u16 | (01 00 00 00 | key)…`), the Max answers
  `0xF233` = 1 entry, type 0 → `0xF234`, and `0xF234` = 4 entries `0xF260`–`0xF263` in that format. `genSaveCoefPayload`
  writes `block count u16 | 00 00 | blocks`, the same as `0xF260`–`0xF263`. Custom slot i (0–3, shown as 1–4) goes to coefficient
  key `0xF27C + i` (`0xF27C`–`0xF27F`) and UI data `0xEF00 + i` (`MgrPeqData.setPeqCoefTargetNvKey(i)` = `i + 0xF27C`,
  `UpdateAndSavePeqData` accepts 0…3; read wrongly as 1-based until 2026-12-13, AirReps Studio's `PEQ_NVKEY_AB1562`
  pointed it out, and Flycc's AB157x slots `0xE42C + i` / `0xEF00 + i` count the same way); the steps are `0x0A03` RECLAIM, `0x0A01` WRITEFULLKEY of the
  coefficients, the group list with the new entry appended, `0x09FD` save status, then `0x0900` group index. On AB1571AM
  Flycc saves to `0xE42C + n` with group list `0xE402` instead (see "Approved write commands"). None of this is sent to the
  Max: flash writes stay blocked until approved and tested (rules 1, 2, 3, 6). Device type: `CommonStageGetDeviceType`
  reads NVKEY `0xF2B0`, byte 8 of the answer: 0 = headset, else earbuds; the SDK only uses it for key mapping. Model
  name: the FOTA path reads NVKEY `0xF500` (company and model name as text) for display only. The SDK never tells models
  of one chip apart; Flycc does that in its encrypted code.
- **Report 9 (FlyEQ 0.9.11, macOS, 2026-12-14):** three 10-band `0x0E03` frames (431 bytes, sent in 160-byte pieces)
  each answered `00`; the tester says custom EQs work. Live custom EQs on the Max are confirmed.
- **Saving, stage 1 (approved by the maintainer 2026-12-15):** the function test's "EQ groups" step (only on an
  experimental chip with a live EQ, i.e. the Max) sets every announced preset with `0F 0A` and reads the `0x0901` group
  of each, then sends `0x0900 00 00 <g>` to one other announced preset's group, only when the presets map to the groups
  1…n one to one (`BudsSession.selectFactoryGroup` refuses anything above `eqPresetCount`), reads it back and asks
  whether the sound changed. The preset is set again at the end. No NVKEY is written. Open: whether `0x0900`/`0x0901`
  count the same way as on AB1571AM, and what group the hidden fourth curve `0xF263` is. AirReps Studio's
  `saveCustomSlot` (read 2026-12-15) appends a new slot as group *count + 1*, so the first slot on the Max would be
  group 5; it writes only the coefficients and the group list (no `0x0A03`, no `0xEF00` UI data, no `0x09FD`), with
  no sign it was tried on a Max.
- **Stage 1 result (tester's report, FlyEQ 0.9.12, macOS, 2026-12-15):** `0x0901` answers `00 00 00 <g>`; Z EQ →
  group 1, Ultra Bass → 2, Pure Voice → 3, so the Max counts groups from 1 like AB1571AM, in the order of the group
  list `0xF234`. `0x0900 00 00 02` was answered `00 00 00`, read back as 2, and the settings EQ byte followed (`31`),
  so a group switched with `0x0900` shows up like a preset. Restored at the end (`0F 0A` → `30`). The tester gave no
  answer to "did the sound change", so audibility is unconfirmed. A first slot appended to `0xF234` (4 entries, the
  hidden `0xF263` is group 4) would be group 5.
- **Saving, stage 2 (approved by the maintainer 2026-12-15):** the function test's last step "Save to the
  headphones" (only after "EQ groups" passed in the same run) backs up `0xF234`, `0xF27C` and the `0x0901` group,
  writes the trial bass boost (+9 dB at 80 Hz, master −6 dB) to `0xF27C`, appends it to `0xF234` (group 5), sends
  `0x0A03 06 00` + `0x09FD 00 7C F2` and `0x0900 00 00 05`, reads back the group and records the settings EQ byte
  (it may point past the three presets while group 5 plays, so the undo does not go through the layout check). The
  end of the test switches back, writes `0xF234` and `0xF27C` back as they were and reads them back. Deviations from
  the SDK: no `0xEF00` UI data (FlyEQ keeps the bands in the app; restoring the Max's default UI layout would need
  another guard exception) and no relay (headphones). Saving for users stayed locked until 2026-12-26.
- **Slots in the app (approved and verified by the maintainer 2026-12-26, iOS/Mac):**
  - **Two stores:** each cup keeps its own NVKEYs. Slot writes reach only the connected cup, so every write goes to
    the agent and through the `0x0D01` relay to the partner. The live curve `0x0E03` was believed to be mirrored by the
    firmware; on 2026-12-30 the maintainer heard a live EQ on one side only, and the same EQ evenly once it was saved.
    Whether a relayed `0x0E03` reaches the second cup is still to be tested (`tools/live_eq_test.py`). Partner address = the bytes
    `payload[-4:-2]` of the Targets answer (`00 00 05 07 03 05` → `05 07`).
  - **Prepare status 2:** the partner may answer NVKEY-prepare with status 2 instead of 1; both mean ready.
  - **EQ byte (index 10):** `0x30` with only factory tunings (the fourth factory group is hidden and not counted). With
    one slot saved and playing it reads `0x44`: 4 groups, index 4. So saved slots are counted, and the index can equal
    the count. FlyEQ takes used slots out of the preset count and accepts that index.
  - **Second slot (2026-12-26):** with two slots saved and the second one selected (group 6), `0x0901` answers 6 but the
    settings byte reads `0x50`, index 0, like the first factory preset. On such chips FlyEQ therefore asks `0x0901`
    whenever the byte says index 0 and a slot is saved. While group 6 plays, the preset
    setting `0F 0A` is answered with OK but ignored (byte stays `0x50`, `0x0901` stays 6), so FlyEQ leaves a saved slot
    with `0x0900` and the factory group instead. After a restart the headphones came back with Z EQ; whether a
    slot in group 5 survives a restart is open.
  - **No bands on the buds:** this layout stores only coefficients. FlyEQ recognises its EQs by comparing them, also
    those saved on another device. A slot written by another app can be played, but not turned back into sliders.
  - **Freeing a slot** writes the empty marker `00` (one byte, must be read back as such on the partner too) and removes
    the group. Later groups move up by one, so a later slot that was playing is selected again under its new number.
  - Android does the same since 2026-12-29 (tested on simulated headphones only).
- **Flycc iOS on these headphones (tester's screenshots, 2026-12-11):** chip shown as "AB1562AE" (FlyEQ read `AB1562E`
  from NVKEY `0x1002`, so Flycc's label probably comes from its own model table), BLE name `cc ultra max`, one battery
  (79 %). EQ Select offers **3 presets: Z EQ, Ultra Bass, Pure Voice** (Z EQ selected, matches the EQ byte `0x30` =
  3 groups, index 0); none of the known `EQ_Select_*` tables has this set, and there is no custom EQ on iOS. Further
  pages: noise control (Noise Cancellation / Off / Transparency), ANC filter ("traffic"), ANC control mode
  ("ANC/Transparent", the button's cycle, which explains why the button never reached Off), Digital Crown direction
  ("Back to Front"), wearing detection, intelligent wearable linkage, EMP connect mode ("Smart EMP mode"), wind noise
  reduction, sensitivity ("Medium"), call control ("Press Once"), voice control, game mode (triple click). Commands for
  all of these unknown on this chip.

### `0x0E`: challenge/response, probably authentication (observed)

```
CMD: 0E 02 01 00 <16 random bytes>
RSP: 0E 02 01 00 <16 bytes>
```
Comes first after reading the NVKEYs. sonabud does **not** do this step, and the settings work there anyway. So it is probably not needed. Confirm at the first write test.

### `0x09`: device info (observed)

The last 4 bytes of the answer have the same format as the status push (`right left case flags`). Live: `…64 64 4B 85` = R 100 %, L 100 %, case 75 %, lid open.

According to sonabud the format is `09 44 <prj> 56 49 43 <prj>`; for us `prj` = `45` (which happens to spell "DEVICE").
`CMD: 09 44 45 56 49 43 45` → `RSP: 09 91 AD 63 63 21 00 1B 00 5C 5E 01 05` (ends with the same bytes as the `0D` status message).

### `0x0A`: read all settings (hypothesis)

`CMD: 0A` → 39-byte answer: `0A 01 00 00 02 01 02 02 01 03 52 00 01 01 01 01 01 64 64 20 01 00 01 00 00 00 00 FF FF FF 01 FF FF 02 00 FF FF 00 FF`.
Current state of all settings. Capture (20:56) compared with live (21:29):
```
Index        0  1  2  3  4  5  6  7  8  9  10 11 ... 33
Capture      0A 01 00 00 02 01 02 02 01 03 52 00 ... 02
Live         0A 01 00 00 02 01 02 02 01 02 54 00 ... 01
```
Index 9 = noise control fits (`03` transparency → `02` ANC).
**Index 10 = EQ preset as `0x50 + preset number`** (verified 2026-12-03): SL `50`, Pure Voice `51`, Electric `52`, HiFi `53`, Ultra Bass `54`. Setting Pure Voice changed only this byte `54→51`, resetting `51→54`.
**Correction 2026-12-05:** the high nibble is the number of EQ groups (5 factory presets + one per saved custom slot), the low nibble is the selected group from 0. With 4 custom slots: HiFi `93`, custom 2 `96`. `0F 0A <preset>` leaves an active custom slot (checked on the buds).
Index 33 changed after conversation awareness was switched on (not confirmed yet).
According to sonabud the ANC filter is at **payload index 8** and the ANC mode at **index 9** (head tracking 20, EMP 21). In the capture: filter `01`, mode `03` (transparency). Hypothesis: index = setting ID. For index 10 (EQ) this does not fit (`52`); to be clarified.

## Connection sequence (Flycc, observed)

1. CCCD `0x0056` ← `01 00` (notifications on)
2. `0x0D00` targets
3. Read NVKEY `0x1002`, `0x183D`
4. `0x2100 0E …` challenge/response
5. `0x0E30`
6. `0x2100 09 "DEVICE"`, `0x2100 0A` (settings)
7. NVKEY `0xFB14`, `0xFC06` (firmware version)

## Further notes from sonabud

- Flycc on **Android** uses SPP/RFCOMM, on iOS (our capture) GATT. sonabud could not get a GATT connection from Android. For Web Bluetooth on the Mac this is the biggest risk.
- The channel is exclusive: Flycc must not be connected at the same time.
- Without activity the buds stop answering at some point. sonabud therefore polls every 5 s.
- Rename: `0x0A01` NVKEY `0xF203` (`03 F2` + name). Find me: `0x2C01`. Both are write commands, only after approval.
- **Rename on S705 (firmware read, 2026-12-17, nothing sent):** the name lives in NVKEY `0xF203` (classic name, raw UTF-8,
  no trailing NUL); at boot the firmware reads it (up to 31 bytes, used up to 30), falls back to `0xF202` (LE name) and
  then to a name built from the address, and puts it into the inquiry/advertising data. `0x3901` is the name the
  Apple-emulation layer reports over AACP (`0x1D` device info); when it is empty it is derived from `0xF203`. The
  firmware has its own rename path: an AACP `0x1A` packet from an iPhone or Mac (`… 1A 00 01 <len u16> <name>`, i.e.
  renaming in the system's Bluetooth settings) makes it write `0xF203` itself, update the live name and pass it to
  the partner bud. A RACE `0x0A01` write to `0xF203` skips that live update, so the new name would show after the buds
  restart, and phones that cached the old one may need to forget and re-pair. AirReps Studio writes `0xF203`, `0xF202`
  and `0x3901` (the latter two only when set) with `0x0A01` on the agent and through the `0x0D01` relay on the
  partner, max 32 bytes, and reads every copy back.

## Open questions

- Is the `0E` challenge required? sonabud says no.
- Meaning of the extra byte in the EQ answer and of `01 05` in the status.
- **Custom EQ:** Flycc only has preset IDs (`0F 0A`). Where and how the band parameters live is still open (phase 1, SDK analysis).

## Custom EQ – research status (2026-12-03)

**Short:** no public project has written a custom EQ to AB1571AM/Flycc buds. Flycc on iOS only knows preset IDs (`0x2100/0F 0A`). The only known encoder is PairFree, ported from the JBL app, and according to its docs never captured on real hardware.

**PairFree** (`android/protocol/.../jbl/JblAirohaEq.kt`, `.../airoha/AirohaPeq.kt`, `docs/jbl/PROTOCOL.md` §11):
- Write sequence:
  1. `0x0E2B`: UI data and peak
  2. `0x0E03`: real-time PEQ
  3. for earbuds `0x0D00`/`0x0D01`: relay to the partner
  4. several **`0x0A01` NVKEY writes** (UI data `EF00+slot`, extra `EF10`, peak `EF20`, coefficients `coefBase+28+slot`, group list)
  5. `0x09FD`: save PEQ
  6. `0x0900`: select group
- `0x0E03` payload: `00 | block count u16 LE | 00 00 | blocks`.
  - Block: `rate ID u16 LE` (1 = 44.1k, 2 = 48k, 5 = 88.2k, 6 = 96k) `| count u16 LE | shorts LE`.
  - The coefficients (biquads b0 b1 b2 a1 a2, Q23/Q22, master gain Q26) are computed by the **phone**, as a port of `libnative-peq.so`.
- 10 UI bands: each enable, type (always 2 in the code), frequency, gain, bandwidth and Q as `int32 LE × 100`.
- Platform logic: `AB157*` counts as AB158x there. That gives v3 keys (audio path `E401`, groups `E402`, coefficients `E410`) and four sample rates. **Not verified** for AB1571AM.

**sonabud:** preset selection only (`0x0900 00 00 <n>`). The annex lists `0x0E03` DSP_REALTIME_PEQ and `0x09FD` PEQ_SAVE_STATUS, without payload. **BudsBar:** no RACE (AA framing), presets only. **race-toolkit:** no EQ IDs.

**Assessment under the rules:**
- The full PairFree sequence writes NVKEYs (`0x0A01`) and is not proven for our chip. It stays blocked (rule 2).
- The only candidate for a first test is **`0x0E03` (real time)**. Whether it only acts in RAM is open. Approval only after the SDK analysis (AirReps APK) and asking the maintainer.

**Next steps:**
1. ✅ `race_cli.py peq-read`: only reads the PEQ NVKEYs (`0x0A00`, already allowed) and backs them up to `captures/peq-nvkeys-*.json`. Shows whether the old or the v3 keys exist and what the coefficient blocks look like.
2. Decompile the AirReps156X APK (Airoha SDK): `0x0E03` format, branches for 157x, RAM vs. flash.
3. Only then: request a `0x0E03` listening test (flat → strong bass boost → flat).

### Flycc Android 2.0.29 (APK analysis 2026-12-03)

- Package `com.airoha.twshelper`: Airoha's TWS helper demo under the name Flycc. The Java code is packed with **360 Jiagu** (encrypted DEX, `assets/libjiagu*.so`). jadx only sees the stub, command bytes cannot be read statically.
- Unencrypted and analysed: resources and native libraries.
- **A custom EQ exists** (layout `yfy_fragment_peq.xml`, Airoha SDK PEQ editor):
  - 1–10 bands, each frequency (Hz), gain (dB) and Q.
  - Default frequencies 200, 500, 400, 550, 770, 1000, 2000, 4000, 8000, 16000 Hz, Q 2 each.
  - Buttons: "Current" (read the current EQ index), "Set EQ" (set the index), "Realtime" (send the parameters live to the buds, for previewing), "Save" (store the coefficients and set them as EQ), "EQ Disable", "Save Peq Ui Data", "Replace And Save Data", "Reset EQ".
  - Note in the app: only while music is playing and with both earbuds.
- **10 EQ slots on AB157x** (`arrays.xml` → `EQ_Select_AB157X`): 0 Z/SL EQ, 1 Pure Voice, 2 Electric Sound, 3 HiFi, 4 Ultra Bass, **5–9 Customize 1–5**. Indices 0–4 match our verified `0F 0A <n>`. Assumption: custom slots are index 5–9. **Not tested and not in the allowlist.**
- **`libnative-peq.so`** (`Java_com_airoha_libNativePeq_NativePeq_*`, "AB1530/AB1550_PEQ Rev#21384") computes the coefficients:
  - Functions: `setParam` (FS, total_band, mode), `setPeqPoint` (F, G, Q), `setLsfPoint`/`setHsfPoint`/`setXpfPoint` (shelf and pass filters), `generateCofe`, `getCofeParam`, `changeRescaleCofe`, `generateFreqResp`.
  - It is the same library PairFree ported in `AirohaPeq.kt`. So the filter maths is known.
- `libYfyDataCode.so`: the vendor's crypto (`yfyEncodeData`, `yfyGetProductSendCmd`), probably for the `0E` challenge. Not relevant for the EQ.

**Conclusion:** the feature exists and runs through the Airoha SDK. It is probably driven by the same commands as in PairFree/JBL (`0x0E03` real time, saving via NVKEY and `0x09FD`). The exact bytes can only be proven like this:
1. **Android HCI snoop log** of the custom EQ in Flycc Android (unambiguous, no unpacking)
2. the AirReps156X APK (same SDK, possibly not packed)
3. dynamic unpacking (rooted Android, laborious)

### AirReps156X 1.5.0 / Airoha SDK (APK analysis 2026-12-03)

The APK is not packed, the full source is readable. Relevant classes: `com.airoha.libpeq.AirohaPeqMgr`, `libpeq.stage.*`, `sdk.AirohaPEQControl`, `utapp.sdk.PeqFragment`.

**Real-time EQ = a single command, no flash:**
- `AirohaPeqMgr.startRealtimeUpdate()` and `UpdateAndSavePeqData(…, save=false)` queue **only** `PeqStageRealTimeUpdate`.
- All NVKEY steps (`0x0A01` WRITEFULLKEY, `0x0A03` RECLAIM, subset, audio path, `0x09FD` save status, `0x0900` group index) run only with `save=true` ("Save" button).
- **`0x0E03` DSP_REALTIME_PEQ**, type `0x5A`, answer `0x5B`. Success on status `00` (`PeqStage.parsePayloadAndCheckCompeted`). It is **not** relayed to the partner via `0x0D01`, so it only goes to the agent bud. Whether the firmware carries the second bud along is open and to be checked in the listening test.

**Payload `0x0E03`** (`PeqStageRealTimeUpdate.genCmd`, `CoefParamStruct.getRaw`, `Converter.shortToBytes` = LE):
```
00 | block count u16 LE | 00 00 | block…
block = rate ID u16 LE | short count u16 LE | shorts (each LE)
```
- Rate IDs (`libpeq.constant.Rate`): 0 = 32k, **1 = 44.1k, 2 = 48k**, 3 = 16k, 4 = 8k, 5 = 88.2k, 6 = 96k. SDK default: 44.1k and 48k (`initRateValueMap`), more from the buds' UI ext data.
- Shorts from `NativePeq` (`libnative-peq.so`): `setParam(0, fs, bandCount, mode=1, 0, 0)` → per band `setPeqPoint(0, i, freq, gain, bw)` → `generateCofe` → `changeRescaleCofe(masterGain)` → `getCofeParam`.
  - According to the PairFree port (`AirohaPeq.kt`, GPL-3.0, checked against the library): `[band count] + per stage b0 b1 b2 a1 a2 as int32 (Q23/Q22/Q23/Q22/Q23), high short first` + master gain int32 Q26.
  - The library normalises the stages for headroom; the level reserve sits in the master gain.

**Bands** (`PeqBandInfo`, `AirohaPEQControl.genPeqUiDataStru`):
- up to 10 bands, type 2 (peaking) only
- `bw = freq / Q` (`setPeqPoint` takes the bandwidth in Hz)
- Gain **−12 … +12 dB**, resolution 0.01 dB (`PeqFragment.getGainProgressMax` = 24 / 0.01)
- This SDK version has 4 custom slots (category 101–104, index 0–3); Flycc AB157x shows 5.

**Platform:** no 157x branches in the PEQ code (the app is from 2021). According to PairFree, differences on AB157x only concern NVKEY numbers and rates, i.e. the save path, not `0x0E03`.

**Proposed first write test (waiting for approval):**
- `race_cli.py peq-realtime`: `0x0E03` with 1 band (e.g. 100 Hz, +9 dB, Q 0.7) for 44.1k and 48k, music playing.
- Then back to flat: 0 bands or 1 band at 0 dB.
- Back up the settings before, read back settings and EQ preset after (rule 4).
- Check: audible difference? Both ears? Does the effect stay after a preset change or a restart?

### Implementation (2026-12-03)

- `tools/airoha_peq.py`: Python port of PairFree `AirohaPeq.kt` (GPL-3.0). **Bit-exact** against all 30 test vectors of the real library (`shared/fixtures/airoha-peq-vectors.json`). Builds the `0x0E03` payload for 44.1k and 48k.
- `race_cli.py peq-realtime`: listening test with one band (default 100 Hz, +9 dB, Q 0.7).
  - Sequence: back up settings → `0x0E03` → check status → compare settings → reset via the preset (neighbouring preset, then the current one again; both approved `0F 0A`).
  - Example frame (71 bytes): `05 5A 43 00 03 0E 00 02 00 00 00 01 00 0D 00 01 00 90 6B 00 22 41 96 00 26 F3 67 00 11 C8 80 00 BE 75 7E 00 21 CF 04 00 E9 02 00 0D 00 01 00 90 6B 00 22 1B 96 00 BA 3D 68 00 0F B8 80 00 46 95 7E 00 09 CE 04 00 D5`
- Guard: `0x0E03` is only allowed with `PEQ_REALTIME_APPROVED = True`, and then only if structurally valid: type `0x5A`, 1–2 blocks, rate IDs 1/2 without duplicates, 1–10 bands, short count = 3 + 10 × bands, no surplus bytes. **Approved 2026-12-03** (listening test pending).

### Listening test 1 (2026-12-03, 22:46)

- Buds: answer `05 5B 03 00 03 0E 00` → **status 00, accepted**. Bass audibly stronger.
- The settings array stays unchanged, index 10 (preset) stays `52` too. So the real-time EQ does not show up there.
- The maintainer noticed that voices also became louder and more present. Two possible causes:
  1. Q 0.7 is wide. By calculation +4.3 dB at 200 Hz, +3.0 dB at 250 Hz, +1.3 dB at 400 Hz. That is the fundamental and warmth range of voices.
  2. The real-time EQ probably **replaces** the preset curve (Electric Sound before) instead of adding to it. What the preset cuts in the mids is then gone.
- To clarify with test 2: `peq-realtime --gain 0` (flat curve). If that sounds different from Electric Sound, the command replaces the preset.
- Both sides: **yes** (maintainer, 2026-12-03). The firmware applies the EQ to the partner, no relay needed.

### Listening test 2 (2026-12-03): flat curve

- `peq-realtime --gain 0` (1 band, 0 dB) **changes the sound** compared with Electric Sound.
- **Result: `0x0E03` replaces the active preset curve, it does not add.**

Consequences for the app:
- A custom EQ is always the complete curve, starting from flat.
- "Flat" (0 dB) is a neutral sound of its own, not "preset off".
- Back to a preset: select the preset again (`0F 0A`). If the same preset is already set, switch through a neighbouring preset first.
- The presets cannot be reproduced; their curves are unknown (they live in the PEQ NVKEYs, see `peq-read`).

### Listening test 3 (2026-12-03): frequency and sign with test tones

`captures/testtoene.wav` (`tools/make_test_tones.py`): 100 Hz, 1 kHz and 6 kHz alternating, −24 dBFS, 48 kHz. By calculation each test changes only its tone by ±12 dB, the others by 0.0 dB.

| Test | Band | Expectation | Result |
|---|---|---|---|
| A | 1 kHz, +12 dB, Q 4 | only the middle tone louder | ✅ as expected |
| B | 100 Hz, −12 dB, Q 2 | only the low tone quieter | ✅ as expected |
| C | 6 kHz, +12 dB, Q 4 | only the high tone louder | ✅ as expected |

**This fully verifies `0x0E03`:** frequencies, sign and gain are applied as computed, on both sides.


### Factory tuning (peq-read, 2026-12-04)

`race_cli.py peq-read` (only `0x0A00`, read) on the buds. Result: `captures/peq-nvkeys-20261204-004104.json`, test data in `shared/fixtures/stock-presets-ab1571.json`.

- The buds use the **v3 keys**: audio path `0xE401`, group list `0xE402`, coefficients **`0xE410 + preset`** (0–4). The old keys (`0xF2xx`) and the custom slots (`0xE42C`, `0xEF00`, `0xEF20`) are empty (3 bytes `00 00 00`).
- NVKEY content = `length u16 | block count u16 | 00 00 | blocks`, blocks exactly as in the `0x0E03` payload (rate 1 = 44.1k, rate 2 = 48k, shorts `[n, b0 b1 b2 a1 a2 …, master gain]`). Coefficients decoded with b0/b2/a2 = int32/2³¹, b1/a1 = int32/2³⁰, gain = int32/2²⁶, denominator `1 + a1·z⁻¹ + a2·z⁻²`.
- Stages per preset: SL EQ 10, Pure Voice 10, Electric Sound 9, HiFi 7, Ultra Bass 2. Master gain −4 to +0.2 dB.
- Group list `0xE402`: 5 groups; presets 0 and 1 each have a second entry (`0xE42A`, `0xE42B`, audio path 1).
- **Path 1 read (2026-12-04, `captures/peq-nvkeys-20261204-012719.json`):** `0xE42A` and `0xE42B` are identical, each 2 blocks (44.1k/48k) with **one** stage plus master gain +1.5 dB. Together that gives exactly 0 dB at all frequencies, i.e. a neutral placeholder stage. When path 1 is active (separate user stage, other audio scenario) is open.
- **Not usable for a user EQ "on top":** the Airoha SDK always writes the first byte of the `0x0E03` payload as `00` (`PeqStageRealTimeUpdate.genCmd`); there is no path parameter. Path 1 could only be changed by saving via NVKEY (`PeqStageReclaimNvkey`, `SavePeqPath`), which stays blocked. So the custom EQ stays factory curve + user curve, fitted and sent via `0x0E03`.
- **Sound:** SL EQ (default) lowers bass/fundamentals relative to the treble by about 10 dB (lowest point 100–250 Hz) and has a dip at 4–6 kHz. Ultra Bass has only 2 dips (200 Hz, 5 kHz): the raw driver is strongly bass/fundamental heavy. That is why a custom EQ without a base sounds muffled – `0x0E03` replaces this tuning.
- **Conclusion:** custom EQ = factory curve + user curve, fitted to ≤ 10 peaking bands (prototype: SL EQ alone RMS 0.33 dB, with user sliders 0.1–0.6 dB RMS, max. 2 dB with extreme zigzag). Only the approved `0x0E03` is sent, with parameters within the SDK limits.


### Comparison with Flycc Android (HCI snoop, 2026-12-05)

Capture of Flycc 2.0.29 on an Android phone (LineageOS 23.2, `adb bugreport`, parser `tools/parse_btsnoop.py`).
- Flycc Android speaks RACE over **RFCOMM/SPP** (classic), not over GATT. Framing and IDs are the same.
- **Mac app (2026-12-17):** `MacRaceLink` (RaceKit) keeps GATT as the first path and opens RACE over classic RFCOMM (`RFCOMMLink`, IOBluetooth) only when GATT has found nothing for 6 s and a connected device lists the Airoha SPP UUID in its SDP record. The channel comes from that record, never a guessed one (Studio's bridge falls back to 21; we don't, so RACE bytes can't land on HFP). Since 2026-12-19 it is read from the record's ProtocolDescriptorList itself (`SDPChannel`), because on some Macs IOBluetooth's `getRFCOMMChannelID` gives the Handsfree channel 1 (found by AirReps Studio's macOS bridge, v1.13.1); the system value is used only when the record names no RFCOMM entry, and the channel that opens must be that one before anything is sent (also for the Huilian/HR reads). Pieces of at most the channel MTU, the buds reassemble by length. Same `OutgoingGuard`. Settings › About These Earbuds shows the connection; the diagnostics report's `Link` says `RFCOMM channel n`. `swift run racekit-demo <cmd> --rfcomm` forces RFCOMM for a test from Terminal. **Not yet run against real buds** (none connected while building it); checked: the sandboxed app lists paired devices through IOBluetooth and keeps running with the fallback armed.
- "Realtime" in the custom editor sends `0x0E03` with two blocks, **48 kHz first**, then 44.1 kHz (we: the other way round, the chip accepts both).
- The custom starting curve is **flat**: 10 bands 32, 64, 125, 250, 500 Hz, 1, 2, 4, 8, 16 kHz, 0 dB, Q 2, master 0 dB. It does not build on the selected preset.
- **Bit-exact:** `airoha_peq.realtime_payload` with the same values and rate order (48k, 44.1k) gives exactly Flycc's 425 bytes for flat, 250 Hz +8 dB Q 2 and 250 Hz +8 dB Q 1. With odd values (8.1 dB) Flycc computes in Float32: with inputs rounded to Float32 it is identical too, otherwise one byte (LSB) differs.
- "Realtime" writes no NVKEY.

#### "Save" in Flycc (capture 2026-12-05, 9 bands: 32 Hz −3 dB Q 2, 1 kHz +5 dB Q 1, 8 kHz −6 dB Q 3)

**Observed only at the time of the capture** (approved and verified later the same day, see "Approved write commands"). When saving, Flycc writes NVKEYs, each first to the partner bud (relay `0x0D00` query partner → `0x0D01` `05 06 <inner RACE frame>`), then to its own. Before each write `0x0A03 <length u16>` (answer `01`), then `0x0A01 <NVKEY u16> <data>`:
1. `0x0E03` as for Realtime (our payload: bit-exact).
2. `0xEF00` custom UI data, 185 bytes: `01 00 00 00 00`, then 10 records of 18 bytes `<type 00 01 02 | 00 00 02> | freq×100 u32 | gain×100 i32 | bandwidth×100 u32 | Q×100 u16 | 00`. Unused bands: type `00 00 02`, rest 0. **No name** on the buds, the name lives only in the app.
3. `0xEF10` custom extra: `65 00 00 00 06 00 00 00 44 ac 00 00 09 00 00 00 00 00` (group 6, 44100 Hz, 9 bands; `0x65` unclear).
4. Reads `0xE401` (path) and `0xE402` (group list).
5. `0xE42C` custom coefficients (384 bytes) = `0x0E03` payload without the leading `00`.
6. `0xE402` new group list: 6 instead of 5 groups, new entry `2c e4` (length `0x2E`).
7. `0x09FD 00 2c e4` (probably: reload the PEQ group), then `0x0900 00 00 06` = group 6 active, `0x0901 00 00` reads it back (`00 00 00 06`).

**Second slot (capture 2026-12-05, "Customize 2", 10 bands, 125 Hz +4 dB):** same sequence with `0xEF01`, `0xEF11` (`66 00 00 00 07 …`, 10 bands), `0xE42D` (424 bytes), `0xE402` with 7 entries (+ `2d e4`), `0x09FD 00 2d e4`, `0x0900 00 00 07`. Scheme for slot n = 0…4: UI `0xEF00+n`, extra `0xEF10+n` (first byte `0x65+n`, group `6+n`), coefficients `0xE42C+n`, selection `0x0900 00 00 <6+n>`. Saving the same slot again overwrites it, the group list keeps its length. Flycc can neither delete nor rename slots: there are 5 fixed slots "Customize 1–5" that can only be overwritten. So the group list `0xE402` only grows and is never shortened.

Afterwards Flycc switches between a preset and a saved custom EQ only via `0x0900 00 00 <group>` (3 = preset, 6 = custom), without `0x0E03`. So the saved custom EQ lives in the buds' flash and is kept.

**Slots read on the real device (2026-12-05, `peq-read`):** slots 1 and 2 in use (Flycc tests), 3 and 4 free (`0xEF02/03`, `0xE42E/2F` = `00 00 00`, `0xEF12/13` with default values). **`0xE430` is not a free slot:** it holds a flat 1-band curve (200 Hz, 0 dB) for 4 rates, `0xEF14` is missing. FlyEQ therefore uses only **slots 1–4**.

**RaceKit (2026-12-05):** `PEQSlots` + `BudsSession.readSlots/saveSlot/resetSlot/selectSlot`, allowlist as in the CLI. Checked on the buds with `racekit-demo slot-test 4` (partner + agent read back, then flat). FlyEQ saves the curve it also sends live (factory base + own bands, fitted), including the master gain for level matching; Flycc saves master 0. A saved master of −4 dB was accepted and read back identically.

Before approval this meant for FlyEQ: a permanent custom EQ is possible, but needs NVKEY writes including the group list `0xE402` (errors there can make the presets unusable). Only after approval, back up all affected NVKEYs first, test in the CLI first (rules 2–7). This was done on 2026-12-05, see "Approved write commands".

### Further settings from Flycc Android (capture 2026-12-05)

All via `0x2100 / 0F <id> 00 00 <value>`, answer `0F <id> 01 00 00`. This confirms **index in the settings array = setting ID** (array after the test, byte 0 = `0A`: 0x11/0x12 = `4B`, 0x13 = `20`, 0x16 = `02`, 0x1A = `00`, 0x02 = `01`). IDs 0x11, 0x12, 0x13, 0x16 and 0x1A were approved and verified later (see "Approved write commands"); 0x02 is observed only, not approved.

| ID | Function | Values |
|---|---|---|
| `0x02` | Voice control | `01` on (afterwards the buds disconnect briefly and reconnect) |
| `0x11` | Button sensitivity left | percent as a byte, `4B` = 75 % (default, "Reset") |
| `0x12` | Button sensitivity right | as left |
| `0x13` | Press timing | low nibble press speed (0 faster, 1 medium, 2 slower), high nibble long press (0 shorter, 1 medium, 2 longer) |
| `0x16` | Wind noise sensitivity | 0 low, 1 medium, 2 high |
| `0x1A` | End call | 0 click, 1 double click |

Array bytes with a value but no known function yet (candidates, do not try them): 3, 4–7, 12–15, 21, 23–25, 30, 34, 37. `FF` = probably not supported.

### Features of the Flycc family (resources of Flycc Android 2.0.29, sonabud, 2026-12-05)

From `res/layout/fragment_setting.xml` and `res/values/arrays.xml` (unencrypted). Flycc hides sections depending on the model; on AB1571AM only some were visible. The setting IDs of the hidden features are **unknown** (the code is packed); do not try them.

- **Noise control:** off / ANC / transparency / adaptive, "Vivid transparent", ANC filter (`ANC_7X_Select`: traffic, original, meditation).
- **Press and hold (pressure sensor) left/right** (`PressSensor_Control_Pro2`): voice control, ANC/Tran., ANC/Off/Tran., Off/Tran./Adap., Off/Adap./ANC, Tran./Adap./ANC, Off/Tran., Off/Adap., Off/ANC, Tran./Adap., Adap./ANC, Off/Tran./Adap./ANC.
- **ANC button** (`anc_button_select`): ANC/Off, Transparent/Off, ANC/Transparent, ANC/Off/Transparent.
- **Tapping via accelerometer** (G-sensor) left/right: double tap (voice control, play/pause, next, previous, off), triple (noise control variants or next/previous), five times (game mode on/off).
- **Wear detection** with sensitivity left/right (reset), "Intelligent wearable linkage" (sensors only active in the ear).
- **Head tracking** (ID 20, verified by sonabud), gyro calibration, **head gestures** (nod = accept, shake = decline).
- **Conversation awareness** (ID 33), **wind noise** (ID 16, sensitivity ID 22), **game mode** (ID 11).
- **EMP (Enhanced Multi Point):** mode smart/normal, "EMP Start" (time-limited). sonabud: array index 21 = EMP mode.
- **Charging case sounds** on/off (only takes effect after taking the buds out and putting them back with the lid open).
- **Swap left/right automatically**, voice control (ID 2), call control (ID 26), Flycc popup.
- **Find me** (`0x2C01 01 01 02` / `00 00 02`, sonabud), rename (NVKEY `0xF203`, sonabud).
- Over-ear "Max" only: Digital Crown, colour style. Engineering mode (password, ANC dumps, antenna test): do not touch.

Candidates in the array (hypotheses only, to be mapped by capture or observation): L/R pairs like 0x11/0x12 sit next to each other, so e.g. 4/5, 6/7, 12/13, 14/15, 23/24 for pressure sensor, G-sensor or wear sensitivity L/R.

### Flycc engineering mode (resources + Airoha SDK, 2026-12-08)

Flycc Android 2.0.29 has a hidden "Engineering mode" ("Engineering mode on/off", "enter password", "Wrong password");
the password and the screen logic sit in the 360-Jiagu-encrypted code. The screens and the Airoha SDK
(AirReps156X 1.5.0, `com.airoha.utapp.sdk.MenuFragment`, unencrypted) show what it does. IDs read from the SDK only,
not checked against Flycc or the buds.

| Screen (layout) | What it does | RACE ID (SDK `RaceId`) | Verdict |
|---|---|---|---|
| ANC dump (`fragment_ancdump`) | streams raw mic data: "Main MIC + Ref MIC" or "Main MIC + Echo Ref", Start/Stop Dump | `0x0E0A` RACE_ANCDUMP_ONOFF, `0x0E0B` RACE_AIRDUMP_ONOFF | factory ANC tuning, not for FlyEQ |
| Adaptive ANC engineering (`Adaptive_ANC_Engineering_Mode`, `…_Operation_Mode`) | Freeze, Static ANC, ANC Off Dump; free-run / Lib Mode / SW Timer Mode | in the encrypted code | changes the ANC control loop: do not touch |
| Antenna UT (`fragment_antenna`, `_1562`) | RSSI to the phone and between the buds, report every 1–10 s, statistics, chart, agent + partner log | `0x1700` RACE_ANTENNAUT_REPORT_ENABLE, type `0x5A`, no payload; partner via relay | read only: candidate for a "connection quality" diagnostic (needs approval + CLI test) |
| Gyro calibration | calibrates the head-tracking sensor (Pass/Fail) | in the encrypted code | writes calibration data: do not touch |

The SDK menu also has memory/log dumps (`0x1E02` RACE_GET_DUMP_ADDR, `0x1E04` RACE_GET_DUMP_REGION_INFO, `0x1E03`
RACE_TRIGGER_LOG_DUMP), "Restore NVR" (flash) and FOTA: off limits by the hard rules.

`AntennaInfo` (answer to `0x1700`) carries among others `Rssi`, `AagcRssi`, `PhoneRssi`, `PhoneAagcRssi`; field
offsets are in `com.airoha.libmmi.model.AntennaInfo`.

**Unpacking Flycc:** the open-source `jiagu_unpacker` (SafaSafari) targets the Frezrik/Jiagu packer (shell DEX +
appended AES/XOR payload, length in the last 4 bytes). Flycc's `classes.dex` is exactly the size its header states
(1 996 748 bytes, nothing appended) and ships `assets/libjiagu*.so` + `.jgapp`: the commercial 360 Jiagu, decrypted
at run time. Only a run-time dump (e.g. frida-dexdump on a rooted device or emulator) would show the code; not worth
it for these screens, since the SDK already shows the commands.

#### Runtime dump of a "FlyCC 2.0.29" APK (2026-12-20; recovered package `com.airoha.twshelper`)

A runtime DEX dump of a file the user downloaded as `FlyCC_v2.0.29.apk` (SHA-256 `29d220a9…1de092`), in an isolated,
offline Android 15 emulator, recovered the parts the 2026-12-08 review could not. **No earbuds were connected and no
RACE command was sent**; the emulator passed only the privacy consent dialog (Bluetooth/Wi-Fi off). Everything below
is recovered Java/SDK code, not observed traffic, and is **not confirmed on AB1571**.

**Which app this is (clarified 2026-12-20).** This **is** the consumer Flycc; the visible app, the password dialog and
the engineering setting are Flycc's own. Its manifest package reads `com.airoha.twshelper` with launcher classes under
`com.airoha.utapp.sdk` because Flycc **bundles the Airoha SDK**, which is why the dump also shows a broad engineer MMI.
Consequence: the **password mode and ear-detection sensitivity** (`com.airoha.yfy.*`) are real Flycc UI and apply to
the consumer app; the **broad engineer menu** (BLE select, Restore NVR, Custom Command, FOTA, antenna, ANC dump) comes
from the bundled SDK path and **could not be opened from Flycc's UI** in the emulator, so a normal user very likely
cannot reach it. We never implement it regardless.

- **The password mode is not what we hoped.** `com.airoha.yfy.SettingFragment`: tap the batch-number label **five
  times within one second while no device is connected**, then enter password **`789456`** (stores
  `flyccengineermode=1`). Its one concrete effect is a hidden **in-ear-detection sensitivity** card under "Automatic
  Ear Detection": left/right sliders 0–100 %, Reset → 40 %, the right row hidden for one model. It shows only once a
  config response is ≥ 39 bytes with byte 38 ≠ `0xFF`; the displayed values are read from response **bytes 37 and 38**.
  This is **not** an ANC gain/balance control. We have only this display decode, **not** the read or the set command,
  so it is a lead for a future capture, nothing to build yet.
- **Separate unguarded "EngineerMode" (danger).** `MainActivity.setClickListenerOnActionBar()` has a three-taps-in-
  three-seconds path (`changePrivilege(EngineerMode)`) that would expose **BLE radio selection, Restore NVR and Custom
  Command**. Not password gated; its listener call site was not recovered, so whether it is reachable in the shipped
  app is unconfirmed. **Never implemented in FlyEQ**: Custom Command (arbitrary hex), Restore NVR (NVRAM/flash) and
  FOTA are off limits by hard rules 1–2. Recorded so we recognise this path, not to use it.
- **Custom Command default `05 5A 03 00 D6 0C 01`** is only the page's prefilled text, not a capture. It matches the
  SDK `TWS_GET_BATTERY` (`0x0CD6`); FlyEQ's buds don't use `0x0CD6`, so the verified `0x2100` battery path stays.
- **`0x0E03` PEQ structure confirms ours.** SDK `PeqStageRealTimeUpdate` builds a `0x5A`/`0x0E03` request with payload
  `00 | rate_count u16 LE | 00 00 | rate records`, each record `sampleRateId u16 LE | paramCount u16 LE | raw
  coefficient bytes` (response `0x5B`, status 0 = ok). `AirohaEQPayload` band types: high-pass 0, low-pass 1,
  band-pass 2, low-shelf 3, high-shelf 4. This matches FlyEQ's live-EQ framing; the dB/Hz/Q → coefficient maths sits
  in the stripped `libnative-peq.so`, which we already have our own verified port of. No new packet.
- The MMI device-info screen lists ANC/passthrough mode and **gain fields**, but the runtime dump did not recover the
  actual RACE requests for them. ANC balance therefore stays where it was: only the generic SDK IDs `0x1203`/`0x1205`
  (see "Read-only SDK commands …" / ANC gain), no read-back, no capture.

### Ear tip fit test `0x0E13`: wrong payload on 2026-12-08, answers with `0B 01` (2026-12-16, see Approved write commands)

- **Source:** Airoha SDK in AirReps156X 1.5.0, `MmiStageLeakageDetecttion` (`RaceId.DSP_REALTIME_ANC_ADAPTIVE_CHECK`
  = `0x0E13`): CMD `05 5A 04 00 13 0E 00 01` (mode 0, enable 1). The SDK waits up to 15 s for a `0x5D` answer with
  15 payload bytes; payload bytes 13 and 14 are the sealing of agent and partner, 0 = sealed. Its test view offers it
  for AB155x and AB1568 only (hidden for AB1562); AB157x does not appear. Flycc does not offer it.
- **Test on the buds** (approved by the maintainer for one CLI run, `race_cli.py fit-test`, log
  `captures/live-20261208-162018.jsonl`): buds in the ears, ANC on. **No answer to `0x0E13` within 20 s**; the only
  frame was the usual `0D 04 00` that also follows a settings read. Settings array identical before and after.
- **Result:** the AB1571AM firmware does not answer this command. Blocked again (`FIT_TEST_APPROVED = False`), not
  in RaceKit. No other IDs are tried (no fuzzing). A fit test stays open only if a capture from an app that offers
  one on AB157x turns up.

### Read-only SDK commands: candidates for AB157x (SDK review 2026-12-08, nothing sent)

From the Airoha SDK in AirReps156X 1.5.0 (`RaceId`, 113 IDs; chip branches AB155x, AB1562, AB1568, none for
AB157x). Only queries whose request and answer layout the SDK shows. **None is approved**; each would be one CLI run
after the maintainer's yes, like the fit test.

| ID | Request | Answer (SDK parser) | Use for FlyEQ |
|---|---|---|---|
| `0x0CCF` GET_A2DP_PARAMETER | no payload | `0x5B`, 13 payload bytes: status, preferred rate, latency u32, codec type, min/max bitpool, bit rate u32 | **verified 2026-12-08, see below** |
| `0x1E08` GET_BUILD_VERSION_INFO | no payload | status, CPU id, 16-byte and two 48-byte strings (version, build) | **verified 2026-12-08, see below** |
| `0x0901` HOSTAUDIO_MMI_GET_ENUM | u16 LE module: 5 ANC status + gain, 6 game mode, 7 transparency gain, 10 audio path, 12 share mode, 2/3 voice prompt language/index | module echo, status, value(s) | module 7 answers, gain 0 (2026-12-08, see below) |
| `0x0A0B` READ_KEY_ACTION_NVKEY_FROM_RAM | no payload | key action table (tap, double, long, triple per side) | **no answer on AB1571AM** (2026-12-08) |
| `0x2C11` GET_IN_EAR_ON_OFF | no payload | 1 byte on/off | repeats the `0x2100` setting "wear"; no use |

**`0x0CCF` on AB1571AM (CLI `race_cli.py codec-info`, approved, 2026-12-08):** CMD `05 5A 02 00 CF 0C`, answer
`05 5B 0F 00 CF 0C` + 13 bytes, all little endian:

| Byte | Field | Music playing (Mac, `live-20261208-162558.jsonl`) |
|---|---|---|
| 0 | status, 0 = valid | `00` |
| 1 | preferred rate | `00` |
| 2–5 | latency, µs (u32) | `E0 22 02 00` = 140 000 µs = 140 ms |
| 6 | codec: 0 SBC, 2 AAC, else vendor | `02` AAC |
| 7–8 | min/max bitpool (SBC only) | `FF FF` |
| 9–12 | bit rate, bit/s (u32) | `00 E8 03 00` = 256 000 |

Without an audio stream the status is `01` and the other bytes are left over from the previous answer (here the tail
of the `0x2100/09` device info), so they must be ignored (`live-20261208-162446.jsonl`). Settings array unchanged in
both runs. Read only; usable in the apps (show codec, bit rate and latency while music plays).

**Further queries on AB1571AM (CLI `race_cli.py sdk-read`, approved, 2026-12-08), settings array unchanged in every run:**

- **`0x1E08` build info** (`live-20261208-162754.jsonl`): CMD `05 5A 02 00 08 1E`, answer 113 bytes: `00`, then three
  NUL-padded ASCII fields of 16, 48 and 48 bytes. Here: `ab157x_evk` (board), `IoT_SDK_for_BT_Audio_V3.10.0.c43sp_YFY_1`
  (Airoha SDK version plus the maker's tag), `2026/06/15 15:05:39 GMT +08:00` (build time). Useful in the diagnostics
  export: tells firmware builds of one model apart.
- **`0x0A0B` key actions** (`live-20261208-162810.jsonl`): no answer within 5 s. Not supported, as expected while the
  touch controls run over Apple's AAP.
- **`0x0901` module 7, transparency gain** (`live-20261208-162823.jsonl`): CMD `05 5A 04 00 01 09 07 00`, answer
  `07 00 00 00 00` = module 7, status 0, gain 0 (s16 LE). The same with transparency on
  (`live-20261208-162920.jsonl`, settings confirm "Transparency"), so the value does not follow the mode. It is set through `0x0E06` sub `0F` (see "Approved write commands", verified 2026-12-16).

**Left out on purpose:** `0x0E14` ANC adaptive result (its stages update the ANC calibration, "ANC_K"), the FOTA
group `0x1Cxx`, storage/flash `0x04xx`/`0x07xx`, NVKEY reclaim/reload `0x0A03`/`0x0A09`, DSP suspend/resume
`0x0E01`/`0x0E02`, log dump `0x1Exx` except the build query, reboot/key `0x1101`, ANC gain writes `0x1203`/`0x1205`.

### Apple-side stem settings (observed 2026-12-06, read only)

Test: CLI `listen --status --poll 2` (read only, log `captures/live-press-hold.jsonl`) while the user changed the earbuds' settings in macOS System Settings › Bluetooth. Result:

- **Changed the RACE settings array:** only **`0x1A` end call** (0 press once, 1 press twice). macOS changes it implicitly too: mute/unmute and end call cannot both be "press twice", so picking one moves the other (3 changes seen for 3 such clicks). FlyEQ already offers `0x1A` on every platform.
- **No change in the array and no other RACE packet:** press and hold left/right (Siri ↔ noise control), the modes press and hold cycles through (off, transparency, adaptive, ANC), mute/unmute, head gestures (switch and nod/shake assignment). These travel over Apple's own accessory protocol (AAP, L2CAP), not RACE, and are invisible to the Flycc channel `0x2100`.

Consequence for Android: these settings cannot be offered through RACE. The only route would be AAP over L2CAP (as in LibrePods), which Android apps can only use with root plus an Xposed hook of the Bluetooth process on most phones. Decided 2026-12-06: not pursued (Xposed is too much for users); revisit only if Android opens classic L2CAP to apps. Unknown IDs were not tried (rule 5).


## Chip detection and other earbuds (2026-12-04)

- On connect, RaceKit reads (only `0x0A00`) NVKEY `0x1002` (chip name, ASCII, here `AB1571AM_Earbuds`) and `0xFC06` (firmware, here `V310.1.705.59`).
- **Writes only for a verified chip:** `ChipInfo.verifiedFamilies = ["AB157"]`. AB1571AM is tested; Flycc (`EQ_Select_AB157X`) and the Airoha SDK treat the AB157x family alike. For another or unreadable chip, `BudsSession` throws `BudsError.unverifiedChip` before every write command, and the app shows a read-only notice. Factory curves (`0xE410+n`) are not read then.
- Demo: the launch argument `-demoChip AB1565` simulates unverified earbuds.

**Preset names in Flycc Android 2.0.29** (`res/values/arrays.xml`). The buds only know index 0–4; the app sets the names per product:

| Table | 0 | 1 | 2 | 3 | 4 |
|---|---|---|---|---|---|
| `EQ_Select` (default) | Live Show | Cinema Stereo | Stage Rhythm | Classic | POP |
| `EQ_Select_AB157X` | Z EQ | Pure Voice | Electric Sound | HiFi | Ultra Bass |
| `EQ_Select_SL` (our buds) | SL EQ | Pure Voice | Electric Sound | HiFi | Ultra Bass |
| `EQ_Select_SPEC` | Z EQ | Pure | Stage Rhythm | Classic | POP |
| `EQ_Select_YHZY` | Z EQ | Cinema Stereo | Stage Rhythm | Classic | POP |
| `EQ_Select_FYSX_Gbuds` | X EQ | Cinema Stereo | Stage Rhythm | Classic | POP |
| `EQ_Select_FYSX_Greenbuds` | X EQ | Stage Rhythm | Cinema Stereo | Classic | POP |
| `EQ_Select_UF_Gbuds` | X EQ | Bass | Live | Pure Voice | POP |

Which table Flycc picks is decided by the code encrypted with 360 Jiagu; it cannot be read statically. Probably via the project/model bytes of the `0x2100/09` answer or the device name.

**Commands of other chips:** Flycc Android's command logic is encrypted, nothing can be taken over 1:1. For AB156x there are only static analyses of the Airoha SDK (sonabud: `0x0E06` ANC, `0x0CD6` battery), never checked on real hardware. Under rule 3 they only enter the allowlist after a test on such earbuds.

**Airoha SDK (AirReps156X, unencrypted) as a source for other chips:** `com.airoha.sdk` knows the chip types AB155x, AB1562 and AB1568 (AB157x/AB158x run through the 1568 branch according to sonabud), each with its own `DeviceControl` class: ANC, EQ, touch on/off, ear detection on/off, auto power off, key mapping, share mode. The 1568 branch uses `RACE_GET/SET_MMI_COMMON_CONFIG` for this. It is a useful source for other earbuds and for our open P2 features (touch mapping). None of it is **checked on real hardware**. Under rules 3 and 6 only with approval and a CLI test.

## Chip tiers, diagnostics export and SDK commands of other chips (2026-12-04)

**Tiers** (`BudsSession.writeAccess`):
- `verified`: chip name starts with `AB157` (tested on AB1571AM). Everything unlocked, factory curves are read.
- `experimental`: another chip, but the `0x2100/0A` answer has the Flycc layout (`DeviceSettings.looksLikeFlycc`: noise control at index 9 and the EQ byte at index 10 readable, 3–9 EQ groups; until 2026-12-11 it also needed ≥ 34 bytes and 5–9 groups). Writes allowed, every change is read back: noise control, the presets the buds announce (`eqPresetCount`), and only the options present in their answer. Custom EQ (`0x0E03`) only with the full AB1571AM layout (`hasFullFlyccLayout`: ≥ 34 bytes, ≥ 5 groups), or when the picked model is marked `liveEQ` in `clone-models.json` (Max V3 TB since 2026-12-11, confirmed by ear); its factory tunings then come from the old layout (`0xF233` → `0xF234` → `0xF260 + n`, only the presets the settings announce). Slots (Save to Earbuds) stay verified-only, in RaceKit and android/race. Preset names from the picked model (`CloneModel.presetNames`), otherwise neutral ("Preset 1–5"), because Flycc picks the name table per product in its encrypted code. No factory curves (NVKEY layout only known for AB157x).
- `readOnly`: chip unreadable or no Flycc layout. Display only.

**Diagnostics export** (`BudsSession.collectDiagnostics`, read commands only): device info `09`, settings `0A`, NVKEYs `0x1002` chip, `0xFC06` firmware, `0xF202`/`0xF203` device name, `0xF2F0` ear detection, `0xF2F3` touch, `0xF2E7` key mapping, `0xF2EA` voice assistant, `0xE18C` configuration (all from the SDK, AB155x/1562), `0xE410`–`0xE414` factory EQ curves (since 2026-12-11, so a report shows how many presets a chip has and how they sound), `0xE401`/`0xE402` and the old-layout EQ keys `0xF233`, `0xF234`, `0xF260`–`0xF265`, the SDK's custom EQ targets `0xF27C`–`0xF27F` and `0xEF00`–`0xEF03` (until 2026-12-13 wrongly `0xF27D`–`0xF280`, `0xEF01`–`0xEF04`), device type `0xF2B0` and model name `0xF500` (since 2026-12-11) (AB1562E answered `0xE410`–`0xE414` empty), plus `0x2C83` GET_MMI_COMMON_CONFIG modules 0/1/2/12 and the last 200 log lines. JSON `flyeq-diagnose-1`. Since 2026-12-19 `0xF203` (the name the user gave the earbuds) is reported only as `set, n bytes (content hidden)` and its answer is logged without content, since reports often become public issues (idea from AirReps Studio v1.13, which masks NVKEY payloads in logs). After an NVKEY read times out, the next one waits 1 s: the `0x0A00` answer names no key, so a late answer would otherwise be taken for the next read. `0x2C83` is in both allowlists as a read command, `0x2C82` (SET) stays blocked.

**SDK commands per chip** (AirReps156X, read statically, not checked on any hardware):

| Chip (SDK) | Function | Read | Set |
|---|---|---|---|
| AB1568 (according to sonabud also 157x/158x) | touch on/off (module 0), auto power off (1, value + seconds), ear detection/auto pause (2), share mode (12) | `0x2C83` module u16 → answer status, module u16, value | `0x2C82` module u16 + value(s) |
| AB1562 | ear detection | `0x2C11` | `0x2C10` |
| AB1562 | key mapping | `RACE_READ_KEY_ACTION_NVKEY_FROM_RAM` | `RACE_SET_KEY_ACTION_NVKEY_TO_RAM` |
| AB155x | ear detection | NVKEY `0xF2F0` (1 byte) | RACE `0x000A` + 1 byte |
| AB155x | touch on/off | NVKEY `0xF2F3` (1 byte) | RACE `0x000E` + 1 byte |
| AB155x | low latency | `RACE_HOSTAUDIO_MMI_GET_ENUM` | `0x1101` |
| AB155x/1562 | key mapping, further configuration | read NVKEY | **NVKEY `0x0A01` WRITEFULLKEY + `RECLAIM` (flash)** |

Plan: unlock flash write paths only once a diagnostics export from such earbuds shows that the key's length and layout match the SDK. Then only: back up the key, change exactly the byte the SDK changes, abort on a different layout, read back.

### Recognising the model on one chip (2026-12-13, from AirReps Studio, MIT)

Several models share a chip (AB1571AM: Pro 3 V7, Pro 2 V5.3, 4 V3). Two things the buds already send tell them apart,
both read only (`CloneModels.detect`, same in RaceKit, android/race and windows/RaceCore, fixture
`shared/fixtures/clone-models.json` fields `firmwareProjects` / `deviceProjects`):

- **Flycc's project id**, byte 1 of the `0x2100/09` info answer: `0x81` = two-mic Max (H25, our tester's Max V3 TB:
  `09 81 AF …`), `0x80` = one-mic Max (H20, AB1561M, not mapped: two of our models fit). AB1571AM answers `0x91`.
- **The project number in the firmware version** (NVKEY `0xFC06`), the third of four numbers: `V310.1.705.59` → 705 =
  S705 = Pro 2 V5.3 TB (the maintainer's buds), 865 = Pro 3 V7, 605 = 4 V3, 505 = Pro 2 V5.2, 62/65 = 4 V2, 235 = 2 V3E,
  25 = Max V3 TB (H25), 82 = Pro 3 V6 (S82, AB1563E), 52 = Pro 2 V5.2 on the AB1562F (S52, `130.6.52.x`), 230 = Max V3P
  (H230) only as `152.6.230.x`: `130.6.230.x` are small earbuds (S230), so there the first number has to fit too
  (`firmwareMajor`; last four from AirReps Studio, 2026-12-28). An update changes the last number (the build, e.g. H20 `…20.125` → `…20.126`);
  Flycc's update server also files firmware by project. The Max answers `0xFC06` empty, so there the project id counts.

A model counts as recognised only when exactly one of the chip's models fits; otherwise FlyEQ asks as before. The user's
pick always wins, and the picker shows the recognised model as "… (recognised)". It unlocks nothing a picked model
would not (on the Max: the confirmed live EQ, Flycc's option list).

**Read-only display of further settings (2026-12-13):** `ExtraSetting.read` (RaceKit, android/race; fixture
`shared/fixtures/extra-settings.json` from `tools/make_extra_settings_fixture.py`) shows, under Settings › "More from the
Earbuds", what the `0A` array holds at these ids (AirReps Studio's names, which cite Flycc's `SettingFragment`):
2 Hey Siri (1 on), 3 connection pop-up (0 on), 4/5 double tap (0 voice control, 1 play/pause, 2 next, 3 previous, 4 off),
6/7 press and hold (Flycc's 12-entry `PressSensor_Control_Pro2` list), 12/13 triple tap (0 off, 1 ANC/transparency,
2 ANC/off/transparency), 14/15 five taps (0 off, 1 low-latency toggle), 21 multipoint switching (0 smart, 1 normal),
23 case sound, 24 Digital Crown, 25 ANC button (Max only), 28 adaptive ANC and 29 vivid transparency (Flycc: `!= 0`),
30 touch only while worn, 31/32 in-ear sensitivity %, 34 head gestures (bit 4 on, low nibble 1 = shake), 36 multipoint
(1 on, 2 off). `0xFF` = not on this model; info flags hide more (flags1 bit 0 Hey Siri, bit 4 five taps; flags2 bit 2
multipoint switching, bit 4 pop-up; stem controls hidden on the Max). Nothing of this is written: none of these ids is in
the allowlist (a test checks it), and each needs a CLI test on a real model and approval first. On the maintainer's
AB1571AM it reads: double tap next / play-pause, press and hold ANC/off/transparency, triple tap ANC/transparency,
touch only while worn on, Hey Siri off, pop-up on, case sound off, head gestures off.

Other findings from the same source, not adopted yet:
- **Max settings bytes** (Flycc `SettingFragment`, matches the tester's settings `… 24:00 25:02 26:00 27:05` and his Flycc
  screenshots): 24 Digital Crown direction (0 back to front, 1 front to back), 25 ANC button cycle (0 ANC/Off,
  1 Transparency/Off, 2 ANC/Transparency, 3 ANC/Off/Transparency), 27 headset colour (hidden on H25; 0-9 = space gray, silver, green, sky blue, pink, midnight, starlight, blue, orange, purple from the firmware's table, 6 and 7 verified; since 2026-12-28 `HeadsetColor` reads it for the picture in the app). Writes
  `0F 18 …` / `0F 19 …` not approved.
- **Battery flags** (last byte of `0D 00` and of the info answer): AirReps reads `& 0x7F == 5` as "both buds report", and
  bit 7 as "left is the agent" when only one does, while FlyEQ reads bit 7 as the lid (`05` closed / `85` open, both
  observed). Open: check with one bud in the case and the lid closed.

## Chip landscape of the clones (AirReps community, as of 2026-12-05)

Source: airpodsreplicas.com (`/useful-apps`, StarFun and FlyCC guides, `/introduction/features`). The community maps model versions to chips and apps. Community data, not checked by us.

| Maker / chip | Model versions (community names) | App Android / iOS | Meaning for FlyEQ |
|---|---|---|---|
| TigerBuilder (TB), Airoha **1571AM** | Pro 3 V7 TB, Pro 2 V5.3 TB, 4 V3 TB | FlyCC / FlyCC | **verified** (our buds) |
| TigerBuilder, Airoha **1562AE** | Pro 2 V5.2 TB (also with **1562E**, BLE name `cc ultra`: issue #1 and the maintainer's own memory, 2026-12-05), Max V3 TB, Pro 1 V4.9 | FlyCC / FlyCC | experimental (Flycc layout expected) |
| TigerBuilder, Airoha **1563E / 1562E** | Pro 3 V6 TB, 4 V2 TB, 2 V3E | FlyCC / FlyCC | experimental; according to the community only "standard EQ, touch, firmware" |
| TigerBuilder, Airoha **1561M / 1562F** | Max V3P, Max V2 Metal, older ones | FlyCC (Max EQ formerly Airoha156x) | experimental or read only |
| **HR** builds, Airoha 1562AE/E | older Pro 2 V5.3 HR / V5.2 HR | BullSuper / G&Link | Airoha chip, but settings via AT text commands on SPP `0x1101`, only the EQ via the Airoha SDK (see "HR builds") → probably read only |
| **Huilian** 247 / 277 / 377 / 377H3 | Pro 3 V7 Huilian (377H3), Pro 3 V6 Huilian (247), Pro 2 V5.4 (377), Pro 2 V5.3 Huilian (277 Pro Max), 4 V2 Huilian (247), 3 V1.2 (A10) | StarFun / StarFun | detected (notice + report + Android read test), not supported |
| BES | Pro 2 BES2600 (Bluetooth name "CsPro2 Hyb" or "CsPro2 Hybird", "BES" on the box, head tracking; not listed by AirReps, issue #13, recognised by the name via `CloneModels.detect`), discontinued models (V4.8, V1.3, Max V2 BES) | – / HBluetooth | unknown, report only |
| Realtek 8763ESE ("KKX") | Max V2.5 | KKX / – | unknown, report only |
| Jieli | cheap clones | no app | no control known, report only |

Further points:
- **FlyCC features according to the community:** 10-band EQ (fixed, "Save to Earbuds" writes into the DSP and stays after switching devices), pressure sensor sensitivity 1–5, mapping of single/double/triple press, **ANC balance left/right** (feed-forward microphones), head tracking, OTA. "Full" for 1571AM and 1562AE, for 1563E/1562E only "standard EQ, touch, firmware". We do not know the sensor sensitivity and ANC balance commands yet (capture needed, rules 3/6).
- **We already have "Save to Earbuds":** FlyEQ sends live via `0x0E03` and, like FlyCC, saves custom EQs permanently to slots 1–4 (NVKEY writes, approved and verified 2026-12-05, see "Approved write commands").
- **Huilian also stores custom EQs on the buds** ("sync directly across to iOS"), which fits `C0 A4` (save custom EQ) in the StarFun APK.
- **iCloud Connect** (pairing across all Apple devices) exists only on Huilian builds according to the community; those are the recommended models for Mac users. Huilian support would therefore be especially interesting for the Mac app.
- **Brick risk:** "Firmware for an Airoha chip bricks a Huilian board immediately." Confirms rule 1: no OTA, and never reuse commands across chips.
- **Model picker in FlyEQ (2026-12-05):** the table above lives in `shared/fixtures/clone-models.json`, mirrored in `CloneModels.swift` / `CloneModels.kt` (both test suites check against the file). For unverified buds FlyEQ shows the models for the chip name it read (for Huilian, for the detection) plus "I don't know". The choice goes into the diagnostics report as `model` (`id`, `name`, `builder`, `expected` = features the community reports). It **never** unlocks a command; that is still decided by the chip read from the buds.
- The community detects the chip by trying FlyCC and StarFun one after the other. FlyEQ can do this without sending anything (RACE service or Huilian detection) and saves that step.

## HR builds (BullSuper app), Airoha with AT commands (APK analysis 2026-12-05)

BullSuper v1.4.58 (`com.hzm.contro.gearphone`), read statically with jadx, nothing executed, not checked on any hardware. The app code is not encrypted (unlike Flycc).

**Transport:** two paths side by side.
- **Settings via text commands (AT)** on classic **SPP `0x1101`** (library `akexorcist/bluetoothspp`, `createRfcommSocketToServiceRecord`), line ending `\r\n`. No RACE, no `0x2100` channel as with Flycc.
- **Custom EQ and OTA via the Airoha SDK** (`com.airoha.sdk`, branches 155x/1562/1568) on the known Airoha channels: SPP `00000000-0000-0000-0099-AABBCCDDEEFF` or RACE GATT `5052494D-…`. EQ: `getAirohaEQControl().setEQSetting(101, payload, true, …)` (101 = custom EQ, permanent), `resetEQSetting(7)`, `getAllEQSettings`.

**Consequence for FlyEQ:** HR buds have the Airoha channel, so FlyEQ finds them. The Flycc settings (`0x2100/0A`) very probably do not exist there → tier "read only". A diagnostics export from HR buds would confirm this. The Huilian read test is not offered to them (`Huilian.canProbe` requires the Airoha UUID to be missing).

**AT commands (read = without `=`, answer `XX=value`):**

| Command | Meaning (from the app) |
|---|---|
| `AT+CB` | Overall status on connect: `CB=<version>,<…>` plus further lines `CA=` name, `CC=` battery, `CE=` ANC, `CD=` ear detection, `CF`/`CG` volume/slider values, `CH=` EQ preset (0–6), `CI=` key mapping (L,R,mode), `CJ=` keys, `CK`, `CL=` gaming mode, `CO`, `CM=` popup icon, `CN=` EQ variant, `VER=`, `PRO=`, `MANU=` |
| `AT+CE=<n>` | Set ANC: 0 ANC, 1 off, 2 transparency, 3 adaptive (corrected 2026-12-17 after AirReps Studio, which cites BullSuper `DevFragment.getATCEKeyByTabIndex`; before we read 0 as off) |
| `AT+CH=<n>` | Set EQ preset |
| `AT+CD=`, `AT+CL=`, `AT+CK=`, `AT+CO=`, `AT+VAD=` | Ear detection, gaming mode, further switches, conversation detection |
| `AT+CJ=<l>,<r>`, `AT+CI=…` | Key mapping left/right |
| `AT+HEAD=`, `AT+YES=`, `AT+NO=` | Head gestures |
| `AT+CF=`, `AT+CG=` | Sliders (values 0–n) |

`CB=` version: `02`/`04` = without ANC selection, `03`/`05`/`06` = with; identifiers `02E`, `03E`, `04E`, `05E`, `06E`, `03M`, `14E` (with/without conversation detection).

**Never send (never goes into any allowlist):** `AT+SN=`, `AT+SNL=`, `AT+SNR=` (write serial numbers), `AT+CA=` (name), `AT+ICON=` (popup icon), `AT+EQE=`, anything via `BtOtaManager`/`libfota*`.

**Detection without sending:** not unambiguous. HR buds do not identify themselves; BullSuper too only recognises them by the answer to `AT+CB`. Hints without sending: the chip name (NVKEY `0x1002`, which FlyEQ reads anyway) starts with `AB1562`/`AB1563`, and the SDP cache contains `0x1101`. That also fits TigerBuilder buds with the same chip, though.

**Decoding (2026-12-17, from AirReps Studio `hr.ts`, MIT):** `CC=<L>,<R>,<Case>` with ≥ 128 = charging (minus 128), 127 and 255 = not there; `CH=` is 1-based (1…7, 7 = custom EQ from the Airoha SDK); `CB=` versions containing `02`/`04`/`14` have no noise control selection. `CloneReads.swift` / `HR.kt`, vectors `shared/fixtures/clone-reads.json`.

**HR check (`AT+CB`), approved by the maintainer 2026-12-05 (pure read command, Android; Mac since 2026-12-17):** only if the chip name and SDP cache match as above and the buds are not verified, the overview shows "Check for HR build". Only after a tap and confirmation, FlyEQ opens a second SPP channel (`0x1101`) to the connected buds, sends exactly `AT+CB\r\n` (guard `HR.Guard`: only these bytes), reads for at most 3 s and closes. The answer (`KEY=value`, without `SN…`) goes into the diagnostics export as `hrProbe`; if it contains `CB=`, the amber notice "HR build detected, not supported yet" appears. **Not tested yet** on real HR buds. **Mac (2026-12-17):** the same check via IOBluetooth RFCOMM on the SDP record of `0x1101` (`ClassicSPP.swift`, guard `HRBuild.Guard`), offered in Settings › About These Earbuds for unverified AB1562/AB1563 buds; FlyEQ talks GATT and knows no address, so it takes the connected classic device with SPP + Airoha SPP of the same name, or the only one. The status is shown read only and goes into the diagnostics export as `hrProbe`. iOS: not possible (no classic SPP for apps).

## Custom EQ level (2026-12-04)

Reported: a custom EQ based on "Electric Sound" without changes sounded louder than the preset. Measured (factory curve vs. sent coefficients, absolute incl. master gain): +2.2 to +7.1 dB per preset. Cause: the fit ignores the overall level, the Airoha library picks about +2 dB by itself at master gain 0, and the factory presets sit at −4 … 0 dB. Fix: `PEQFit.levelMatchedMaster` measures the level of the coefficients at 0 dB (100 Hz–10 kHz) and sets the master gain (≤ 0, linear in the library) so that the curve plays at the level of factory curve + user curve. Test: an unchanged custom EQ deviates by < 0.5 dB for all five presets. Without a base ("Flat") it is aligned to 0 dB.


**Fit accuracy (2026-12-04):** the factory stages can be converted back into peaking bands (frequency exact from the denominator, gain/Q estimated, Airoha's filter formula deviates slightly from RBJ). `PEQFit.tuned` additionally starts the fit there and takes the more accurate result. Unchanged custom EQ against the factory curve, RMS: SL 0.19, Pure Voice 0.07, Electric 0.07, HiFi 0.03, Ultra Bass 0.00 dB (before up to 0.49 dB RMS and 1.2 dB peak).

## Reports about headphones FlyEQ can't support (2026-12-13)

The "Unknown earbuds" report drew issues about brand headphones (SOUNDPEATS H3 with a Qualcomm chip, #3/#4; TRACER
XtremeBeat Lite with only A2DP/AVRCP/HFP, #7/#8). The report screen now states that FlyEQ is made for AirPods-style
clones with an Airoha chip, and `UnknownDevicesReport.gate` (RaceKit, android/race) decides whether it may become an
issue. It looks at the devices without RACE, the connected ones if any:
- all of them with a Qualcomm UUID (base `-d102-11e1-9b23-00025b00a5a5`, e.g. GAIA `00001100-…`, `eb04…eb07`) →
  `guess = "qualcomm"`, "Qualcomm chip detected", no issue;
- the user answers "No, other headphones" to "Are these AirPods-style earbuds?" → no issue;
- an issue was already opened on this device for the same names (stored locally) → "already reported";
- otherwise the issue opens once a question is answered; the answer goes into the report as `clone`.
Saving the file stays possible in every case, so unrecognised clones are never shut out.

## Huilian earbuds (StarFun), no RACE (research 2026-12-05)

Other AirPods clones use chips from **Huilian** (model codes 247, 277, 377, 377H3) and the **StarFun** app. Flycc does not recognise them. Everything here comes from **OpenHuilian** (github.com/spacedouut/OpenHuilian, AGPL-3.0, as of 2026-11-23), checked there on an **H3Pro Max3 (377H3)**, **never tested by us on real hardware**. Only facts taken over, no code.

**Transport:** classic Bluetooth, **SPP/RFCOMM channel 3** (SDP name `SL_SPP`). Channel 1 is HFP (AT commands). Only one SPP connection at a time. Android: RFCOMM as with Airoha. Mac: SPP via IOBluetooth or `/dev/cu.*-SPP` possible, not implemented. **iOS:** SPP does not work there without MFi, but StarFun exists for iOS too. The firmware has its own BLE host (`task bleh`, own `ble_addr`), so StarFun for iOS very probably uses a **GATT service** that OpenHuilian does not document (probably with the same `C0` frames, unconfirmed). The iOS/Mac report for unknown earbuds lists exactly these GATT services; the first report from Huilian buds will show which characteristic it is.

**Framing:** request `C0 <cmd> <payload>`, answer `C0 <cmd> <len u8> <payload>`, values little-endian. The firmware mirrors settings to the other bud itself. Login `C0 01`/`C0 02` (challenge, LFSR-obfuscated); according to OpenHuilian (`hl info`) not needed for read commands.

**Read (approved for the harmless read test, only these):**

| Command | Content |
|---|---|
| `C0 03` | Marketing model (ASCII, e.g. `377H3`, `H3Pro`) |
| `C0 05` | Firmware, 11 decimal digits (ASCII) |
| `C0 09` | Battery, 3 bytes: **right, left, case** (corrected 2026-12-17 after AirReps Studio, which cites StarFun `HomeActivity2.setBatteryInfo`); `0xFF` not there, `0x7F` unknown, bit 7 = charging |
| `C0 59` | ANC mode (index into `{0,1,2,5}` = off, ANC, transparency, adaptive) |

Further read commands according to OpenHuilian, not approved: `04` model literal, `0A` ear status, `10` answering bud, `12` link status, `52` EQ mode, `55` ear detection, `5A`–`5D` gestures, `5E` gaming mode. Deliberately never: `06`/`53` BT address, `07` device ID, `51`/`70`/`71` serial numbers, `54` name (personal).

**Write (not approved, only after a CLI test on real buds and approval, rules 3/6):** `69` set ANC, `65` ear detection, `6E` gaming mode, `6A`–`6D` gestures, `62` EQ mode, `64` name.

**Dangerous, never goes into an allowlist:** `C0 83` read flash (without address check), `C0 61`/`80`/`81` write serial numbers, `C0 63` write BT address, `55 AA …` updater/OTA, text commands `+test=…` (e.g. `+test=recover` = factory reset, `+test=pair_…`), `+NTC=` ANC gains on channel 1.

**AirPods emulation:** the firmware contains an Apple Accessory Protocol server (SDP service `74ec2172-0bad-4d01-8f77-997b2be0722a`, L2CAP PSM `0x1001`) and a proximity pairing advertisement. On the iPhone, the battery popup and possibly noise control therefore run through iOS itself.

**Detection in FlyEQ (without sending):** the Android SDP cache contains SPP (`0x1101`) and the AAP service, but not the Airoha SPP UUID → "probably Huilian" (`UnknownDevice.guess = "huilian"`). Whether the cache really shows the AAP service for Huilian buds is unchecked. The report offers the **read test** for every audio device with SPP and without the Airoha UUID: on the user's tap, SPP via the UUID `0x1101`, exactly the four read commands above via `Huilian.Guard` (only lets `C0 03/05/09/59` without payload through), 3 s time limit each (as in StarFun), one after the other, answers raw (hex) in `unknownDevices.devices[].probe`. Nothing is written.

**Mac (2026-12-17):** the same four reads via IOBluetooth RFCOMM on the SDP record of `0x1101` (`ClassicSPP.swift`, guard `Huilian.Guard`), in the unknown earbuds report under "Read test over the serial port", only for connected devices with SPP and without the Airoha SPP UUID, after a tap and confirmation. Answers raw in `probe` (method `huilian-read`) and decoded on screen (`CloneReads.swift`, vectors `shared/fixtures/clone-reads.json`). Checked only that IOBluetooth lists paired devices inside the sandbox; never run against real Huilian buds.

**iPhone (2026-12-20, best-effort over BLE GATT):** iOS cannot do classic SPP, so the same four reads go over BLE GATT instead (`HuilianReadProbe` in RaceKit, offered as `HuilianBLEReadSection` when a Huilian device is in the report). Since StarFun's iOS GATT channel is undocumented, the probe discovers a writable + notify characteristic under the StarFun service `fff00000-e8a5-bfe5-ae89-e7bb85e8819a` (or the generic `FFF0` next to it) and writes `C0 03/05/09/59` there, each checked by `Huilian.Guard`, one at a time, 3 s each; replies reassembled with `Huilian.ReplyReader`. Same `probe` map shape and method `huilian-read` as the Mac, so the report is identical across platforms. **Update 2026-12-28 (from AirReps Studio, issue #60 there):** the buds advertise over BLE as **"StarFun BLE"**, whatever their audio name is, in the open case and for a short time after leaving it. Studio reached an owner's Pro 3 V6 on an iPhone over `FFF0` (write `FFF1`, notify `FFF2`), after StarFun's handshake (`C0 01`, `C0 02`). FlyEQ now recognises that name in the search, prefers `FFF1`/`FFF2` and scans when the earbuds aren't connected; it still sends only the four getters, so whether they answer without the handshake is open. Not yet verified with FlyEQ on real Huilian hardware.

### StarFun APK (v2.0.7.16, decompiled 2026-12-05, read only)

Static analysis with jadx, nothing executed. Confirms OpenHuilian and adds:

- **SDK:** `com.sjbt` (log tag `SJ_SDK`, Shenju). Android connects only via **SPP**: `createInsecureRfcommSocketToServiceRecord(0x1101)`, i.e. via the UUID, not fixed to channel 3. 3 s time limit per command, only one command open at a time.
- **GATT (probably the iOS path, unconfirmed):** the SDK contains GATT UUIDs that the Android app itself does not use: service `0000fff0-…` with write characteristic `0000fff1-…` (app → buds), read/notify `0000fff2-…`, error `0000fff3-…`, plus a service `fff00000-e8a5-bfe5-ae89-e7bb85e8819a` (buds → app). `FFF0` is a generic service many devices have; it alone does not identify a Huilian device. The iOS/Mac report already lists these services.
- **Handshake:** the app first sends `C0 01 3D` + 61 random ASCII characters, the buds answer with `SL` (`53 4C`) from byte 3, then `C0 02 3D …` as an encryption check. This is how the app checks whether the buds are genuine (if they do not answer with `SL`, it reports "not supported"). Only then it reads `C0 11`, `03`, `04`, `05`, `06`, `07`, `08`, `09`. Whether the firmware also answers read commands without the handshake is not stated in the APK; OpenHuilian says yes. FlyEQ does **not** send the handshake (if nothing comes back in the read test, it says "no answer", which is a result too).
- **Answer:** the app takes the payload from byte 3 and drops the **last byte** (probably a checksum or terminator). Whether `len` counts this byte is open. The report therefore stores the answer raw.
- **Battery `C0 09`:** `0xFF` = no value (bud in the case/off). Order right, left, case according to AirReps Studio (see the table above).
- **Further read commands from the app (not approved):** `C0 0C` ANC support (`00` none, `01` ANC, `A1` ANC + adaptive), `C0 11` working status, `C0 17` EQ support, `C0 90` list of factory EQs, `C0 92`/`93`/`94` custom EQ (parameters, length, data).
- **Write (not approved):** `C0 A0 01 <n>` select factory EQ, `C0 A3 <len> <data>` send custom EQ, `C0 A4 …` save custom EQ (probably flash), EQ band = `00 <band> 00 00 <gain float32 LE>`. So Huilian buds would also have a freely adjustable EQ.
- **Another product line in the same SDK:** "BIU" frames with head `0A`, 16-byte header (sequence, command `0x800x`, split, length, offset, CRC8-Maxim) for `metabuds_tws`, `MS7369`, `MS7771`. Not Huilian, irrelevant for FlyEQ.
- **Product types (`C0 08`):** standard TWS devices of the 2nd/3rd generation, "pro", custom shapes and `yp3`; chip names include `TWS200`, `TWS200G`, `TWS206`.

## Buttons of the Max V3 TB (maintainer's experience, 2026-12-30)

Tried out on one Max V3 TB (firmware V310.6.25.13), written down because no manual says it. Nothing here is sent by FlyEQ; the
help page (`FlyEQ/Sources/Help/HelpGuide.swift`) shows it.

| What | How | What happens |
|---|---|---|
| Pairing mode | hold the noise button for about 5 s | the light at the bottom blinks green, the pairing signal is sent (seen over the air 2026-12-28) |
| Reset | hold the crown and the noise button together for about 10 s | one hears them disconnect, all pairings are gone, they show up under their original name and start again; no factory reset of the settings as far as known. Does not work every time; after a good while in the case it did again (why is unknown) |
| Restart | into the case, flap closed, then out again | the guide waits 20 s, which is chosen, not measured. The magnets do not always catch |

The light is green (amber while charging), never white. One battery only; the soft case has none. From AirReps Studio and
r/AirReps, not seen by us: after a firmware update they can believe they are still in their case and ignore the buttons, noise
cancelling and wear detection until they have been in it once.

**Comparing both ear cups** (`BudsSession.compareSides`, read only): the EQ keys named in `0xF234`, the firmware number `0xFC06` and
the limiter `0xE106` are read from both cups with the approved reads and compared; a difference counts only after a second look. The
maintainer's pair leaves `0xFC06` empty. A live EQ (`0x0E03`) that reached only one cup cannot be seen this way.

## Pop-up signal over Bluetooth LE (2026-12-29)

What makes the battery pop-up appear on an iPhone: a proximity pairing advertisement, manufacturer data of company
`0x004C`, type `07`. The clones imitate it. FlyEQ only receives it (`ProximitySignal` in `android/race`, vectors
`shared/fixtures/proximity-signals.json`); nothing is sent and no RACE command is involved. The field layout comes from
[CAPod](https://github.com/d4rken-org/capod) (GPL-3.0). The Max V3 TB and Pro 2 lines below were heard on 2026-12-28 with
`tools/popup_test.py signal` on the Mac, **not yet on an Android phone**.

**Status form**, `07 19 01` (some clones `07 13 01`), offsets from the `07`:

| Byte | Meaning |
|---|---|
| 3-4 | Model, high byte first: `14 20` Pro 2, `24 20` Pro 2 USB-C, `27 20` Pro 3, `0A 20` Max, `1F 20` Max USB-C |
| 5 | Status. Bit 5: the left earbud is the main one, otherwise left and right are swapped. Bit 6: sent from inside the case. Bit 2: both in the case |
| 6 | Battery in 10 % steps: low half left, high half right (`F` = not there). Headphones: low half |
| 7 | High half: charging (bit 0 left, bit 1 right, bit 2 case). Low half: case in 10 % steps |
| 8 | Lid: bit 3 set = closed. Only valid with status bit 6 or 2 |
| 9 | Colour (not decoded) |
| 11-26 | Encrypted on genuine devices. Clones send them open: 12 left, 13 right, 14 case in percent, bit 7 = charging |

**What the clones do differently:**

- **Max V3 TB:** byte 6 stays at `09` (90 %) whatever the battery is. Byte 12 changed between captures (43, 42, 53, 23 %).
  In one capture bytes 11-26 turned into random-looking data after about 55 s; then the signal holds no usable battery.
- **Pro 2 clone** (which one is not recorded): bytes 6 and 7 stayed at 100/100/70 % while bytes 12-14 changed and said
  93 % for the case. Which of them is right is open, so the decoder returns both readings.

**Short form**, `07 0F 00 <model> <address, 6 bytes> <6 bytes>`: names the sender's **own classic Bluetooth address**
(checked: it equals the address the maintainer's Max is paired with on the Mac). A match with a paired device would
therefore recognise one's own headphones without guessing by model or signal strength. Bytes 11-14 repeat bytes 11-13 of
the status form for the Max (`02 17 17`, then `64`). The Max also sends the short form with `35 35 35 64` and the Pro 2's
model; those look like defaults and are not read as a battery, and the model in the short form is not reliable.
The address is personal: mask it on screen and in reports.

**Capturing on Android:** the debug build has a second launcher icon "FlyEQ Signals" (`app/src/debug/…/signal/`, not part of
releases). It lists the signals with time, count, strength and decoded values, takes marks ("Case opened", "Taken out" …) and
shares everything as text with masked addresses.

**Battery pop-up in the Android app** (Settings › App, off by default; `popup/` in the app, rules in `BatteryPopup`):

- The Bluetooth chip watches in low power mode for the short form with the address of a profile (hardware filter, results
  through a `PendingIntent`, so the app need not run). Other people's earbuds do not even wake it.
- A profile's earbuds connecting counts as well, in case the short form does not come.
- After either, the battery comes from the short form or from up to 7 s of listening for the status form: at least -65 dBm,
  the right kind (over-ear or not, if known), and only if all senders agree. Otherwise nothing is shown.
- Shown once until the earbuds were silent for 60 s, not while the app is open. As a card from below (`PopupWindow`, needs
  "Display over other apps"; a touch next to it only closes it), otherwise, on the lock screen and if
  the user prefers it, as a silent heads-up notification. Page with a preview: Settings › App › Battery Pop-up.
- While the card is up, FlyEQ reads the noise mode, the transparency level and the EQ once (`BudsActionService.ACTION_READ`),
  only from earbuds that already are the phone's headphones, and lets go of the channel. Not reached: the card shows the last
  connection and says so. Reading writes nothing.
- The transparency level (`TransparencyGain`) is the one control so far: greyed out in other modes, a second tap switches
  transparency on. It goes through the usual checks with read-back. No new command.
- MagicPods (named as a source of ideas) controls Airoha clones in its closed Windows app only; its open Linux core has no
  Airoha code, so nothing was taken from it.
- Tested 2026-12-29 on the emulator with simulated beacons (netsim): app closed, app updated, stranger's address, default
  values first, switched off, and the card (app closed, touch beside it, pulled down, timed out, locked phone gets the
  notification instead). A Bluetooth restart ends the search until the app opens or the earbuds connect. **Never tried with real earbuds on a real phone.**

- **Offered after adding earbuds** (`ui/PopupOffer.kt`, 2026-12-31): "Do you like this pop-up?" with the real card, once, unless it is on
  or was declined. Turning it on goes on to the signal check, also under Settings › Battery Pop-up › Check Signals.
- **Signal check** (`SignalCheck` in `android/race`): the earbuds go into the case, then only the lid is opened (headphones are taken out)
  and FlyEQ listens for up to 20 s. Three outcomes: the short form named the pair's own address and there was a battery (comes when the
  case opens); a battery without a name (comes once they connect); nothing usable. If the earbuds were connected just before, their
  battery over RACE also tells which of the two battery fields is right; kept per profile only when exactly one of them fits, never for
  headphones. Its log (closed until asked for) shows only these signals, addresses masked, and can be shared as text.
- Tested on the emulator with made-up signals only ("FlyEQ Add Test" in the debug build).

**Is the short form the pairing signal?** Probably, not proven. In the captures of 2026-12-28 it came once for 12 s in a row (49 times),
which fits holding the noise button for pairing mode, and otherwise as single signals. If it comes in pairing mode only, the pop-up can
never recognise a pair by opening the case and has to wait for the connection; the signal check will show that.

**New earbuds nearby** (2026-12-31; rules `Introduction` in `android/race`, app `popup/NearbyEarbuds.kt`): offers to connect earbuds in
pairing mode that the phone does not know yet. No switch of its own. While FlyEQ is open it listens as long as nothing is connected
("Nearby devices" permission, which the setup asks for anyway) and shows them on the setup's page or the overview (a dot on its tab),
never as a card over the app. While the battery pop-up is on, a card comes over other apps, with the app closed.

- Same signal, same format as above, but the address is not known beforehand, so the Bluetooth chip lets every short form through (for
  the battery pop-up as well, so FlyEQ wakes up more often) and FlyEQ sorts out: at least -55 dBm, at least 3 signals within a 4 s closer look, not paired, no profile, not offered in the last 24 h
  (only a short code of the address is kept for that, at most 20). The numbers are guesses until tried with real earbuds.
- The signal names the imitated model, the same on every chip, so the card promises nothing. "Connect" starts Android's own pairing
  (`createBond`), Android asks the user. Once they are connected for audio, FlyEQ opens the usual control channel, reads the chip and
  settings and lets go; **nothing is written** and there is no new command. The answer is on the page, or a notification: works, can only be read, not
  supported (connected for audio but no answer for 20 s), paired but not connected, not paired. Its tap opens the app, where the sheet for new
  earbuds follows, or the Bluetooth settings.
- Without "Display over other apps", and on the lock screen, the offer is a notification with "Connect".
- Tested on the emulator with made-up signals; there pairing and reading were pretended, only a pairing that fails was real. **Open:** whether the
  phone connects the audio by itself after such a pairing, and whether the signal really comes in pairing mode only.

**Open, needs real earbuds and a real phone:**

- Does an Android phone receive both forms, also with the hardware filter (`07` as the first byte) and with
  `neverForLocation`, which makes Android leave out some beacons?
- Do the clones still send while they are connected to the phone, and how soon after opening the case does the short form come?
- Do bytes 12-14 match the battery over RACE (`0x2100/0D`)? Is `35` (53 %) in the status form a real value or a default?

## BES2600 earbuds (HBluetooth), no RACE (research 2026-12-20)

Another family of AirPods clones uses a **Bestechnic BES2600** chip (issue #13, "CsPro2 Hyb" / "Pro 3 V6 TB" area) and the **HBluetooth** app (iOS, `com.hsc.hbluetooth`). These are **not Airoha** and speak no RACE. Everything here comes from **static analysis of the decrypted HBluetooth binary** (`bes-lab/bes-findings.md`). Control is still untested, but **all five getters have been answered by a real pair** (issue #13): the battery on 2026-12-22 (`A5 00 09 21 01 00 00 03 64 64 64 E7` = 100/100/100, which confirmed the CRC), the rest including the whole EQ on 2026-12-26 with FlyEQ 0.9.21 on an iPhone. Only facts taken over, no code.

**Transport:** BLE **GATT** (not SPP), so the read test runs on iPhone too, unlike Huilian/HR. Primary service `01000100-0000-1000-8000-009078563412`; TX (write / write-without-response) `03000300-0000-1000-8000-009278563412`, RX (notify) `02000200-0000-1000-8000-009178563412`. A second service `66666666-…`/`77777777-…` appears in the issue #13 report but not as a string in the HBluetooth binary. The BES SDK inside Phoenix Nirvana names it the **OTA (firmware update) service** (2026-12-27), so FlyEQ must never touch it. TX/RX roles are probable, not yet confirmed on a live link.

**Framing:** `A5 00 <len> <body> <CRC>`, where `len = len(body) + 1` (one byte at offset 2). Body = command ID (u16 **little-endian**) + subcommand + parameters. **CRC resolved (2026-12-23, confirmed on a real frame):** every command the app sends goes through `assemblyData:`, which builds `getResultData:` (= `A5 00 <len> <body>`, no CRC) and appends **one CRC-8/MAXIM byte** (`crc8_maxin_checkWithBytes:length:`, Dallas/Maxim 1-Wire, reflected, step `0x8C`, init 0) over the whole `A5…` frame. Verified against the real battery reply above: CRC-8/MAXIM of the first 11 bytes = `E7`, the reply's last byte. Replies use the same `A5 00 <len> <body> <CRC>` shape and the app validates them (`crcConfirmError`). RaceKit/`android/race` now build and check this CRC (`BES.crc8Maxim`, `replyCRCValid`). Correction 2026-12-26: sent **without** the CRC only the battery getter was answered, and we concluded the EQ and noise getters were not implemented. With the CRC (FlyEQ 0.9.21) all five answer, so the missing CRC was most likely the reason; always send it. Correct full request frames: battery `… 0F 01 27 00 00 D0`, custom-EQ get `… 32 01 10 00 00 1C`, normal-EQ get `… 31 01 14 00 00 CC`, supported `… 05 01 01 00 00 28`, noise `… 41 01 09 00 00 FB`.

**Read (approved by the maintainer 2026-12-20 for the harmless read test; five until 2026-12-28, now only these four):**

| Command | Frame | Content |
|---|---|---|
| Supported functions | `A5 00 06 05 01 01 00 00` | `getSupportedFunctions` (cmd `0x0105`) |
| Battery | `A5 00 06 0F 01 27 00 00` | `getCangInfo` (cmd `0x010F`); parser reads reply offsets 8/9/10, each masked `0x7F` = left/right/case, top bit unknown |
| Noise mode | `A5 00 06 41 01 09 00 00` | `getCurrentNoiseReductionParameters` (cmd `0x0141`) |
| EQ (custom) | `A5 00 06 32 01 10 00 00` | `getsCustomEqualization` (cmd `0x0132`) |

These are getters only. The allowlist `BES.Guard` (RaceKit `CloneReads.swift`, vectors `shared/fixtures/bes-reads.json`) lets exactly these four frames through and blocks everything else. On iOS and Mac the read test is `BESReadProbe` (its own CoreBluetooth central): connect to the peripheral offering the BES service, subscribe to RX, write each getter, collect the raw reply, disconnect. Answers are stored raw (hex) in `unknownDevices.devices[].probe` (method `bes-read`); the battery reply is also decoded on screen where possible. Nothing is written.

**Android (2026-12-20):** the protocol is mirrored in `android/race` (`Bes.kt`, same fixture `bes-reads.json`, `:race:test`). The read test is `BesGatt` (`app/bt/BesGatt.kt`) over **`BluetoothGatt`** — the one BLE-GATT path in the otherwise RFCOMM-only Android app. Offered in the unknown-earbuds report for a device connected for audio that is not Airoha, on the user's tap: `connectGatt` (needs only `BLUETOOTH_CONNECT`, no scan, so detection is by GATT discovery, not an SDP UUID), discover the BES service, enable the RX notify (CCCD), write the four getters through `Bes.Guard`, collect the raw reply, disconnect. Same `probe` map and `bes-read` method as iOS/Mac. Unverified on real BES hardware; if the service isn't found the test says so.

**EQ reply (decoded 2026-12-26 from real replies, `BES.parseEQ`, fixture `eq` in `bes-reads.json`):** `A5 00 B3 <31|32> 02 <14|10> 00 <00 AC> <172 bytes> <CRC>`. The two bytes before the payload are its length (u16 **big-endian**). Payload: level left and right (float32 LE, both +2.0; probably dB), band count (u32 LE, 10), then 16 bytes per band: type (u32 LE, always 1, probably peak), gain in dB, frequency in Hz, Q (float32 LE). Normal and custom EQ held the same curve: 60 Hz -2.0 / 100 -1.8 / 172 -11.0 / 500 -7.0 / 800 +0.3 / 1900 +0.8 / 2500 +0.3 / 3500 +0.2 / 6000 -1.0 / 16000 +1.0, Q 0.6 to 0.8. Noise mode answered `A5 00 07 41 02 09 00 00 00 27`, supported functions `A5 00 11 05 02 01 00 00 0A BD 64 64 64 00 00 01 00 01 60 98` (not decoded).

**Custom-EQ setter (traced in the app binary 2026-12-27; approved only for the write-back and bass tests, which passed on real earbuds 2026-12-27, and the EQ test):** `A5 00 <len> 33 01 15 <payload length u16 BE> <payload> <CRC>`, the payload being the same block the getter returns. The app copies the 12-byte head (bytes 9 to 20 of the reply) and each band's type from the reply and only changes gain, frequency and Q; its overall gain slider replaces the float at bytes 4 to 7 of the head, so that one is the total gain and "level right" above is only a guess. The packet goes out in one piece, as a write **with** response. HBluetooth sends it on every tap on an EQ (`clickEqualization`) and sends no separate save command after it. Reset (`clickReset`) reads the normal EQ (`0x0131`) again. The call EQ has its own pair (`0x0135` / `0x0136`), not used. New values play right away, without a separate select command (bass test 2026-12-27). Ranges HBluetooth accepts (number dialog `CustomMaskView clickComplete`, same numbers in its hint texts): gain -30 to +30 dB (the slider too), frequency 20 to 100,000 Hz, Q 0 to 5, total gain -5 to +5 dB; its plus and minus buttons step 0.1 dB without any check. These are the app's limits, not proof that the earbuds play such values cleanly. It survives a restart (2026-12-28). Open: from which boost on it distorts. The answer is `A5 00 07 33 02 15 00 00 00 FB`; the last byte before the CRC is probably a status, 0 = OK.

**Second source: Phoenix Nirvana 1.3.9 (Android, read statically 2026-12-27).** Same maker and server as HBluetooth. It confirms the EQ commands (`31` reset, `32` read, `33` write), the field order (type, gain, frequency, Q) and the input ranges: gain -30 to +30 dB, frequency 20 to 100,000 Hz, Q above 0 up to 5, total gain -5 to +5 dB. It writes the total gain to **both** floats at the start of the payload. These are limits of the app, not proof of clean sound.

**Filter types:** the public BES SDK source in [OpenPineBuds](https://github.com/pine64/OpenPineBuds) (`iir_process.h`) has the same structure (`gain0`, `gain1`, count, then type, gain, frequency, Q) and numbers the types 0 low shelf, 1 peak, 2 high shelf, 3 low pass, 4 high pass. So type 1 in the replies is a peak. The other types are untested on real earbuds.

**HBluetooth's EQ pages (tester's screenshots, 2026-12-27):** the EQ list shows "default" plus profiles the user can add ("add eq"), here "Bass" and "Neu". Only "default" comes from the maker (confirmed by the tester). The tester's own profile "Bass": 70 Hz +10.3 dB, 100 +1.8, 172 -0.5, 500 +1.7, 800 +1.0, 16,000 +5.4, 4,900 +8.0, 8,500 +7.9 (Q 0.6 to 1.0, more bands cut off), total gain +1.0. The gain slider ends at +30 dB, and the bands need not be sorted by frequency. None of this shows what the earbuds accept or how it sounds.

**Normal EQ (`0x0131`), not sent since 2026-12-28:** probably not a plain getter but the switch back to the maker's EQ. Both vendor apps send it when the user picks the default EQ, without writing an EQ after it: Phoenix Nirvana in `CustomEqViewModel.setEq` (`isDefault() ? getReverseCmd() : getSaveCmd()`) and `reverseBalance`, HBluetooth in `clickReset` and in the branch at `0x100085c70`. FlyEQ's read test and EQ test sent it as a read. The first restart check sent it right after reconnecting, so its report (2026-12-28: custom EQ `0x0132` reads back unchanged, original sound heard) cannot tell whether the restart or this command brought the original sound back. In the live runs a new EQ always followed it, which would hide the effect. It carries no values, and picking an EQ in the vendor app should undo it. **Second run 2026-12-28 without it:** the custom EQ was heard right after the restart, before any app connected. So the earbuds keep and play it by themselves, and the first result most likely came from this command (one pair, not tested in isolation). FlyEQ 0.9.21 and 0.9.22 beta 1 still send it in the read test.

**Custom EQ in the app (iPhone and Mac, 2026-12-28):** `BESLink` finds the earbuds (known ones by their identifier, new ones by service or name while sound goes to Bluetooth headphones), `BESControl` talks to them, and `BudsLink` hands them to the normal session, so battery, editor, presets and profiles work as with Airoha earbuds. No RACE frame goes out on this connection. The earbuds' own EQ is read and saved per pair before the first write (`besEQ.<id>`, kept when the profile is deleted) and shows as the one factory preset "Original EQ", which is also the way back. Own EQs play on top of it: both curves are fitted into the ten bands (`BES.tuned`), so frequencies and Q change too. The total gain goes down as far as needed to stay under the loudest point of the original; when -5 dB is not enough, all changes are scaled down together and the editor says so. The curve maths assume the usual peak filter (RBJ, 48 kHz), which is not confirmed for this chip. Every EQ is stored on the earbuds, so it is only sent once a slider rests, and the same EQ is never sent twice. An EQ from another app is never overwritten unasked; the user can also make it the new original. Limits: a second device that first connects while one of FlyEQ's EQs is on the earbuds takes that one as the original, and a connection masked by the vendor app gets no answer in normal builds (earbuds in the case, then connect again). Tested against simulated earbuds (`BESControlTests`, `BESReadsTests`; debug launch arguments `-demo -demoBES`), the EQ command itself on one real pair.

**State (decoded 2026-12-28):** the reply to `05 01` holds everything: byte 9 which functions exist (bit 0 noise control, 2 wear detection, 3 game mode), 10/11/12 battery left/right/case, 13 noise mode, 15 wear detection, 16 game mode.

**Other setters (not approved, shown read-only in the app):** wear detection `15 01 43 00 01 <0/1>` and low latency `16 01 07 00 01 <0/1>`, the same bytes in HBluetooth and Phoenix Nirvana. The code can build the frames, the guard blocks them.

**Detection in FlyEQ (without sending):** the GATT survey sees the BES service → `UnknownDevice.gattGuess` returns `"bes"`, which keeps the report's issue gate open (BES is not a foreign chip). The unknown-earbuds report then offers "Read test over Bluetooth" (`BESReadSection`) on the user's tap and confirmation.

**Masked connection (decoded 2026-12-27):** the vendor apps open with a short exchange, and from then on every byte in both directions is XORed with one key byte. The app sends `58 49 4F 4E 47 <random>` ("XIONG" + byte), the earbuds answer with at most 5 bytes starting with `48`, whose last byte is their share of the key. Source: Phoenix Nirvana 1.3.9 (`AppSecret` / `libapp_secret.so`, `BleManager.sendXor`); HBluetooth 1.4.8 contains the same two markers (`58494f4e47`, `485343`). Two replies in the tester's reports fit exactly: `EB 4E 47 6F …` (2026-12-23) is a battery reply with key `4E` (100/100/100), `8A 2F 26 0E 2E 2F 2F 2C 76 72 7F 46` (2026-12-27) one with key `2F` (89/93/80), both with a correct CRC once unmasked. Every frame starts with `A5`, so the key is simply the first byte XOR `A5`. How the two shares are combined is not settled: the Android code read literally gives keys up to `0F` only. In both reports the plain getters got no answer, so the earbuds most likely ignore unmasked commands while a connection is masked. FlyEQ never sends the exchange. It unmasks what comes in (`BESChannel` in RaceKit), and since 2026-12-27 **test builds** (`BES_WRITE_TEST`) also send the approved BES commands masked with the key read from the earbuds' own frames (approved by the maintainer 2026-12-27 for test builds; the same commands and guards, checked before masking). A getter without an answer is tried with the known key, then unmasked, then FlyEQ listens up to 20 s once for a frame that gives the key away. The EQ is only written after a getter was answered with the same key. Normal builds send unmasked only. Not yet run on real earbuds. The report lists the key and the raw bytes received.

**Does HBluetooth have to be open?** Probably not, and open it can get in the way: iOS shares one Bluetooth connection between apps, so its masking hits FlyEQ too. Not proven: the successful runs of 2026-12-26 and 27 were made with it open as instructed, perhaps before it had started the masking. To check: HBluetooth force-closed, the earbuds in the closed case for a moment (ends the old connection), then only FlyEQ.

**Control on Android (2026-12-29):** the same as on iPhone and Mac (`BesChannel`, `BesControl`, `BesEQ` in `android/race`, `BesLink` and `BudsLink` in the app). While headphones with a BES name are connected for audio, `BesLink` first tries the control device it found last, otherwise searches up to 6 s by name or service (closest device, RSSI −70 or better), connects with `BluetoothGatt` and asks for a larger MTU, so that an EQ goes out in one write. The search needs `BLUETOOTH_SCAN` (declared `neverForLocation`, same "Nearby devices" question). Only plain frames are sent. Checked with unit tests and simulated earbuds (`--ez demoBES true`, `--ez demoBESForeign true`); whether real earbuds are found and answer on Android is open.

**Not supported for control yet:** wear detection, low latency, head tracking, and everything on Windows.

## Bluetrum earbuds (Pro 3 SE / XiaoBai), no RACE (research 2026-12-20)

Issue #11 (Linde612) reported "Pro 3 SE – Jenny" earbuds. They are **Bluetrum (中科蓝讯) BT892x/BT893x** silicon, not Airoha, with no companion app. All of the following is **ported from AirReps Studio** (MIT, `src/lib/bluetrum.ts`, `docs/bluetrum-pro3-se.md`), where it is hardware-verified on a real Pro 3 SE. On our side the four reads (2026-12-21, again 2026-12-29) and the noise-control write (2026-12-29, by ear) are confirmed by a tester. Only facts taken over, no code copied verbatim.

**Transport:** classic Bluetooth, **SPP/RFCOMM channel 1** (`0x1101`, MTU 256). Over BLE they expose only a spoofed Apple Device Information service (`180A`: the `A3065` / firmware strings our report already reads) and a spoofed Find My service (`4715650B-5E9D-4AC2-B898-A4FC0AA5DF78`); the consumer control GATT services are **not** enabled on this firmware. So the control path is SPP only: the **Mac** (IOBluetooth) and **Android** (RFCOMM) can reach it, the **iPhone cannot** (no SPP for third-party apps, no GATT control channel). iOS therefore detects and reports these buds but offers no read test.

**Detection (without sending):** the GATT survey sees the Find My service → `UnknownDevice.gattGuess` returns `"xiaobai"` (keeps the report's issue gate open; these are clones, not a foreign chip). On the Mac the report then shows `BluetrumReadSection`; on Android, where SDP shows only SPP (the same as Huilian), both the Huilian and the Pro 3 SE read test are offered and the user picks.

**Approved read commands (own guard `Bluetrum.Guard`, only on the user's tap):** four plain ASCII queries, no CRC on the way out.

| Query | Bytes | Reply | Meaning |
|---|---|---|---|
| `EQ?#` | `45 51 3F 23` | `EQ0*`/`EQ1*` + 12-byte caps | handshake; PEQ band count, ANC-EQ flag |
| `ANC?` | `41 4E 43 3F` | `ANC*` (`41 4E 43 2A`) | noise-control subsystem present (no mode read-back) |
| `DR?#` | `44 52 3F 23` | `DR0*` + 12-byte caps | dynamic-range (DRC) band count |
| `aec?` | `61 65 63 3F` | 11-byte `aec…` | call mic analog/digital/post gain + AEC |

Replies carry a trailing **CRC-16/CCITT-FALSE** (poly `0x1021`, init `0xFFFF`, non-reflected, little-endian on the wire); `Bluetrum.verifyCrc16` checks EQ and DRC. Parsers and these vectors live in RaceKit `Bluetrum.swift`, mirrored in `android/race/Bluetrum.kt`, tested against `shared/fixtures/bluetrum-reads.json` (`swift test`, `:race:test`). The read test is `ClassicSPP.bluetrumReads` (Mac) and `SppLink.probeBluetrum` (Android); answers are stored raw (hex) in `unknownDevices.devices[].probe`, method `bluetrum-read`, decoded on screen where possible.

**Safety — the FOT/OTA magic is NEVER sent:** AirReps Studio documents that the auth sequence `CC AA 55 EE 12 19 E4` latches the firmware into FOT (OTA) mode, after which the SPP dispatcher swallows every later frame until the link drops. `Bluetrum.fotAuthMagic` is kept only so a test asserts the guard rejects it. This matches CLAUDE.md hard rule 1 (no OTA/flash) anyway.

**Control so far:** noise control (`ANC`, 16 bytes) works, but only from the guided test on the Mac; it is not a normal control in the app yet. The EQ (`EQ0#`) is approved for a guided test with three fixed frames only (2026-12-29, see "Approved write commands"); that test worked the same day, but the EQ was still on after ten seconds in the case. A freely adjustable EQ waits for the way back to the original sound and another approval. The `aec` write is not approved.

Credit: AirReps Studio (github.com/airpodsreplicas/airreps-studio), Bluetrum support.
