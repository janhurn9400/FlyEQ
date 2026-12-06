# Projekt: FlyEQ – Companion-App für Airoha/Flycc-Earbuds (iOS + macOS + Android)

Arbeitstitel „FlyEQ“. Eigene native App für **iOS und macOS**, die die Funktionen der offiziellen **Flycc**-App nachbaut (ohne Firmware-Updates) und zusätzlich einen **frei einstellbaren EQ** bietet. Den hat Flycc auf iOS nicht, dort gibt es nur Presets. Am Mac gibt es Flycc gar nicht.

Die Earbuds sind AirPods-Pro-Replikas mit **Airoha AB1571AM** (AB157x-Plattform, die Flycc ab Version 1.1.1 unterstützt). Bei Befehlen aus fremden Projekten darauf achten, für welche Plattform sie gelten: Beispiele für AB155x/AB156x können auf AB157x abweichen. Gesteuert werden sie über das proprietäre Airoha-Protokoll **RACE** (Realtek/Airoha Command Extensions) über **GATT**. Das läuft sehr wahrscheinlich über die bestehende Classic-Audio-Verbindung (GATT über BR/EDR), siehe `docs/protocol.md`.

**Plattform-Entscheidung (2026-12-03):** Nur native Apps über **CoreBluetooth**. Eine Web-App (Web Bluetooth) ist kein Ziel mehr. Chrome kann am Mac kein GATT zu Buds, die mit dem Mac gekoppelt sind (im Chromium-Quellcode nachvollzogen). Safari und Firefox unterstützen Web Bluetooth gar nicht. Unter Android hat sonabud bei diesen Buds auch kein GATT hinbekommen. CoreBluetooth funktioniert dagegen nachweislich, auch während die Buds als Kopfhörer verbunden sind.

**Android (ab 2026-12-05):** Eigene native App in `android/` (Kotlin, Compose, Material 3 Expressive), gleiche Logik wie iOS. Transport **RFCOMM/SPP** wie Flycc Android (UUID `00000000-0000-0000-0099-AABBCCDDEEFF`), nicht GATT. Protokollmodul `android/race` spiegelt RaceKit und testet gegen `shared/fixtures/` (`./gradlew :race:test`).

---

## Ziel-Features

| Feature | Priorität | Status / Quelle |
|---|---|---|
| Akkustand links / rechts / Case (inkl. Laden) | P0 | verifiziert (Status-Push `0x2100/0D`) |
| Noise Control: Aus / ANC / Transparenz / Adaptiv | P0 | Mitschnitt + sonabud, Schreib-Befehl freigegeben |
| EQ-Presets auswählen (wie Flycc) | P0 | Mitschnitt (`0x2100/0F 0A`) |
| **macOS-App** (Menüleiste: Akku, Noise Control, EQ) | P0 | gleiche Codebasis wie iOS |
| **Custom EQ** (mehrbandig, frei einstellbar, eigene Presets speichern) | P1, Alleinstellungsmerkmal | verifiziert (`0x0E03` Echtzeit-PEQ, Airoha-SDK + PairFree-Port; dauerhaft auf Platz 1–4 seit 2026-12-05) |
| **EQ-Presets teilen** per QR-Code und Datei (für die Reddit-Community) | P1, Alleinstellungsmerkmal | eigenes Format, siehe Phase 5 |
| **Hörtest → Hör-Ausgleich** (wie Nothing Personal Sound: Ebene über jedem EQ, Stärke-Regler, ein Kurve für beide Ohren + Balance-Hinweis) | P1 | gebaut 2026-12-06 (`HearingProfile`/`HearingSearch` in RaceKit + android/race, Fixtures `shared/fixtures/hearing-profile.json`); live über `0x0E03`, beim Speichern auf Platz 1–4 eingerechnet (`slotHearing`, sonst Platz „veraltet“), nie in geteilten Presets; an echten Buds noch ungetestet |
| **Find my sound** (A/B-Vergleich mit eigener Musik → EQ „My Sound“) | P1 | gebaut 2026-12-07 (`PreferenceSearch` in RaceKit + android/race, Fixtures `shared/fixtures/preference-search.json`): ≤ 11 Paare über Bass/Mitten/Höhen ±6 dB, Seiten zufällig, pegelgleich (`levelTrims`), 2 Wiederholungs-Checks. Basis = laufende Werks-Abstimmung (`hearingTestBase`), Kompensation bleibt obendrauf und steckt nicht im EQ. Nur `0x0E03` live, nichts auf die Buds geschrieben; eigenes Fenster/Sheet (Einstellungen › Klang, EQ-Liste, Hörtest-Ergebnis); an echten Buds noch ungetestet |
| Ohrerkennung, Conversation Awareness, ANC-Filter | P1 | Mitschnitt + sonabud |
| Gaming-/Low-Latency-Modus, Windgeräusch, Head Tracking | P2 | sonabud |
| Touch-Steuerung belegen | P2 | Druck-Empfindlichkeit, Tempo, Halten, Auflegen verifiziert (`0x11/12/13/1A`); die Belegung selbst blendet Flycc auf AB1571AM aus, sie läuft über die Bluetooth-Einstellungen des Geräts |
| Gerät umbenennen | P2 | sonabud (`0x0A01` NVKEY `0xF203`) |
| ~~Web-App (Web Bluetooth)~~ | **verworfen** | siehe Plattform-Entscheidung, Gerüst liegt in `web/` |
| ~~Firmware-Update (OTA)~~ | **Out of Scope** | – |

