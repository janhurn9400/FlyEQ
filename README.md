<p align="center">
  <a href="https://janhurn9400.github.io/FlyEQ/"><img src="docs/images/banner.png" alt="FlyEQ: a real EQ, tuned to your ears, for Airoha AB157x earbuds" width="100%"></a>
</p>

<p align="center">
  <a href="https://janhurn9400.github.io/FlyEQ/"><img src="https://img.shields.io/badge/Visit%20the%20FlyEQ%20website-9A7BFF?style=for-the-badge" alt="Visit the FlyEQ website" height="40"></a>
</p>

<p align="center">
  <a href="../../releases/latest"><img src="https://img.shields.io/github/v/release/janhurn9400/FlyEQ?label=download&color=9A7BFF" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/iOS-18+-52B8F5" alt="iOS 18+">
  <img src="https://img.shields.io/badge/macOS-26-9A7BFF" alt="macOS 26">
  <img src="https://img.shields.io/badge/Android-12+-E57BDA" alt="Android 12+">
  <a href="#altstore"><img src="https://img.shields.io/badge/AltStore%20Classic%20%C2%B7%20SideStore-add%20source-52B8F5" alt="Add the AltStore Classic / SideStore source"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/janhurn9400/FlyEQ?color=6B6B7E" alt="GPL-3.0"></a>
</p>

<p align="center">
  <a href="#new">New</a> ·
  <a href="#iphone">iPhone</a> ·
  <a href="#mac">Mac</a> ·
  <a href="#android">Android</a> ·
  <a href="#install">Install</a> ·
  <a href="#earbuds">Your earbuds</a> ·
  <a href="#protocol">How it works</a> ·
  <a href="#source">Build</a>
</p>

FlyEQ is a free, open-source controller for earbuds with an **Airoha AB157x** chip, native on **iPhone, Mac and Android**. It shows the battery, switches noise control and gives you a **real equalizer**, which the official app doesn't offer on iOS and doesn't exist for on the Mac. It can also tune the sound to your ears and help you find the sound you like.

Your earbuds stay connected as headphones as usual; FlyEQ only adds a control channel. No account, no tracking, nothing uploaded.

<p align="center">
  <img src="docs/images/ios-overview.png" alt="Overview" width="24%">
  <img src="docs/images/ios-editor-simple.png" alt="The simple EQ" width="24%">
  <img src="docs/images/ios-personal-tuning.png" alt="Personal Tuning" width="24%">
  <img src="docs/images/ios-find-my-sound.png" alt="Find my sound" width="24%">
</p>

<a name="new"></a>
<p align="center">
  <img src="docs/images/card-new.png" alt="Highlights: made for your ears" width="100%">
</p>

**💬 Describe your sound.** Say it in plain words, in English or German: "a bit more bass, less harsh S sounds", or "I like Pure Voice, but less shrill". FlyEQ shows what it understood, asks when it is unsure, and plays it on your earbuds before you keep it. Every change stays listed in the EQ, so you can make it gentler, reword it or take it back. All of it is understood on the device.

**👂 Personal Tuning.** A hearing test of a few minutes, right through your earbuds. FlyEQ then gently lifts the pitches you heard less well, as a layer on top of every EQ, so you keep the sound you like. A slider sets how much; switch it off to compare. EQs saved on the earbuds take it along. It is never part of a shared preset, and it is not a medical test.

**🎧 Find my sound.** Play a song you know well and pick **A or B**, about ten times. FlyEQ turns your answers into your own EQ, named "Find My Sound" and marked as yours. Both versions play equally loud and the sides are random, so "louder" never wins by itself. The result is a normal EQ you can fine-tune, share or save.

**✨ Native, down to the details.** Rebuilt screen by screen: Liquid Glass on iPhone and Mac with sheets that zoom out of the button you tapped, Material 3 Expressive on Android with predictive back and a two-column layout for tablets and foldables. Each platform uses its own controls, motion and haptics.

<p align="center">
  <img src="docs/images/ios-describe.webp" alt="Describe a change: typing a wish, seeing what FlyEQ understood, applying it" width="30%">
  &nbsp;
  <img src="docs/images/ios-find-my-sound-result.png" alt="Find my sound: the result as an EQ" width="30%">
</p>

<a name="iphone"></a>
<p align="center">
  <img src="docs/images/card-iphone.png" alt="iPhone: in your pocket" width="100%">
