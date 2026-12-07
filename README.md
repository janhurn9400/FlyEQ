<p align="center">
  <img src="docs/images/banner.png" alt="FlyEQ: a real EQ, tuned to your ears, for Airoha AB157x earbuds" width="100%">
</p>

<p align="center">
  <a href="../../releases/latest"><img src="https://img.shields.io/github/v/release/janhurn9400/FlyEQ?label=download&color=6A5CFF" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/iOS-26-3A7BFF" alt="iOS 26">
  <img src="https://img.shields.io/badge/macOS-26-9B5CFF" alt="macOS 26">
  <img src="https://img.shields.io/badge/Android-12+-3DDC84" alt="Android 12+">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/janhurn9400/FlyEQ?color=2EC5FF" alt="GPL-3.0"></a>
</p>

<p align="center">
  <a href="#new">What's new</a> ·
  <a href="#iphone">iPhone</a> ·
  <a href="#mac">Mac</a> ·
  <a href="#android">Android</a> ·
  <a href="#install">Install</a> ·
  <a href="#earbuds">Earbuds</a> ·
  <a href="#source">Build</a>
</p>

**FlyEQ** is a free, open-source controller for earbuds with an **Airoha AB157x** chip, native on **iPhone, Mac and Android**. It shows the battery, switches noise control and gives you a **real equalizer**, which the official app on iOS doesn't have and which doesn't exist on the Mac at all. On top of that it can **tune the sound to your ears** with a short hearing test, and **find the sound you like** by letting you compare two versions of your own music.

Your earbuds stay connected as headphones as usual; FlyEQ only uses an additional control channel. Nothing is uploaded, there is no account and no tracking.

<p align="center">
  <img src="docs/images/ios-overview.png" alt="Overview: battery, noise control and settings" width="250">
  &nbsp;
  <img src="docs/images/ios-editor-simple.png" alt="The simple EQ: bass, mids and treble on a Liquid Glass blob" width="250">
  &nbsp;
  <img src="docs/images/ios-personal-tuning.png" alt="Personal Tuning after the hearing test" width="250">
</p>

<a name="new"></a>
<p align="center">
  <img src="docs/images/card-new.png" alt="New in 0.8: made for your ears" width="100%">
</p>

### 👂 Personal Tuning

A hearing test of a few minutes, right through your earbuds: eight pitches per ear, each searched coarse and then fine, with 1 kHz repeated as a check. FlyEQ then boosts the pitches you heard less well, as a **layer on top of every EQ**, the factory presets and your own, so you keep the sound you like.

- A **strength slider** sets how much is compensated. It starts at 20 %, because a fixed EQ also lifts loud sounds and is no hearing aid; the boost stays gentle (at most 6 dB, the lows at most 3 dB).
- The result says what it found in plain words, for example when the low pitches came out weaker, which with earbuds is usually the fit and not your hearing.
- The earbuds take one curve for both ears, so a difference between your ears shows up as a hint for the system's balance setting.
- **Switch it off to compare**, retake it any time in Settings › Sound. EQs saved on the earbuds take it along, so it also plays without the app.
- It stays personal: it is never part of a shared preset. And it is not a medical test.

### 🎧 Find my sound

Don't know what to change in an EQ? Play music you know well and let FlyEQ do the work. It plays your song in two versions, **A and B**, and you pick the one you like better. After about ten pairs you have your own EQ, **"My Sound"**.

- It tries more or less **bass, mids and treble** (±6 dB) on top of the factory tuning that plays now.
- Both versions play **equally loud**, and which side gets the change is random, so neither "louder" nor "A" wins by itself.
- Switch between A and B as often as you like; "No difference" is an answer too. Two pairs come back at the end to check that your choice was clear.
- The result is a normal EQ: fine-tune it on the blob, compare it with the factory tuning, share it or save it to the earbuds. Your Personal Tuning stays on top, so you judge the sound as it will play.

<p align="center">
  <img src="docs/images/ios-find-my-sound.png" alt="Find my sound: compare A and B with your own music" width="250">
  &nbsp;
  <img src="docs/images/ios-find-my-sound-result.png" alt="Find my sound: the result as an EQ you can fine-tune" width="250">
  &nbsp;
  <img src="docs/images/ios-settings.png" alt="Settings › Sound: Personal Tuning and Find my sound" width="250">
