# Max V3 TB: the "weird bass", analysed

Why loud 808s sound blurred on the Max V3 TB, how we found the cause, and what helps. As of 2026-12-27.

## Summary

- **Symptom:** in songs with heavy 808s the bass sounds odd and squashed, and the rest of the song dips with it. In our
  reference song a hiss that should stay even gets quieter under every 808.
- **Cause:** two things together. The factory EQ raises the deep bass far above full scale (+7 dB, the bass preset
  +12.8 dB). A compressor behind the EQ then limits everything hard at **-5 dB** and turns the music down with it.
- **What helps:** raising that limit from -5 to 0 dB (16 of 960 bytes in NVKEY `0xE106`, called `mid0` here) **plus** an
  EQ that keeps its bass below full scale ("headroom"). Each one alone helps only in part.
- **What does not help:** switching the compressor off (breaks the volume control), copying the Max V2's settings (same
  limit), or raising all limits far up (`flat`: loud EQs clip).
- **How sure is this?** The data and the listening results fit, but the listening was done by **one person on one pair**,
  knowing what was playing. Long-term effects on the drivers were not tested.

| Part | State in FlyEQ |
|---|---|
| Clean Bass: EQs play just quiet enough for the limit of the headphones | in 0.9.22 (iOS, Mac). Sounds clearly better to the maintainer together with the Bass Fix (2026-12-26) |
| Raw limiter data of both cups | in 0.9.22 (iOS, Mac), read only |
| Bass Fix: writing the raised limit and going back | in 0.9.22 (iOS, Mac), experimental. Written from the iPhone app on the maintainer's pair without problems (2026-12-26); no other pair yet |

## The device

Max V3 TB (over-ear), Airoha AB1562E, firmware H25 (`V310.6.25.13`). The stock firmware package and the maintainer's own
headphones hold byte-identical values in `0xE106`, `0xE010` and the EQ keys, so findings from the package apply to the
real pair.

The music path in the firmware:

```
codec -> 3d (empty) -> 27 (left/right) -> 25 (EQ) -> 24 (compressor, 0xE106) -> 20 (sample format)
```

`0xE106` is the only stage found there that changes the level depending on the signal. The EQ sits **before** it, so
every dB the EQ adds pushes the music further into the limit. What the analysis cannot see: code in the chip's mask ROM,
the ANC path, the converter and the amplifier.

## What is in `0xE106`

960 bytes. Levels are u32 little endian, 2^27 (`00 00 00 08`) = 0 dB, full scale. The layout comes from Airoha's
compander library, which is present as a readable ELF in the dump of another model (S705, Pro 2 V5.3 TB; its music key is
`0xE441`). The Max keeps its copy of that code in ROM, so the same layout is assumed; the round dB values support it.

| Offset | Meaning | Factory (H25) | `mid0` |
|---|---|---|---|
| `0x00` | block on/off, read when the sound path starts | `01` | `01` |
| `0x22` | stage 1: threshold | -1 dB | same |
| `0x26`, `0x2A` | stage 1: two more levels, role not decoded | -1 / -1 dB | same |
| `0x2E` | stage 1: output for a full-scale input | 0 dB | same |
| `0x44` | **stage 0: threshold** | -5 dB (`CF AC 7F 04`) | **0 dB** (`00 00 00 08`) |
| `0x48`, `0x4C` | stage 0: two more levels, role not decoded | -21.9 / -28 dB (`E9 8F A4 00`, `48 88 51 00`) | 0 / 0 dB |
| `0x50` | **stage 0: output for a full-scale input** | -5 dB (`CF AC 7F 04`) | **0 dB** |
| `0x5E`, `0x62` | stage 2: threshold and ceiling | +17 / +18 dB | same |
| `0x70` | probably a make-up gain that belongs to the volume table `0xE010` | 0 dB | same |
| `0x80`-`0x1AB` | crossover filters for 48 and 44.1 kHz, poles around 160 and 194 Hz | | same |

Threshold and output of stage 0 are equal: a hard limit, nothing louder than -5 dB gets through. How much it takes away
follows from how far the EQ lifts the bass. Calculated for bass that is at full scale in the song:

| EQ | Bass peak after the EQ | Taken away, factory | Taken away, `mid0` |
|---|---|---|---|
| Ultra Bass (factory) | +12.8 dB | 17.8 dB | 12.8 dB |
| Z EQ (factory) | +7.1 dB | 12.1 dB | 7.1 dB |
| Clean Punch | +2.8 dB | 7.8 dB | 2.8 dB |
| Clean Punch Final | -0.7 dB | 4.3 dB | 0 dB |

These are worst cases; quieter bass loses less. They are calculated, not measured at the headphones' output.

## The way there

### 1. Suspects ruled out early
- **A leak at the ear pads:** pressing them on gave no more bass.
- **The song:** it sounds right on Pro 2 V5.3 TB in-ears.

### 2. Off switch: breaks the volume
Byte 0 = `00` skips the whole block. Changed while music plays, nothing happens, because the value is only read when the
sound path starts. After a restart the headphones play at a small fixed level and the volume control does nothing: the
block also carries the volume. **Never write `00` there.**

