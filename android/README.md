# FlyEQ for Android

Native Android app (Kotlin, Jetpack Compose, Material 3 Expressive) with the same logic as the iOS/Mac app.
Runs on Android 12 (API 31) and later.

## Structure

- `race/` – the RACE protocol as a plain Kotlin/JVM module, mirror of `RaceKit`: framing (`Frame.kt`), Flycc channel
  (`Flycc.kt`), allowlist (`OutgoingGuard.kt`), Airoha PEQ library (`AirohaPeq.kt`, bit-exact against
  `shared/fixtures/airoha-peq-vectors.json`, using `StrictMath` so JVM tests and phones compute the same bits),
  slots (`PeqSlots.kt`), session (`Session.kt`) and demo buds.
- `app/` – the Android app: RFCOMM link (`bt/SppLink.kt`), `AppModel` (ViewModel), Compose UI.

## Connection

Flycc for Android speaks RACE over **RFCOMM/SPP**, not GATT (HCI snoop 2026-12-05, `docs/protocol.md`).
FlyEQ opens the Airoha SPP service `00000000-0000-0000-0099-AABBCCDDEEFF` on the buds that are already paired and
connected for audio. No location permission, only "Nearby devices" (`BLUETOOTH_CONNECT`, `BLUETOOTH_SCAN`).

BES2600 earbuds are the exception: they are controlled over BLE GATT (`bt/BesLink.kt`), and their control channel has to
be searched for. FlyEQ only scans while headphones with such a name are connected. `bt/BudsLink.kt` picks between both.

In-app updates (`update/Updater.kt`): once a day (switch in Settings › Updates) the app reads the latest GitHub
release, downloads `FlyEQ-<version>.apk`, verifies it against `SHA256SUMS.txt` and the installed app's signing
certificate, and hands it to `PackageInstaller` (the user confirms). This is why the app has the `INTERNET` and
`REQUEST_INSTALL_PACKAGES` permissions; nothing else goes online. Debug builds (`….flyeq.debug`, own key) only link to
the release page.
The channel is exclusive: Flycc must not be connected at the same time.

Everything outgoing passes `OutgoingGuard` twice (session and socket).

## Build and test

```bash
cd android
./gradlew :race:test          # protocol tests against shared/fixtures
./gradlew :app:assembleDebug  # app/build/outputs/apk/debug/app-debug.apk
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

Demo mode without Bluetooth (debug build only):

```bash
adb shell am start -n io.github.janhurn9400.flyeq.debug/io.github.janhurn9400.flyeq.MainActivity --ez demo true
```

`--ez demoMax true` simulates Max V3 TB headphones (live EQ, saving to the headphones, Clean Bass, Bass Fix, colour).
`--ez demoBES true` simulates BES2600 earbuds, `--ez demoBESForeign true` ones that hold an EQ from another app.

"FlyEQ Pop-up Test" (debug build, emulator only) opens a floating button over all apps that sends made-up pop-up signals
over the emulator's simulated Bluetooth: earbuds, low battery, headphones, and cases where nothing may come up. Everything
after that is real, so the battery pop-up has to be switched on and FlyEQ itself must not be in front. The signals come from
a helper on the computer:

```bash
python3 tools/popup_beacons.py
```

The debug build also installs a second icon, "FlyEQ Signals": it shows the pop-up signals earbuds nearby broadcast (receive
only, `docs/protocol.md` → "Pop-up signal over Bluetooth LE"). With sample data:

```bash
adb shell am start -n io.github.janhurn9400.flyeq.debug/io.github.janhurn9400.flyeq.signal.SignalScanActivity --ez sample true
```

The debug build has the package ID `io.github.janhurn9400.flyeq.debug` and can be installed next to a release.
The debug log (terminal icon at the top right) shows every frame sent and received.

## Release

`scripts/release.sh` (repo root) builds the DMG, IPA and **APK** in one run. The version for all platforms comes from
`FlyEQ/project.yml` (`MARKETING_VERSION` → `versionName`, `CURRENT_PROJECT_VERSION` → `versionCode`).

Releases are signed with a dedicated release key that is **not** in the repo: `~/.android/flyeq-release.jks`
(RSA 4096, alias `flyeq`, created 2026-12-05). `~/.android/flyeq-release.properties` points to it (alternatively
`android/keystore.properties`, gitignored):

```properties
storeFile=/Users/<you>/.android/flyeq-release.jks
storePassword=…
keyAlias=flyeq
keyPassword=…
```

Every version must be signed with the **same** key, otherwise Android will not install the update over the old app.
So keep the keystore and the passwords safe (password manager, backup). Without the file,
`./gradlew :app:assembleRelease` builds an unsigned APK and `release.sh` stops.

SHA-256 of the signing certificate (to check a downloaded APK with `apksigner verify --print-certs`):

```
EE:14:3F:06:6B:5E:AB:2F:69:E2:7C:A4:24:45:A1:72:16:63:E1:BE:D1:19:7C:60:F6:79:2C:34:61:3C:17:F4
```

## Status

1. ✅ Transport (RFCOMM), protocol module with tests, battery + noise control (+ ANC filter, Conversation Awareness,
   low latency in the overview). **Checked on the buds 2026-12-05** (Android 16, AB1571AM): RFCOMM connects,
   chip, battery, noise control and ANC filter read, switching with read-back without errors.
2. ✅ Settings and factory presets
3. ✅ Custom EQs (basic, 10 bands, parametric)
4. ✅ Slots on the buds
5. ✅ Sharing, import, transfer
6. ✅ Polish: diagnostics export (read only, same JSON as iOS/Mac), GitHub link with version, language picker only from
   Android 13 on (it crashed on Android 12), FlyEQ no longer offered as its own share target, lint without errors.
   Release signing and APK in `scripts/release.sh`.
7. ✅ Home screen widget (Glance) and Quick Settings tile for noise control (ANC → Transparency → Off).
   A tap starts `BudsActionService` (foreground, `connectedDevice`, only for those few seconds), connects if needed,
   switches through `AppModel` (allowlist, read-back) and then releases the channel again so Flycc can use it.
   Exception: while an EQ plays only from the app (RAM), the connection stays open as before. Without the Bluetooth
   permission, widget and tile open the app. `AppModel` now belongs to the process (`FlyEQApp`) instead of an
   activity. Checked in the emulator (demo), not yet on real buds.

8. ✅ Guided function test, device profiles, preset gallery, hearing test, "Find My Sound", "Describe Your Sound".
9. ✅ 2026-12-29, checked in the emulator only (Pixel Fold and tablet sizes, demo buds), not on a real device yet:
   described changes with undo, Clean Bass, Bass Fix and headphones colour (Max V3 TB, on simulated headphones),
   and the wide layout.

### Tablets and foldables

From 640 × 480 dp the overview stays on the left and equalizer or settings, with the pages they open, are on the right
(`HomeScreen.kt`, `isWide`). The split is the middle of the window, so the fold lies between the columns. "Describe",
sharing and the QR scanner take the whole window. Folding and unfolding keeps the open page and a half-typed wish.

Since 2026-12-29 EQs can also be saved on the Max V3 TB, and BES2600 earbuds can be controlled (battery, noise control,
custom EQ), as on iOS and Mac. Both were only tested on simulated earbuds so far.

3D models (`ui/model/`, meshes in `shared/assets/models/`): FlyEQ's own drawn earbuds, cases and headphones (`docs/models.md`). They turn once on the
battery pop-up; on the overview a long press takes them to the middle of the screen where two fingers turn them and pulling them away with one puts them back.