</p>

### ✨ Native, down to the last detail

FlyEQ 0.8 was rebuilt screen by screen to feel like it came with your device. No web views, no cross-platform toolkit, no imitations: each platform uses its own system controls and its own motion.

- **iPhone (iOS 26):** Liquid Glass throughout, sheets and pages that **zoom out of the button you tapped**, real navigation bars with the system close button, system toggles and pickers, settings as native sub-pages, a tab bar that shrinks while you scroll. Every EQ in the list shows a small curve that glides to its new shape; long-press one for a larger preview. Battery digits roll, symbols swap with system symbol effects, selections tick with haptics. The simple EQ is a **Liquid Glass blob** that bends the light of the rails beneath it and wobbles into place when you let go.
- **Mac (macOS 26):** a menu bar panel of glass that grows into the editor, response curves right in the menu, a settings window with native toolbar tabs that glides to each pane's height, the hearing test and Find my sound as real windows.
- **Android:** **Material 3 Expressive** with Material You colours, the system's predictive back animation, Navigation 3 with Material motion, a container transform from the New EQ button, modal bottom sheets, toggle rows with system haptics and the wavy charging indicator.

Every flow was checked on all three platforms: closing a running test asks first, whether you tap the close button or swipe the sheet away; sheets open as tall as their content; nothing is cut off.

<a name="iphone"></a>
<p align="center">
  <img src="docs/images/card-iphone.png" alt="FlyEQ for iPhone: in your pocket" width="100%">
</p>

### Everything on one screen

Battery for left, right and the case, noise control (off, ANC, transparency, adaptive) with the ANC filter, conversation awareness and low-latency mode. More settings such as wear detection, wind noise reduction, press speed and head tracking are one tap away in Settings › Earbuds.

The **Equalizer** tab lists the earbuds' own factory presets and your EQs, each with a small curve of its sound. The one that plays is marked; tap another to switch.

<p align="center">
  <img src="docs/images/ios-overview.png" alt="Battery, noise control and settings" width="250">
  &nbsp;
  <img src="docs/images/ios-eqs.png" alt="Factory presets and custom EQs, each with its curve" width="250">
</p>

### A real equalizer

Pick a factory tuning as your **sound base** and shape it from there, so you start from the sound you already know. Changes are live: you hear every move right away.

- **Simple**: bass, mids and treble, ±6 dB. Drag the arms of the glass blob, or switch to three sliders
- **10-band**: octave bands from 32 Hz to 16 kHz, ±12 dB
- **Parametric**: up to 10 free bands with frequency, gain and Q, with draggable points on the curve

<p align="center">
  <img src="docs/images/ios-editor-simple.png" alt="Simple mode: bass, mids and treble on the glass blob" width="240">
  &nbsp;
  <img src="docs/images/ios-editor-10band.png" alt="10-band mode" width="240">
  &nbsp;
  <img src="docs/images/ios-editor-parametric.png" alt="Parametric mode with draggable bands" width="240">
</p>

### Share and import

Every custom EQ becomes a card with its name, author, curve and a QR code. Send it as an **image**, a **`.flyeq` file** or a **`flyeq://` link**, or post it on Reddit. A preset only holds EQ values, never raw commands.

To load one, **scan the QR code** in the app or with the Camera app, pick a **screenshot from Photos**, or open a **`.flyeq` file**. FlyEQ checks every import and shows a preview; tap **Listen** to try it before you add it.

<p align="center">
  <img src="docs/images/ios-share.png" alt="A preset card with a QR code and colour themes" width="250">
  &nbsp;&nbsp;
  <img src="docs/images/import.gif" alt="Scanning a QR code in FlyEQ, listening and adding the preset" width="250">
</p>

### Saved on the earbuds

Your earbuds have **four slots** for custom EQs. A saved EQ sounds the same without FlyEQ, after the earbuds restart and on any phone. Your EQs are listed in two groups:

- **On the earbuds** (up to four): saved in a slot, marked with the earbuds icon
- **Only in the app**: for trying things out; they play while FlyEQ is connected. Tap the icon next to one to save it. When all four slots are taken, FlyEQ asks which one to swap