### 3. The Max V2's settings: a wrong turn
The Max V2 is known for too much bass, so we took its values for "compressor off". Two files came from that: `v2off`
(12 bytes) and `v2full` (its complete key). Neither changed the sound for the better. Two mistakes were behind it:

- **The values were read two bytes out of place.** Read correctly, the V2's first stage starts at -5 dB instead of -1 dB,
  so those files probably compressed more, not less.
- **The stage that matters was never touched.** Stage 0 is the same in the V2, the V3 and both test files.

### 4. Tests that misled us
- **Quiet test tones** (1 kHz with 55 Hz bass, a bass staircase) showed no ducking. We called the compressor "audibly
  inert"; the tones had only stayed below the limit. With a strong bass EQ the 1 kHz tone pumped clearly.
- **That second test was overdriven** itself, at least +6 dB over full scale, so it did not prove much either.
- **Listening before a restart:** the key is read when the sound path starts, so a value written a minute earlier was
  probably not in use yet.
- **The second cup:** the address for the relay was taken from the wrong place in the answer to `0x0D00` (on the Max the
  partner is the second to last pair, not the first). For a while we believed that cup had never been written. A backup
  showed later that it had been.

The conclusion at that point was "it is not `0xE106`". It was wrong.

### 5. Ten firmwares side by side
The -5 dB limit is the same in all ten music compressors we could read, in-ears and over-ears. The factory EQs are not:

| | Bass peak of the factory EQs (30-100 Hz) |
|---|---|
| In-ears, 28 curves | -8.6 to +5.3 dB |
| Max family, 16 curves | +5.7 to +12.8 dB |

The in-ears get their strong bass by **lowering the mids** and stay near 0 dB. The Max raises everything above it. That
explains why the same limiter goes unnoticed on the in-ears.

One thing does not fit neatly: by this measure the Max V2 is limited even more, and its reputation is too much bass.

### 6. The proof by ear
| Written to both cups, read back identical | Result in the reference song |
|---|---|
| `flat`: every limit of stages 0 and 1 at +6 dB | the odd bass is gone, but loud EQs distort; Z EQ heavily |
| `flat` + EQ 5 dB lower | clean, no ducking |
| `mid0` + Z EQ | better in many songs, this one still ducks audibly |
| `mid0` + EQ with headroom | clean, no ducking |

The distortion with `flat` was there at low headphone volume too, and gone as soon as the **player** was turned down.
That is digital clipping before the volume stage, not the driver giving up.

### 7. Why `mid0` and not `flat`
`flat` puts the limit above full scale, where nothing can be reproduced: whatever goes over simply clips. At 0 dB the
limiter still catches it. `mid0` also changes less, 16 bytes instead of 41. `mid` (-2 dB) was built but never written.

### 8. Do other Max clones have the same problem? (2026-12-27)
Calculated from the firmware, not heard. "Over the limit" is for bass that is at full scale in the song, first preset:

| Airoha Max | Bass peak of the factory EQ | Over the -5 dB limit |
|---|---|---|
| Max V3 TB (H25) | +7.1 dB | about 12 dB |
| H23 (another Max variant) | +8.3 dB | about 13 dB |
| Max V3P | +11.8 dB | about 17 dB |
| Max V2 | +12.3 dB | about 17 dB |

There are also Max clones with **Bestechnic (BES)** chips. Their maker's app downloads its firmware from a public list with
18 Max files. We read two of them (`hts274_2600ihc_max_sm_cg` V0017, `hts274_v3_2700yp_max` V0008), nothing was flashed:

| BES Max | Bass peak of the factory EQs (30-100 Hz) | Mids, average (300 Hz-3 kHz) |
|---|---|---|
| BES2600IHC, 2 curves | -3.5 to -0.2 dB | -6.5 to -2.2 dB |
| BES2700YP, 3 curves | -1.2 to +2.0 dB | -9.1 to -4.7 dB |

- **They keep the EQ near full scale instead of far above it,** the same idea as Clean Bass. The peak is at about 30 Hz;
  at 100 Hz the curves cut 7 to 16 dB. How that sounds depends on the driver, so it does not prove cleaner bass.
- **No music limiter found.** The `limiter` strings belong to the head tracking: in the BES2700YP code its input is the
  head angle. A stage without a name, or one inside the chip, cannot be ruled out.
- **The digital volume stops at -7 or -8 dB** at the top step for music. The Max V3 TB probably goes up to 0 dB.
- **The analog amplifier stays at one fixed value** at every volume step (code read on the BES2700YP; the volume tables
  of the BES2600IHC are identical).

Not covered: the "KingKong" Max (KKX app). Its app points to a Bluetrum chip, and we found no firmware for it.

## Is there another lever? (2026-12-27)