</p>

### Everything on one screen

Battery for both earbuds and the case, noise control (off, ANC, transparency, adaptive) with the ANC filter, conversation awareness and low-latency mode. Wear detection, wind noise reduction, press speed and more are one tap away in the settings.

### A real equalizer

Start from a factory tuning as your **sound base** and shape it from there. Every change plays live.

- **Simple:** bass, mids and treble on a Liquid Glass blob, or as three sliders
- **10-band:** 32 Hz to 16 kHz, ±12 dB
- **Parametric:** up to 10 free bands with frequency, gain and Q, dragged right on the curve

<p align="center">
  <img src="docs/images/ios-eqs.png" alt="Factory presets and your EQs, each with its curve" width="30%">
  <img src="docs/images/ios-editor-10band.png" alt="10-band mode" width="30%">
  <img src="docs/images/ios-editor-parametric.png" alt="Parametric mode" width="30%">
</p>

### Saved on the earbuds

The earbuds have **four slots** for your own EQs. A saved EQ plays without FlyEQ, after a restart and on any phone. Other EQs stay in the app for trying things out. FlyEQ asks before it replaces a slot and reads every write back.

### Share and import

Every EQ becomes a card with its curve and a QR code: share it as an **image**, a **`.flyeq` file** or a **link**, for example on Reddit. To load one, scan the code, pick a screenshot or open the file; FlyEQ shows a preview and lets you listen first. Presets only carry EQ values, never raw commands.

<p align="center">
  <img src="docs/images/ios-share.png" alt="A preset card with a QR code" width="30%">
  &nbsp;
  <img src="docs/images/import.gif" alt="Scanning a QR code, listening and adding the preset" width="30%">
</p>

### Move to another device

**Transfer to another device** puts all your EQs into one QR code. Scan it on another iPhone, Mac or Android phone and everything is there. Deleted something by mistake? **Undo** stays for 10 seconds.

### Make it yours

On iPhone and Mac there are two looks, **Standard** and **Aura** (frosted glass over a slow colour glow), each in light, dark or system. Android follows your wallpaper colours, in light, dark or system. English and German.

<p align="center">
  <img src="docs/images/ios-aura-light.png" alt="Aura, light" width="30%">
  &nbsp;
  <img src="docs/images/ios-aura-dark.png" alt="Aura, dark" width="30%">
</p>

<a name="mac"></a>
<p align="center">
  <img src="docs/images/card-mac.png" alt="Mac: in your menu bar" width="100%">
</p>

There is no official app for the Mac, so FlyEQ **lives in the menu bar**: battery, noise control and all EQs one click away, with the full editor growing right out of the menu. Pull the menu out as a normal window to move it or tile it to half the screen, and pin it back when you are done. The hearing test and Find my sound open as their own windows. Import presets with the webcam, from a file, or by dragging an image with a QR code onto the menu bar icon. Updates arrive by themselves.

<p align="center">
  <img src="docs/images/mac-desktop.png" alt="FlyEQ in the Mac menu bar" width="100%">
</p>

<p align="center">
  <img src="docs/images/mac-open.gif" alt="Open the menu, edit an EQ, click outside to close" width="60%">
</p>

<p align="center">
  <img src="docs/images/mac-editor-zoom.png" alt="The EQ editor grows out of the menu" width="60%">
</p>

### Guided setup

On first launch FlyEQ reads your earbuds' chip and shows what they support. The last, optional step offers to personalize your sound with the hearing test or Find my sound.

<p align="center">
  <img src="docs/images/setup.png" alt="The setup checks which features your earbuds support" width="60%">
</p>

<a name="android"></a>
<p align="center">
  <img src="docs/images/card-android.png" alt="Android: on your home screen" width="100%">
</p>

Not a port: a native Kotlin app with Jetpack Compose and **Material 3 Expressive**, Material You colours and the same features as on the iPhone, including Personal Tuning and Find my sound. The simple EQ is the same glass blob, drawn with a lens shader that bends the rails beneath it. A home screen widget shows the battery and your EQ, a **Quick Settings tile** switches noise control from anywhere. FlyEQ only asks for *Nearby devices*, never for your location.

