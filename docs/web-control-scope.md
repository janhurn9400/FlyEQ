# Web control (browser) — technical scope

Status: **scoping only**, nothing built yet. This document decides *what* a browser port of
FlyEQ's earbud control would contain, how it stays safe, and where it reuses what we already
have. It is the groundwork for a later prototype, not a commitment to ship.

## Why this is now on the table

The 2026-12-03 platform decision concluded "web is impossible" and dropped the Web Bluetooth
prototype (`web/`). That conclusion was too broad. It was about **Web Bluetooth GATT on macOS
to already-paired buds**, which genuinely stalls (Chromium issue, confirmed independently). It
missed the path that actually works: **Web Serial** (Chrome 117+, ~2023) can open a Classic
Bluetooth RFCOMM/SPP service by its service-class UUID.

AirReps Studio proves it in production for Airoha buds, using three browser-side transports with
a fallback order (verified by reading its source, MIT, branch `main`):

1. **Web Serial RFCOMM** — primary on desktop. `serial.requestPort({ allowedBluetoothServiceClassIds: [SPP_UUID] })`, custom UUID `00000000-0000-0000-0099-aabbccddeeff`, 115200 baud, RACE frames on top.
2. **Web Bluetooth GATT** — Beta fallback. Connects to the RACE service `5052494d-2dab-0341-6972-6f6861424c45`, TX `43484152-2dab-3241-…`, RX `43484152-2dab-3141-…`, `startNotifications`, chunked writes (240 → 20 bytes).
3. **Native macOS bridge** — optional, only for edge cases (older AB1562AE whose RFCOMM channel 1 collides with macOS `Headset_HS`, and the Chrome GATT connect stall). Not needed for the common case.

Browsers: Chrome / Edge / Brave on desktop (Win/Mac/Linux) and Chrome / Edge on Android.
Safari and Firefox support neither Web Serial nor Web Bluetooth. iOS: only Bluefy (experimental).

**The key fact for us:** the SPP service-class UUID Studio uses over Web Serial is the *same*
UUID FlyEQ already uses for its Android RFCOMM transport
(`00000000-0000-0000-0099-AABBCCDDEEFF`, see CLAUDE.md and `RaceKit`). So the
"RACE-over-SPP" path is already proven inside FlyEQ — a web port reuses our existing protocol,
it does not invent one.

## What the port is, and is not

**Is:** a TypeScript port of the transport-agnostic *core* of RaceKit (framing, decode,
commands, the allowlist, the PEQ math), plus two browser transports (Web Serial, Web Bluetooth),
driving a small control UI. Tested against the **same `shared/fixtures/`** JSON the Swift and
Kotlin mirrors use, so parity and safety are provable, not hoped for.

**Is not:** a second product. The native apps stay the headline (no bridge needed, iPhone
support, the full feature set). The web port is a convenience surface and a funnel into the apps,
and the honest differentiator vs Studio stays the *native* experience + our features
(custom EQ, Personal Tuning, Find My Sound, sharing, gallery), not "we also have web".

## Architecture: mirror the existing cores

RaceKit (Swift) and `android/race` (Kotlin) are already two mirrors of the same protocol, both
tested against `shared/fixtures/`. The web port becomes the **third mirror**, same structure,
same fixtures:

```
web/                          # revive the dropped folder with a clean Vite + TS build
  src/race/                   # the third protocol mirror (transport-agnostic)
    frame.ts                  # ← RaceKit Frame.swift        framing + stream reassembly
    flycc.ts                  # ← RaceKit Flycc.swift        0x2100 09/0A/0D/0F decode, battery, ANC, EQ preset
    guard.ts                  # ← RaceKit OutgoingGuard.swift  THE allowlist (hard gate)
    peq.ts                    # ← AirohaPEQ.swift + PEQFit    coefficient math (already has golden vectors)
    commands.ts               # ← command builders (noise, eq preset, 0x0E03 live)
    session.ts                # ← BudsSession.swift           set-with-read-back, keep-alive
    sharedPreset.ts           # ← SharedPreset.swift          .flyeq / flyeq:// codec (for the playground export)
  src/transport/
    byteTransport.ts          # interface: write(bytes), onData(cb), onDisconnect(cb), kind
    webSerial.ts              # Chrome 117+ RFCOMM, primary
    webBluetooth.ts           # BLE GATT to the RACE service, fallback
    demo.ts                   # simulated buds (also powers the offline EQ playground)
  src/ui/                     # the control panel + browser gating
  test/                       # runs the SAME shared/fixtures/*.json
```

### Which fixtures gate the port (already exist)

