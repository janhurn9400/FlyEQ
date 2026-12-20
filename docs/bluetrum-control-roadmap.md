# Bluetrum (Pro 3 SE / XiaoBai) — verification & control roadmap

Status: the four **reads** (`EQ?#`, `ANC?`, `DR?#`, `aec?`) are implemented and shipped in
0.9.19 (one auto-identifying serial-port test on macOS), but **not yet verified on real
hardware**. The **ANC write** (2a) is now approved (2026-12-21) and built as a guided macOS
test (`BluetrumAncTest` in `ClassicReadSection`, `Bluetrum.ancFrame`, `ClassicSPP.bluetrumSetAnc`,
allowlisted in `Bluetrum.Guard`) — but **not yet run on real hardware**; the guided test *is*
the on-hardware test (no Bluetrum buds here), the same way the Max V3 TB function test was.
The **EQ** and **aec** writes below are still *reference only*, ported from AirReps Studio
(`src/lib/bluetrum.ts`, MIT), **not implemented and not in the allowlist**; each still needs
approval before it goes anywhere near `Bluetrum.Guard` (CLAUDE.md hard rules 3/6/7).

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

### 2a. ANC / noise control — 16 bytes, no DSP math — ✅ built 2026-12-21 (guided macOS test, awaiting hardware)

```
41 4E 43 00 0B <ch> <ctl> 00 <adj0> <adj1> 00 00 00 00 <crcLo> <crcHi>
```
- `ch`: 1 = L, 2 = R, 3 = both (default 3)
- `ctl`: `00` off, `01` ANC, `21` transparency — **no adaptive mode on Bluetrum**; bit1 (save) forced 0
- `adj0`/`adj1`: FF / FB digital-gain trims, signed int8, 0.2 dB steps, clamp ±30 (±6 dB)
- CRC-16/CCITT-FALSE over bytes 0..13, little-endian
- ACK `59 00 <err> <chk>` ('Y'), `chk = (-(0x59+err)) & 0xFF`; err 0 = OK (1 = CRC, 2 = bad channel)

This is the easiest first write to CLI-test (off / ANC / transparency), no coefficients involved.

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
- RAM-only (resets on reboot; TWS-synced on EQ1*). No flash/persist opcode in Studio.
- **Blocker:** the biquad coefficients come from Studio's `./peq` `designBiquad()` (filter type,
  frequency, Q, gain → b0,b1,b2,a1,a2). That module was not fetched yet. It is standard RBJ
  "Audio EQ Cookbook" math — fetch `src/lib/peq.ts` (or port the cookbook) when building 2b.
  Our Airoha PEQ port (`tools/airoha_peq.py`) does **not** apply (different chip/format).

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
