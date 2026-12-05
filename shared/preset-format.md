# FlyEQ-Preset-Format (Version 1)

Ein geteiltes Preset beschreibt **nur EQ-Parameter**, niemals RACE-Bytes. Die App baut die Befehle beim Anwenden
immer selbst (`FlyccCommand.realtimePEQ`), mit denselben Grenzen wie im Editor. Eine manipulierte Datei kann
also nichts anderes an die Buds schicken als eine EQ-Kurve.

Umsetzung: `RaceKit/Sources/RaceKit/SharedPreset.swift`, Tests in `RaceKit/Tests/RaceKitTests/SharedPresetTests.swift`.

## Inhalt

| Feld | Bedeutung | Grenzen |
|---|---|---|
| Name | Anzeigename | 1–40 Zeichen, Steuerzeichen entfernt |
| Autor | optional | 0–40 Zeichen |
| Ziel-Chip | Familie, für die die Kurve gebaut ist | `AB157x` (bei anderen: Warnung beim Import) |
| Basis | Werks-Preset, auf das die Kurve addiert wird | 0–4 (SL EQ, Pure Voice, Electric Sound, HiFi, Ultra Bass) oder keine („Flach“) |
| Stufe | `basic` / `graphic` / `parametric` | |
| Kurve | basic: Bass, Mitten, Höhen | je −6…+6 dB, ganze dB |
| | graphic: 10 Gains (32 Hz … 16 kHz, Q 1,4) | je −12…+12 dB, ganze dB |
| | parametric: 1–10 Peaking-Bänder | 20–20 000 Hz, −12…+12 dB (0,1 dB), Q 0,1–10 (0,01) |
| Farbthema | Hintergrund der Teilen-Karte | 0–7 |

Die Basis ist nur ein Verweis: Die Werkskurve selbst steht nicht im Preset. Auf Earbuds mit anderer Abstimmung
klingt dieselbe Kurve deshalb anders; mit „Flach“ ist ein Preset unabhängig von den Buds.

## Datei `.flyeq` (JSON, UTType `io.github.flyeq.preset`)

```json
{
  "format": "flyeq-preset",
  "version": 1,
  "chip": "AB157x",
  "name": "Warm Vocals",
  "author": "u/beispiel",
  "base": 2,
  "mode": "basic",
  "tone": [2, 1, -1],
  "theme": 3
}
```
- `base`: Zahl 0–4 oder `null` (flach).
- `theme`: Karten-Hintergrund 0–9. 0–7 Farb-Auren, 8 schlicht hell, 9 schlicht dunkel (ohne Aura). Ältere Versionen begrenzen 8 und 9 auf 7.
- `mode: "graphic"` → `"gains": [10 Zahlen]`; `mode: "parametric"` → `"bands": [{"frequency": 120, "gain": 4.5, "q": 0.8}, …]`.
- Beim Import: unbekanntes `format`, höhere `version`, falsche Anzahl oder nicht endliche Zahlen → abgelehnt.
  Werte außerhalb der Grenzen werden begrenzt. Anderer `chip` → Warnung, Import trotzdem möglich.

## QR-Code / Link

`flyeq://preset?d=<Base64URL ohne Padding>`, Daten binär (Little Endian):

| Byte | Inhalt |
|---|---|
| 0 | Version (`01`) |
| 1 | Bits 0–1 Stufe (0 basic, 1 graphic, 2 parametric), Bits 2–4 Basis (0–4, 7 = flach), Bits 5–7 Chip-Familie (0 = AB157x) |
| 2 | Farbthema (0–7) |
| 3 | Länge Name n (1–120 Byte UTF-8) |
| 4… | Name |
| | Länge Autor m (0–120), Autor |
| | basic: 3 × int8 dB · graphic: 10 × int8 dB · parametric: Anzahl (1–10), je Band Frequenz u16 Hz, Gain int8 (0,1 dB), Q u16 (×100) |
| letztes | CRC-8 (Polynom 0x07) über alle Bytes davor |

Größter Fall (10 parametrische Bänder, 40 Zeichen Name, ohne Autor) ≈ 100 Byte ≈ 140 Zeichen Base64URL:
ein QR-Code der Version 7–8, gut scanbar auch vom Bildschirm.

## Sammlung (`.flyeqlib`, Übertragung auf ein anderes Gerät)

Alle eigenen EQs auf einmal (höchstens 30), für den Umzug zwischen Mac und iPhone.

- **Datei** `.flyeqlib` (UTType `io.github.flyeq.library`, JSON, höchstens 512 KB):
  `{ "format": "flyeq-library", "version": 1, "presets": [ <Preset wie in der .flyeq-Datei>, … ] }`
- **Link / QR-Code** `flyeq://library?d=<Base64URL>`, binär:

| Bytes | Inhalt |
|---|---|
| 1 | Version (`1`) |
| 1 | Anzahl Presets (1–30) |
| je Preset | Länge (1 Byte) + Binärform des Einzel-Presets (siehe oben) |
| letztes | CRC-8 (Polynom 0x07) über alle Bytes davor |

Ein QR-Code wird nur erzeugt, wenn der Link höchstens 1100 Zeichen hat (Fehlerkorrektur M, ohne Logo), sonst nur die Datei.
Beim Import gelten dieselben Prüfungen wie für Einzel-Presets. Kommt eine Sammlung über den normalen Preset-Import, warnt die App vorher.
Die Sammlung enthält keine Slot-Zuordnung: Das empfangende Gerät erkennt EQs, die schon auf den Buds liegen, selbst (Neuberechnung der Kurve).