---

## Language: English first (fixed rule, 2026-12-05)

FlyEQ is built English first. Commit messages, tags, release notes, docs (`docs/`, `shared/*.md`, README, CONTRIBUTING), code comments, values written into reports/exports and the apps' source strings are English. German exists only as a localization (Android `values-de/`, Apple `Localizable.xcstrings`). The chat with the maintainer may be German; the repo is not. The Apple app switched to English `sourceLanguage` on 2026-12-06; report values, log lines, diagnostics file names (`FlyEQ-Diagnostics-…`) and the Android README followed. Open debt: parts of `tools/` (mainly `race_cli.py`) have German comments and output, and CLAUDE.md itself is German.

## Harte Regeln (Sicherheit, nicht brechen)

RACE erlaubt direkten Lese- und Schreibzugriff auf Flash und RAM. Ein falscher Befehl kann die Buds unbrauchbar machen.

1. **Keine** OTA-, Flash-Write-, Flash-Erase- oder RAM-Write-Befehle implementieren oder senden.
2. **Keine NVKEY-Writes**, außer der Befehl ist per Mitschnitt aus Flycc oder aus dem Airoha-SDK eindeutig als EQ- bzw. Settings-Befehl belegt.
3. Jeden neuen Schreib-Befehl zuerst mit dem **CLI** (`tools/race_cli.py`) an den echten Buds testen, erst danach in die App (`RaceKit`) übernehmen.
4. Bei EQ und Settings immer zuerst den aktuellen Zustand **lesen und sichern**, dann schreiben, dann zurücklesen und vergleichen.
5. Unbekannte Befehls-IDs nicht „ausprobieren“ (kein Fuzzing an den echten Buds).
6. Vor jedem neuen Schreib-Befehl beim User nachfragen.
7. Alles Ausgehende läuft durch eine **Allowlist** (CLI: `check_outgoing` in `tools/race_cli.py`, später gleichwertig in `RaceKit`). Ein Schreib-Befehl kommt erst nach Freigabe durch den User hinein und wird in `docs/protocol.md` unter „Approved write commands“ eingetragen.

---

## Protokollwissen (Stand 2026-12-03, Details in `docs/protocol.md`)

- RACE-Service `5052494D-2DAB-0341-6972-6F6861424C45`
  - TX `43484152-2dab-3241-6972-6f6861424c45` (write / write-without-response)
  - RX `…-3141-…` (notify)
  - `…-3041-…` (notify + read, Zweck unbekannt)
- **Verbinden:** Die Buds sind meist schon fürs Audio verbunden und werben dann nicht. Man findet sie über `retrieveConnectedPeripherals(withServices: [RACE-Service])`, nicht per Scan. Der BLE-Name ist `cc ultimate`.
- **Framing** (verifiziert): `| 0x05 | Type | Length u16 LE | ID u16 LE | Payload |`, Length = 2 + Payload. Status-Pushes kommen als `0x5B`, nicht als `0x5D`.
- Fast alle Funktionen laufen über den Flycc-Kanal **`0x2100`**: `09` Info, `0A` Settings lesen, `0D` Status-Push (Akku, ANC), `0F <id> 00 00 <wert>` Setting setzen.
- Keine Authentifizierung nötig (die `0E`-Challenge von Flycc kann entfallen).
- Die sonabud-IDs `0x0CD6`/`0x0E06` verwendet Flycc auf diesen Buds nicht.