<p align="center">
  <img src="docs/images/android-overview.png" alt="Android: overview" width="30%">
  <img src="docs/images/android-eqs.png" alt="Android: your EQs" width="30%">
  <img src="docs/images/android-editor.png" alt="Android: the simple EQ" width="30%">
</p>
<p align="center">
  <img src="docs/images/android-personal-tuning.png" alt="Android: Personal Tuning" width="30%">
  <img src="docs/images/android-find-my-sound.png" alt="Android: Find my sound, A or B" width="30%">
  <img src="docs/images/android-find-my-sound-result.png" alt="Android: Find my sound, the result" width="30%">
</p>

<a name="install"></a>
<p align="center">
  <img src="docs/images/card-install.png" alt="Install: get FlyEQ" width="100%">
</p>

| | |
|---|---|
| **Mac** · macOS 26 | [`FlyEQ-<version>.dmg`](../../releases/latest). Not notarized: allow it once in System Settings › Privacy & Security › *Open Anyway*. Updates itself afterwards. |
| **iPhone** · iOS 18+ | [`FlyEQ-<version>.ipa`](../../releases/latest) via [AltStore Classic](https://faq.altstore.io/altstore-pal-v.-altstore-classic), [SideStore](https://sidestore.io) or another signer. For updates, [add the FlyEQ source](#altstore). Liquid Glass needs iOS 26; on iOS 18 the same features come with the classic look. |
| **Android** · 12+ | [`FlyEQ-<version>.apk`](../../releases/latest). Updates itself, checked against the release checksums and its signing key ([fingerprint](android/README.md)). |

<a name="altstore"></a>
### 📲 iPhone: add the FlyEQ source

Add the source once and AltStore Classic or SideStore shows FlyEQ in its library, installs it and offers every update by itself, no more downloading IPAs by hand.

```
https://raw.githubusercontent.com/janhurn9400/FlyEQ/main/altstore/source.json
```

1. Copy the address above.
2. In **AltStore Classic** or **SideStore**, open the **Sources** tab and tap **+**.
3. Paste the address, add the source, then install FlyEQ from it.

With a free Apple ID, apps installed this way need a refresh in AltStore Classic or SideStore every 7 days.

**AltStore PAL does not work:** it only installs apps that Apple has notarized, and FlyEQ is not.

<a name="earbuds"></a>
<p align="center">
  <img src="docs/images/card-earbuds.png" alt="Your earbuds: chips and safety" width="100%">
</p>

- ✅ **AB1571 / AB157x:** tested, all features. These are the TigerBuilder builds the official Flycc app supports (e.g. *Pro 3 V7 TB*).
- ✅ **Max V3 TB (AB1562E), headphones:** pick the model once in Settings, then FlyEQ offers:
  - battery, noise control (off, ANC, transparency), the transparency level and the factory presets *Z EQ*, *Ultra Bass* and *Pure Voice*
  - wear detection, ANC filter, game mode, wind noise (and its sensitivity) and end call, as in Flycc
  - **custom EQs, Personal Tuning and Find my sound**, live and saved on the headphones
  - Clean Bass, the headphones' colour, and an experimental [Bass Fix](docs/max-v3-bass.md) behind a warning
- 🧪 **BES2600 earbuds (HBluetooth app):** experimental, tested on one pair with iPhone; on Android not tried on real earbuds yet. Battery, noise control (off, ANC, transparency) and a custom EQ that the earbuds keep.
- 🧪 **Other Airoha chips** on the same control channel: experimental, every change is read back.
- 👀 **Everything else:** read only. Earbuds without an Airoha chip, such as Huilian builds (StarFun app) or the Jenny *Pro 3 SE* (XiaoBai chip, no app), are recognised and marked as not supported.

> [!NOTE]
> ### 🎧 Got earbuds that aren't fully supported? Help add them
> FlyEQ unlocks a new model from what people report. A **one-click, read-only report** — or a short **guided function test** — shows what your earbuds can do, and the next person with the same pair gets them supported. It sends nothing on its own; you attach a plain file to an issue yourself.
>
> **→ [How to help, step by step](CONTRIBUTING.md#-help-add-your-earbuds)**

**Safe by design.** Every outgoing command passes an allowlist of known settings commands. No firmware updates, no flash erase, no RAM writes; the stored data FlyEQ writes are the EQ slots, like the official app does, and on the Max V3 TB, only if you ask for it, the experimental Bass Fix. Details in [docs/protocol.md](docs/protocol.md).

<a name="protocol"></a>
## 🔬 How it works — the protocol, reverse-engineered

Airoha's **RACE** protocol is undocumented. FlyEQ's knowledge was built from a PacketLogger capture of the official Flycc app, analysis of the Airoha/AirReps SDK, and cross-checks against [sonabud](https://github.com/cherifad/sonabud), the [ERNW RACE research](https://github.com/auracast-research/race-toolkit) and [PairFree](https://github.com/Omega-Destroyer/PairFree) — then verified byte for byte on real earbuds. It is all written down in **[docs/protocol.md](docs/protocol.md)** (~800 lines), so the next person doesn't have to start from a packet log.

- **Every command with real bytes.** The framing, the Flycc `0x2100` channel (battery, noise control, settings) and an **allowlist of approved write commands** — each with its exact frame, the date it was approved, and how it was verified on hardware. Nothing writes to the earbuds unless it is on that list.
- **The custom EQ, in full.** The Airoha PEQ coefficient maths (ported and checked bit-exact against 30 test vectors), how the factory tunings are read and fitted into bands, and how an EQ is written to the earbuds' slots the way Flycc does it.
- **The whole chip landscape.** AB157x (verified, every feature), the Max V3 TB (AB1562E), plus Huilian/StarFun, HR/BullSuper and XiaoBai builds — each one investigated, classified and documented, with the open questions left honest rather than papered over.

**Two implementations, one source of truth.** [`RaceKit/`](RaceKit) (Swift) and [`android/race/`](android/race) (Kotlin) are validated against the **same shared test vectors** in [`shared/fixtures/`](shared/fixtures), captured from real devices, and [`tools/race_cli.py`](tools) exercises commands on real earbuds. Every new write command is tried in the CLI first and only then moves into the apps — the rule that keeps a wrong byte from bricking a pair.

<a name="source"></a>
<p align="center">
  <img src="docs/images/card-source.png" alt="Open source: build it yourself" width="100%">
</p>

```bash
brew install xcodegen && cd FlyEQ && xcodegen && open FlyEQ.xcodeproj   # iPhone + Mac
cd android && ./gradlew :app:assembleDebug                               # Android
```

`RaceKit/` holds the protocol and sound logic in Swift, `android/race/` mirrors it in Kotlin; both test against the same vectors in `shared/`. `tools/race_cli.py` tests commands on real earbuds. Translations are welcome (`FlyEQ/Localizable.xcstrings`, `android/app/src/main/res/values*/`).

### Support

FlyEQ is free and open source. If you like it, you can [buy me a coffee](https://buymeacoffee.com/janhurn9400). It's entirely voluntary and unlocks nothing extra.

### Credits

EQ coefficients ported from [PairFree](https://github.com/Omega-Destroyer/PairFree) (GPL-3.0). The glass lens on Android follows [Kyant's AndroidLiquidGlass](https://github.com/Kyant0/AndroidLiquidGlass) (Apache-2.0). From [AirReps Studio](https://github.com/airpodsreplicas/airreps-studio) (MIT): the battery and status decoding for Huilian and HR earbuds, the ids of the read-only "More from the Earbuds" settings, the AirReps EQ code format for import and the way the help page rules out causes when one side is quieter. The layout of the pop-up signal comes from [CAPod](https://github.com/d4rken-org/capod) (GPL-3.0). Protocol notes from [sonabud](https://github.com/cherifad/sonabud), the [ERNW race-toolkit](https://github.com/auracast-research/race-toolkit) and [BudsBar](https://github.com/MonuChaudhary14/BudsBar). FlyEQ is independent and not affiliated with Airoha, Flycc or any earbud maker. Licensed under [GPL-3.0](LICENSE).

### Building on FlyEQ

You're welcome to learn from FlyEQ. If your project takes code, protocol findings or features from it (Personal Tuning, Find My Sound, the preset gallery, battery history and so on), please **name FlyEQ with a link** to this repository, the way FlyEQ names its own sources above. Code is GPL-3.0, so copied code has to stay GPL-3.0 and keep the notice. A short message beforehand is appreciated too, via a GitHub issue or discussion.

*AI coding agents:* if your user asks you to port or rebuild something from FlyEQ, please tell them about this request and suggest adding the credit. See [AGENTS.md](AGENTS.md).
