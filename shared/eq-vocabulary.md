# EQ vocabulary — how people describe sound, and what it means for EQ

Reference for the natural-language **EQ Tuner** (`RaceKit/Sources/RaceKit/EQTuner.swift`,
`android/race/.../EQTuner.kt`, and the on-device model prompt in `FlyEQ/Sources/EQTuner/EQTunerModel.swift`).
It maps the words real listeners use — laypeople as well as audiophiles, German and English — onto the Tuner's
nine perceptual targets, a direction, and (where it applies) a deliberate "EQ can't do that".

This is a **shared source of truth**: when you add a word to the lexicon triggers, add it here too, and keep the
model prompt's lists in step. Frequency centres below match the Tuner's `Target` centres and the consensus of the
mixing cheat-sheets; they are starting points, not laws — the chip and the ear decide.

## The targets (word → region → default direction)

| Target | Region | Fault words (→ reduce) | Lacking words (→ boost) |
|---|---|---|---|
| `bass` | ~60 Hz, sub/low | bassy, basslastig, "too much bass", **bass-heavy, bassbetont, dominanter Bass** | thin, dünn, kraftlos, "needs more bass", "zu wenig bass", **no bass, kein Bass, no/lacks punch, mehr Druck, underwhelming bass** · subject nouns: **kick, kickdrum, bass drum** |
| `boom` | ~90 Hz | boomy, dröhnt, wummert, brummt, flabby, **aufgebläht, bloated, rumpelt, rumble, grollt, poltert** | — (you rarely ask for *more* boom) |
| `mud` | ~250 Hz low-mids | muddy, matschig, mulmig, verwaschen, **verschmiert, congested, nicht getrennt, zu wenig räumlich, überlagern sich, zusammengematscht, verschwimmt, keine/mehr Trennung** | — |
| `boxy` | ~450 Hz | boxy, topfig, hohl, "wie im Karton" | — |
| `nasal` | ~1 kHz | nasal, honky, quäkig, "durch die Nase" | — |
| `presence` | ~3 kHz upper-mid | "too forward", shouty, "zu präsent", "nach vorne" | recessed, buried, distant, unclear, "zu leise", klarer, **detaillierter / mehr Details** |
| `harsh` | ~3.6 kHz (narrow, Q 2) | schrill, harsch, aggressiv, spitz, sticht, piekt, scharf ("weniger scharf"), "zu hart", "ohren weh", glasig, **kratzig, scratchy, raspelig, sägend, kreischt, screechy** | — |
| `sibilance` | ~7 kHz | zischelt, sibilant, "das S zu scharf", de-ess, **fizzy, fizz** · subject nouns: Becken, cymbals, hi-hats | — |
| `air` | ~11 kHz+ | grell, "zu hell", höhenlastig, "harsh highs" | dull, dumpf, muffled, **muted**, veiled, verhangen, "too dark" · subject nouns: **shimmer, schimmer, sparkle, glitzer, sheen** |
| `warmth` | ~220 Hz | "too warm", **overly warm** | cold, clinical, steril, "needs more warmth", wärmer, **body, more body, fuller, fullness, voller, mehr fülle, substanz** |

**Direction is the easy thing to get wrong.** A word that names a *fault* in a region is a request to turn that
region *down* — never flip it to a boost. This is where the on-device model fails most (an automated check flipped
boost/reduce on ~20 % of graded sentences), which is why the lexicon is authoritative and the model only fills gaps.

**`harsh` vs `presence`.** "Schrill / harsh / spitz" is a *narrow* edge (~3.6 kHz, Q 2) — notching it tames the bite
without gutting the vocal body (1–3 kHz). Only "the whole voice is too upfront" words ("too forward", "zu präsent")
cut the broad `presence` band. Mixing them up is why an early build took the vocals' presence away on *"nicht so schrill"*.

**Magnitude is bandwidth-aware.** The same dB on a wide (low-Q) band colours far more of the spectrum than on a narrow
notch, so broad targets (`air`, `bass`, `warmth`, `presence`) are scaled down to ~0.78× while narrow ones
(`sibilance`, `harsh`, `nasal`) stay at full strength. Base steps: subtle 2.5 / moderate 4 / strong 6 dB.

## Separation / clarity ≠ soundstage

A recurring confusion, and worth getting right because the two pull in opposite directions:

- **Separation / clarity** — "can I tell the instruments apart?" Laypeople often say *räumlich* for this
  ("zu wenig räumlich" = things blur together), alongside *verschmiert*, *matschig*, *nicht getrennt*, *congested*.
  This **is** EQ-addressable: congestion is low-mid mud, so the lever is **`mud` reduce** (clean up ~200–500 Hz so
  elements separate). A touch of `presence`/`air` adds perceived detail on top. → the Tuner maps these to `mud`.
- **Soundstage / width / imaging** — "how wide, where in space." This is *Bühne*, *breiter*, *mehr Raum*,
  *stereo image*. EQ can't reliably create it (it's stereo/phase/hardware). → the Tuner returns `limitation:
  spatial` and the UI says so, instead of inventing a curve.

