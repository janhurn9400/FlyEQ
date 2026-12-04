# FlyEQ

**A native iOS and macOS controller for earbuds with an Airoha AB157x chip** (for example earbuds that use the Flycc app).
Battery, noise control, EQ presets and a freely adjustable custom EQ, plus sharing of EQ presets as a QR code or file.

FlyEQ is an independent open-source project. It is not affiliated with Airoha, Flycc or any earbud manufacturer.

## Features

- Battery for left, right and the case, including charging state
- Noise control: off, ANC, transparency, adaptive
- EQ presets as stored on the earbuds
- **Custom EQ** (the earbuds' own app on iOS only offers presets):
  - Simple mode: 10 bands from 32 Hz to 16 kHz, ±12 dB
  - Advanced mode: free parametric bands with draggable points
  - Built on top of a factory tuning you choose
- **Share presets** as an image with a QR code, a `flyeq://` link or a `.flyeq` file. Imports are validated and previewed before anything is sent
- Further settings: wear detection, conversation awareness, ANC filter, game mode, wind noise, head tracking
- Mac: lives in the menu bar and can open at login. iPhone: a single page
- Two looks: Standard (native) or Aura (dark glass with a colour glow)

Requires **iOS 26** or **macOS 26**. The interface is in English and German (it follows the system language and can be switched in the app); translations are welcome in `FlyEQ/Localizable.xcstrings`.

## Install

### macOS

1. Download `FlyEQ-<version>.dmg` from [Releases](../../releases) and drag FlyEQ into Applications.
2. The app is not notarized, so Gatekeeper blocks the first launch. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to FlyEQ.
3. Allow Bluetooth access when asked.

### iOS (sideloading)

FlyEQ is GPL-3.0 licensed and therefore not on the App Store. Install the unsigned `FlyEQ-<version>.ipa` from [Releases](../../releases) with [AltStore](https://altstore.io) or [SideStore](https://sidestore.io). With a free Apple ID the app has to be refreshed every 7 days, which AltStore and SideStore do for you.

## Supported earbuds

| Chip | Status |
|---|---|
| AB1571 / AB157x | **Tested.** All features |
| Other Airoha chips that answer on the same control channel | **Experimental.** Every change is read back; FlyEQ reports anything the earbuds did not take |
| Everything else | **Read only.** FlyEQ shows what it can read and sends no settings |

On first launch FlyEQ reads the chip and shows which group your earbuds are in. If your earbuds are not fully supported, you can help: see [CONTRIBUTING.md](CONTRIBUTING.md).

## Safety

Airoha's control protocol (RACE) can also read and write flash memory and RAM. FlyEQ is built so that it cannot damage your earbuds:

- An **allowlist** checks every outgoing command. Only settings commands confirmed by captures of the official apps or by Airoha's SDK pass it.
- **No firmware updates, no flash or RAM writes.** The custom EQ is sent with the real-time EQ command and lives only in RAM; FlyEQ sends it again on every connect.
- Shared presets contain **only EQ parameters**, never raw commands. FlyEQ builds the commands itself and clamps every value to the chip's limits.

## Building

```bash
brew install xcodegen
cd FlyEQ && xcodegen && open FlyEQ.xcodeproj
```

- `RaceKit/`: Swift package with the protocol (framing, commands, allowlist, CoreBluetooth link). Run its tests with `cd RaceKit && swift test`.
- `FlyEQ/`: the SwiftUI app for iOS and macOS. Debug builds have a demo mode without Bluetooth (launch argument `-demo`).
- `tools/`: Python command line tool (`race_cli.py`, uses `bleak`) for testing commands on real earbuds, and a parser for Bluetooth captures.
- `docs/protocol.md`: everything known about the protocol. `shared/`: test vectors used by both the Python and the Swift tests, and the preset format.
- `scripts/release.sh`: builds the DMG and the IPA into `build/release/`. `scripts/render-assets.swift` renders the app icon and the DMG background.

## Credits

- [PairFree](https://github.com/Omega-Destroyer/PairFree) (GPL-3.0): FlyEQ's EQ coefficient code is a port of its Airoha PEQ library
- [sonabud](https://github.com/cherifad/sonabud): protocol notes for Airoha/Flycc earbuds
- [ERNW race-toolkit](https://github.com/auracast-research/race-toolkit) and the ERNW research on Airoha RACE
- [BudsBar](https://github.com/MonuChaudhary14/BudsBar)

## License

[GPL-3.0](LICENSE)
