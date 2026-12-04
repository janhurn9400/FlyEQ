<p align="center">
  <img src="docs/images/banner.png" alt="FlyEQ: battery, noise control and a custom EQ for Airoha AB157x earbuds" width="100%">
</p>

<p align="center">
  <a href="../../releases/latest"><img src="https://img.shields.io/github/v/release/janhurn9400/FlyEQ?label=download&color=6A5CFF" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/iOS-26-3A7BFF" alt="iOS 26">
  <img src="https://img.shields.io/badge/macOS-26-9B5CFF" alt="macOS 26">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/janhurn9400/FlyEQ?color=2EC5FF" alt="GPL-3.0"></a>
</p>

<h3 align="center">Your earbuds, your sound.</h3>

<p align="center">
  A native iPhone and Mac app for earbuds with an Airoha AB157x chip<br>
  (for example earbuds that come with the Flycc app)
</p>

<p align="center">
  <a href="#️-a-real-equalizer">Equalizer</a> ·
  <a href="#-share-with-a-qr-code">Share</a> ·
  <a href="#-load-eqs-from-anywhere">Import</a> ·
  <a href="#-make-it-yours">Looks</a> ·
  <a href="#-right-in-your-menu-bar">Mac</a> ·
  <a href="#-widgets-and-dynamic-island">Widgets</a> ·
  <a href="#️-install">Install</a>
</p>

---

<table>
<tr>
<td width="50%" valign="top">

**🔋 Battery at a glance**<br>
Left, right and the case, with charging state.

**🎧 Noise control**<br>
Off, ANC, transparency and adaptive, plus conversation awareness, wear detection, low latency, wind noise and head tracking.

**🎚️ A real equalizer**<br>
Simple, 10-band or fully parametric. The official app on iOS only has presets.

**🔗 Share and import**<br>
QR code, link or file. Scan an EQ from a Reddit screenshot and listen before you add it.

</td>
<td width="50%" valign="top">

**🎨 Make it yours**<br>
Standard or Aura look, light or dark, your own colours.

**💻 Made for the Mac too**<br>
Lives in the menu bar, where there is no official app at all.

**📱 Widgets and Dynamic Island**<br>
Switch EQs from the home screen, the lock screen or the Dynamic Island.

**🛡️ Safe by design**<br>
Only verified settings commands, never firmware or flash writes.

</td>
</tr>
</table>

## 🎚️ A real equalizer

Pick a factory tuning as your **sound base** and shape it from there, so you start from the sound you already know. Changes are live: you hear every move right away.

- **Simple**: bass, mids and treble, ±6 dB
- **10-band**: octave bands from 32 Hz to 16 kHz, ±12 dB
- **Parametric**: up to 10 free bands with frequency, gain and Q, with draggable points on the curve

<p align="center">
  <img src="docs/images/iphone-simple.png" alt="Simple mode: bass, mids and treble" width="240">
  &nbsp;
  <img src="docs/images/iphone-editor.png" alt="10-band mode" width="240">
  &nbsp;
  <img src="docs/images/iphone-parametric.png" alt="Parametric mode with draggable bands" width="240">
</p>

## 🔗 Share with a QR code

Every custom EQ becomes a card: name, author, curve and a QR code, on a moving colour gradient of your choice. Send it as an **image**, a **`.flyeq` file** or a **`flyeq://` link**, or post it on Reddit.

A preset only holds EQ values, never raw commands, so a shared file cannot send anything harmful to your earbuds.

<p align="center">
  <img src="docs/images/share.png" alt="A preset card with a QR code and colour themes" width="280">
</p>

## 📥 Load EQs from anywhere

**Import preset** opens a menu with three ways in:

- **Scan QR code** with the camera, right in the app (or with the Camera app)
- **From Photos**: a screenshot of someone's card, for example from Reddit
- **From Files**, or just open a `.flyeq` file from AirDrop or a messenger

FlyEQ checks every import, clamps it to what the chip supports and shows a preview. Tap **Listen** to try it before you add it.

<p align="center">
  <img src="docs/images/import.gif" alt="Scanning a QR code in FlyEQ, listening and adding the preset" width="280">
</p>

## 🎨 Make it yours

- **Two looks**: **Standard** (native) or **Aura** (frosted glass with a colour glow)
- **Light, dark or system**, in the setup and in Settings
- **Your own colours** for the Aura glow
- **English and German**: follows the system language, switchable in the app

<p align="center">
  <img src="docs/images/iphone-home.png" alt="Aura look in dark mode" width="240">
  &nbsp;
  <img src="docs/images/iphone-light.png" alt="Aura look in light mode" width="240">
