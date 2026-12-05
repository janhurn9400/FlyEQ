# Contributing

Thanks for helping! The most valuable contribution is **data from earbuds FlyEQ does not support yet**.

## Your earbuds are not supported (yet)

FlyEQ only sends a command after it was confirmed on real earbuds. To unlock more earbuds we need to know what they answer.

### 1. Export a diagnostic report

Connect the earbuds, then:

- **Mac:** menu bar icon → `⋯` → **Export diagnostics …**
- **iPhone:** Settings (in FlyEQ) → Info → **Diagnostics → Export …**
- **Android:** Settings tab → Info → **Export diagnostics …** (also on the Overview tab for untested chips)

On iPhone and Mac the first-launch setup offers the same button. The report **only reads**: chip name, firmware, the settings answer, some read-only memory areas and the last lines of the log. It contains the device name of your earbuds. FlyEQ does not ask the earbuds for their Bluetooth address; the file is plain JSON, so you can look it over before posting it.

### 2. Open an issue

[Open an issue](../../issues/new) and attach the `.json` file. Please add:

- the model name and where you bought the earbuds
- what works in FlyEQ and what does not

### 3. Optional: a Bluetooth capture of the manufacturer's app

A capture shows the exact bytes the official app sends, for example for touch controls. On an iPhone:

1. Install Apple's **Bluetooth logging profile** for iOS (from Apple's developer "Profiles and Logs" page) and restart the iPhone.
2. Install **PacketLogger** on a Mac (part of "Additional Tools for Xcode").
3. Connect the iPhone by cable, open PacketLogger → File → New iOS Trace.
4. In the manufacturer's app, change **one setting at a time** and write down the time and what you changed.
5. Save the trace (`.pklg`) and attach it with your notes.

A capture contains your earbuds' Bluetooth address. Only share it if you are fine with that, or send it privately.

## Safety rules for code contributions

These rules protect people's earbuds. Pull requests that break them are not merged.

1. No firmware update (OTA), flash write, flash erase or RAM write commands.
2. No NVKEY writes, unless a capture of the official app or Airoha's SDK clearly shows it as an EQ or settings command.
3. Every new write command is tested on real earbuds with `tools/race_cli.py` first (read and save → write → read back → compare), and only then added to RaceKit.
4. No trying out unknown command IDs on real earbuds (no fuzzing).
5. Every outgoing command passes the allowlist: `check_outgoing` in `tools/race_cli.py` and `OutgoingGuard.swift` in RaceKit. New write commands are added to both and documented in `docs/protocol.md` under the approved write commands.
6. Presets never contain raw protocol bytes.

## Pull requests

- Run the tests: `cd RaceKit && swift test` and `tools/.venv/bin/python tools/test_race_cli.py` (also `test_parse_pklg.py`, `test_airoha_peq.py`).
- New protocol knowledge goes into `docs/protocol.md`; real bytes go into `shared/fixtures/` as test vectors.
- Neutral naming: describe earbuds by their chip, no brand names of other companies' products in the app or screenshots.