---

## Phasen

### Phase 0 – Mitschnitt ✅ (erledigt 2026-12-03)
- PacketLogger-Mitschnitt aus Flycc/iOS: `captures/mitschnitt.pklg`, Notizen in `captures/NOTES.md`
- Parser `tools/parse_pklg.py` (iOS-Format, ATT über dynamische L2CAP-Kanäle)
- Weitere gezielte Mitschnitte nur bei Bedarf (z. B. Touch-Belegung)

### Phase 1 – SDK-Analyse für Custom EQ
- AirReps156X-APK (`com.airoha.utapp.sdk`) mit **jadx** dekompilieren (APK besorgt der User)
- Nach PEQ/EQ-Klassen suchen: Befehls-IDs, Payload-Format (Bänder, Frequenz, Gain, Q, Filtertyp, Sample-Rate-Varianten), Koeffizienten-Berechnung
- Zusätzlich PairFree (Airoha-Route, Custom-EQ-Kurve) und sonabud als Referenz lesen
- Ergebnis in `docs/protocol.md` dokumentieren

### Phase 2 – CLI-Testwerkzeug (`tools/race_cli.py`)
Python + `bleak` (CoreBluetooth), läuft im normalen Terminal (braucht dort die Bluetooth-Berechtigung). Ersetzt die frühere Web-App als Testumgebung.
- ✅ `scan`, `listen` (Log nach `captures/live-*.jsonl`), Akku, Settings lesen
- ✅ `set-noise` (erster Schreib-Befehl: sichern → setzen → zurücklesen → zurückstellen), an den Buds verifiziert
- ✅ `set-eq` (EQ-Preset), an den Buds verifiziert. Preset steht im Settings-Array an Index 10 als `0x50 + n`
- ✅ `peq-read` (nur lesen): PEQ-NVKEYs abfragen und sichern, Vorbereitung Custom EQ
- ✅ `tools/airoha_peq.py`: Port der Airoha-PEQ-Bibliothek (aus PairFree), bitgenau gegen 30 Testvektoren (`shared/fixtures/airoha-peq-vectors.json`), plus `0x0E03`-Payload
- `peq-realtime` (Custom EQ live, `0x0E03`) ist gebaut, freigegeben und **an den Buds verifiziert** (2026-12-03: hörbar, beide Seiten, Frequenz und Vorzeichen per Testtönen geprüft). Der Befehl **ersetzt** die Preset-Kurve
- ✅ `peq-save --slot n` (Custom EQ dauerhaft auf Platz 1–4 wie Flycc „Save“, NVKEY-Writes `0xEF00+n`, `0xEF10+n`, `0xE42C+n`, Gruppenliste `0xE402`, Auswahl `0x0900`), freigegeben und an den Buds verifiziert 2026-12-05. `0xE430` bleibt gesperrt

**Kritischer Test:** Klingt ein per GATT geschriebener Custom EQ hörbar anders, ist das Kernfeature machbar. Diesen Test vor größerer UI-Arbeit machen.

### Phase 3 – App für iOS + macOS
**Stand 2026-12-03:** `RaceKit` steht (Swift 6, iOS 17+/macOS 14+, baut für beide). Enthalten:
- `Frame.swift`: Framing und Stream-Reassembly
- `Flycc.swift`: Typen, Decoder, Befehle
- `OutgoingGuard.swift`: Allowlist, Spiegel der CLI-Allowlist
- `CoreBluetoothLink.swift`: Verbindung über retrieveConnected, Scan als Rückfall, Auto-Reconnect, Guard beim Schreiben
- `BudsSession.swift`: `@Observable`, Setzen mit Zurücklesen, Keep-Alive
- 21 Tests gegen `shared/fixtures/` und eine Mock-Buds-Simulation (`swift test` in `RaceKit/`)
- `racekit-demo` (macOS-CLI) zum Testen am Gerät: `swift run racekit-demo status|listen|noise|eq`. An den Buds verifiziert (status, noise transparency)
- SwiftUI-App `FlyEQ/` steht (XcodeGen, **iOS 26+/macOS 26+** wegen Liquid Glass; RaceKit bleibt 17/14). Mac: Menüleiste (NSStatusItem + eigenes randloses Panel mit Glasblase und Pfeil; die Blase wächst per SwiftUI zum Editor, das Fenster selbst animiert nie. Debug-Startargumente `-showPopover -showEditor -slowAnimations -demoChip <Name>`), iPhone: Liste mit Glass-Controls. Debug-Builds haben einen Demo-Modus (Startargument `-demo`, simulierte Buds, kein Bluetooth). Aufs iPhone: `xcodebuild … DEVELOPMENT_TEAM=<Team> -allowProvisioningUpdates`, Team-ID nicht ins Repo

