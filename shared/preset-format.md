# FlyEQ preset format (file version 1–2, link version 1–3)

A shared preset describes **only EQ parameters**, never RACE bytes. When applying it, the app always builds the
commands itself (`FlyccCommand.realtimePEQ`), with the same limits as in the editor. So a manipulated file cannot send
anything to the buds but an EQ curve.

Implementation: `RaceKit/Sources/RaceKit/SharedPreset.swift`, tests in `RaceKit/Tests/RaceKitTests/SharedPresetTests.swift`.

## Content

| Field | Meaning | Limits |
|---|---|---|
| Name | display name | 1–40 characters, control characters removed |
| Author | optional | 0–40 characters |
| Target chip | family the curve is built for | `AB157x` (others: warning on import) |
| Base | factory preset the curve is added to | 0–4 (SL EQ, Pure Voice, Electric Sound, HiFi, Ultra Bass) or none ("Flat") |
| Level | `basic` / `graphic` / `parametric` | |
| Curve | basic: bass, mids, treble | −6…+6 dB each, whole dB |
| | graphic: 10 gains (32 Hz … 16 kHz, Q 1.4) | −12…+12 dB each, whole dB |
| | parametric: 1–10 bands, peaking, low shelf or high shelf | 20–20 000 Hz, −12…+12 dB (0.1 dB), Q 0.1–10 (0.01) |
| Colour theme | background of the share card | 0–7 |

The base is only a reference: the factory curve itself is not in the preset. On earbuds with a different tuning the
same curve therefore sounds different; with "Flat" a preset is independent of the buds.

## Origin (optional)

Where a preset was made, so the receiver can tell whether it sounds as intended on their earbuds. Added by the share
panel only (not by library transfers); presets without it stay valid.

| Field | Meaning | Limits |
|---|---|---|
| Device | the picked model's name from the community table (`CloneModels`), else the chip family (e.g. `AB1571AM`). Never the Bluetooth name, which often holds the owner's name | 1–40 characters; empty → no origin |
| Model | `CloneModels` id (e.g. `tb-pro3-v7`) when the user picked one | `a-z 0-9 . -`, up to 40; unknown ids are kept |
| Tuning | fingerprint of the base's factory curve on those earbuds | u32, none for flat presets or when the curve was not read |

**Fingerprint:** FNV-1a 32 over the factory curve as stored in NVKEY `0xE410 + base` (48 kHz block, else the first):
sample rate (u32 LE), stage count (u8), per stage b0 b1 b2 a1 a2 (i32 LE as stored), master gain (i32 LE). Every bud
stores all five factory curves, so the comparison works whatever preset the receiver plays: same fingerprint for
the preset's base → the same factory tuning, the EQ sounds as intended; different → same character, not the same
sound. Vectors: `shared/fixtures/preset-origin.json` (from `tools/make_origin_fixture.py`).

**Gallery filter "My Earbuds":** an entry counts when its model id equals the user's picked model, or when its
fingerprint equals the user's factory curve for that base. The chip alone is not enough: clones with one chip are
often tuned differently.

**Picking the model:** the buds report only the chip, so the model comes from the user. The apps offer only the
models the community table lists for the chip read from the buds (plus "I don't know"). A chip with a single model
is taken without asking; otherwise the apps ask once where it matters (share panel, "My Earbuds"), and Settings can
change it later. `tools/gallery_add.py` rejects model ids that are not in `shared/fixtures/clone-models.json`.

## File `.flyeq` (JSON, UTType `io.github.flyeq.preset`)

```json
{
  "format": "flyeq-preset",
  "version": 1,
  "chip": "AB157x",
  "name": "Warm Vocals",
  "author": "u/example",
  "base": 2,
  "mode": "basic",
  "tone": [2, 1, -1],
  "theme": 3,
  "device": "Pro 3 V7 TB",
  "model": "tb-pro3-v7",
  "tuning": "81f668bb"
}
```
- `base`: number 0–4 or `null` (flat).
- `device`, `model`, `tuning`: the optional origin; `tuning` as 8 hex digits. A malformed `tuning` only drops the
  comparison, never the preset.
