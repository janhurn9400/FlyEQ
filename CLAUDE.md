# Project: FlyEQ – companion app for Airoha/Flycc earbuds (iOS + macOS + Android)

Working title "FlyEQ". Our own native app for **iOS and macOS** that rebuilds the features of the official **Flycc** app (without firmware updates) and adds a **freely adjustable EQ**. Flycc on iOS doesn't have one, only presets. On the Mac there is no Flycc at all.

The earbuds are AirPods Pro replicas with an **Airoha AB1571AM** (AB157x platform, supported by Flycc from version 1.1.1). With commands from other projects, check which platform they are for: examples for AB155x/AB156x may differ on AB157x. They are controlled through Airoha's proprietary **RACE** protocol (Realtek/Airoha Command Extensions) over **GATT**. That most likely runs over the existing classic audio connection (GATT over BR/EDR), see `docs/protocol.md`.

**Platform decision (2026-12-03):** Native apps over **CoreBluetooth** only. A web app (Web Bluetooth) is no longer a goal. Chrome on the Mac can't do GATT to buds that are paired with the Mac (traced in the Chromium source). Safari and Firefox don't support Web Bluetooth at all. On Android, sonabud didn't get GATT working with these buds either. CoreBluetooth, on the other hand, demonstrably works, even while the buds are connected as headphones.