- **Swift Package `RaceKit`** (iOS + macOS): Framing, Encoder/Decoder, Command-Typen, Allowlist, `Transport`-Protokoll (CoreBluetooth-Implementierung + Mock für Tests)
- **SwiftUI-Multiplatform-App**:
  - iOS: Home mit Akku (L/R/Case), Noise-Control-Umschalter, EQ-Screen
  - macOS: Menüleisten-App (`MenuBarExtra`) mit denselben Funktionen, optional ein Fenster für den EQ-Editor
- CoreBluetooth: Gerät über `retrieveConnectedPeripherals` holen, Scan nur als Rückfall. Automatisch neu verbinden. Der Steuer-Kanal ist exklusiv (nicht gleichzeitig mit Flycc). Gelegentlich Settings lesen, damit die Buds aktiv bleiben
- Info.plist: `NSBluetoothAlwaysUsageDescription`. macOS: App-Sandbox mit Bluetooth-Entitlement
- Unit-Tests gegen echte Bytes aus `shared/fixtures/`. Python-CLI und Swift nutzen dieselben **Testvektoren** (JSON: Befehl + Parameter → erwartete Bytes, echte Antworten → erwartete Werte)

### Phase 4 – Custom EQ
- **Stand 2026-12-03:** In der App eingebaut. Einfacher Modus (Standard): 10 feste Bänder 32 Hz–16 kHz, Q 1,4, ±12 dB in 1-dB-Schritten, senkrechte Regler. Eigene EQs bauen auf einer Werks-Abstimmung auf (Basis wählbar, Standard SL EQ): die App liest die Werkskurven (NVKEY `0xE410 + Preset`, nur lesen) und passt Werkskurve + Nutzerkurve per Fit in 10 Bänder für `0x0E03` ein (`PEQFit` in RaceKit). Schalter „Erweitert“: freie Bänder (Frequenz, Gain ±12, Q) mit ziehbaren Punkten. Eigene EQs liegen in UserDefaults (`customEQs.v2`); live gesendet wird über `0x0E03` (RAM). **Seit 2026-12-05 auch dauerhaft auf den Buds:** „Auf die Buds schreiben“ speichert einen EQ auf Platz 1–4 (eigener Platz, sonst ein freier, sonst wählt der Nutzer, welcher ersetzt wird) und aktiviert ihn (`PEQSlots`, `BudsSession.readSlots/saveSlot/resetSlot/selectSlot`, Details `docs/protocol.md` → "Save" in Flycc). Gespeichert wird die eingepasste Kurve samt Master-Gain zum Pegelausgleich. Auf den Buds liegt kein Name, nur die Kurve. Flycc Android hat nur eine Airoha-Entwickleransicht (10 Zeilen Freq/Gain/Q), kein Vorbild für die einfache Ansicht
- Grafischer EQ mit ziehbaren Punkten (Stil: Apple-like, Material-artige Kurve)
- Eigene Presets lokal speichern, Import von AutoEQ-Parametrik optional
- Vor dem Schreiben: Werte auf das vom Chip unterstützte Maximum begrenzen (Bänderzahl, Gain-Range)

### Phase 5 – Presets teilen (QR-Code + Datei)
**Stand 2026-12-04:** Format und Codec fertig (`SharedPreset` in RaceKit, Spezifikation `shared/preset-format.md`, Tests für Round-Trip und manipulierte Eingaben). Teilen-Panel (`FlyEQ/Sources/Sharing/`): bewegter Farbverlauf (MeshGradient, 8 Themen), Name/Autor, Karte als PNG (1080 × 1800), `.flyeq`-Datei, Link; QR-Code mit Fehlerkorrektur H und FlyEQ-Zeichen in der Mitte (Decodierung des exportierten Bildes geprüft). Import über `flyeq://`-Link (Kamera-App) und `.flyeq`-Datei mit Vorschau und Bestätigung. iOS: Import-Menü (Dateien, QR-Scan mit VisionKit, Bild aus Fotos). Mac: „Preset importieren …“ im Menü (Webcam-Scan als Glas-Seite, Datei oder Bild mit QR über Vision) und Drop auf das Menüleisten-Symbol oder das offene Menü.