FlyEQ recognises its own EQs on the earbuds, also ones you saved from another device, so nothing is written twice. Before a slot is overwritten FlyEQ asks, and every write is read back from both earbuds.

### Move to another device

**Settings › Transfer to another device** bundles all your EQs into one QR code (or a `.flyeqlib` file when there are too many). Scan it on your other iPhone, Mac or Android phone and everything is there, including which EQs are already on the earbuds. Deleted an EQ or took over a collection by mistake? An **Undo** button stays for 30 seconds.

### Make it yours

Two looks, **Standard** (native) and **Aura** (frosted glass over a slow colour glow, in your own colours if you like), each in **light, dark or system**. FlyEQ speaks **English and German**; it follows the system language and can be switched in the app.

<p align="center">
  <img src="docs/images/ios-aura-light.png" alt="Aura look in light mode" width="240">
  &nbsp;
  <img src="docs/images/ios-aura-dark.png" alt="Aura look in dark mode" width="240">
</p>

### Widgets and Dynamic Island

Home screen widgets in two sizes show the active EQ with its curve: the small one steps through your EQs with arrows, the medium one has a button for each. Lock screen widgets show the curve and the name. The **Live Activity** puts your EQ and the battery into the Dynamic Island and onto the lock screen, with buttons to switch between your own EQs (Settings → *In the Dynamic Island*).

<p align="center">
  <img src="docs/images/widget-small.png" alt="Small widget: the active EQ with arrows to switch" width="220">
  &nbsp;&nbsp;
  <img src="docs/images/widget-medium.png" alt="Medium widget: the active EQ and buttons for your own EQs" width="474">
</p>

<a name="mac"></a>
<p align="center">
  <img src="docs/images/card-mac.png" alt="FlyEQ for Mac: in your menu bar" width="100%">
</p>

### One click away

There is no official app for the Mac, so FlyEQ **lives in the menu bar**. Click it for battery, noise control, the factory presets and your own EQs, each with its curve. Turn on **Open at login** and forget about it.

<p align="center">
  <img src="docs/images/mac-desktop.png" alt="FlyEQ open in the Mac menu bar" width="100%">
</p>

<p align="center">
  <img src="docs/images/mac-open.gif" alt="Opening the menu and the EQ editor" width="400">
</p>

### The same editor, right in the menu

The EQ editor grows out of the menu: simple, 10-band and parametric, with exact values to type in. Sharing works just like on the iPhone, as an image, a file or a link. The hearing test and Find my sound open as their own windows.

<p align="center">
  <img src="docs/images/mac-editor-zoom.png" alt="The EQ editor grows out of the menu" width="520">
</p>

### Import with the webcam or by drag and drop

**Import preset** in the menu scans a QR code with your Mac's camera: hold up your phone with a shared card and FlyEQ picks it up. You can also choose a `.flyeq` file or a picture with a QR code, such as a screenshot from Reddit, or simply **drag either onto the FlyEQ symbol in the menu bar**. Every import shows a preview first.

### Guided setup