</p>

## 💻 Right in your menu bar

On the Mac, FlyEQ is a menu bar app: battery, noise control and your EQs one click away. The same editor grows out of the menu when you need it. Turn on **Open at login** and forget about it.

<p align="center">
  <img src="docs/images/mac-menu.png" alt="FlyEQ in the Mac menu bar" width="330">
  &nbsp;&nbsp;
  <img src="docs/images/mac-editor.png" alt="The parametric EQ editor on the Mac" width="480">
</p>

## 📱 Widgets and Dynamic Island

- **Home screen widgets** (small and medium): the active EQ with its curve, arrows or buttons to switch
- **Lock screen widgets**: the curve and the name of your EQ
- **Live Activity**: your EQ and battery in the Dynamic Island and on the lock screen, with buttons to switch between your own EQs. Turn it on in Settings → *In the Dynamic Island*

<p align="center">
  <img src="docs/images/widget-small.png" alt="Small widget: the active EQ with arrows to switch" width="230">
  &nbsp;&nbsp;
  <img src="docs/images/widget-medium.png" alt="Medium widget: the active EQ and buttons for your own EQs" width="467">
</p>

## 🧪 Helps with other earbuds too

The first-launch setup reads the chip and shows what your earbuds support. Earbuds with an untested chip get a short guided **function test**: you start each step and tap what you hear, and the report helps add support for your model.

<p align="center">
  <img src="docs/images/setup.png" alt="The setup checks which features your earbuds support" width="420">
</p>

## ⬇️ Install

### Mac (macOS 26)

1. Download **`FlyEQ-<version>.dmg`** from the [latest release](../../releases/latest) and drag FlyEQ into Applications.
2. FlyEQ is not notarized, so macOS blocks the first launch. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
3. Allow Bluetooth access. The setup then checks your earbuds and can turn on **Open at login**.

### iPhone (iOS 26)

FlyEQ is GPL-licensed and therefore not on the App Store. Install **`FlyEQ-<version>.ipa`** from the [latest release](../../releases/latest) with [AltStore](https://altstore.io), [SideStore](https://sidestore.io) or another signing service. With a free Apple ID the app has to be refreshed every 7 days; AltStore and SideStore do that for you.

The widgets need an App Group. The IPA carries one; if your signing service replaces it, FlyEQ uses the group the service hands out instead. Should the widget still say "No App Group", the Dynamic Island keeps working.


## 🎧 Supported earbuds

| Chip | Status |
|---|---|
| **AB1571 / AB157x** | ✅ Tested, all features |
| Other Airoha chips that answer on the same control channel | 🧪 Experimental: every change is read back, FlyEQ reports anything the earbuds did not take |
| Everything else | 👀 Read only: FlyEQ shows what it can read and sends no settings |

On first launch FlyEQ reads the chip and tells you which group your earbuds are in. **Not supported yet?** A short guided **function test** checks what works: you start each step yourself and just tap what you hear, FlyEQ only uses commands it sends anyway and restores everything at the end. Or export a read-only diagnostic report with one click. Nothing is uploaded. Attach the report to an issue and help add your earbuds, see [CONTRIBUTING.md](CONTRIBUTING.md).

## 🛡️ Safe by design

Airoha's control protocol (RACE) can also write flash memory and RAM. FlyEQ is built so that it cannot damage your earbuds:

- **Allowlist.** Every outgoing command is checked. Only settings commands confirmed by captures of the official apps or by Airoha's SDK get through.
- **No firmware updates, no flash or RAM writes.** The custom EQ is sent with the real-time EQ command and lives only in RAM; FlyEQ sends it again on every connect.
- **Presets contain only EQ values**, never raw commands. FlyEQ builds the commands itself and clamps every value to the chip's limits.

## 🛠️ Build it yourself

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

## 🙏 Credits

- [PairFree](https://github.com/Omega-Destroyer/PairFree) (GPL-3.0): FlyEQ's EQ coefficient code is a port of its Airoha PEQ library
- [sonabud](https://github.com/cherifad/sonabud): protocol notes for Airoha/Flycc earbuds
- [ERNW race-toolkit](https://github.com/auracast-research/race-toolkit) and the ERNW research on Airoha RACE
- [BudsBar](https://github.com/MonuChaudhary14/BudsBar)

FlyEQ is an independent open-source project. It is not affiliated with Airoha, Flycc or any earbud manufacturer.

## 📄 License

[GPL-3.0](LICENSE)
