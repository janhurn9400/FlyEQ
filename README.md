<p align="center">
  <img src="docs/images/banner.png" alt="FlyEQ: battery, noise control and a custom EQ for Airoha AB157x earbuds" width="100%">
</p>

<p align="center">
  <a href="../../releases/latest"><img src="https://img.shields.io/github/v/release/janhurn9400/FlyEQ?label=download&color=6A5CFF" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/iOS-26-3A7BFF" alt="iOS 26">
  <img src="https://img.shields.io/badge/macOS-26-9B5CFF" alt="macOS 26">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/janhurn9400/FlyEQ?color=2EC5FF" alt="GPL-3.0"></a>
</p>

<p align="center">
  <b>A native iPhone and Mac app for earbuds with an Airoha AB157x chip</b><br>
  (for example earbuds that come with the Flycc app)
</p>

---

FlyEQ shows the battery of your earbuds, switches noise control and gives you a **freely adjustable equalizer**, which the official app on iOS doesn't have. On the Mac, where there is no official app at all, FlyEQ lives in the menu bar.

<p align="center">
  <img src="docs/images/mac-menu.png" alt="FlyEQ in the Mac menu bar" width="380">
  &nbsp;&nbsp;
  <img src="docs/images/mac-editor.png" alt="The EQ editor on the Mac" width="380">
</p>

## Features

**🔋 Battery and status**: left, right and the case, with charging state, right in the menu bar.

**🎧 Noise control**: off, ANC, transparency and adaptive, plus ANC filter, conversation awareness, wear detection, low-latency mode, wind noise reduction and head tracking.

**🎚️ Custom EQ**
- **Simple**: bass, mids and treble
- **10-band**: octave bands from 32 Hz to 16 kHz, ±12 dB
- **Parametric**: free bands with frequency, gain and Q, with draggable points
- Built on top of a factory tuning of your choice, so you adjust the sound you already know

**🔗 Share presets** as an image with a QR code, a `flyeq://` link or a `.flyeq` file. Import them from Files, by scanning the QR code in the app or with the Camera app, or from a screenshot in Photos (straight from a Reddit post). Imports are checked and previewed before anything is sent.

**📱 Widgets and Dynamic Island (iPhone)**: your EQ with its curve on the home screen, the lock screen and in the Dynamic Island; switch between your own EQs without opening the app.

**✨ Two looks**: Standard (native) or Aura (frosted glass with a colour glow, with your own colours if you like), each in light or dark.

**🌍 English and German**: follows the system language, switchable in the app.

<p align="center">
  <img src="docs/images/iphone-home.png" alt="FlyEQ on the iPhone, Aura look in dark mode" width="240">
  &nbsp;
  <img src="docs/images/iphone-editor.png" alt="The 10-band EQ editor on the iPhone" width="240">
  &nbsp;
  <img src="docs/images/iphone-light.png" alt="FlyEQ on the iPhone in light mode" width="240">
</p>

### Share and import

Every custom EQ becomes a card with a QR code. Post it, and anyone with FlyEQ scans it and listens before adding it.

<p align="center">
  <img src="docs/images/share.png" alt="Sharing a preset as a card with a QR code" width="260">
  &nbsp;&nbsp;
  <img src="docs/images/import.gif" alt="Scanning a QR code in FlyEQ and adding the preset" width="260">
</p>

## Install

### Mac (macOS 26)

1. Download **`FlyEQ-<version>.dmg`** from the [latest release](../../releases/latest) and drag FlyEQ into Applications.
2. FlyEQ is not notarized, so macOS blocks the first launch. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
3. Allow Bluetooth access. The setup then checks your earbuds and can turn on **Open at login**.

### iPhone (iOS 26)

FlyEQ is GPL-licensed and therefore not on the App Store. Install **`FlyEQ-<version>.ipa`** from the [latest release](../../releases/latest) with [AltStore](https://altstore.io), [SideStore](https://sidestore.io) or another signing service. With a free Apple ID the app has to be refreshed every 7 days; AltStore and SideStore do that for you.

The widgets need an App Group. The IPA carries one; if your signing service replaces it, FlyEQ uses the group the service hands out instead. Should the widget still say "No App Group", the Dynamic Island keeps working.

<p align="center">
  <img src="docs/images/setup.png" alt="The first-launch setup checks which features your earbuds support" width="420">
</p>

## Supported earbuds

| Chip | Status |
|---|---|
| **AB1571 / AB157x** | ✅ Tested, all features |
| Other Airoha chips that answer on the same control channel | 🧪 Experimental: every change is read back, FlyEQ reports anything the earbuds did not take |
| Everything else | 👀 Read only: FlyEQ shows what it can read and sends no settings |

On first launch FlyEQ reads the chip and tells you which group your earbuds are in. **Not supported yet?** A short guided **function test** checks what works: you start each step yourself and just tap what you hear, FlyEQ only uses commands it sends anyway and restores everything at the end. Or export a read-only diagnostic report with one click. Nothing is uploaded. Attach the report to an issue and help add your earbuds, see [CONTRIBUTING.md](CONTRIBUTING.md).

## Safe by design

Airoha's control protocol (RACE) can also write flash memory and RAM. FlyEQ is built so that it cannot damage your earbuds:

- **Allowlist.** Every outgoing command is checked. Only settings commands confirmed by captures of the official apps or by Airoha's SDK get through.
- **No firmware updates, no flash or RAM writes.** The custom EQ is sent with the real-time EQ command and lives only in RAM; FlyEQ sends it again on every connect.
- **Presets contain only EQ values**, never raw commands. FlyEQ builds the commands itself and clamps every value to the chip's limits.

## Build it yourself

```bash
brew install xcodegen
cd FlyEQ && xcodegen && open FlyEQ.xcodeproj
```

| Folder | What's inside |
|---|---|
| `RaceKit/` | Swift package with the protocol: framing, commands, allowlist, CoreBluetooth link. Tests: `cd RaceKit && swift test` |
| `FlyEQ/` | The SwiftUI app for iOS and macOS. Debug builds have a demo mode without Bluetooth (launch argument `-demo`) |
| `tools/` | Python command line tool (`race_cli.py`, uses `bleak`) for testing commands on real earbuds, and a parser for Bluetooth captures |
| `docs/protocol.md` | Everything known about the protocol |
| `shared/` | Test vectors shared by the Python and Swift tests, and the preset format |
| `scripts/` | `release.sh` builds the DMG and the IPA; `render-assets.swift` renders the icon, the DMG background and the banner |

Translations live in `FlyEQ/Localizable.xcstrings`; new languages are welcome.

## Credits

- [PairFree](https://github.com/Omega-Destroyer/PairFree) (GPL-3.0): FlyEQ's EQ coefficient code is a port of its Airoha PEQ library
- [sonabud](https://github.com/cherifad/sonabud): protocol notes for Airoha/Flycc earbuds
- [ERNW race-toolkit](https://github.com/auracast-research/race-toolkit) and the ERNW research on Airoha RACE
- [BudsBar](https://github.com/MonuChaudhary14/BudsBar)

FlyEQ is an independent open-source project. It is not affiliated with Airoha, Flycc or any earbud manufacturer.

## License

[GPL-3.0](LICENSE)
