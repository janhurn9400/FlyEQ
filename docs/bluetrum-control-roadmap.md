# Bluetrum (Pro 3 SE / XiaoBai) — verification & control roadmap

Status: the four **reads** (`EQ?#`, `ANC?`, `DR?#`, `aec?`) are implemented and shipped in
0.9.19 (one auto-identifying serial-port test on macOS) and are now **verified on real
hardware** (2026-12-21, issue #13 capture: a Bluetrum pair that showed up as "AirPods Pro"
alongside the BES2600 returned CRC-valid `EQ1*` / `ANC*` / `DR0*` / `aec` frames, buried in a
debug-log flood — the parsers now scan past it). The **ANC write** (2a) is approved (2026-12-21),
built as a guided macOS test (`BluetrumAncTest` in `ClassicReadSection`, `Bluetrum.ancFrame`,
`ClassicSPP.bluetrumSetAnc`, allowlisted in `Bluetrum.Guard`) and **confirmed by ear on a real Pro 3 SE** (2026-12-29,
0.9.24: ANC and transparency switch). The **EQ** math (2b) is **ported and tested**
(`tools/bluetrum_peq.py`, RaceKit `Bluetrum.buildEQFrame`, android `BluetrumPeq`; byte-for-byte
vs Studio in `shared/fixtures/bluetrum-eq-vectors.json`) — and since 2026-12-29 **three
fixed frames** (more bass, less bass, neutral) are approved for a guided Mac test (`Bluetrum.EQTest`,
`BluetrumEQTest`) and **work on a real Pro 3 SE** (audible, ACK 0); any other EQ stays blocked. The **aec** write stays reference only. Each write still
needs approval before it goes anywhere near `Bluetrum.Guard` (CLAUDE.md hard rules 3/6/7).

Transport: classic SPP (`0x1101`, RFCOMM), 256-byte MTU chunks with ~25 ms gaps. Mac + Android
only — the iPhone cannot reach these (no SPP, no GATT control channel).

---

## Stage 1 — verify the reads (as soon as a real report arrives)

Issue #14 (Markus) runs the macOS read test on 0.9.19 and sends the report. The probe bytes
land raw (hex) in `unknownDevices.devices[].probe`, method `bluetrum-read`. Check each:

- **`EQ?#`** reply `45 51 (30|31) 2A <06> <00> <maxBands> .. .. <flags> <crcLo> <crcHi>`
  → `Bluetrum.parseEqCaps` must return non-nil (CRC-16/CCITT-FALSE valid, size field == 6).
  - 3rd byte `30` = EQ0* (fixed-point scale 2^23); `31` = EQ1* (scale 2^27). This decides the EQ-write scale.
  - byte 6 = max PEQ bands (0 → 10). flags bit0 = ANC-EQ supported.
- **`ANC?`** → `41 4E 43 2A` ("ANC*") = noise-control subsystem present (no mode read-back).
- **`DR?#`** → `44 52 .. 2A …` → DRC band count.
- **`aec?`** → 11 bytes `61 65 63 …` → mic analog/digital/post gains, noise, echo, far-offset.

Then drop the real hex into `shared/fixtures/bluetrum-reads.json` as a hardware vector and run
`swift test` (RaceKit) + `./gradlew :race:test` (Android).
- Parsers match → **our first verified non-Airoha protocol.** Proceed to Stage 2.
- Mismatch → adjust the parsers to the real bytes first. A plain "no answer" means the SPP
  channel/handshake assumption is wrong, not that control is impossible.

---

## Stage 2 — control (gated; do ANC first, EQ second)

Preamble for every write: the four reads (the handshake) must have run in the same session;
Studio's client calls `assertVerified()` otherwise. No separate unlock.
**Never send the FOT/OTA magic `CC AA 55 EE 12 19 E4`** — it latches the firmware into OTA
mode and swallows every later frame (reply `90 <seq> 40`) until the SPP link reconnects.

### 2a. ANC / noise control — 16 bytes, no DSP math — ✅ built 2026-12-21, works on a real Pro 3 SE (2026-12-29, by ear)