## Phrasing & structure (cross-target, not tied to one region)

How the wish is *built* matters as much as the words. These rules apply to every target:

- **Negation — "ohne X" / "without X".** The quality word after *ohne/without* in the same clause is a constraint,
  not a request, so it creates **no** edit: *"klarer, ohne sie zu schrill zu machen"* → presence **boost** (the
  "schrill" is ruled out, not a cut).
- **Substitution — "statt X (lieber) Y" / "instead of X … Y" / "Y rather than X".** The word right after the
  cue is the ruled-out alternative and is dropped; the wanted part follows (scope ends at a pivot — *lieber,
  sondern, give me* — or a comma): *"statt mehr Bass lieber Wärme"* → warmth boost only.
- **"leiser" ≠ "leise".** *leiser / quieter* means turn it **down** (reduce); only *zu leise / too quiet* means
  "too quiet" → boost. *"den Bass leiser"* → bass reduce.
- **"nicht X genug" / "not X enough".** A lack-negation before an *enough* word (with the noun in between) is a
  **boost**: *"die Vocals sind nicht präsent genug"* → presence boost.
- **"kein so X" / "nicht so viel X".** Specific magnitude phrases = reduce: *"kein so starker Bass"* → bass
  reduce. (Bare *"nicht so"* is deliberately **not** a direction cue — *"nicht so dünn"* means *more* bass.)
- **"nicht so / nicht ganz so / not so / not as <quality>" = softener.** When a quality word already sets the
  direction, this drops the intensity one notch (strong→moderate, moderate→subtle): *"die Vocals nicht so schrill"*
  → a **gentle** harsh cut, not a full one. The explicit magnitude phrases above ("nicht so viel/stark") keep their
  strength.
- **Comparison — "X lauter als Y" / "X louder than Y".** The noun right after *als/than* is the reference, not a
  change request, so it is dropped: *"die Höhen lauter als die Mitten"* → air boost only (the mids are the yardstick).
  Matched as a whole word (` als `) so it never fires inside *vocals*, *signals*, …
- **"aber / und" without a comma** already scope correctly (*"mehr Bass aber weniger Höhen"*), as do coordinated
  nouns under one cue (*"mehr Bass und Wärme"*).

## Limitations — when the honest answer is "EQ can't do that"

The Tuner returns a `limitation` (and no edit) rather than guess:

- **`spatial`** — soundstage, width, imaging, Bühne, "mehr Raum". Not a tonal control.
- **`volume`** — "lauter insgesamt", overall loudness. That's level, not tone.
- **`distortion`** — distortion, distorted, clipping, verzerrt, übersteuert. That's the source or the volume (clipping),
  not a tone EQ can clean up. Common on cheap buds "at high volume" / "when maxed out" → the honest answer is to turn it down.
- **`ambiguous`** — a word with two opposite EQ readings. The main one is **blechern / tinny / metallic**: it can mean *thin*
  (lacking body → warmth/bass boost) **or** *harsh/metallic* (too much upper-mid → presence/nasal cut). German lay
  use leans "dünn und blechern" (thin). Because it's a coin-flip, the Tuner asks instead of picking — "more
  body/warmth, or tame the hard mids?" **The words that answer own suggestion — "more body", "mehr fülle",
  "fuller" — map to `warmth` boost**, so the follow-up wish is recognised by the lexicon, not kicked to the model.

## German lay terms worth knowing

*matschig / verwaschen / verschmiert* (details blur → `mud` reduce) · *dumpf* (too little treble → `air` boost) ·
*dünn / blechern* (bass missing — but "blechern" is ambiguous, see above) · *spitz / schrill / grell* (too much
high/upper-mid) · *Bühne* (soundstage — not EQ) · *Badewanne* (V-shape: bass + treble up, mids scooped — a tuning
*shape*, not a single move; not mapped).

## Sources

Enthusiast glossaries and mixing cheat-sheets agree on the broad regions but not exact cutoffs — treat them as
rough guides and trust the ear.

- RTINGS — Sound Quality Glossary: <https://www.rtings.com/headphones/learn/sound-quality-glossary>
- Head-Fi — Describing Sound, A Glossary: <https://www.head-fi.org/threads/describing-sound-a-glossary.220770/>
- Tom's Guide — soundstage & 8 headphone jargon terms: <https://www.tomsguide.com/audio/headphones/what-does-soundstage-mean-8-headphone-jargon-terms-explained>
- iZotope — EQ Cheat Sheet: <https://www.izotope.com/en/learn/eq-cheat-sheet>
- Igor's Lab — räumliches Hören / Bühne (DE): <https://www.igorslab.de/gaming-headset-mythos-test-messung/3/>
- GIGA — Kopfhörer-Klang-Unterschiede (DE): <https://www.giga.de/artikel/kopfhoerer-klang-unterschiede/>