- `flycc-ios-2026-12-03.json`, `status-pushes.json` → framing + decode parity (battery, ANC).
- `airoha-peq-vectors.json`, `custom-slots-ab1571.json`, `stock-presets-ab1571.json` → PEQ math + fit parity.
- `shared-presets.json`, `preset-origin.json`, `eq-import.json` → the `.flyeq`/QR codec for the playground.
- The allowlist (`guard.ts`) must reproduce `OutgoingGuard`/`check_outgoing` exactly; add a tiny shared "approved vs rejected frame" fixture if one is missing, so all three mirrors test the same gate.

## Safety — the allowlist is the whole point

The web is more exposed than the apps (anyone can open devtools), so the hard rules matter *more*,
not less. The port keeps every CLAUDE.md rule:

- **`guard.ts` is a hard gate on every outgoing frame**, a byte-exact mirror of `OutgoingGuard`:
  only approved setting IDs + values, only the approved command IDs (`peqRealtime`, transparency
  level, the allowed reads), everything else rejected. No OTA, no flash, no RAM write, no NVKEY
  write beyond the approved EQ-slot writes.
- **No raw RACE bytes ever come from a shared preset** — `sharedPreset.ts` validates + clamps
  and the app rebuilds commands itself, same as today.
- **No new write command** enters the web port that is not already approved and in
  `docs/protocol.md` → "Approved write commands". The web port adds *transports*, not commands.
- **Read-only first:** the MVP connects and reads before it writes anything, so the transport is
  proven harmless before a single setting is sent.

## Scope tiers

**Milestone 0 — connect proof (do this before anything else).**
Web Serial connect to a real AB1571AM over the SPP UUID, read the status push (battery, ANC).
If and only if that works on our hardware is the rest worth building. (See open questions — Studio
targets "TigerBuilder" units; AB1571AM specifically is unverified by us.) Add the Web Bluetooth
GATT fallback and confirm it too.

**MVP — parity with the app's control basics.**
Battery (L/R/case), noise control (off/ANC/transparency/adaptive, ANC filter, conversation
awareness), EQ preset select, live custom EQ over `0x0E03`. All through `guard.ts`.

**Phase 2.**
Write custom EQ to slots 1–4 (`PEQSlots`), transparency level, read-only settings surface
("More from the Earbuds"). Each still only approved commands.

**Playground (works in every browser, no buds).**
The draggable EQ editor + base tuning, exports `.flyeq` / QR / `flyeq://`. This is the Safari /
Firefox / iPhone fallback — nothing is "greyed out", you just design and export into the app.

**Out of scope.**
OTA/firmware, anything not in the allowlist, the macOS bridge (defer), and the heavy app-side
logic (Hearing test, Find My Sound) — those stay in the native apps; the playground covers the
"make an EQ in a browser" need.

## Browser / OS gating (matches the user's idea exactly)

Feature-detect `navigator.serial` and `navigator.bluetooth`:

- Chrome / Edge / Brave desktop, Chrome / Edge Android → **Connect** enabled.
- Brave → Web Bluetooth needs its flag; Web Serial works as-is.
- Safari / Firefox / iPhone → **Connect disabled** with a clear line ("Earbud control needs
  Chrome, Edge or Brave on desktop or Android — on iPhone use the app"), plus the offline
  playground and app download. This is the "greyed-out button + needs Chrome" UX, done the same
  way Studio does (`checkWebSerialSupport` / `checkWebBluetoothSupport`).

## Effort (rough)

- `frame.ts` + `flycc.ts` + fixtures parity: small–medium (direct translation of tested code).
- `guard.ts` parity: small, but must be exact and fixture-covered.
- `peq.ts`: small (golden vectors already exist, math already ported once as reference).
- Two transports + stream reassembly + chunking: medium (the genuinely new code).
- Control UI + gating: medium.
- `session.ts` + keep-alive + read-back: small–medium.

The protocol core is mostly mechanical translation of already-tested Swift; the real new work is
the two browser transports and the UI.

## Open questions (need the Milestone 0 proof)

- Does **AB1571AM** expose the SPP service class to the OS so Web Serial sees it? Studio's Web
  Serial path is documented for "TigerBuilder" units; our main chip is unverified over Web Serial.
- Does Web Bluetooth GATT to the RACE service work on AB1571AM, or does it hit the same macOS
  stall as AB1562AE? (Likely fine on Android/Windows; macOS is the risk.)
- Do we want the optional native bridge at all, or declare macOS-edge-case buds "use the app"?
- Where exactly does the shared allowlist fixture live, and do we backfill it into the Swift/
  Kotlin suites at the same time (keep all three mirrors honest)?

## Follow-up for CLAUDE.md

The "web is impossible" note in CLAUDE.md (platform decision 2026-12-03) is now disproven for the
Web Serial RFCOMM path and should be corrected when we act on this, so the repo's own record is
accurate.