Ziel: Nutzer exportieren ihre Custom-EQ-Presets und laden fremde Presets, etwa aus Reddit-Posts.

**Format**
- Ein Preset beschreibt nur **EQ-Parameter**: Name, Autor (optional), Ziel-Chip (`AB1571`), Formatversion, Preamp, Bänder (Typ, Frequenz, Gain, Q).
- **Niemals rohe RACE-Bytes im Preset.** Die App baut die Befehle immer selbst aus den Parametern. So kann eine geteilte Datei keine gefährlichen Befehle (Flash, OTA) an die Buds schicken.
- Datei: JSON mit eigener Endung `.flyeq`, als eigener UTType registriert, damit sie sich aus Dateien, AirDrop oder Messenger direkt in der App öffnet (iOS und macOS).
- QR-Code / Link: kompakte Binärkodierung (Versions-Byte + gepackte Bänder) → Base64URL → `flyeq://preset?d=…` (optional zusätzlich als Universal Link). Daten so klein halten, dass der QR-Code gut scannbar bleibt.

**Import (Validierung ist Pflicht)**
- Formatversion und Ziel-Chip prüfen, bei Abweichung warnen.
- Alle Werte auf die vom Chip erlaubten Bereiche begrenzen (Bänderzahl, Frequenz, Gain, Q), ungültige Presets ablehnen.
- Vor dem Anwenden eine Vorschau der Kurve zeigen, erst nach Bestätigung schreiben.

**UI**
- Teilen über das Share-Sheet: Datei, QR-Bild, Link.
- iOS: QR-Scan mit VisionKit (`DataScannerViewController`) und Import aus der Fotomediathek (Screenshot von Reddit). macOS: Datei öffnen, Drag & Drop, QR aus Bild erkennen (Vision).
- Tests: Round-Trip (Export → Import ergibt dasselbe Preset), kaputte und manipulierte Eingaben.

---

## Repo-Struktur

```
captures/         # .pklg-Mitschnitte, NOTES.md, live-*.jsonl-Logs, Settings-Backups
docs/protocol.md  # verifizierte Befehle, Payloads, freigegebene Writes, offene Fragen
shared/fixtures/  # gemeinsame Testvektoren (Python-CLI, RaceKit/Swift, Web-Prototyp)
shared/preset-format.md  # Spezifikation .flyeq / QR-Kodierung
tools/            # Python: parse_pklg.py, race_cli.py (+ Tests, .venv, requirements.txt)
RaceKit/          # Swift Package (iOS + macOS)
FlyEQ/            # SwiftUI-Multiplatform-App (iOS + macOS)
android/          # Android-App (Kotlin/Compose): race/ = Protokoll (Spiegel von RaceKit), app/ = UI
web/              # verworfen: Web-Bluetooth-Prototyp, nur noch Referenz
```

## Veröffentlichung
- **Open Source auf GitHub**, Lizenz **GPL-3.0** (entschieden 2026-12-03, `LICENSE`). Grund: Die PEQ-Koeffizienten stammen aus dem Port von PairFree (GPL-3.0), siehe `tools/airoha_peq.py`. Credits im README. Kein regulärer App Store (GPL-Konflikt), nur Sideloading und AltStore
- **iOS:** fertige IPA in den GitHub Releases zum Sideloaden über AltStore Classic / SideStore (gratis, 7-Tage-Neusignierung, max. 3 Apps mit freier Apple-ID). Optional eine AltStore-Source-JSON im Repo, damit Updates direkt in AltStore erscheinen
- **macOS:** `.app` als ZIP/DMG in den GitHub Releases. Ohne Developer-Account unsigniert bzw. ad-hoc signiert: Gatekeeper blockiert beim ersten Start, Nutzer öffnen sie über Systemeinstellungen → Datenschutz & Sicherheit → „Trotzdem öffnen“. Im README erklären. Optional Homebrew-Cask
- **Später, falls die Community wächst:** Apple Developer Program (99 €/Jahr) → macOS mit Developer ID signieren + notarisieren (kein Gatekeeper-Problem), iOS über AltStore PAL (notarisiert, kein 7-Tage-Limit)
- **Naming:** kein „AirPods“, kein Apple-Logo oder SF-Pro-Font, keine Apple-Produktfotos in README, App oder Screenshots. Neutral als „Controller für Airoha-Earbuds (AB157x)“ beschreiben