```
41 4E 43 00 0B <ch> <ctl> 00 <adj0> <adj1> 00 00 00 00 <crcLo> <crcHi>
```
- `ch`: 1 = L, 2 = R, 3 = both (default 3)
- `ctl`: `00` off, `01` ANC, `21` transparency — **no adaptive mode on Bluetrum**; bit1 (save) forced 0
- `adj0`/`adj1`: FF / FB digital-gain trims, signed int8, 0.2 dB steps, clamp ±30 (±6 dB)
- CRC-16/CCITT-FALSE over bytes 0..13, little-endian
- ACK `59 00 <err> <chk>` ('Y'), `chk = (-(0x59+err)) & 0xFF`; err 0 = OK (1 = CRC, 2 = bad channel)

The first 2026-12-29 report showed no ACK because the parser only looked at offset 0 while the earbuds stream log
lines; it scans now, and the second report has ACK 0 for ANC and transparency.

### 2b. EQ / live PEQ — the prize, needs the biquad math

```
45 51 30 23 <sizeLo sizeHi> <band_num> <N> 00 00 00 00 00 00 <total_gain u32> [N × (b0 b2 -a1 b1 -a2 : int32 LE)] <crcLo crcHi>
```
- header is always `EQ0#` (`45 51 30 23`) even on EQ1* firmware
- `size` (u16 LE) = 14 + N*20; total frame = size + 6; N ≤ min(12, maxBands)
- `total_gain` (u32 LE, Q23: `0x00800000` = 0 dB) = pre-gain; auto value = −min(12, max positive band gain);
  `round(10^(gainDb/20) * 2^23)` clamped to `[1, 0x07FFFFFF]`
- each band = RBJ biquad, **scale 2^27 if EQ1*, else 2^23**, sample rate 44100, rounded/clamped to ±0x7FFFFFFF;
  disabled band or |gain| < 0.01 → pass-through `[scale, 0, 0, 0, 0]`
- CRC-16/CCITT-FALSE, little-endian; sent in 256-byte chunks
- ACK `41 <band_num> <err> <chk>` ('A'), `chk = (-(0x41+band_num+err)) & 0xFF`; err 0 = OK (1 = CRC)
- RAM-only according to Studio (resets on reboot; TWS-synced on EQ1*), no flash/persist opcode there. On a real
  Pro 3 SE the EQ still played after ten seconds in the closed case (2026-12-29). Open before a free EQ: does it go
  away after a longer time in the case, and does the flat "neutral" frame sound like the original?
- **Math ported (2026-12-21):** the biquad is Studio's `peq.ts` `designBiquad()`
  (RBJ "Audio EQ Cookbook"), the frame is `bluetrum.ts` `buildBluetrumEqFrame`. Ported to
  `tools/bluetrum_peq.py`, RaceKit `Bluetrum.buildEQFrame` and android `BluetrumPeq`, each checked
  **byte-for-byte** against `shared/fixtures/bluetrum-eq-vectors.json` (generated from Studio's own
  code via Node; `Math.round` = `floor(x+0.5)`, replicated in all three ports). The real `EQ1*`
  (Q27, 12 bands) caps came from the #13 hardware read. `Bluetrum.Guard` lets
  through only the three test frames (2026-12-29); a free EQ needs that test's result and another approval. Our Airoha PEQ port
  (`tools/airoha_peq.py`) does **not** apply (different chip/format).

### 2c. AEC / call mic — 10 bytes, no CRC (low priority)

```
61 65 63 <anlGain 0-31> <digGain 0-63> <postGain 0-15> <noiseLo> <noiseHi> <echo 0-31> <farOffset 0-255>
```
Reply: the 6 bytes `61 65 63 20 6F 6B` ("aec ok").

---

## Hard-rule gates (apply to every write above)

1. Implement behind `Bluetrum.Guard` (extend the allowlist) **and** a CLI command in `tools/race_cli.py`.
2. Back up current state (read) → send → read back → compare.
3. CLI-test on a **real Pro 3 SE first**, never straight into the app.
4. Maintainer approval per command; record it under `docs/protocol.md` → "Approved write commands".
5. Only then port to RaceKit, `android/race`, and the app UI.

## Open constraint — who can test

Writes can only be tested on real Pro 3 SE hardware, over SPP, from a **Mac or Android**. The
maintainer has no such buds, so Stage 2 needs either:
- (a) Markus running `race_cli.py` on his Mac — which first needs a **read-only** Bluetrum
  command added to the CLI (`race_cli.py` has no Bluetrum path yet), or
- (b) acquiring a Pro 3 SE pair.

Credit: AirReps Studio (github.com/airpodsreplicas/airreps-studio), Bluetrum support.