- `theme`: card background 0–9. 0–7 colour auras, 8 plain light, 9 plain dark (without aura). Older versions clamp 8 and 9 to 7.
- `mode: "graphic"` → `"gains": [10 numbers]`; `mode: "parametric"` → `"bands": [{"frequency": 120, "gain": 4.5, "q": 0.8}, …]`.
- Shelves (since 2026-12-13): a band may carry `"type": "lowShelf"` or `"type": "highShelf"` (RBJ cookbook shelf, Q as
  Equalizer APO's `LSC`/`HSC`); without `type` it is peaking. A file with a shelf is `version: 2`, every other file
  stays version 1, so older apps keep reading it. Bands switched off in the editor are not shared.
  Shelves never reach the buds as such: the app fits the curve into peaking bands first (`PEQFit`), like a factory base.
- On import: unknown `format`, higher `version`, wrong count or non-finite numbers → rejected.
  Values outside the limits are clamped. Different `chip` → warning, import still possible.

## QR code / link

`flyeq://preset?d=<Base64URL without padding>`, binary data (little endian):

| Byte | Content |
|---|---|
| 0 | version (`01`; `02` when an origin block follows the curve; `03` when a band is a shelf) |
| 1 | bits 0–1 level (0 basic, 1 graphic, 2 parametric), bits 2–4 base (0–4, 7 = flat), bits 5–7 chip family (0 = AB157x) |
| 2 | colour theme (0–7) |
| 3 | name length n (1–120 bytes UTF-8) |
| 4… | name |
| | author length m (0–120), author |
| | basic: 3 × int8 dB · graphic: 10 × int8 dB · parametric: count (1–10), per band frequency u16 Hz, gain int8 (0.1 dB), Q u16 (×100) |
| | version 3: one more byte per parametric band after Q, filter type (0 peaking, 1 low shelf, 2 high shelf; other values → rejected) |
| | version 2 and 3: device length (0–120) + UTF-8, model length (0–120) + ASCII, tuning u32 (0 = unknown); version 3 always has the block, device length 0 = no origin |
| last | CRC-8 (polynomial 0x07) over all bytes before |

A preset without origin is still written as version 1, so older apps read it; older apps reject version 2 links.
Version 3 only for shelves, which older apps could not play correctly anyway.
This preset version is its own counter: the library link below has a version 2 of its own (Personal Tuning block).

Largest case (10 parametric bands, 40-character name, no author) ≈ 100 bytes ≈ 140 characters of Base64URL:
a QR code of version 7–8, easy to scan even from a screen.

## Collection (`.flyeqlib`, transfer to another device)

All custom EQs at once (at most 30), for moving between Mac and iPhone.

- **File** `.flyeqlib` (UTType `io.github.flyeq.library`, JSON, at most 512 KB):
  `{ "format": "flyeq-library", "version": 1, "presets": [ <preset as in the .flyeq file>, … ], "tuning": { … } }`
  `tuning` is optional (Personal Tuning, see below): `{ "left": [8 dB], "right": [8 dB], "notHeard": [Hz, …], "strength": 0–1, "enabled": bool }`,
  thresholds per hearing-test frequency (250, 500, 1000, 2000, 3000, 4000, 6000, 8000 Hz), −100…0 dB in 0.5 dB steps.
- **Link / QR code** `flyeq://library?d=<Base64URL>`, binary:

| Bytes | Content |
|---|---|
| 1 | version (`1`, or `2` when a tuning block follows the presets) |
| 1 | number of presets (1–30) |
| per preset | length (1 byte) + binary form of the single preset (see above) |
| 20 (v2 only) | tuning block: `0x54`, enabled (0/1), strength × 10 (0–10), 8 × left and 8 × right threshold as `−dB × 2` (u8), bitmask of the frequencies not heard (bit i = frequency i) |
| last | CRC-8 (polynomial 0x07) over all bytes before |

The tuning is personal: it travels only in a transfer between the user's own devices (Settings › Transfer). On import it is taken without asking only if the receiving device has none; otherwise the user chooses whether to replace their own. It never goes into a single shared preset.

A QR code is only generated if the link has at most 1100 characters (error correction M, without logo), otherwise only the file.
On import the same checks apply as for single presets. If a collection arrives through the normal preset import, the app warns first.
The collection contains no slot mapping: the receiving device recognises EQs that are already on the buds by itself (recomputing the curve).

## Gallery (`gallery/index.json`)

The preset gallery lives in this repository and is read by the apps over HTTPS
(`https://raw.githubusercontent.com/janhurn9400/FlyEQ/main/gallery/index.json`, cached up to 5 minutes by GitHub).
Implementation: `PresetGallery` in RaceKit and `android/race`, test vectors in `shared/fixtures/gallery.json`.

```json
{
  "format": "flyeq-gallery",
  "version": 1,
  "presets": [
    {
      "id": "warm-vocals",
      "added": "2026-12-08",
      "github": "example-user",
      "description": "Warm, forward vocals for singer-songwriter music.",
      "official": false,
      "preset": { "format": "flyeq-preset", "version": 1, "name": "Warm Vocals", "…": "…" }
    }
  ]
}
```
- `id`: 1–60 of `a-z 0-9 -`, unique. `added`: `YYYY-MM-DD`; the apps show the newest first.
- `github`: the GitHub account that submitted the preset (shown as `@name`). Required.
- `description`: what the EQ is for, one line, at most 140 characters (longer text is cut).
- `official`: `true` would mark a preset by FlyEQ itself (badge "FlyEQ"); everything else shows "Community". Since
  2026-12-18 the gallery holds community presets only: no invented starters, each one made and tuned on real earbuds
  (`device` / `model` say which), added from a "Gallery: …" issue.
- `preset`: an ordinary `.flyeq` object with the usual validation. An entry that fails any check is left out;
  the file as a whole needs the right `format` and a `version` the app understands.

**Submitting:** Share › "Submit to Gallery" asks for the description and opens a prefilled GitHub issue
("Gallery: <name>") with a `**Description:**` line, the preset as a ```json block and its link. The app sends
nothing itself. The maintainer reviews the issue and runs `tools/gallery_add.py --issue <number>`, which takes the
author from the issue's GitHub account (so it can't be faked), checks every limit and appends the entry;
`tools/gallery_add.py --check` validates the whole gallery.

**Best Match:** besides "Newest", the apps can order the gallery by closeness to the user's own sound (the newest EQ
"Find My Sound" made). Compared is what is heard (factory tuning + bands) as a shape only: the root mean square of
the mean-free difference over 40 log-spaced points from 30 Hz to 16 kHz. Entries within 1.5 dB are marked "Fits You".
Without the factory tunings only entries on the same base compare. Implementation: `SoundMatch` in RaceKit and
`android/race`, vectors in `shared/fixtures/sound-match.json` (`tools/make_sound_match_fixture.py`).

**Made on another model:** when the origin's model differs from the user's (and the tuning is not the same), the import
preview says so and offers "Adapt to My Earbuds" (off by default). It takes what the EQ changes against the standard
factory tuning (preset 0) of the earbuds it was made on and puts that on the user's own preset 0, as a 10-band EQ in
whole dB. Only the broad shape of the factory tunings counts (one octave average): narrow dips tame resonances of one
housing. It needs the original's factory tuning, which the apps know for the models in `KnownTunings` (from
`tools/make_known_tunings.py`), and is not offered when the ten bands miss the wanted curve by more than 1.5 dB. An
estimate: it assumes both factory tunings aim at a similar sound.