**Android (from 2026-12-05):** Its own native app in `android/` (Kotlin, Compose, Material 3 Expressive), same logic as iOS. Transport **RFCOMM/SPP** like Flycc Android (UUID `00000000-0000-0000-0099-AABBCCDDEEFF`), not GATT. Tablets and unfolded foldables show two columns split at the reported fold, half open on the table (tabletop) the overview is above the fold and the rest below, the EQ editor and share page use both halves (Google's `ListDetailPaneScaffold`, `FoldLayout.kt`/`LocalFoldLayout`, since 2026-12-29); check new screens in all of them: `adb shell cmd device_state state 0|1|2` (closed, half open, open; tabletop = half open + rotated). The Pixel_10_Pro_Fold emulator image reports the fold in the wrong place; correct it with `settings put global display_features "fold-[1427,0,1427,2007]"`. Android has no Aura look since 2026-12-31 (only light, dark or system, chosen right in the settings list); iPhone and Mac still have it. The protocol module `android/race` mirrors RaceKit and tests against `shared/fixtures/` (`./gradlew :race:test`).

---

## Target features

| Feature | Priority | Status / source |
|---|---|---|
| Battery left / right / case (incl. charging) | P0 | verified (status push `0x2100/0D`) |
| Battery history: time left, full charge per side, health trend, charge cycles | P1 | built 2026-12-07 (`BatteryHistory` in RaceKit + android/race, fixtures `shared/fixtures/battery-history.json` from `tools/make_battery_fixture.py`): log of every reading while connected, on the device only; drain counted between new lows from 95 % down, because the reported level flickers by 1-2 % (since 2026-12-29; before, every downward flicker counted and the times per mode were not comparable), without the first 5 minutes of a stretch; a time across all modes is labelled as such |
| Noise control: off / ANC / transparency / adaptive | P0 | capture + sonabud, write command approved |
| Select EQ presets (like Flycc) | P0 | capture (`0x2100/0F 0A`) |
| **macOS app** (menu bar: battery, noise control, EQ) | P0 | same codebase as iOS; since 2026-12-26 the menu can be pulled out into a normal window and pinned back (`MenuBarController.detach/attach`, `MenuWindow.swift`) |
| **Custom EQ** (multi-band, freely adjustable, save your own presets) | P1, unique selling point | verified (`0x0E03` realtime PEQ, Airoha SDK + PairFree port; permanently on slots 1–4 since 2026-12-05). Max V3 TB (AB1562E): live only since 2026-12-11, full 10-band EQs confirmed by the tester on the Mac with 0.9.11 (2026-12-14: 431-byte `0x0E03` frames in 160-byte pieces, each answered OK) (model marked `liveEQ` in `clone-models.json`, factory tunings from the old-layout keys `0xF233`/`0xF234`/`0xF260+n`), since 2026-12-26 also permanently on its own slots (`0xF27C+n`, both cups; Android since 2026-12-29, simulated headphones only so far). Since 2026-12-13 low/high shelf and per-band on/off in advanced mode, plus EQ text import (Equalizer APO / AutoEQ filters, AirReps Studio codes; `EQTextImport`, `shared/eq-import.md`, fixtures `shared/fixtures/eq-import.json`): shelves and switched-off bands are always fitted into peaking bands before sending, no new command |
| **BES2600 earbuds** (HBluetooth, no RACE) | P1 | built 2026-12-28 for iOS and Mac, 2026-12-29 for Android (`BesLink.kt`, needs the Bluetooth scan permission; simulated earbuds only so far) (`BESLink`/`BESControl`/`BESEQ`/`BudsLink` in RaceKit, `docs/protocol.md` → "BES2600 earbuds"): battery, custom EQ kept by the earbuds, "Original EQ" as the way back; noise control (off / ANC / transparency), wear detection and low latency read only. EQ, battery and all noise modes confirmed by the tester 2026-12-28 |
| **Share EQ presets** via QR code and file (for the Reddit community) | P1, unique selling point | own format, see phase 5. Since 2026-12-08 with an optional origin (picked model from `CloneModels` or chip, never the Bluetooth name; fingerprint of the base's factory curve; link version 2, fixtures `shared/fixtures/preset-origin.json` from `tools/make_origin_fixture.py`): import preview says whether it sounds as intended, gallery filter "My Earbuds" = same model or same factory curve; the model picker is now always in Settings; a chip with one model is taken automatically, otherwise asked once in the share panel / "My Earbuds", only the table's models for the read chip. Since 2026-12-26 an EQ from another model gets a clear note in the import preview with an optional "Adapt to My Earbuds" switch (`KnownTunings`, `shared/preset-format.md`; known tunings: Pro 2 V5.3 TB and Max V3 TB) |
| **Bass Fix + Clean Bass** (Max V3 TB, experimental) | P1 | built 2026-12-26 for iOS and Mac (`MusicLimiterFix`, `MusicHeadroom`, `BudsSession.setMusicLimiter` in RaceKit; app `FlyEQ/Sources/BassFix/`; analysis `docs/max-v3-bass.md`): Clean Bass lowers the level of the curves FlyEQ sends until their bass stays below the limiter in NVKEY `0xE106` (read on every connect; opt-in per profile; stored and shared EQs and plain factory presets unchanged). Bass Fix writes the raised limit (16 bytes; Settings › Experimental Settings, called "Advanced Settings" until 2026-12-29, behind a warning with a typed sentence, then a page with the bytes before/after, backup, a two-tap flash button and the log) or the factory value; approved for this key and change alone. In normal releases from 0.9.22, decided by the maintainer although it was only used on the maintainer's own pair; reports from others are still welcome. Android has both since 2026-12-29 (writing tested on simulated headphones only). A Max V3 TB that still holds bass back gets the fix suggested once per profile on the overview, named as experimental and riskier (`BassFixSuggestion`). Since 2026-12-30 a guide after writing asks for the restart (`RestartGuide` in RaceKit + android/race, `RestartGuideView`/`RestartGuideSheet`): put them into the case (own 3D model, `CaseScene`, `docs/models.md`), 20 seconds, take them out, then the key is read again on both cups and the result is shown; tested on simulated headphones only |
| **Help page** (Max V3 TB, more models later) | P1 | built 2026-12-30 for iOS and Mac (`FlyEQ/Sources/Help/`), 2026-12-31 for Android (`ui/HelpScreen.kt`, `HelpGuideSheet.kt`, `SidesSheet.kt`; simulated headphones only so far): guides with the 3D headphones (restart, reset, pairing mode, iPhone and Mac again, fit; `GuideScene`), 20 topics to find in one's own words (`HelpFinder`: word rules plus the closest of ~900 example sentences, `shared/help-examples.json` → `tools/make_help_examples.py`, fixtures `shared/fixtures/help-topics.json`, no AI) and "Check Left and Right" (`SideCheck`: tones and questions, an ear cup is blamed only after everything else was ruled out; meanwhile `compareSides` reads both cups, read only). Works without a connection. Rules: tips, not a repair; every tip names where it comes from (`HelpOrigin`); nothing taken over from Apple's help unseen; never a firmware as a repair, AirReps Studio is linked for what FlyEQ cannot check |
| Preset gallery (community EQs as tiles: curve, description, `@github`, "Community"/"FlyEQ" badge) | P1 | built 2026-12-08 (`PresetGallery` in RaceKit + android/race, fixtures `shared/fixtures/gallery.json`): `gallery/index.json` in the repo, loaded over HTTPS; tap = normal import preview. Community presets only since 2026-12-18 (the six untested FlyEQ starters were removed); tiles name the earbuds a preset was made on. Submit via Share › "Submit to Gallery" (description required) → prefilled GitHub issue; add with `tools/gallery_add.py --issue <n>` (takes the issue's **Name:** line, so submitters can rename). "Best Match" (filter on top: newest / best match) ranks by closeness to the Find My Sound result and marks tiles within 1.5 dB "Fits You" (`SoundMatch`: factory tuning + bands, shape only, 30 Hz–16 kHz; fixtures `shared/fixtures/sound-match.json` from `tools/make_sound_match_fixture.py`) |
| **Hearing test → Personal tuning** (like Nothing Personal Sound: a layer over every EQ, strength slider, one curve for both ears + balance hint; called "hearing compensation" in code, "Personal Tuning" in the UI since 2026-12-07) | P1 | built 2026-12-06 (`HearingProfile`/`HearingSearch` in RaceKit + android/race, fixtures `shared/fixtures/hearing-profile.json`); live via `0x0E03`, folded in when saving to slots 1–4 (`slotHearing`, otherwise the slot is "outdated"), never in shared presets, but travels with a transfer between own devices (library link v2 / `.flyeqlib` `tuning`, asked before replacing an existing one, since 2026-12-08); tested by the maintainer on iPhone with real buds (2026-12-07) |
| **Find my sound** (A/B comparison with your own music → EQ "Find My Sound", marked as found) | P1 | built 2026-12-07 (`PreferenceSearch` in RaceKit + android/race, fixtures `shared/fixtures/preference-search.json`): ≤ 17 pairs over bass/vocals/treble ±6 dB (`SoundAxes`, since 2026-12-08 vocals = presence bump 1–4 kHz instead of the broad mids, which level matching turned into less bass and treble; the result is a graphic EQ, older found EQs keep their basic mode via `FoundSound.axes`) (each pair names the control to listen for; "Ask again later" sets a pair aside once per control, since 2026-12-08), each pair = current setting against one change (since 2026-12-07, before −3 vs +3 pushed people away from an overdone side): 0 vs +6, if 0 won 0 vs +3, then 0 vs −6 and 0 vs −3, a won 6 refined with 6 vs 3 (since 2026-12-08: 3 dB steps were too close to hear after level matching, searches ended with no preference), fixture from `tools/make_preference_fixture.py`, sides random, level-matched (`levelTrims`, K-weighted power mean over a music-like spectrum since 2026-12-08), 2 repeat checks, then (since 2026-12-18, only when a preference was found) a blind final check of the found sound against the factory tuning until one side wins twice, 3 rounds at most (`BlindConfirmation`, fixtures `shared/fixtures/blind-confirmation.json`); the result page says whether it held up. Base = the factory tuning playing now (`hearingTestBase`), personal tuning stays on top and is not part of the EQ; the found EQ remembers the tuning it was found with (`FoundSound.tuning`) and suggests finding again once the tuning changed (since 2026-12-08). Only `0x0E03` live, nothing written to the buds; own window/sheet (Settings › Sound, EQ list, hearing test result, optional last setup step); tested by the maintainer on iPhone with real buds (2026-12-07) |
| **Describe your sound / Describe a change** (say it in plain words, the EQ follows) | P1 | `EQTuner` in RaceKit + android/race, fixtures `shared/fixtures/eq-tuner.json`. Since 2026-12-29 each part of a wish has its own amount (tiny / subtle / moderate / strong, English and German), a wish without a direction ("subtle change to the bass") asks "more or less?", and on iOS and Mac an EQ keeps its described changes (`EQChangeLog`, at most 20: switch off, change the strength, reword, remove, from iOS 27 / macOS 27 also with a swipe: `rowSwipeActions` in `Compat.swift`) with a 10-second undo after applying. While Clean Bass is on, "more bass" fills in next to the bass peak before it raises it (`BassRoom`, iOS and Mac, being tried by ear). The big wish text is a UITextView/NSTextView that reports its own line breaks to the drawn text (`WishField`), so the caret stays at the last letter. Android has the same since 2026-12-29 (`DescribedChanges.kt`). Wishes FlyEQ did not understand can be reported together as one prefilled GitHub issue from Settings › Your Descriptions (`IssueLink.unreadWishes`); nothing is sent automatically |
| Device profiles (one per pair of earbuds: own EQs, Personal Tuning, factory tunings; like Nothing X) | P1 | built 2026-12-19 for iOS, Mac and Android (`DeviceProfile`/`ProfileMatch` in RaceKit + android/race, fixtures `shared/fixtures/device-profiles.json`; app `FlyEQ/Sources/Profiles/`, Android `ProfileStore.kt` + `ui/ProfileViews.kt`; Android untested on a device so far): earbuds are recognised by the link's id (`RaceLink.deviceID`, CoreBluetooth UUID or RFCOMM address, local only), two identical pairs stay apart: a profile that already has an id of that kind belongs to other earbuds; same chip + Bluetooth name over a kind of link the profile never used (Mac GATT vs RFCOMM) is asked once ("Are these your …?"), never merged silently; earbuds that look new (e.g. paired again after the phone forgot them) get the best fitting profile suggested, and "Already Added" lists only profiles of the same chip and model (`ProfileMatch.candidates`); new earbuds are offered ("… recognised · Add", also in the setup), known ones open their profile by themselves (offered instead while an EQ editor is open). Data per profile under `<key>@<profile id>`; data from before profiles becomes one profile that only earbuds with its factory tunings' chip take over. Another profile can be viewed and edited offline; `isReady` is false then (Android: `session.writesAllowed`), so nothing is sent to the connected earbuds. On Android new earbuds come with a sheet once per link (`ui/WelcomeSheet.kt`, since 2026-12-31, simulated earbuds only so far): headphones and earbuds come out of their case (`CaseScene`, `BudsCaseScene`; which clone gets which 3D model: `EarbudShape`, `shape` in `clone-models.json`), name on top, Add or Not Now; when a known pair is suggested only the card on the overview asks. The first setup opens the app only once earbuds were added; no EQ can be made or imported before. Model picker and battery log per profile (old per-chip choice and per-name log move over once) |
| Battery pop-up (Android) | P1 | built 2026-12-29, off by default, simulated earbuds only so far (`ProximitySignal`/`BatteryPopup`/`PopupLayout` in android/race, app `popup/`, `docs/protocol.md` → "Pop-up signal"): a card from below when one's own earbuds leave the case, nothing is written until the user changes something on it. The card is a grid of 4 to 6 columns and up to 7 rows the user arranges (widgets from 1 × 1 on, own text instead of the profile name, with or without tiles, light/dark like the app or its own) in Settings › Battery Pop-up (`PopupGrid.kt`, `ui/PopupPage.kt`; per profile, new earbuds start with the last one); noise mode, transparency level and EQ on it are read when it appears, otherwise they are those of the last connection; the transparency level can be changed on it (`PopupControls`/`ConnectedBuds`, through `BudsActionService` like the home screen widget, approved commands only). Since 2026-12-31 the picture comes in as a 3D model (`PopupEntrance` in android/race, stored with the layout, "Unfold" is the standard; `PopupArrival.kt`): its pencil in the editor opens six ready-made ways, none, or the values by hand (`ui/EntranceSheet.kt`), and the card stays at least until the picture has arrived. Since 2026-12-31 it is offered once after adding earbuds (`ui/PopupOffer.kt`), and a signal check listens while the lid is opened once and says whether the card can come with the case or only with the connection (`SignalCheck`; simulated earbuds only so far; "FlyEQ Add Test" in the debug build plays all of it). "New Earbuds Nearby" (2026-12-31, no switch of its own; rule: FlyEQ open = built into the setup and the overview, `ui/NearbyEarbudsCard.kt`, with a dot on the tab, FlyEQ closed = card over other apps while the pop-up is on): earbuds in pairing mode next to the phone are offered on a card, Android pairs them, FlyEQ reads what they are and says whether it supports them (`Introduction` in android/race, `popup/NearbyEarbuds.kt`; pairing and reading never tried with real earbuds). Test in the emulator with "FlyEQ Pop-up Test" + `tools/popup_beacons.py` |
| Transparency level (−6…+6 dB, snaps at Standard / Clearer / Clearest) | P1 | built 2026-12-16 (`TransparencyGain` in RaceKit + android/race, fixtures `shared/fixtures/transparency-gain.json`): `0x0E06 0F` runtime gain, read back via `0x0901` module 7, CLI-verified on AB1571AM; RAM only, the buds store it in NVKEY `0xE1E0` on power-off; slider in Settings › noise, changeable only while transparency plays because the buds apply the gain to the active mode. Since 2026-12-29 also on the Max V3 TB (iOS, Mac, Android), which forgets the level in the case: the app keeps it per profile (`transparencyLevel`) and sets it again while connected (`keepTransparencyLevel`) |
| Ear detection, conversation awareness, ANC filter | P1 | capture + sonabud |
| Gaming/low-latency mode, wind noise, head tracking | P2 | sonabud |
| Assign touch controls | P2 | press sensitivity, speed, hold, end call verified (`0x11/12/13/1A`); Flycc hides the assignment itself on AB1571AM, it runs through the device's Bluetooth settings. Since 2026-12-13 the stored tap/hold actions and further settings (Hey Siri, pop-up, case sound, head gestures, multipoint, Max crown/ANC button …) are shown read only under "More from the Earbuds" (`ExtraSetting`, ids from AirReps Studio); writing them needs a CLI test per model first |
| Rename device | P2 | sonabud (`0x0A01` NVKEY `0xF203`) |
| ~~Web app (Web Bluetooth)~~ | **dropped** | see platform decision, scaffold lives in `web/` |
| ~~Firmware update (OTA)~~ | **out of scope** | – |

---

## Language: English first (fixed rule, 2026-12-05)

FlyEQ is built English first. Commit messages, tags, release notes, docs (`docs/`, `shared/*.md`, README, CONTRIBUTING, this file), code comments, values written into reports/exports, the tools' output and the apps' source strings are English. German exists only as a localization (Android `values-de/`, Apple `Localizable.xcstrings`). The chat with the maintainer may be German; the repo is not. The Apple app switched to English `sourceLanguage` on 2026-12-06; report values, log lines, diagnostics file names (`FlyEQ-Diagnostics-…`) and the Android README followed; `tools/` and this file on 2026-12-07.

## Native from the start (hard rule, 2026-12-29)

New UI is built with the platform's own controls and animations in its first version, not converted later. Before writing a view, look for the system control and the system transition first.

- **Text that changes in place** (status, mode, name, value, button title) gets the system's replace animation right away: `.contentTransition(.numericText())` with an `.animation(.smooth, value:)`; a changed symbol gets `.contentTransition(.symbolEffect(.replace))`; views that swap get `.transition(.blurReplace)`. No hard swap, no plain cross-fade of two different words on top of each other. Long explanatory sentences may fade.
- **iPhone list rows:** `.animation(_:value:)` inside a row is dropped by iOS unless the row has a background of its own, so such text switches hard in the Standard look and animates in Aura. Rows whose content changes get `.liveRow()` (`AuraPage.swift`); test in both looks.
- **Rows and cards that come, go or grow** are animated on the whole page, not inside the card: an inner `.animation` reaches only the card, and what stands below jumps. Overview, equalizer, Mac menu and settings animate on `AppModel.pageLayout` (`PageLayout.swift`); add new conditions there. Never `.transaction { $0.animation = nil }` on a text, it drops the move of its position too; a view with a spring of its own gets `.geometryGroup()`.
- **Controls:** `Stepper`, `Slider`, segmented `Picker`, `Menu`, `Toggle`, dialogs and popovers of the system instead of drawn look-alikes. A custom control needs a reason (nothing native does it, or it protects the user, like the two-tap flash button), and the reason goes into its comment.
- **The same function works the same way on iPhone and Mac** (e.g. new EQs behind "+").
- **Endless effects** (`symbolEffect` pulse/breathe, `TimelineView`) stop while nobody can see them (`isOnScreen`).
- Android follows the same rule with Material 3 Expressive. Buttons, icon buttons and switches come from `ui/Buttons.kt` (Material's own with the pressed shapes; Material only morphs when they are passed in), one-of-few choices from `ConnectedChoice` (no segmented buttons), buttons side by side from `ActionGroup` or `IconGroup` (the pressed one gets wider and its neighbours give way, everywhere since 2026-12-29; never a plain `Row` of equally wide buttons), one-line labels in them from `ButtonLabel`, menus from `ExpressiveMenu`, row groups from `Section`/`SegmentedColumn` (every row its own surface, no dividers). Never `DropdownMenu`, `CircularProgressIndicator` or a bare Material button in a screen.
- Check this before calling a new screen done.

## Hard rules (safety, never break)

RACE allows direct read and write access to flash and RAM. A wrong command can brick the buds.

1. Do **not** implement or send OTA, flash-write, flash-erase or RAM-write commands.
2. **No NVKEY writes**, unless a capture from Flycc or the Airoha SDK clearly shows the command to be an EQ or settings command.
3. Test every new write command with the **CLI** (`tools/race_cli.py`) on the real buds first, and only then move it into the app (`RaceKit`).
4. For EQ and settings, always **read and back up** the current state first, then write, then read back and compare.
5. Don't "try out" unknown command IDs (no fuzzing on the real buds).
6. Ask the user before every new write command.
7. Everything outgoing passes an **allowlist** (CLI: `check_outgoing` in `tools/race_cli.py`, equivalently in `RaceKit`). A write command only goes in after the user approves it, and is recorded in `docs/protocol.md` under "Approved write commands".

---

## Protocol knowledge (as of 2026-12-03, details in `docs/protocol.md`)

- RACE service `5052494D-2DAB-0341-6972-6F6861424C45`
  - TX `43484152-2dab-3241-6972-6f6861424c45` (write / write-without-response)
  - RX `…-3141-…` (notify)
  - `…-3041-…` (notify + read, purpose unknown)
- **Connecting:** The buds are usually already connected for audio and then don't advertise. Find them with `retrieveConnectedPeripherals(withServices: [RACE service])`, not by scanning. The BLE name is `cc ultimate`.
- **Framing** (verified): `| 0x05 | Type | Length u16 LE | ID u16 LE | Payload |`, Length = 2 + payload. Status pushes arrive as `0x5B`, not `0x5D`.
- Almost every function runs over the Flycc channel **`0x2100`**: `09` info, `0A` read settings, `0D` status push (battery, ANC), `0F <id> 00 00 <value>` set a setting.
- No authentication needed (Flycc's `0E` challenge can be skipped).
- Flycc doesn't use the sonabud IDs `0x0CD6`/`0x0E06` on these buds.

---

## Phases

### Phase 0 – Capture ✅ (done 2026-12-03)
- PacketLogger capture of Flycc/iOS: `captures/mitschnitt.pklg`, notes in `captures/NOTES.md`
- Parser `tools/parse_pklg.py` (iOS format, ATT over dynamic L2CAP channels)
- Further targeted captures only when needed (e.g. touch assignment)

### Phase 1 – SDK analysis for the custom EQ
- Decompile the AirReps156X APK (`com.airoha.utapp.sdk`) with **jadx** (the user provides the APK)
- Look for PEQ/EQ classes: command IDs, payload format (bands, frequency, gain, Q, filter type, sample-rate variants), coefficient calculation
- Also read PairFree (Airoha route, custom EQ curve) and sonabud as references
- Document the result in `docs/protocol.md`

### Phase 2 – CLI test tool (`tools/race_cli.py`)
Python + `bleak` (CoreBluetooth), runs in the normal terminal (needs the Bluetooth permission there). Replaces the former web app as the test environment.
- ✅ `scan`, `listen` (log to `captures/live-*.jsonl`), battery, read settings
- ✅ `set-noise` (first write command: back up → set → read back → restore), verified on the buds
- ✅ `set-eq` (EQ preset), verified on the buds. The preset sits in the settings array at index 10 as `0x50 + n`
- ✅ `peq-read` (read only): query and back up the PEQ NVKEYs, groundwork for the custom EQ
- ✅ `tools/airoha_peq.py`: port of the Airoha PEQ library (from PairFree), bit-exact against 30 test vectors (`shared/fixtures/airoha-peq-vectors.json`), plus the `0x0E03` payload
- `peq-realtime` (custom EQ live, `0x0E03`) is built, approved and **verified on the buds** (2026-12-03: audible, both sides, frequency and sign checked with test tones). The command **replaces** the preset curve
- ✅ `peq-save --slot n` (custom EQ permanently on slots 1–4 like Flycc "Save", NVKEY writes `0xEF00+n`, `0xEF10+n`, `0xE42C+n`, group list `0xE402`, selection `0x0900`), approved and verified on the buds 2026-12-05. `0xE430` stays blocked

**Critical test:** If a custom EQ written over GATT sounds audibly different, the core feature is feasible. Do this test before larger UI work.

### Phase 3 – App for iOS + macOS
**As of 2026-12-03:** `RaceKit` is in place (Swift 6, iOS 17+/macOS 14+, builds for both). Contents:
- `Frame.swift`: framing and stream reassembly
- `Flycc.swift`: types, decoder, commands
- `OutgoingGuard.swift`: allowlist, mirror of the CLI allowlist
- `CoreBluetoothLink.swift`: connection via retrieveConnected, scan as fallback, auto-reconnect, guard on write
- `BudsSession.swift`: `@Observable`, set with read-back, keep-alive
- 21 tests against `shared/fixtures/` and a mock-buds simulation (`swift test` in `RaceKit/`)
- `racekit-demo` (macOS CLI) for testing on the device: `swift run racekit-demo status|listen|noise|eq`. Verified on the buds (status, noise transparency)
- SwiftUI app `FlyEQ/` is in place (XcodeGen, **iOS 18+/macOS 26+**, Liquid Glass from iOS 26: every iOS 26 API goes through `FlyEQ/Sources/Views/Compat.swift`, which falls back to materials and bordered buttons on iOS 18 (since 2026-12-07); RaceKit stays 17/14). Mac: menu bar (NSStatusItem + its own borderless panel with a glass bubble and arrow; the bubble grows into the editor through SwiftUI, the window itself never animates. Debug launch arguments `-showPopover -showEditor -slowAnimations -demoChip <name>`), iPhone: list with glass controls. Debug builds have a demo mode (launch argument `-demo`, simulated buds, no Bluetooth). Onto the iPhone: `xcodebuild … DEVELOPMENT_TEAM=<team> -allowProvisioningUpdates`, keep the team ID out of the repo

- **Swift package `RaceKit`** (iOS + macOS): framing, encoder/decoder, command types, allowlist, `Transport` protocol (CoreBluetooth implementation + mock for tests)
- **SwiftUI multiplatform app**:
  - iOS: home with battery (L/R/case), noise control switch, EQ screen
  - macOS: menu bar app (`MenuBarExtra`) with the same features, optionally a window for the EQ editor
- CoreBluetooth: get the device via `retrieveConnectedPeripherals`, scan only as a fallback. Reconnect automatically. The control channel is exclusive (not at the same time as Flycc). Read the settings now and then to keep the buds active
- Info.plist: `NSBluetoothAlwaysUsageDescription`. macOS: app sandbox with the Bluetooth entitlement
- Unit tests against real bytes from `shared/fixtures/`. The Python CLI and Swift share the same **test vectors** (JSON: command + parameters → expected bytes, real responses → expected values)

### Phase 4 – Custom EQ
- **As of 2026-12-03:** Built into the app. Simple mode (default): 10 fixed bands 32 Hz–16 kHz, Q 1.4, ±12 dB in 1 dB steps, vertical sliders. Custom EQs build on a factory tuning (base selectable, default SL EQ): the app reads the factory curves (NVKEY `0xE410 + preset`, read only) and fits factory curve + user curve into 10 bands for `0x0E03` (`PEQFit` in RaceKit). "Advanced" switch: free bands (frequency, gain ±12, Q) with draggable points. Custom EQs live in UserDefaults (`customEQs.v2`); live sending goes through `0x0E03` (RAM). A live EQ remembers the bud selection it played over (`activeOverSelection`); if another device changed the selection meanwhile, the app does not resend it on reconnect or audio start (since 2026-12-08). **Since 2026-12-05 also permanently on the buds:** "Write to earbuds" saves an EQ to slots 1–4 (its own slot, otherwise a free one, otherwise the user picks which one to replace) and activates it (`PEQSlots`, `BudsSession.readSlots/saveSlot/resetSlot/selectSlot`, details `docs/protocol.md` → "Save" in Flycc). What's saved is the fitted curve with master gain for level matching. The buds store no name, only the curve. Flycc Android only has an Airoha developer view (10 rows freq/gain/Q), no model for the simple view
- Graphical EQ with draggable points (style: Apple-like, Material-style curve)
- Save your own presets locally, optional import of AutoEQ parametric data
- Before writing: clamp values to the chip's supported maximum (band count, gain range)

### Phase 5 – Sharing presets (QR code + file)
**As of 2026-12-04:** Format and codec done (`SharedPreset` in RaceKit, spec `shared/preset-format.md`, tests for round trip and tampered input). Share panel (`FlyEQ/Sources/Sharing/`): moving gradient (MeshGradient, 8 themes), name/author, card as PNG (1080 × 1800), `.flyeq` file, link; QR code with error correction H and the FlyEQ mark in the middle (decoding of the exported image checked). Import via `flyeq://` link (Camera app) and `.flyeq` file with preview and confirmation. iOS: import menu (Files, QR scan with VisionKit, image from Photos). Mac: "Import Preset …" in the menu (webcam scan as a glass page, file or image with a QR via Vision) and drop onto the menu bar icon or the open menu.

Goal: users export their custom EQ presets and load other people's presets, e.g. from Reddit posts.

**Format**
- A preset describes **EQ parameters** only: name, author (optional), target chip (`AB1571`), format version, preamp, bands (type, frequency, gain, Q).
- **Never raw RACE bytes in a preset.** The app always builds the commands itself from the parameters. That way a shared file can't send dangerous commands (flash, OTA) to the buds.
- File: JSON with its own `.flyeq` extension, registered as its own UTType so it opens straight in the app from Files, AirDrop or messengers (iOS and macOS).
- QR code / link: compact binary encoding (version byte + packed bands) → Base64URL → `flyeq://preset?d=…` (optionally also as a Universal Link). Keep the data small enough that the QR code stays easy to scan.

**Import (validation is mandatory)**
- Check the format version and target chip, warn on mismatch.
- Clamp every value to the ranges the chip allows (band count, frequency, gain, Q), reject invalid presets.
- Show a preview of the curve before applying, write only after confirmation.

**UI**
- Share through the share sheet: file, QR image, link.
- iOS: QR scan with VisionKit (`DataScannerViewController`) and import from the photo library (Reddit screenshot). macOS: open file, drag & drop, detect a QR in an image (Vision).
- Tests: round trip (export → import gives the same preset), broken and tampered input.

---

## Repo structure

```
captures/         # .pklg captures, NOTES.md, live-*.jsonl logs, settings backups
docs/protocol.md  # verified commands, payloads, approved writes, open questions
shared/fixtures/  # shared test vectors (Python CLI, RaceKit/Swift, web prototype)
shared/preset-format.md  # spec for .flyeq / QR encoding
tools/            # Python: parse_pklg.py, race_cli.py (+ tests, .venv, requirements.txt)
RaceKit/          # Swift package (iOS + macOS)
FlyEQ/            # SwiftUI multiplatform app (iOS + macOS)
android/          # Android app (Kotlin/Compose): race/ = protocol (mirror of RaceKit), app/ = UI
web/              # dropped: Web Bluetooth prototype, reference only
```

## Publishing
- **Open source on GitHub**, license **GPL-3.0** (decided 2026-12-03, `LICENSE`). Reason: the PEQ coefficients come from the PairFree port (GPL-3.0), see `tools/airoha_peq.py`. Credits in the README. No regular App Store (GPL conflict), only sideloading and AltStore
- **iOS:** finished IPA in the GitHub Releases for sideloading through AltStore Classic / SideStore (free, re-signing every 7 days, max. 3 apps with a free Apple ID). Optionally an AltStore source JSON in the repo so updates show up directly in AltStore
- **macOS:** `.app` as ZIP/DMG in the GitHub Releases. Without a developer account unsigned or ad-hoc signed: Gatekeeper blocks the first launch, users open it through System Settings → Privacy & Security → "Open Anyway". Explain this in the README. Optionally a Homebrew cask
- **Later, if the community grows:** Apple Developer Program (99 €/year) → sign macOS with a Developer ID + notarize (no Gatekeeper problem), iOS via AltStore PAL (notarized, no 7-day limit)
- **Credits in release notes (2026-12-19):** when a release adds something taken from or inspired by another project or app (code, protocol findings, decoding, a feature idea, limits read from a vendor app), its notes end with a short "Credits" line naming the source with a link, like the README's Credits. Studio did the same for features inspired by FlyEQ (v1.14.0). Findings from our own captures and the Airoha SDK need no line.
- **Headphones shape (2026-12-28):** `FlyEQ/Assets.xcassets/HeadphonesShape` is the maintainer's flat one-colour silhouette for over-ear models, tinted by `HeadsetColor` (RaceKit: setting 27; a wrong factory value can be corrected on a Max V3 TB in Settings › Experimental Settings, USB-C colours only; can also be picked per profile in the profile menu; Android too since 2026-12-29) and shown next to the battery. Apple's rendered product pictures stay out.
- **Naming:** no "AirPods", no Apple logo or SF Pro font, no Apple product photos in the README, app or screenshots. Describe it neutrally as a "controller for Airoha earbuds (AB157x)"

## References
- ERNW race-toolkit: github.com/auracast-research/race-toolkit
- ERNW whitepaper 74 "Bluetooth Headphone Jacking: Airoha RACE Vulnerabilities"
- sonabud (Android, Airoha/Flycc, verified on AB1571AM): github.com/cherifad/sonabud, especially `PROTOCOL.md` section 11
- PairFree (Android, Airoha route with custom EQ): github.com/Omega-Destroyer/PairFree
- BudsBar (RACE over BLE, Electron/Swift tests): github.com/MonuChaudhary14/BudsBar
- AirReps156X (Android, Airoha SDK, PEQ): package `com.airoha.utapp.sdk`
- Chromium Web Bluetooth on the Mac: `device/bluetooth/bluetooth_classic_device_mac.mm`, `content/browser/bluetooth/bluetooth_device_chooser_controller.cc` (crbug.com/41322850)

## Open questions
- Custom EQ: does the PEQ format in the Airoha SDK differ on AB157x from older platforms? Look for platform-dependent branches (157x / 1571) in the decompiled SDK.
- How many EQ bands does the chip support, parametric or fixed?
- Other chips: AB157x tested; other chips with the Flycc settings layout experimental (write with read-back), otherwise read-only mode. The diagnostics export (read only) collects data for unlocking them. Guided function test (`FlyEQ/Sources/FunctionTest/`, offered in setup and in settings; Android `FunctionTest.kt` + `ui/FunctionTestScreen.kt` in Settings › About since 2026-12-11, same steps and report): every step started by the user, only already approved commands, back up state → set → read back → restore at the end; on read-only chips only observe. Result + answers (yes/no/don't know) go into the diagnostics export, nothing is sent automatically. The SDK's flash write paths (AB155x/1562) only after a matching export. Which preset name table Flycc uses when is open (see `docs/protocol.md` → "Chip tiers, diagnostics export and SDK commands of other chips").
- Meaning of the extra byte in the response to `0F 0A` (set EQ)?
- What is the third characteristic `…-3041-…` for?
- Touch assignment and ANC left/right calibration: Flycc hides both on AB1571AM, so no capture is possible and they are probably unsupported. Only tackle them if someone with other buds sees the options in Flycc Android and sends an HCI snoop log. Press sensitivity and speed are done (2026-12-05).
- Huilian earbuds (StarFun app, own `C0` protocol, no RACE): detected and marked "not supported yet", Android and, since 2026-12-17, the Mac (IOBluetooth SPP, unknown earbuds report) offer a read test (only `C0 03/05/09/59`). Control only after tests on real Huilian buds. The iOS/Mac path probably runs over GATT (`FFF0`/`fff00000-…`), see `docs/protocol.md` → "Huilian earbuds" and "Chip landscape of the clones".
- HR builds (Airoha 1562/1563, BullSuper app, AT text commands): with a matching chip name + SPP, Android and, since 2026-12-17, the Mac (Settings › About These Earbuds) offer the `AT+CB` check (approved 2026-12-05, read only), untested on real HR buds. Control only after reports. Model selection from the AirReps table (`shared/fixtures/clone-models.json`, `CloneModels`) is in the diagnostics export and function test (iOS, Mac, Android) and ends up as `model` in the report; it never unlocks write commands. Open: align the function test steps with the expected features. See `docs/protocol.md` → "HR builds".