## Referenzen
- ERNW race-toolkit: github.com/auracast-research/race-toolkit
- ERNW Whitepaper 74 „Bluetooth Headphone Jacking: Airoha RACE Vulnerabilities“
- sonabud (Android, Airoha/Flycc, an AB1571AM verifiziert): github.com/cherifad/sonabud, besonders `PROTOCOL.md` Abschnitt 11
- PairFree (Android, Airoha-Route mit Custom EQ): github.com/Omega-Destroyer/PairFree
- BudsBar (RACE über BLE, Electron/Swift-Tests): github.com/MonuChaudhary14/BudsBar
- AirReps156X (Android, Airoha-SDK, PEQ): Paket `com.airoha.utapp.sdk`
- Chromium Web Bluetooth am Mac: `device/bluetooth/bluetooth_classic_device_mac.mm`, `content/browser/bluetooth/bluetooth_device_chooser_controller.cc` (crbug.com/41322850)

## Offene Fragen
- Custom EQ: Weicht das PEQ-Format im Airoha-SDK auf AB157x von älteren Plattformen ab? Im dekompilierten SDK nach plattformabhängigen Verzweigungen suchen (157x / 1571).
- Wie viele EQ-Bänder unterstützt der Chip, parametrisch oder fest?
- Andere Chips: AB157x getestet; andere Chips mit Flycc-Settings-Layout experimentell (Schreiben mit Zurücklesen), sonst Nur-lesen-Modus. Diagnose-Export (nur lesen) sammelt Daten zum Freischalten. Geführter Funktionstest (`FlyEQ/Sources/FunctionTest/`, Angebot im Setup und in den Einstellungen): jeder Schritt vom Nutzer gestartet, nur bereits freigegebene Befehle, Zustand sichern → setzen → zurücklesen → am Ende zurückstellen; bei Nur-lesen-Chips nur Beobachten. Ergebnis + Antworten (Ja/Nein/Weiß nicht) landen im Diagnose-Export, nichts wird automatisch gesendet. Flash-Schreibwege des SDK (AB155x/1562) erst nach passendem Export. Welche Preset-Namenstabelle Flycc wann nutzt, ist offen (siehe `docs/protocol.md` → "Chip tiers, diagnostics export and SDK commands of other chips").
- Bedeutung des Zusatzbytes in der Antwort auf `0F 0A` (EQ setzen)?
- Wozu dient die dritte Characteristic `…-3041-…`?
- Touch-Belegung und ANC-Abgleich links/rechts: Flycc blendet beides auf AB1571AM aus, also kein Mitschnitt möglich und vermutlich nicht unterstützt. Nur angehen, wenn jemand mit anderen Buds die Optionen in Flycc Android sieht und einen HCI-Snoop-Log schickt. Druck-Empfindlichkeit und Tempo sind erledigt (2026-12-05).
- Huilian-Earbuds (StarFun-App, eigenes `C0`-Protokoll, kein RACE): werden erkannt und als „noch nicht unterstützt“ markiert, Android bietet einen Lesetest (nur `C0 03/05/09/59`). Steuerung erst nach Tests an echten Huilian-Buds. Der iOS/Mac-Weg läuft vermutlich über GATT (`FFF0`/`fff00000-…`), siehe `docs/protocol.md` → „Huilian earbuds“ und „Chip landscape of the clones“.
- HR-Builds (Airoha 1562/1563, BullSuper-App, AT-Text-Befehle): Android bietet bei passendem Chipnamen + SPP die Prüfung `AT+CB` an (freigegeben 2026-12-05, nur lesen), an echten HR-Buds ungetestet. Steuerung erst nach Berichten. Modell-Auswahl laut AirReps-Tabelle (`shared/fixtures/clone-models.json`, `CloneModels`) steht in Diagnose-Export und Funktionstest (iOS, Mac, Android) und landet als `model` im Bericht; schaltet nie Schreib-Befehle frei. Offen: Funktionstest-Schritte nach den erwarteten Funktionen ausrichten. Siehe `docs/protocol.md` → „HR builds“.
