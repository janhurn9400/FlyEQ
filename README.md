<p align="center">
  <img src="docs/images/banner.png" alt="FlyEQ: a real EQ, tuned to your ears, for Airoha AB157x earbuds" width="100%">
</p>

<p align="center">
  <a href="../../releases/latest"><img src="https://img.shields.io/github/v/release/janhurn9400/FlyEQ?label=download&color=9A7BFF" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/iOS-26-52B8F5" alt="iOS 26">
  <img src="https://img.shields.io/badge/macOS-26-9A7BFF" alt="macOS 26">
  <img src="https://img.shields.io/badge/Android-12+-E57BDA" alt="Android 12+">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/janhurn9400/FlyEQ?color=6B6B7E" alt="GPL-3.0"></a>
</p>

FlyEQ is a free, open-source controller for earbuds with an **Airoha AB157x** chip, native on iPhone, Mac and Android: battery, noise control and a real equalizer, which the official app doesn't offer on iOS and doesn't exist for on the Mac. No account, no tracking, nothing uploaded.

<p align="center">
  <img src="docs/images/ios-overview.png" alt="Overview" width="24%">
  <img src="docs/images/ios-editor-simple.png" alt="The simple EQ" width="24%">
  <img src="docs/images/ios-personal-tuning.png" alt="Personal Tuning" width="24%">
  <img src="docs/images/ios-find-my-sound.png" alt="Find my sound" width="24%">
</p>

## New in 0.8

**Personal Tuning.** A few minutes of hearing test through your earbuds, then FlyEQ gently lifts the pitches you heard less well, on top of whatever EQ plays. One slider for how much.

**Find my sound.** Play a song you know, pick A or B about ten times, and get your own EQ. Both versions are level-matched and the sides are random, so louder never wins by itself.

**Native, down to the details.** Liquid Glass on iPhone and Mac, Material 3 Expressive on Android, each with its own system controls, transitions and haptics.

## What it does

- **Battery** for both earbuds and the case, **noise control** (ANC, transparency, adaptive) and the earbuds' other settings
- **Equalizer** in three depths: bass/mids/treble on a glass blob, 10 bands, or fully parametric, live while you listen
- **Four slots on the earbuds**, so your EQ plays without the app and on any phone
- **Share EQs** as a QR card, file or link, and import them from a scan or a screenshot
- **Widgets**, Dynamic Island, a Mac menu bar app and an Android Quick Settings tile

<table>
  <tr>
    <td width="50%"><img src="docs/images/mac-editor-zoom.png" alt="FlyEQ in the Mac menu bar"></td>
    <td width="50%" align="center">
      <img src="docs/images/android-eqs.png" alt="Android: your EQs" width="48%">
      <img src="docs/images/android-find-my-sound-result.png" alt="Android: Find my sound" width="48%">
    </td>
  </tr>
  <tr>
    <td align="center"><b>Mac</b> · lives in the menu bar</td>
    <td align="center"><b>Android</b> · Material 3 Expressive</td>
  </tr>
</table>

## Install

| | |
|---|---|
| **Mac** · macOS 26 | [`FlyEQ-<version>.dmg`](../../releases/latest). Not notarized: allow it once in System Settings › Privacy & Security › *Open Anyway*. Updates itself afterwards. |
| **iPhone** · iOS 26 | [`FlyEQ-<version>.ipa`](../../releases/latest) via [AltStore](https://altstore.io), [SideStore](https://sidestore.io) or another signer. For updates add the source below. |
| **Android** · 12+ | [`FlyEQ-<version>.apk`](../../releases/latest). Updates itself, checked against the release checksums and its signing key ([fingerprint](android/README.md)). |

```
https://raw.githubusercontent.com/janhurn9400/FlyEQ/main/altstore/source.json
```

## Your earbuds

Made for and tested on **AB1571 / AB157x**, the TigerBuilder builds the official Flycc app supports (e.g. *Pro 3 V7 TB*). Other Airoha chips work experimentally with every change read back; anything else is read-only. Not supported? A one-click diagnostics report helps to add your earbuds, see [CONTRIBUTING.md](CONTRIBUTING.md).

FlyEQ can't harm them: every outgoing command passes an allowlist of known settings commands, there are no firmware, flash or RAM writes, and shared presets carry only EQ values, never raw commands. Details in [docs/protocol.md](docs/protocol.md).

## Build

```bash
brew install xcodegen && cd FlyEQ && xcodegen && open FlyEQ.xcodeproj   # iPhone + Mac
cd android && ./gradlew :app:assembleDebug                               # Android
```

`RaceKit/` holds the protocol and sound logic in Swift, `android/race/` mirrors it in Kotlin; both test against the same vectors in `shared/`. `tools/race_cli.py` tests commands on real earbuds. Translations are welcome (`FlyEQ/Localizable.xcstrings`, `android/app/src/main/res/values*/`).

## Credits

EQ coefficients ported from [PairFree](https://github.com/Omega-Destroyer/PairFree) (GPL-3.0). Protocol notes from [sonabud](https://github.com/cherifad/sonabud), the [ERNW race-toolkit](https://github.com/auracast-research/race-toolkit) and [BudsBar](https://github.com/MonuChaudhary14/BudsBar). FlyEQ is independent and not affiliated with Airoha, Flycc or any earbud maker. Licensed under [GPL-3.0](LICENSE).
