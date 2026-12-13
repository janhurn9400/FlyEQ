# EQ text import

FlyEQ reads EQ curves people post as text and turns them into a parametric custom EQ on the **flat** base (these curves
replace the earbuds' tuning; they are not meant to be added to a factory preset). Like every import it only fills the
preview: nothing is stored or sent before the user confirms, and no new command goes to the buds.

Implementation: `RaceKit/Sources/RaceKit/EQTextImport.swift`, mirrored in `android/race/.../EQTextImport.kt`. Shared
cases: `shared/fixtures/eq-import.json` (both test suites).

## Equalizer APO / AutoEQ / Squiglink

```
Preamp: -6.2 dB
Filter 1: ON LSC Fc 105 Hz Gain 5.8 dB Q 0.70
Filter 2: ON PK Fc 1406 Hz Gain 2.9 dB Q 1.74
Filter 3: ON HSC Fc 10000 Hz Gain -1.4 dB Q 0.70
```

- Types: `PK`/`PEQ` peaking, `LS`/`LSC` low shelf, `HS`/`HSC` high shelf. Others (`LP`, `HP`, `NO`, `AP`, `BP` …) are
  counted and left out.
- `OFF` filters are counted and left out. More than 10 filters: the first 10 are kept, the rest counted.
- `Fc` in Hz, or `kHz`; `Gain` in dB; `Q`, else `BW Oct` (Q = √2^N / (2^N − 1)), else Equalizer APO's defaults
  (1.41 peaking, 0.71 shelf). Decimal comma accepted. Values are clamped to the editor's limits.
- `Preamp` is reported, not applied: FlyEQ sets the level itself (level matching against the factory tuning).
- Name: the file name without extension, else the first `#` comment, else "Imported EQ".
- `GraphicEQ:` lines are a measured curve, not filters: refused with a hint to take AutoEQ's ParametricEQ file.

## AirReps Studio share code

`AIRREPS-EQ1:` + Base64 of `{"v":1,"n":"name","b":[[freq, gain, q, enabled, "ls"|"hs"?], …]}` (AirReps Studio,
MIT). Found anywhere in the pasted text. Bands with `enabled` 0 are left out; up to 10 are kept.

## Sending

The library on the buds takes only peaking bands. A curve with a shelf or a switched-off band is always fitted into
10 peaking bands first (`PEQFit.fit` on the curve's response, or `PEQFit.tuned` with a factory base), and
`AirohaPEQ.validate` refuses anything else, so nothing but `0x0E03` / the approved slot writes with peaking bands ever
goes out.
