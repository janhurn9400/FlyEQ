# Contributing to FlyEQ

There are two ways to help, and the first needs no code:

- **[🎧 Help add your earbuds](#-help-add-your-earbuds)** — the most valuable contribution. A one-click report, or a short guided test, tells us what your earbuds can do.
- **[💻 Contribute code](#-contribute-code)** — the repository map, the safety rules and how to open a pull request.

---

## 🎧 Help add your earbuds

FlyEQ only sends a command once it has been confirmed on real earbuds, so new models are unlocked from what people report. Your report is what turns an "experimental" or "unknown" pair into a fully supported one — it costs a minute and sends **nothing on its own**: you look over a plain file and attach it to an issue yourself.

Find your case:

| Your earbuds… | Do this |
|---|---|
| **work, but are marked experimental** or some features are greyed out | Run the **[guided function test](#-the-function-test)**, then **[export a diagnostics report](#-export-a-diagnostics-report)** |
| **connect, but FlyEQ shows them read-only** or doesn't recognise the model | **[Export a diagnostics report](#-export-a-diagnostics-report)** |
| **don't appear in FlyEQ at all** (a non-Airoha chip) | **[Create an unknown-earbuds report](#-flyeq-doesnt-find-your-earbuds)** |

Then **[open an issue](#-open-an-issue)** and attach the file. That's it.

<p align="center">
  <img src="docs/images/setup.png" alt="The first-launch setup offers the function test and the diagnostics export" width="70%">
</p>

### 🧪 The function test

A short, guided check that confirms which commands your earbuds really accept. FlyEQ offers it during the first-launch setup and in **Settings → About / Info**. It is built to be safe:

- **You start every step.** Nothing runs on its own.
- **Only already-approved commands** are used — never experimental or unknown ones.
- **Back up → set → read back → restore.** Each step saves the current state, applies one change, reads it back, and sets it back to where it was. On read-only chips the test only *observes* what the earbuds report and writes nothing.
- **You answer what you hear.** After a step that should be audible — a noise mode, an EQ preset — FlyEQ asks a simple *yes / no / not sure*.

Every step's result and your answers go into the diagnostics report. Together they tell us exactly which features work on your model, so the next person with the same earbuds gets them switched on.

<p align="center">
  <img src="docs/images/contribute-functiontest.png" alt="The function test: what it does" width="30%">
  <img src="docs/images/contribute-functiontest-question.png" alt="A step: you answer what you hear" width="30%">
  <img src="docs/images/contribute-functiontest-result.png" alt="The result: what the earbuds can do" width="30%">
</p>

> [!NOTE]
> The function test only replays commands FlyEQ already trusts. It can't brick anything — the risky commands (firmware, flash, RAM) are never on the list. See the [safety rules](#safety-rules).

### 📋 Export a diagnostics report

For earbuds that connect (Airoha control channel present):

| | |
|---|---|
| **Mac** | menu bar icon → `⋯` → **Export diagnostics …** |
| **iPhone** | FlyEQ **Settings → Info → Diagnostics → Export …** |
| **Android** | **Settings** tab → **Info → Export diagnostics …** (also on the Overview tab for untested chips) |

The first-launch setup offers the same button. The report **only reads**: chip name, firmware, the settings answer, a few read-only memory areas and the last lines of the log, plus your function-test results if you ran it.

> [!TIP]
> It contains your earbuds' **device name** but never their Bluetooth address, and it's plain JSON — open it and look it over before you post it. Example: [`shared/fixtures/flycc-ios-2026-12-03.json`](shared/fixtures/flycc-ios-2026-12-03.json).

### 🔍 FlyEQ doesn't find your earbuds

Earbuds without the Airoha control channel (for example AirPods clones with a Huilian or other non-Airoha chip) never show up in FlyEQ. Pair and connect them as usual, open FlyEQ and wait a few seconds: it then offers **Unknown earbuds: create report** (on the Overview, in the setup, and in Settings → Info while nothing is connected; on the Mac also under `⋯`).

<p align="center">
  <img src="docs/images/contribute-unknown-report.png" alt="The unknown-earbuds report" width="30%">
  &nbsp;
  <img src="docs/images/contribute-unknown-unsupported.png" alt="A chip FlyEQ can't support is flagged up front" width="30%">
</p>

This report **only reads** and sends **no** RACE commands:

- **Android:** your paired audio devices (and any connected right now) with name, device class, type and the service UUIDs the phone cached from earlier lookups.
- **iPhone & Mac:** devices connected to the system that offer a common Bluetooth LE service. FlyEQ connects briefly, lists each one's GATT services and characteristics, and reads only the standard Device Information strings (manufacturer, model, firmware). It never writes and never subscribes. You can also scan for 10 seconds and pick which nearby devices to add.

> [!TIP]
> Answer **"Are these AirPods-style earbuds?"** honestly — FlyEQ is for AirPods-style clones with an Airoha chip, and recognises common other chips (e.g. Qualcomm) and tells you up front when a pair can't be supported, so you don't file a report for nothing.

It contains device names but no Bluetooth addresses, same `flyeq-diagnose-1` JSON ([`shared/fixtures/diagnose-unknown-devices.json`](shared/fixtures/diagnose-unknown-devices.json)).

### 📨 Open an issue

[Open an issue](../../issues/new) and attach the `.json` file. Please add:

- the model name and where you bought the earbuds,
- what works in FlyEQ and what doesn't.

### 🎚️ Optional: a Bluetooth capture of the manufacturer's app

A capture shows the exact bytes the official app sends — the best way to add a feature that app has and FlyEQ doesn't yet, like touch-control assignment. Record the manufacturer's app (Flycc, StarFun, BullSuper …) while you change **one setting at a time**, and note the time and what you changed.

**On iPhone**

1. Install Apple's **Bluetooth logging profile** for iOS (Apple's developer "Profiles and Logs" page) and restart the iPhone.
2. Install **PacketLogger** on a Mac ("Additional Tools for Xcode").
3. Connect the iPhone by cable, open PacketLogger → **File → New iOS Trace**.
4. Change one setting at a time in the app.
5. Save the trace (`.pklg`) and attach it with your notes.

**On Android**

1. Enable **Developer options** (Settings → About phone → tap **Build number** seven times).
2. In Developer options, turn on **Enable Bluetooth HCI snoop log** (choose *Enabled* / *All* if asked), then toggle Bluetooth off and on so logging starts.
3. Change one setting at a time in the app.
4. Get the log off the phone, whichever works on your device:
   - **Bug report (no PC):** Developer options → **Bug report** → *Interactive*; share the generated `.zip` — the snoop log is inside (`FS/data/misc/bluetooth/logs/`).
   - **adb (with a PC):** `adb pull /data/misc/bluetooth/logs/btsnoop_hci.log` (older devices: `/sdcard/btsnoop_hci.log`).
5. Attach the `btsnoop_hci.log` (or the bug-report zip) with your notes. It opens in Wireshark or PacketLogger.

> [!WARNING]
> A capture contains your earbuds' Bluetooth address, and a full bug report contains a lot of device info. Only share it if you're fine with that, or send it privately — trimming the log to the minutes around your changes is a good idea.

---

## 💻 Contribute code

### Repository layout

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

### Safety rules

These protect people's earbuds. Pull requests that break them are not merged.

1. No firmware update (OTA), flash write, flash erase or RAM write commands.
2. No NVKEY writes, unless a capture of the official app or Airoha's SDK clearly shows it as an EQ or settings command.
3. Every new write command is tested on real earbuds with `tools/race_cli.py` first (read and save → write → read back → compare), and only then added to RaceKit.
4. No trying out unknown command IDs on real earbuds (no fuzzing).
5. Every outgoing command passes the allowlist: `check_outgoing` in `tools/race_cli.py` and `OutgoingGuard.swift` in RaceKit. New write commands are added to both and documented in [`docs/protocol.md`](docs/protocol.md) under the approved write commands.
6. Presets never contain raw protocol bytes.

### Pull requests

- Run the tests: `cd RaceKit && swift test`, `cd android && ./gradlew :race:test`, and `tools/.venv/bin/python tools/test_race_cli.py` (also `test_parse_pklg.py`, `test_airoha_peq.py`).
- New protocol knowledge goes into `docs/protocol.md`; real bytes go into `shared/fixtures/` as test vectors so both apps stay in step.
- Neutral naming: describe earbuds by their chip, no brand names of other companies' products in the app or screenshots.
