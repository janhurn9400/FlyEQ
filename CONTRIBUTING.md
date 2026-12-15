# Contributing

Thanks for helping! The most valuable contribution is **data from earbuds FlyEQ does not support yet**.

## Repository layout

| Path | What |
|---|---|
| [`docs/protocol.md`](docs/protocol.md) | The RACE protocol reference: verified commands, byte payloads, the write allowlist, open questions. Start here to understand the device side. |
| [`RaceKit/`](RaceKit) | Swift package (iOS + macOS): framing, decoder, command types, the outgoing allowlist, EQ maths, CoreBluetooth transport. The reference implementation. |
| [`android/race/`](android/race) | Kotlin mirror of `RaceKit`, byte-for-byte. `android/app/` is the Compose UI. |
| [`FlyEQ/`](FlyEQ) | The SwiftUI app (iPhone + Mac). |
| [`windows/`](windows) | The WinUI 3 app; mirrors the Android logic. |
| [`shared/fixtures/`](shared/fixtures) | Test vectors captured from real devices — the single source of truth both implementations are validated against. [`shared/*.md`](shared) specs the preset and EQ-import formats. |
| [`tools/`](tools) | `race_cli.py` (test commands on real earbuds), `parse_pklg.py`, `airoha_peq.py` and their tests. |
| [`captures/`](captures) | PacketLogger traces and live logs the protocol was derived from. |

New device knowledge goes into `docs/protocol.md`; the real bytes go into `shared/fixtures/` so both apps stay in step.

## Your earbuds are not supported (yet)

FlyEQ only sends a command after it was confirmed on real earbuds. To unlock more earbuds we need to know what they answer.

### 1. Export a diagnostic report

Connect the earbuds, then:

- **Mac:** menu bar icon → `⋯` → **Export diagnostics …**
- **iPhone:** Settings (in FlyEQ) → Info → **Diagnostics → Export …**
- **Android:** Settings tab → Info → **Export diagnostics …** (also on the Overview tab for untested chips)

On iPhone and Mac the first-launch setup offers the same button. The report **only reads**: chip name, firmware, the settings answer, some read-only memory areas and the last lines of the log. It contains the device name of your earbuds. FlyEQ does not ask the earbuds for their Bluetooth address; the file is plain JSON, so you can look it over before posting it.

### FlyEQ does not find your earbuds at all

Earbuds without the Airoha control channel (for example AirPods clones with a Huilian or other non-Airoha chip) never show up in FlyEQ. Pair and connect them as usual, open FlyEQ and wait a few seconds: it then offers **Unknown earbuds: create report** (Overview / menu bar, the setup, and Settings → Info while nothing is connected; on the Mac also `⋯` → **Unknown earbuds: create report …**).

The report **only reads** and sends no RACE commands:

- **Android:** your paired audio devices (and any device connected right now) with name, device class, type and the service UUIDs the phone has cached from earlier SDP lookups. FlyEQ sends nothing to the devices.
- **iPhone and Mac:** devices connected to the system that offer a common Bluetooth LE service. FlyEQ connects to each briefly, lists its GATT services and characteristics with their properties and reads only the standard Device Information strings (manufacturer, model, firmware, PnP ID). It never writes and never subscribes. Optionally you can scan for 10 seconds and pick which nearby devices to add; only those are connected, the rest are not saved.

It contains device names but no Bluetooth addresses. The file is the same `flyeq-diagnose-1` JSON as the diagnostic report, with `"access": "noRace"` and a field `unknownDevices` (example: [`shared/fixtures/diagnose-unknown-devices.json`](shared/fixtures/diagnose-unknown-devices.json)). Attach it to an issue as below.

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