On first launch the setup reads the chip of your earbuds and shows what they support. Earbuds with an untested chip get a short guided **function test** (more under [Your earbuds](#earbuds)). The last, optional step offers to **personalize your sound** with the hearing test or Find my sound.

<p align="center">
  <img src="docs/images/setup.png" alt="The setup checks which features your earbuds support" width="440">
</p>

<a name="android"></a>
<p align="center">
  <img src="docs/images/card-android.png" alt="FlyEQ for Android: on your home screen" width="100%">
</p>

### The same app, made for Android

Not a port: a native Kotlin app built with Jetpack Compose and **Material 3 Expressive**, with the same protocol code, tests and features as on the iPhone. Battery, noise control, the factory presets, the equalizer (simple, 10-band, parametric), the four slots on the earbuds, **Personal Tuning**, **Find my sound**, sharing by card, file or link, the QR scanner and the transfer to another device. FlyEQ follows your wallpaper colours (Material You) and speaks English and German.

<p align="center">
  <img src="docs/images/android-overview.png" alt="Android: overview" width="200">
  &nbsp;
  <img src="docs/images/android-eqs.png" alt="Android: your EQs, on the earbuds and in the app" width="200">
  &nbsp;
  <img src="docs/images/android-editor.png" alt="Android: the simple EQ" width="200">
</p>

<p align="center">
  <img src="docs/images/android-personal-tuning.png" alt="Android: Personal Tuning" width="200">
  &nbsp;
  <img src="docs/images/android-find-my-sound.png" alt="Android: Find my sound, A or B" width="200">
  &nbsp;
  <img src="docs/images/android-find-my-sound-result.png" alt="Android: Find my sound, the result" width="200">
</p>

### Widget and Quick Settings tile

The **home screen widget** shows the battery and your active EQ with its curve. Small, it steps through your EQs with arrows; wider, it has a button for each. The **Quick Settings tile** switches noise control from anywhere: ANC, transparency, off.

A tap connects for a few seconds, switches, reads the setting back and then lets go of the earbuds again. There is no permanent notification and nothing running in the background.

### Light on permissions

FlyEQ only asks for **Nearby devices**. It talks to earbuds that are already paired and connected, never scans and never asks for your location. If your earbuds have an untested chip, **Export diagnostics** (Settings › About these earbuds) writes the same read-only report as on the iPhone and Mac. The guided function test is iPhone and Mac only for now.

<a name="install"></a>
<p align="center">
  <img src="docs/images/card-install.png" alt="Install" width="100%">
</p>

### Mac · macOS 26

1. Download **`FlyEQ-<version>.dmg`** from the [latest release](../../releases/latest) and drag FlyEQ into Applications.
2. FlyEQ is not notarized, so macOS blocks the first launch. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
3. Allow Bluetooth access. The setup then checks your earbuds and can turn on **Open at login**.

FlyEQ updates itself on the Mac (Sparkle): once a day it reads the release feed (`appcast.xml` in this repo), shows what's new and installs the new DMG when you quit. Updates are signed with FlyEQ's EdDSA key and anything without a valid signature is refused. Switch it off in **Settings › App**, or check by hand with **Check for Updates …** in the ••• menu.

### iPhone · iOS 26

FlyEQ is GPL-licensed and therefore not on the App Store. Install **`FlyEQ-<version>.ipa`** from the [latest release](../../releases/latest) with [AltStore](https://altstore.io), [SideStore](https://sidestore.io), FlareStore or another signing service. With a free Apple ID the app has to be refreshed every 7 days; AltStore and SideStore do that for you.

To get updates right in the app, copy this link and add it as a source in AltStore, SideStore, FlareStore or any app that reads AltStore sources (usually **Sources › +**):

```
https://raw.githubusercontent.com/janhurn9400/FlyEQ/main/altstore/source.json
```

The widgets need an App Group. The IPA carries one; if your signing service replaces it, FlyEQ uses the group the service hands out instead. Should the widget still say "No App Group", the Dynamic Island keeps working.

### Android · Android 12 or newer

1. Download **`FlyEQ-<version>.apk`** from the [latest release](../../releases/latest) and open it. Allow your browser or file manager to install apps when Android asks.
2. Allow **Nearby devices**. FlyEQ finds earbuds that are paired and connected in the Bluetooth settings.
3. Add the widget from your home screen's widget list, and the tile by editing Quick Settings.

FlyEQ checks for updates itself: once a day it asks GitHub for the latest release and offers it in the overview and in **Settings › Updates**. The app downloads the APK, checks it against the release's `SHA256SUMS.txt` and against FlyEQ's signing key, and Android asks you to confirm the install. Only the public GitHub release is requested; nothing about you or your earbuds is sent. The check can be switched off in Settings. Every APK is signed with the same key; its SHA-256 fingerprint is listed in [android/README.md](android/README.md).

<a name="earbuds"></a>
<p align="center">
  <img src="docs/images/card-earbuds.png" alt="Your earbuds: supported chips and safety" width="100%">
</p>

### Supported chips

- ✅ **AB1571 / AB157x**: tested, all features. In community version names these are the TigerBuilder builds such as *Pro 3 V7 TB*, *Pro 2 V5.3 TB* or *4 V3 TB*, the ones the official app is made for
- 🧪 **Other Airoha chips** that answer on the same control channel (e.g. 1562AE, 1562E, 1563E in *V5.2 TB*, *V6 TB* or *Max V3 TB*): experimental. Every change is read back, FlyEQ reports anything the earbuds did not take
- 👀 **Everything else**: read only. FlyEQ shows what it can read and sends no settings
- ❓ **Earbuds without the Airoha control channel** (for example clones with a Huilian or other non-Airoha chip): FlyEQ cannot find them, so it cannot control them. After a few seconds of searching it offers **Unknown earbuds: create report**, a read-only list of the Bluetooth services your earbuds offer. It helps to decide whether support is possible later. **Huilian earbuds** (the StarFun builds, e.g. *V7 Huilian*, *V5.4*) are recognised and marked as not supported yet; on Android an optional read test asks them for model, firmware, battery and noise mode, nothing else

On first launch FlyEQ reads the chip and tells you which group your earbuds are in. **Not supported yet?** On the iPhone and Mac a short guided **function test** checks what works: you start each step yourself and just tap what you hear, FlyEQ only uses commands it sends anyway and restores everything at the end. Or export a read-only diagnostic report with one click, on every platform. Nothing is uploaded. Attach the report to an issue and help add your earbuds, see [CONTRIBUTING.md](CONTRIBUTING.md).

### Safe by design

Airoha's control protocol (RACE) can also write flash memory and RAM. FlyEQ is built so that it cannot damage your earbuds:

- **Allowlist.** Every outgoing command is checked. Only settings commands confirmed by captures of the official apps or by Airoha's SDK get through.
- **No firmware updates, no flash erase, no RAM writes.** EQs you try out, Personal Tuning and every Find my sound comparison are sent with the real-time EQ command and live only in the earbuds' working memory. The only stored data FlyEQ writes are the four custom-EQ slots, with the same commands and in the same order as the official app, checked against captures; every write is read back from both earbuds.
- **Presets contain only EQ values**, never raw commands. FlyEQ builds the commands itself and clamps every value to the chip's limits.

<a name="source"></a>
<p align="center">
  <img src="docs/images/card-source.png" alt="Open source: build it yourself" width="100%">
</p>

```bash
brew install xcodegen
cd FlyEQ && xcodegen && open FlyEQ.xcodeproj
```

For Android, open `android/` in Android Studio or run `./gradlew :app:assembleDebug` there.

- **`RaceKit/`**: Swift package with the protocol and the sound logic: framing, commands, allowlist, CoreBluetooth link, EQ fitting, the hearing test and Find my sound. Tests: `cd RaceKit && swift test`
- **`FlyEQ/`**: The SwiftUI app for iOS and macOS. Debug builds have a demo mode without Bluetooth (launch argument `-demo`)
- **`android/`**: The Android app (Kotlin, Jetpack Compose); `race/` is the protocol module, a mirror of RaceKit with the same test vectors. See [android/README.md](android/README.md)
- **`tools/`**: Python command line tool (`race_cli.py`, uses `bleak`) for testing commands on real earbuds, and a parser for Bluetooth captures
- **`docs/protocol.md`**: Everything known about the protocol
- **`shared/`**: Test vectors shared by the Python, Swift and Kotlin tests, and the preset format
- **`scripts/`**: `release.sh` builds the DMG, the IPA and the APK; `render-assets.swift` renders the icon and the DMG background, `render-readme-cards.swift` the banner and the title cards of this page (with the real glass blob from `scripts/assets/blob.png`)

Translations live in `FlyEQ/Localizable.xcstrings` and `android/app/src/main/res/values*/strings.xml`; new languages are welcome.

### Credits

- [PairFree](https://github.com/Omega-Destroyer/PairFree) (GPL-3.0): FlyEQ's EQ coefficient code is a port of its Airoha PEQ library
- [sonabud](https://github.com/cherifad/sonabud): protocol notes for Airoha/Flycc earbuds
- [ERNW race-toolkit](https://github.com/auracast-research/race-toolkit) and the ERNW research on Airoha RACE
- [BudsBar](https://github.com/MonuChaudhary14/BudsBar)

FlyEQ is an independent open-source project. It is not affiliated with Airoha, Flycc or any earbud manufacturer.

### License

[GPL-3.0](LICENSE)