| Lever | Verdict |
|---|---|
| Limit in `0xE106` (Bass Fix) | works by ear. At 0 dB it is at full scale, higher only clips |
| Level of the EQ (Clean Bass) | works by ear, costs loudness |
| Attack and release of the limiter | might make the pumping less obvious; the fields are not safely decoded, untested |
| Make-up gain (`0xE106` `0x70`) and volume table (`0xE010`) | no gain: at full volume they would clip, below it the normal volume control does the same |
| Analog amplifier | probably found, use not proven, see below |

**Analog amplifier.** `0xE020`-`0xE027` sit next to the digital volume tables `0xE010`-`0xE017` and match them in size, so
they are probably the analog gain per volume step. No public source confirms it. Every entry is 8, in all ten Airoha
firmwares compared, which looks like a platform default. The code we can read loads the digital tables but never these;
the chip's ROM may read them, or they are unused. What 8 means in dB, and whether it is the maximum, is unknown.

It would not stop the ducking, because the limiter sits before it; it could only win back loudness lost to headroom.
Against that stand sudden loudness, stress on the drivers, and ANC, which may share the amplifier. **Do not write these
keys.** FlyEQ's guards do not allow it.

A safer idea for more loudness: let Clean Bass lower only the deep bass that hits the limit instead of the whole curve.
Not built.

**"More bass" next to the peak** (`BassRoom`, 2026-12-29, not yet judged by ear). A wish like "a bit more bass" used to
lift the curve on its bass peak, and Clean Bass took the same amount off everything. With Clean Bass on it now fills in
beside the peak first, by 5 dB at most, and raises the peak only for the rest, until the bass (30-125 Hz) has as much more
energy as with the plain lift. Calculated for Clean Punch, limit at 0 dB:

| Wish | Level before | Lift on the peak | Next to it first |
|---|---|---|---|
| a bit more bass | -3.3 dB | -5.3 dB | -3.3 dB |
| more bass | -3.3 dB | -6.4 dB | -4.2 dB |
| a lot more bass | -3.3 dB | -7.9 dB | -6.3 dB |

The price is a wider, less narrow bass.

## Headroom

An EQ needs headroom so that its loudest bass stays under the limit. FlyEQ's **Clean Bass** does that when an EQ is sent:
it reads the limit, works out the whole curve (factory tuning, own bands, Personal Tuning) and lowers the level until the
bass (25-160 Hz) is 0.5 dB below the limit and nothing exceeds full scale, by 12 dB at most. The EQ itself, shared EQs and
plain factory presets are not changed.

The EQ tuned by ear for `mid0`, **Clean Punch Final** (flat base, Q 1.4):

| 32 | 64 | 125 | 250 | 500 | 1k | 2k | 4k | 8k | 16k Hz |
|---|---|---|---|---|---|---|---|---|---|
| -4.4 | +1.3 | -4.6 | -5.0 | -0.3 | -1.4 | -1.3 | +0.1 | -2.9 | -3.9 dB |

## Risks and going back

- **It is a write to the headphones' settings memory,** not a firmware flash. An interrupted write can leave the two cups
  different.
- **The factory limit may be there to protect the drivers.** With it raised, loud bass reaches them up to 5 dB louder.
  No damage was noticed, but nobody has tested this for long or at full volume.
- **Only the known factory value may be changed,** in the headphones' own data. Other units or firmwares may hold
  something else; FlyEQ recognises the known value by its checksum and treats everything else as unknown.
- **Going back:** the 16 factory bytes are known (table above), so the original can be restored exactly, checked by its
  checksum. Whether flashing the firmware again also resets the key has **not** been verified.
- **What FlyEQ does about it:** it writes only when both cups hold known data, keeps a backup, reads everything back and
  undoes a failure. If the connection breaks, it offers to repair the cups on the next connection, but only on the
  headphones the write broke off on.
- **Other models:** the fix is offered only for the Max V3 TB, and not when the headphones report another model than the
  picked one. The write itself checks chip, model and the checksum of all 960 bytes of both cups again. The checksum
  alone is not enough: the **Max V3P** (AB1561M / AB1562F, `V152.6.230.5`) holds the very same `0xE106`; its chip and
  project number keep it out. The Pro 2 V5.2 TB (S505) and four other in-ear firmwares differ in 12 bytes. Not covered:
  a model with the same chip and the same bytes that FlyEQ cannot recognise and somebody picks as Max V3 TB, or a batch
  of the Max V3 TB with other drivers.
- The headphones have to be restarted after every change.

## Open questions
- Does it hold on other Max V3 TB units, and do they have the same `0xE106`?
- Which of the two stages handles the low band, and what do `0x48` and `0x4C` do?
- A blind comparison at equal loudness, and a measurement at the ear cup.
- What does raising the limit mean for the drivers over months?
- Does anything read `0xE020`-`0xE027`, and what does 8 stand for?
- Do the other Airoha Max models duck audibly? The numbers say so, nobody has listened for it.

## Sources
Own analysis of the stock firmware packages and of the maintainer's own headphones (read only), plus listening tests.
BES firmware: the public update list of the HBluetooth / Phoenix Nirvana maker, read only.
[AirReps Studio](https://github.com/airpodsreplicas/airreps-studio) was used for the first NVKEY writes. Commands and approved writes:
[protocol.md](protocol.md).
