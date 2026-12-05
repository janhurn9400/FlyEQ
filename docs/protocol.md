# RACE-Protokoll – FlyEQ (AB1571AM)

Status-Legende: **beobachtet** = einmal im Flycc-Mitschnitt gesehen, **Hypothese** = vermutet, noch nicht bestätigt.
Von uns gesendet wurden bisher **nur Lese-Befehle** (`0x2100` `09` und `0A`), mit `tools/race_cli.py` am 2026-12-03. Log: `captures/live-20261203-212938.jsonl`.

Quellen:
- **Mitschnitt** `captures/mitschnitt.pklg` (iOS/Flycc), Notizen in `captures/NOTES.md`
- **sonabud** `PROTOCOL.md` Abschnitt 11 (github.com/cherifad/sonabud, Stand 2026-12-02): Flycc 2.0.35 (Android) dekompiliert, an AB1571AM-Buds getestet. Wo es dem iOS-Mitschnitt widerspricht, gilt der Mitschnitt.

Mitschnitt-Details:  (2026-12-03, iPhone17,1 / iOS, Firmware der Buds `V310.1.705.59`), Notizen in `captures/NOTES.md`.

## Freigegebene Schreib-Befehle

Jeder Schreib-Befehl wird einzeln vom User freigegeben und in beiden Allowlists eingetragen: `RaceKit/Sources/RaceKit/OutgoingGuard.swift` und `tools/race_cli.py` (`check_outgoing`). Alles andere wird blockiert.

| Befehl | Frame | Freigegeben | Getestet an den Buds |
|---|---|---|---|
| Noise Control setzen | `05 5A 07 00 00 21 0F 09 00 00 <1–4>` | 2026-12-03 | **verifiziert 2026-12-03**: ANC→Transparenz→ANC hörbar, jeweils OK und Index 9 korrekt zurückgelesen, sonst keine Änderungen (`captures/live-20261203-215359.jsonl`) |
| EQ-Preset setzen | `05 5A 07 00 00 21 0F 0A 00 00 <0–4>` | 2026-12-03 | **verifiziert 2026-12-03**: Ultra Bass→Pure Voice→Ultra Bass hörbar, OK, Index 10 korrekt, danach Ausgangszustand (`captures/live-20261203-215642.jsonl`) |
| Custom EQ live (`0x0E03` DSP_REALTIME_PEQ, nur Echtzeit, kein NVKEY/Flash) | `05 5A <len> 0E 03 \| 00 \| Blöcke u16 \| 00 00 \| je Block: Rate-ID (1/2) u16, Shorts-Anzahl u16, Shorts` – nur aus `airoha_peq.py` gebaut, Guard prüft Struktur | 2026-12-03 | **verifiziert 2026-12-03**: 100 Hz +9 dB Q 0,7 angenommen (`05 5B 03 00 03 0E 00`, Status 00, nach 42 ms), hörbar. Settings-Array unverändert. Rückstellung über Preset-Wechsel OK, wirkt auf **beiden Seiten** (`captures/live-20261203-224610.jsonl`) |
| Trageerkennung, ANC-Filter, Low-Latency, Wind, Head Tracking, Conversation Awareness | `05 5A 07 00 00 21 0F <01/08/0B/10/14/21> 00 00 <wert>`, Werte: 01/0B/10 `00`/`01`, 08 `01–03`, 14 `01–03`, 21 `01` an / `02` aus | 2026-12-04 | **Vom User ohne vorherigen CLI-Test freigegeben** (Befehle aus Flycc-Mitschnitt bzw. sonabud). Die App liest nach jedem Setzen zurück (Index = Setting-ID, Hypothese) und meldet Abweichungen. Aus-Wert `02` für 0x21 unbestätigt (stand im Mitschnitt vor dem Einschalten im Array). CLI: `race_cli.py set-option` |

| Tastenempfindlichkeit L/R, Druck-Timing, Wind-Empfindlichkeit, Anruf beenden | `05 5A 07 00 00 21 0F <11/12/13/16/1A> 00 00 <wert>`, Werte: 11/12 `50–100` (%), 13 `(lang << 4) \| tempo` mit je 0–2, 16 `0–2`, 1A `0/1` | 2026-12-05 | **verifiziert 2026-12-05** im CLI (`tools/test_new_settings.sh`): je ein Byte an Index = ID geändert (17, 18, 19, 22, 26), Rückstellung ohne Abweichung zum Backup. Befehle aus dem Flycc-Android-Mitschnitt |

| Custom EQ auf Platz 1–4 speichern (wie Flycc „Save“): `0x0D00`, `0x0D01` Relay, `0x0A03 <len>`, `0x0A01` nur `0xEF00–03`, `0xEF10–13`, `0xE42C–2F`, `0xE402` (Gruppenliste), `0x09FD 00 <0xE42C–2F>`, `0x0900 00 00 <1–9>`, `0x0901 00 00` | Struktur je Schlüssel geprüft (`tools/peq_slots.py`, `check_slot_frame`), Daten nur aus Parametern gebaut. `0xE430` gesperrt | 2026-12-05 | **verifiziert 2026-12-05** (`race_cli.py peq-save --slot 1`): Platz 1 gesichert, Testkurve 1 kHz +8 dB geschrieben, auf Agent und Partner identisch zurückgelesen, Sicherung zurückgeschrieben und identisch zurückgelesen, Auswahl wiederhergestellt. Gruppenliste dabei nicht geschrieben (Platz belegt). Freier Platz 3 (`--new`): Gruppenliste auf 8 Einträge erweitert (Agent und Partner gleich, 60 Byte), Testkurve hörbar, danach flache Kurve, Platz bleibt in der Liste |

Test-Ablauf (`race_cli.py set-noise` / `set-eq`): Einstellungen lesen und nach `captures/settings-backup-*.hex` sichern → setzen → zurücklesen (Index 9) → mit dem Stand davor vergleichen → nach 10 s zurückstellen und wieder prüfen. `set-eq` meldet alle geänderten Bytes (auch Index 10), um die Position des Presets im Settings-Array zu finden. Das Rückstell-Preset kommt per `--back`.
Abweichung von CLAUDE.md Regel 3: Erster Test im CLI statt in der Web-App, weil Chrome am Mac nicht verbinden kann (siehe unten).

Freigegebene Lese-Befehle außerhalb von RACE (eigene Guards, nur auf Klick des Nutzers): Huilian `C0 03/05/09/59` (siehe „Huilian-Earbuds“), HR `AT+CB` (siehe „HR-Builds“).

## Verbindung vom Mac aus (verifiziert 2026-12-03)

- **CoreBluetooth (bleak) funktioniert**, auch während die Buds als Kopfhörer mit dem Mac verbunden sind.
- Die Buds sind dann **nicht in der BLE-Suche** sichtbar. Man findet sie nur über `retrieveConnectedPeripherals(withServices: [RACE-Service])`. Die iOS-App muss das genauso machen, und vermutlich macht Flycc es auch so.
- BLE-Name (GAP): `cc ultimate`. Der Name `JantschigPods` gehört zum Classic-/Audio-Teil.
- **Chrome (Web Bluetooth) am Mac scheitert** mit „Unsupported device“. Ursache laut Chromium-Quellcode (main, 2026-12):
  - `BluetoothClassicDeviceMac::CreateGattConnectionImpl` gibt fest `ERROR_UNSUPPORTED_DEVICE` zurück. Chrome kann am Mac kein GATT über Classic/BR/EDR.
  - Gekoppelte Classic-Geräte kommen über `IOBluetoothDevice pairedDevices` in die Liste, ihre UUIDs stammen aus SDP. Deshalb passt `JantschigPods` auf den Service-Filter.
  - Die Geräteauswahl ruft `retrieveConnectedPeripherals` **nicht** auf (`BluetoothDeviceChooserController::PopulateConnectedDevices`, TODO crbug.com/41322850). Sie zeigt nur werbende Geräte oder solche, die Chrome selbst schon verbunden hat.
  - Folge: Chrome funktioniert nur, wenn die Buds per **BLE werben** und man den LE-Eintrag wählt. Solange sie mit dem Mac verbunden sind, werben sie nicht (bleak-Scan: kein RACE-Advertising).
  - Offen: Werben die Buds per BLE, wenn sie nur mit dem iPhone (oder gar nicht) verbunden sind? Test: Am Mac trennen, dann `race_cli.py scan -v`.
- Characteristics im RACE-Service:
  - `43484152-2dab-3241-6972-6f6861424c45`: **TX** (write, write-without-response), Handle 82
  - `43484152-2dab-3141-6972-6f6861424c45`: **RX** (notify), Handle 84
  - `43484152-2dab-3041-6972-6f6861424c45`: notify + read, Handle 87, **Zweck unbekannt**
- MTU 515.
- Ohne die `0E`-Challenge antworten die Buds auf `09` und `0A`, und der Status-Push startet. **Die Challenge ist nicht nötig.**

## Transport iOS (beobachtet)

- BLE, Connection Handle `0x026`. Die Buds bewerben den Service `5052494D-2DAB-0341-6972-6F6861424C45` im Advertising (Name dort: `AirohaBLE`).
- iOS nutzt ATT über **dynamische L2CAP-Kanäle** (TX CID `0x0047`, RX CID `0x140B`), nicht über CID `0x0004`. Im ganzen Mitschnitt gibt es kein LE-Verbindungs-Event. Wahrscheinlichste Erklärung: **GATT über BR/EDR** (ATT über die klassische Audio-Verbindung, PSM 31). Die Buds müssen dafür nicht per BLE werben. Für Web Bluetooth und CoreBluetooth ist das egal, nur der Parser musste es berücksichtigen.
- ATT-Handles in diesem Mitschnitt:
  - `0x0053`: RACE-TX (iPhone → Buds), **Write Command** (ohne Response)
  - `0x0055`: RACE-RX (Buds → iPhone), Notification
  - `0x0056`: CCCD von `0x0055`. Flycc schreibt `00 00`, dann `01 00`.
- Handles können sich ändern, darum per Characteristic-UUID ansprechen, nicht per Handle.

## RACE-Framing (beobachtet, passt zu ERNW)

```
05 | type | len u16 LE | id u16 LE | payload        len = 2 + len(payload)
```
Flycc sendet `0x5A` (CMD), die Buds antworten mit `0x5B` (RSP). Auch die unaufgeforderten Status-Meldungen kommen als `0x5B`, nicht als `0x5D`.

## Verwendete RACE-IDs

| ID | Bedeutung | Status |
|---|---|---|
| `0x0D00` | Verfügbare Ziele/Rolle abfragen. CMD ohne Payload, RSP `05 06` | beobachtet |
| `0x0A00` | NVKEY lesen. Payload `key u16 LE, maxlen u16 LE` (`E8 03` = 1000). RSP `len u16 LE + Daten` | beobachtet, nur **Lesen** |
| `0x0E30` | unbekannt. CMD `00 01 00 00 00 00` → RSP `00 01 01 04 00 00 01 00 00 02` | beobachtet |
| `0x2100` | **Flycc-/Kunden-Befehle** mit eigenem Sub-Protokoll, siehe unten | beobachtet |

Die IDs aus sonabud (`0x0CD6` Akku, `0x0E06` ANC, `0x0901`) verwendet Flycc auf diesen Buds **nicht**.

### Gelesene NVKEYs (Init)

| Key | Antwort |
|---|---|
| `0x1002` | `"AB1571AM_Earbuds"` |
| `0x183D` | 48 Byte Binärdaten, enthält u. a. `0D 20 B6 12 33 11` (sieht nach BD-Adresse aus) |
| `0xFB14` | `25 03 19 AA` |
| `0xFC06` | `"V310.1.705.59"` (Firmware-Version) |

## Sub-Protokoll in `0x2100`

Das erste Payload-Byte ist ein Sub-Befehl.

sonabud dokumentiert zusätzlich die Reihenfolge: zuerst `09`, dann `0A`. Der `0D`-Status-Stream startet erst **nach** dem Lesen der Settings (`0A`).

### `0x0F`: Einstellung setzen (beobachtet + sonabud)

```
CMD: 0F <setting> 00 00 <wert>        (sonabud: Wert als u16 LE, Flycc/iOS sendet nur 1 Byte)
RSP: 0F <setting> 01 00 00 [extra]
```

| Setting | Funktion | Werte | Zeitpunkt im Mitschnitt |
|---|---|---|---|
| `0x09` | Noise Control | `01` Aus, `02` ANC, `03` Transparenz, `04` Adaptiv | 20:56:55 / 20:57:13 / 20:57:30 / 20:57:44 |
| `0x08` | ANC-Filter | `01` Traffic, `02` Indoor, `03` Meditation (Namen wie in Flycc; sonabud nennt `02` „Original“) | 20:58:08 / 20:58:27 / 20:58:50 |
| `0x21` | Conversation Awareness | `01` an (aus vermutlich `00`) | 20:59:06 |
| `0x0A` | EQ-Preset | `00` SL EQ, `01` Pure Voice, `02` Electric Sound, `03` HiFi, `04` Ultra Bass | 20:59:35 – 21:00:53 |
| `0x01` | Wearing Detection (Ohrerkennung) | `00` aus, `01` an | 21:01:15 |
| `0x0B` | Gaming-Modus | `00` / `01` | nur sonabud |
| `0x10` | Windgeräusch-Reduktion | `00` / `01` | nur sonabud |
| `0x14` | Head Tracking | `01` aus, `02` getrackt, `03` fix | nur sonabud |

Beim EQ enthält die Antwort ein zusätzliches Byte (Mitschnitt `52`, `51`, `51`, `52`, `53`; live zweimal `51`). Es ist **nicht** das neue oder alte Preset. Bedeutung unbekannt.

### `0x0D`: Status-Push, u. a. Akku (sonabud, passt zum Mitschnitt)

```
0D <event> <rechts> <links> <case> <flags>
```
- Live beobachtet: `0D 04 00` direkt nach dem Settings-Read, `0D 08 01` (Noise Control → Aus) bei Umschalten am Bud.
- Events: `00` Status, `05` Akku, `06` Deckel/Case, `07` Gaming-Modus, `08` ANC-Modus (dann `payload[2]` = Modus 1–4)
- Akku-Byte: Bit 7 = lädt, Bits 0–6 = Prozent
- `case`: wie die Bud-Bytes, Bit 7 = lädt, Bits 0–6 = Prozent. Live: `E3` = 99 %, lädt
- `flags`: Bit 7 folgt dem Deckel. `05` = zu, `85` = offen (beides beobachtet)
- Live verifiziert: `0D 00 5E 5F E3 85` → rechts 94 %, links 95 %, Case 99 % (lädt), Deckel offen. Passt zur macOS-Anzeige.
- Mitschnitt: `0D 00 5B 5E 01 05` → rechts 91 %, links 94 %, Case 1 %, Deckel zu. Case = Akku in % (macOS zeigte zur selben Zeit Case 1 %, L 95 %, R 94 %). Etwa alle 60 s, Werte sinken langsam.
- Ohrerkennung (Bud im Ohr) wird hier laut sonabud **nicht** gemeldet.
- Wichtig: Die Pushs kommen als Typ `0x5B` (Response), nicht als `0x5D`.
Bei der Init: CMD-Antwort `0D 04 00`.

### `0x0E`: Challenge/Response, vermutlich Authentifizierung (beobachtet)

```
CMD: 0E 02 01 00 <16 Byte Zufall>
RSP: 0E 02 01 00 <16 Byte>
```
Kommt als Erstes nach dem Lesen der NVKEYs. sonabud führt diesen Schritt **nicht** aus, und die Settings funktionieren dort trotzdem. Wahrscheinlich ist er also nicht nötig. Beim ersten Schreib-Test bestätigen.

### `0x09`: Geräteinfo (beobachtet)

Die letzten 4 Bytes der Antwort haben dasselbe Format wie der Status-Push (`rechts links case flags`). Live: `…64 64 4B 85` = R 100 %, L 100 %, Case 75 %, Deckel offen.

Laut sonabud lautet das Format `09 44 <prj> 56 49 43 <prj>`, bei uns ist `prj` = `45` (ergibt zufällig „DEVICE“).
`CMD: 09 44 45 56 49 43 45` → `RSP: 09 91 AD 63 63 21 00 1B 00 5C 5E 01 05` (enthält am Ende dieselben Bytes wie die `0D`-Statusmeldung).

### `0x0A`: Alle Einstellungen lesen (Hypothese)

`CMD: 0A` → 39 Byte Antwort: `0A 01 00 00 02 01 02 02 01 03 52 00 01 01 01 01 01 64 64 20 01 00 01 00 00 00 00 FF FF FF 01 FF FF 02 00 FF FF 00 FF`.
Aktueller Zustand aller Settings. Vergleich Mitschnitt (20:56) mit Live (21:29):
```
Index        0  1  2  3  4  5  6  7  8  9  10 11 ... 33
Mitschnitt   0A 01 00 00 02 01 02 02 01 03 52 00 ... 02
Live         0A 01 00 00 02 01 02 02 01 02 54 00 ... 01
```
Index 9 = Noise Control passt (`03` Transparenz → `02` ANC).
**Index 10 = EQ-Preset als `0x50 + Preset-Nummer`** (verifiziert 2026-12-03): SL `50`, Pure Voice `51`, Electric `52`, HiFi `53`, Ultra Bass `54`. Beim Setzen von Pure Voice wechselte nur dieses Byte `54→51`, beim Zurückstellen `51→54`.
**Korrektur 2026-12-05:** Das obere Nibble ist die Zahl der EQ-Gruppen (5 Werks-Presets + je ein gespeicherter Custom-Platz), das untere die gewählte Gruppe ab 0. Mit 4 Custom-Plätzen: HiFi `93`, Custom 2 `96`. `0F 0A <preset>` verlässt einen aktiven Custom-Platz (an den Buds geprüft).
Index 33 hat sich geändert, nachdem Conversation Awareness eingeschaltet wurde (noch unbestätigt).
 Laut sonabud steht der ANC-Filter an **Payload-Index 8** und der ANC-Modus an **Index 9** (Head Tracking 20, EMP 21). Im Mitschnitt: Filter `01`, Modus `03` (Transparenz). Hypothese: Index = Setting-ID. Für Index 10 (EQ) passt das nicht (`52`); klären.

## Ablauf beim Verbinden (Flycc, beobachtet)

1. CCCD `0x0056` ← `01 00` (Notifications an)
2. `0x0D00` Ziele
3. NVKEY `0x1002`, `0x183D` lesen
4. `0x2100 0E …` Challenge/Response
5. `0x0E30`
6. `0x2100 09 "DEVICE"`, `0x2100 0A` (Einstellungen)
7. NVKEY `0xFB14`, `0xFC06` (Firmware-Version)

## Weitere Hinweise aus sonabud

- Flycc unter **Android** nutzt SPP/RFCOMM, unter iOS (unser Mitschnitt) GATT. Bei sonabud kam ein GATT-Connect von Android aus nicht zustande. Für Web Bluetooth am Mac ist das das größte Risiko.
- Der Kanal ist exklusiv: Flycc darf nicht gleichzeitig verbunden sein.
- Ohne Aktivität antworten die Buds irgendwann nicht mehr. sonabud fragt deshalb alle 5 s ab.
- Umbenennen: `0x0A01` NVKEY `0xF203` (`03 F2` + Name). Find Me: `0x2C01`. Beides ist ein Schreib-Befehl, nur nach Freigabe.

## Offene Fragen

- Ist die `0E`-Challenge zwingend? sonabud sagt nein.
- Bedeutung des Zusatzbytes in der EQ-Antwort und von `01 05` im Status.
- **Custom EQ:** In Flycc gibt es nur Preset-IDs (`0F 0A`). Wo und wie die Band-Parameter liegen, ist weiter offen (Phase 1, SDK-Analyse).

## Custom EQ – Recherchestand (2026-12-03)

**Kurz:** Kein öffentliches Projekt hat einen Custom EQ an AB1571AM/Flycc-Buds geschrieben. Flycc auf iOS kennt nur Preset-IDs (`0x2100/0F 0A`). Der einzige bekannte Encoder ist PairFree, portiert aus der JBL-App, und laut dessen Doku nie an echter Hardware mitgeschnitten.

**PairFree** (`android/protocol/.../jbl/JblAirohaEq.kt`, `.../airoha/AirohaPeq.kt`, `docs/jbl/PROTOCOL.md` §11):
- Ablauf beim Schreiben:
  1. `0x0E2B`: UI-Daten und Peak
  2. `0x0E03`: Echtzeit-PEQ
  3. bei Earbuds `0x0D00`/`0x0D01`: an den Partner weiterleiten
  4. mehrere **`0x0A01`-NVKEY-Writes** (UI-Daten `EF00+slot`, Extra `EF10`, Peak `EF20`, Koeffizienten `coefBase+28+slot`, Gruppenliste)
  5. `0x09FD`: PEQ speichern
  6. `0x0900`: Gruppe wählen
- `0x0E03`-Payload: `00 | Blockzahl u16 LE | 00 00 | Blöcke`.
  - Block: `Rate-ID u16 LE` (1 = 44,1k, 2 = 48k, 5 = 88,2k, 6 = 96k) `| Anzahl u16 LE | Shorts LE`.
  - Die Koeffizienten (Biquads b0 b1 b2 a1 a2, Q23/Q22, Master-Gain Q26) rechnet das **Handy** aus, als Port von `libnative-peq.so`.
- 10 UI-Bänder: je enable, Typ (im Code immer 2), Frequenz, Gain, Bandbreite und Q als `int32 LE × 100`.
- Plattform-Logik: `AB157*` gilt dort als AB158x. Daraus folgen v3-Schlüssel (Audio-Pfad `E401`, Gruppen `E402`, Koeffizienten `E410`) und vier Sample-Raten. Für AB1571AM ist das **nicht verifiziert**.

**sonabud:** nur Preset-Auswahl (`0x0900 00 00 <n>`). Annex nennt `0x0E03` DSP_REALTIME_PEQ und `0x09FD` PEQ_SAVE_STATUS, ohne Payload. **BudsBar:** kein RACE (AA-Framing), nur Presets. **race-toolkit:** keine EQ-IDs.

**Bewertung nach den Regeln:**
- Der volle PairFree-Ablauf schreibt NVKEYs (`0x0A01`) und ist für unseren Chip nicht belegt. Er bleibt gesperrt (Regel 2).
- Kandidat für den ersten Test ist allein **`0x0E03` (Echtzeit)**. Ob er nur im RAM wirkt, ist offen. Freigabe erst nach SDK-Analyse (AirReps-APK) und Rückfrage.

**Nächste Schritte:**
1. ✅ `race_cli.py peq-read`: liest die PEQ-NVKEYs nur (`0x0A00`, bereits erlaubt) und sichert sie nach `captures/peq-nvkeys-*.json`. Klärt, ob es die alten oder die v3-Schlüssel gibt und wie die Koeffizienten-Blöcke aussehen.
2. AirReps156X-APK (Airoha-SDK) dekompilieren: `0x0E03`-Format, Verzweigungen für 157x, RAM vs. Flash.
3. Erst dann: Antrag auf einen `0x0E03`-Hörtest (flach → starker Bass-Boost → flach).

### Flycc Android 2.0.29 (APK-Analyse 2026-12-03)

- Paket `com.airoha.twshelper`: Airohas TWS-Helper-Demo unter dem Namen Flycc. Der Java-Code ist mit **360 Jiagu** gepackt (verschlüsselte DEX, `assets/libjiagu*.so`). jadx sieht nur den Stub, Befehlsbytes sind statisch nicht lesbar.
- Unverschlüsselt und ausgewertet: Ressourcen und native Bibliotheken.
- **Custom EQ existiert** (Layout `yfy_fragment_peq.xml`, Airoha-SDK-PEQ-Editor):
  - 1–10 Bänder, je Frequenz (Hz), Gain (dB) und Q.
  - Standardfrequenzen 200, 500, 400, 550, 770, 1000, 2000, 4000, 8000, 16000 Hz, Q jeweils 2.
  - Buttons: „Current“ (aktuellen EQ-Index lesen), „Set EQ“ (Index setzen), „Realtime“ (Parameter live an die Buds, zum Vorhören), „Save“ (Koeffizienten speichern und als EQ setzen), „EQ Disable“, „Save Peq Ui Data“, „Replace And Save Data“, „Reset EQ“.
  - Hinweis in der App: nur bei laufender Musik und mit beiden Ohrhörern.
- **10 EQ-Plätze bei AB157x** (`arrays.xml` → `EQ_Select_AB157X`): 0 Z/SL EQ, 1 Pure Voice, 2 Electric Sound, 3 HiFi, 4 Ultra Bass, **5–9 Customize 1–5**. Die Indizes 0–4 stimmen mit unserem verifizierten `0F 0A <n>` überein. Vermutung: Custom-Plätze sind Index 5–9. **Nicht getestet und nicht in der Allowlist.**
- **`libnative-peq.so`** (`Java_com_airoha_libNativePeq_NativePeq_*`, „AB1530/AB1550_PEQ Rev#21384“) rechnet die Koeffizienten aus:
  - Funktionen: `setParam` (FS, total_band, Mode), `setPeqPoint` (F, G, Q), `setLsfPoint`/`setHsfPoint`/`setXpfPoint` (Shelf- und Pass-Filter), `generateCofe`, `getCofeParam`, `changeRescaleCofe`, `generateFreqResp`.
  - Es ist dieselbe Bibliothek, die PairFree in `AirohaPeq.kt` portiert hat. Die Filtermathematik ist also bekannt.
- `libYfyDataCode.so`: Krypto des Herstellers (`yfyEncodeData`, `yfyGetProductSendCmd`), vermutlich für die `0E`-Challenge. Für den EQ nicht relevant.

**Folgerung:** Die Funktion gibt es und sie läuft über das Airoha-SDK. Wahrscheinlich wird sie über dieselben Befehle wie bei PairFree/JBL gesteuert (`0x0E03` Echtzeit, Speichern über NVKEY und `0x09FD`). Belegen lassen sich die genauen Bytes nur so:
1. **Android-HCI-Snoop-Log** beim Custom EQ in Flycc Android (eindeutig, ohne Entpacken)
2. die AirReps156X-APK (gleiches SDK, eventuell nicht gepackt)
3. dynamisches Entpacken (gerootetes Android, aufwendig)

### AirReps156X 1.5.0 / Airoha-SDK (APK-Analyse 2026-12-03)

Die APK ist nicht gepackt, der volle Quellcode ist lesbar. Relevante Klassen: `com.airoha.libpeq.AirohaPeqMgr`, `libpeq.stage.*`, `sdk.AirohaPEQControl`, `utapp.sdk.PeqFragment`.

**Echtzeit-EQ = ein einziger Befehl, kein Flash:**
- `AirohaPeqMgr.startRealtimeUpdate()` und `UpdateAndSavePeqData(…, save=false)` stellen **nur** `PeqStageRealTimeUpdate` in die Warteschlange.
- Alle NVKEY-Schritte (`0x0A01` WRITEFULLKEY, `0x0A03` RECLAIM, Subset, Audio-Pfad, `0x09FD` Save-Status, `0x0900`-Gruppenindex) laufen nur bei `save=true` („Save“-Button).
- **`0x0E03` DSP_REALTIME_PEQ**, Typ `0x5A`, Antwort `0x5B`. Erfolg bei Status `00` (`PeqStage.parsePayloadAndCheckCompeted`). Wird **nicht** per Relay `0x0D01` an den Partner geschickt, geht also nur an den Agent-Bud. Ob die Firmware den zweiten Bud mitzieht, ist offen und beim Hörtest zu prüfen.

**Payload `0x0E03`** (`PeqStageRealTimeUpdate.genCmd`, `CoefParamStruct.getRaw`, `Converter.shortToBytes` = LE):
```
00 | Anzahl Blöcke u16 LE | 00 00 | Block…
Block = Rate-ID u16 LE | Anzahl Shorts u16 LE | Shorts (je LE)
```
- Rate-IDs (`libpeq.constant.Rate`): 0 = 32k, **1 = 44,1k, 2 = 48k**, 3 = 16k, 4 = 8k, 5 = 88,2k, 6 = 96k. Standard im SDK: 44,1k und 48k (`initRateValueMap`), weitere aus den UI-Ext-Daten der Buds.
- Shorts aus `NativePeq` (`libnative-peq.so`): `setParam(0, fs, bandCount, mode=1, 0, 0)` → je Band `setPeqPoint(0, i, freq, gain, bw)` → `generateCofe` → `changeRescaleCofe(masterGain)` → `getCofeParam`.
  - Laut PairFree-Port (`AirohaPeq.kt`, GPL-3.0, gegen die Bibliothek geprüft): `[Bandzahl] + je Stufe b0 b1 b2 a1 a2 als int32 (Q23/Q22/Q23/Q22/Q23), High-Short zuerst` + Master-Gain int32 Q26.
  - Die Bibliothek normiert die Stufen auf Headroom; die Pegelreserve steckt im Master-Gain.

**Bänder** (`PeqBandInfo`, `AirohaPEQControl.genPeqUiDataStru`):
- bis 10 Bänder, nur Typ 2 (Peaking)
- `bw = freq / Q` (an `setPeqPoint` geht die Bandbreite in Hz)
- Gain **−12 … +12 dB**, Auflösung 0,01 dB (`PeqFragment.getGainProgressMax` = 24 / 0,01)
- In dieser SDK-Version gibt es 4 Custom-Plätze (Kategorie 101–104, Index 0–3); Flycc AB157x zeigt 5.

**Plattform:** keine 157x-Verzweigungen im PEQ-Code (die App stammt aus 2021). Abweichungen bei AB157x betreffen laut PairFree nur NVKEY-Nummern und Raten, also den Save-Pfad, nicht `0x0E03`.

**Vorschlag erster Schreib-Test (wartet auf Freigabe):**
- `race_cli.py peq-realtime`: `0x0E03` mit 1 Band (z. B. 100 Hz, +9 dB, Q 0,7) für 44,1k und 48k, Musik läuft.
- Danach flach zurück: 0 Bänder bzw. 1 Band mit 0 dB.
- Vorher Settings sichern, danach Settings und EQ-Preset zurücklesen (Regel 4).
- Prüfen: Hörbarer Unterschied? Beide Ohren? Bleibt der Effekt nach Preset-Wechsel oder Neustart bestehen?

### Umsetzung (2026-12-03)

- `tools/airoha_peq.py`: Python-Port von PairFree `AirohaPeq.kt` (GPL-3.0). **Bitgenau** gegen alle 30 Testvektoren der echten Bibliothek (`shared/fixtures/airoha-peq-vectors.json`). Baut den `0x0E03`-Payload für 44,1k und 48k.
- `race_cli.py peq-realtime`: Hörtest mit einem Band (Standard 100 Hz, +9 dB, Q 0,7).
  - Ablauf: Settings sichern → `0x0E03` → Status prüfen → Settings vergleichen → Rückstellung über das Preset (Nachbar-Preset, dann wieder das aktuelle; beides freigegebenes `0F 0A`).
  - Beispiel-Frame (71 Byte): `05 5A 43 00 03 0E 00 02 00 00 00 01 00 0D 00 01 00 90 6B 00 22 41 96 00 26 F3 67 00 11 C8 80 00 BE 75 7E 00 21 CF 04 00 E9 02 00 0D 00 01 00 90 6B 00 22 1B 96 00 BA 3D 68 00 0F B8 80 00 46 95 7E 00 09 CE 04 00 D5`
- Guard: `0x0E03` ist nur mit `PEQ_REALTIME_APPROVED = True` erlaubt, und dann nur strukturell gültig: Typ `0x5A`, 1–2 Blöcke, Raten-IDs 1/2 ohne Doppelte, 1–10 Bänder, Short-Anzahl = 3 + 10 × Bänder, keine überzähligen Bytes. **Freigegeben 2026-12-03** (Hörtest steht aus).

### Hörtest 1 (2026-12-03, 22:46)

- Buds: Antwort `05 5B 03 00 03 0E 00` → **Status 00, angenommen**. Bass hörbar stärker.
- Das Settings-Array bleibt unverändert, auch Index 10 (Preset) bleibt `52`. Der Echtzeit-EQ taucht dort also nicht auf.
- Beobachtung des Users: Auch Stimmen wurden lauter und präsenter. Zwei mögliche Ursachen:
  1. Q 0,7 ist breit. Rechnerisch +4,3 dB bei 200 Hz, +3,0 dB bei 250 Hz, +1,3 dB bei 400 Hz. Das ist der Grundton- und Wärmebereich von Stimmen.
  2. Der Echtzeit-EQ **ersetzt** wahrscheinlich die Preset-Kurve (vorher Electric Sound), statt sich darüber zu legen. Was das Preset an Mitten absenkt, fällt dann weg.
- Klären mit Test 2: `peq-realtime --gain 0` (flache Kurve). Klingt das anders als Electric Sound, ersetzt der Befehl das Preset.
- Beide Seiten: **ja** (User, 2026-12-03). Die Firmware übernimmt den EQ für den Partner, ein Relay ist nicht nötig.

### Hörtest 2 (2026-12-03): flache Kurve

- `peq-realtime --gain 0` (1 Band, 0 dB) **ändert den Klang** gegenüber Electric Sound.
- **Ergebnis: `0x0E03` ersetzt die aktive Preset-Kurve, es addiert nicht.**

Folgen für die App:
- Ein Custom EQ ist immer die komplette Kurve, ausgehend von flach.
- „Flach“ (0 dB) ist ein eigener, neutraler Klang, kein „Preset aus“.
- Zurück zu einem Preset: Preset neu wählen (`0F 0A`). Steht schon dasselbe Preset, erst über ein Nachbar-Preset wechseln.
- Nachbilden lassen sich die Presets nicht; ihre Kurven sind unbekannt (liegen in den PEQ-NVKEYs, siehe `peq-read`).

### Hörtest 3 (2026-12-03): Frequenz und Vorzeichen mit Testtönen

`captures/testtoene.wav` (`tools/make_test_tones.py`): 100 Hz, 1 kHz und 6 kHz im Wechsel, −24 dBFS, 48 kHz. Rechnerisch ändert jeder Test nur seinen Ton um ±12 dB, die anderen um 0,0 dB.

| Test | Band | Erwartung | Ergebnis |
|---|---|---|---|
| A | 1 kHz, +12 dB, Q 4 | nur der mittlere Ton lauter | ✅ wie erwartet |
| B | 100 Hz, −12 dB, Q 2 | nur der tiefe Ton leiser | ✅ wie erwartet |
| C | 6 kHz, +12 dB, Q 4 | nur der hohe Ton lauter | ✅ wie erwartet |

**Damit ist `0x0E03` vollständig verifiziert:** Frequenzen, Vorzeichen und Gain werden so ausgeführt wie berechnet, auf beiden Seiten.


### Werks-Abstimmung (peq-read, 2026-12-04)

`race_cli.py peq-read` (nur `0x0A00`, lesen) an den Buds. Ergebnis: `captures/peq-nvkeys-20261204-004104.json`, Testdaten in `shared/fixtures/stock-presets-ab1571.json`.

- Die Buds nutzen die **v3-Schlüssel**: Audio-Pfad `0xE401`, Gruppenliste `0xE402`, Koeffizienten **`0xE410 + Preset`** (0–4). Die alten Schlüssel (`0xF2xx`) und die Custom-Plätze (`0xE42C`, `0xEF00`, `0xEF20`) sind leer (3 Byte `00 00 00`).
- NVKEY-Inhalt = `Länge u16 | Blockzahl u16 | 00 00 | Blöcke`, Blöcke exakt wie im `0x0E03`-Payload (Rate 1 = 44,1k, Rate 2 = 48k, Shorts `[n, b0 b1 b2 a1 a2 …, Master-Gain]`). Koeffizienten dekodiert mit b0/b2/a2 = int32/2³¹, b1/a1 = int32/2³⁰, Gain = int32/2²⁶, Nenner `1 + a1·z⁻¹ + a2·z⁻²`.
- Stufen je Preset: SL EQ 10, Pure Voice 10, Electric Sound 9, HiFi 7, Ultra Bass 2. Master-Gain −4 bis +0,2 dB.
- Gruppenliste `0xE402`: 5 Gruppen; Preset 0 und 1 haben je einen zweiten Eintrag (`0xE42A`, `0xE42B`, Audio-Pfad 1).
- **Pfad 1 gelesen (2026-12-04, `captures/peq-nvkeys-20261204-012719.json`):** `0xE42A` und `0xE42B` sind identisch, je 2 Blöcke (44,1k/48k) mit **einer** Stufe plus Master-Gain +1,5 dB. Zusammen ergibt das exakt 0 dB auf allen Frequenzen, also eine neutrale Platzhalter-Stufe. Wann Pfad 1 aktiv ist (eigene Nutzer-Stufe, anderes Audio-Szenario), ist offen.
- **Nicht nutzbar für einen Nutzer-EQ „obendrauf“:** Das Airoha-SDK schreibt im `0x0E03`-Payload das erste Byte fest als `00` (`PeqStageRealTimeUpdate.genCmd`), einen Pfad-Parameter gibt es dort nicht. Pfad 1 ließe sich nur über das Speichern per NVKEY ändern (`PeqStageReclaimNvkey`, `SavePeqPath`), das bleibt gesperrt. Custom EQ bleibt daher Werkskurve + Nutzerkurve per Fit über `0x0E03`.
- **Klang:** SL EQ (Standard) senkt Bass/Grundton gegenüber den Höhen um rund 10 dB (tiefster Punkt 100–250 Hz) und hat eine Senke bei 4–6 kHz. Ultra Bass hat nur 2 Senken (200 Hz, 5 kHz): Der rohe Treiber ist stark bass-/grundtonlastig. Deshalb klingt ein Custom EQ ohne Basis dumpf – `0x0E03` ersetzt diese Abstimmung.
- **Folgerung:** Custom EQ = Werkskurve + Nutzerkurve, per Fit auf ≤ 10 Peaking-Bänder (Prototyp: SL EQ allein RMS 0,33 dB, mit Nutzer-Reglern 0,1–0,6 dB RMS, max. 2 dB bei extremem Zickzack). Gesendet wird weiter nur der freigegebene `0x0E03` mit Parametern im SDK-Rahmen.


### Abgleich mit Flycc Android (HCI-Snoop, 2026-12-05)

Mitschnitt von Flycc 2.0.29 auf einem Android-Handy (LineageOS 23.2, `adb bugreport`, Parser `tools/parse_btsnoop.py`).
- Flycc Android spricht RACE über **RFCOMM/SPP** (Classic), nicht über GATT. Framing und IDs sind dieselben.
- „Realtime“ im Custom-Editor sendet `0x0E03` mit zwei Blöcken, **48 kHz zuerst**, dann 44,1 kHz (wir: umgekehrt, der Chip nimmt beides an).
- Die Custom-Ausgangskurve ist **flach**: 10 Bänder 32, 64, 125, 250, 500 Hz, 1, 2, 4, 8, 16 kHz, 0 dB, Q 2, Master 0 dB. Kein Aufbau auf dem gewählten Preset.
- **Bitgenau:** `airoha_peq.realtime_payload` mit denselben Werten und Rate-Reihenfolge (48k, 44,1k) ergibt für flach, 250 Hz +8 dB Q 2 und 250 Hz +8 dB Q 1 exakt Flyccs 425 Bytes. Bei krummen Werten (8,1 dB) rechnet Flycc mit Float32: Mit auf Float32 gerundeten Eingaben ist auch das identisch, sonst weicht ein Byte (LSB) ab.
- „Realtime“ schreibt keinen NVKEY.

#### „Save“ in Flycc (Mitschnitt 2026-12-05, 9 Bänder: 32 Hz −3 dB Q 2, 1 kHz +5 dB Q 1, 8 kHz −6 dB Q 3)

**Nur beobachtet, nicht freigegeben.** Flycc schreibt beim Speichern NVKEYs, jeweils erst an den Partner-Bud (Relay `0x0D00` Partner abfragen → `0x0D01` `05 06 <inneres RACE-Frame>`), dann an den eigenen. Vor jedem Write `0x0A03 <Länge u16>` (Antwort `01`), dann `0x0A01 <NVKEY u16> <Daten>`:
1. `0x0E03` wie bei Realtime (unser Payload: bitgenau).
2. `0xEF00` Custom-UI-Daten, 185 Byte: `01 00 00 00 00`, dann 10 Datensätze à 18 Byte `<Typ 00 01 02 | 00 00 02> | Freq×100 u32 | Gain×100 i32 | Bandbreite×100 u32 | Q×100 u16 | 00`. Nicht genutzte Bänder: Typ `00 00 02`, Rest 0. **Kein Name** auf den Buds, der Name liegt nur in der App.
3. `0xEF10` Custom-Extra: `65 00 00 00 06 00 00 00 44 ac 00 00 09 00 00 00 00 00` (Gruppe 6, 44100 Hz, 9 Bänder; `0x65` unklar).
4. Liest `0xE401` (Pfad) und `0xE402` (Gruppenliste).
5. `0xE42C` Custom-Koeffizienten (384 Byte) = `0x0E03`-Payload ohne das führende `00`.
6. `0xE402` Gruppenliste neu: 6 statt 5 Gruppen, neuer Eintrag `2c e4` (Länge `0x2E`).
7. `0x09FD 00 2c e4` (vermutlich: PEQ-Gruppe neu laden), dann `0x0900 00 00 06` = Gruppe 6 aktiv, `0x0901 00 00` liest sie zurück (`00 00 00 06`).

**Zweiter Platz (Mitschnitt 2026-12-05, „Customize 2“, 10 Bänder, 125 Hz +4 dB):** gleiche Abfolge mit `0xEF01`, `0xEF11` (`66 00 00 00 07 …`, 10 Bänder), `0xE42D` (424 Byte), `0xE402` mit 7 Einträgen (+ `2d e4`), `0x09FD 00 2d e4`, `0x0900 00 00 07`. Schema für Platz n = 0…4: UI `0xEF00+n`, Extra `0xEF10+n` (erstes Byte `0x65+n`, Gruppe `6+n`), Koeffizienten `0xE42C+n`, Auswahl `0x0900 00 00 <6+n>`. Erneutes Speichern desselben Platzes überschreibt ihn, die Gruppenliste bleibt gleich lang. Flycc kann Plätze weder löschen noch umbenennen: Es gibt 5 feste Plätze „Customize 1–5“, die man nur überschreibt. Die Gruppenliste `0xE402` wächst also nur und wird nie gekürzt.

Danach wechselt Flycc zwischen Preset und gespeichertem Custom nur noch per `0x0900 00 00 <Gruppe>` (3 = Preset, 6 = Custom), ohne `0x0E03`. Der gespeicherte Custom EQ liegt also im Flash der Buds und bleibt erhalten.

**Plätze am echten Gerät gelesen (2026-12-05, `peq-read`):** Platz 1 und 2 belegt (Flycc-Tests), 3 und 4 frei (`0xEF02/03`, `0xE42E/2F` = `00 00 00`, `0xEF12/13` mit Standardwerten). **`0xE430` ist kein freier Platz:** dort liegt eine flache 1-Band-Kurve (200 Hz, 0 dB) für 4 Raten, `0xEF14` fehlt. FlyEQ nutzt deshalb nur **Platz 1–4**.

**RaceKit (2026-12-05):** `PEQSlots` + `BudsSession.readSlots/saveSlot/resetSlot/selectSlot`, Allowlist wie im CLI. Mit `racekit-demo slot-test 4` an den Buds geprüft (Partner + Agent zurückgelesen, danach flach). FlyEQ speichert die Kurve, die es auch live sendet (Werks-Basis + eigene Bänder, eingepasst), samt Master-Gain zum Pegelausgleich; Flycc speichert Master 0. Ein gespeicherter Master von −4 dB wurde angenommen und identisch zurückgelesen.

Für FlyEQ heißt das: Ein dauerhafter Custom EQ wäre machbar, braucht aber NVKEY-Writes inkl. der Gruppenliste `0xE402` (Fehler dort können die Presets unbrauchbar machen). Nur nach Freigabe, vorher Sicherung aller betroffenen NVKEYs, erst im CLI testen (Regeln 2–7).

### Weitere Settings aus Flycc Android (Mitschnitt 2026-12-05)

Alle über `0x2100 / 0F <id> 00 00 <wert>`, Antwort `0F <id> 01 00 00`. **Index im Settings-Array = Setting-ID** ist damit bestätigt (Array nach dem Test, Byte 0 = `0A`: 0x11/0x12 = `4B`, 0x13 = `20`, 0x16 = `02`, 0x1A = `00`, 0x02 = `01`). **Nur beobachtet, nicht freigegeben.**

| ID | Funktion | Werte |
|---|---|---|
| `0x02` | Voice Control | `01` an (danach trennen die Buds kurz und verbinden neu) |
| `0x11` | Tastenempfindlichkeit links | Prozent als Byte, `4B` = 75 % (Standard, „Reset“) |
| `0x12` | Tastenempfindlichkeit rechts | wie links |
| `0x13` | Druck-Timing | Low-Nibble Druckgeschwindigkeit (0 schneller, 1 mittel, 2 langsamer), High-Nibble langes Drücken (0 kürzer, 1 mittel, 2 länger) |
| `0x16` | Empfindlichkeit Windgeräusch | 0 niedrig, 1 mittel, 2 hoch |
| `0x1A` | Anruf beenden | 0 Klick, 1 Doppelklick |

Array-Bytes mit Wert, aber noch ohne bekannte Funktion (Kandidaten, nicht ausprobieren): 3, 4–7, 12–15, 21, 23–25, 30, 34, 37. `FF` = vermutlich nicht unterstützt.

### Funktionsumfang der Flycc-Familie (Ressourcen Flycc Android 2.0.29, sonabud, 2026-12-05)

Aus `res/layout/fragment_setting.xml` und `res/values/arrays.xml` (unverschlüsselt). Flycc blendet je nach Modell Abschnitte aus; auf AB1571AM sichtbar waren nur ein Teil. Die Setting-IDs der ausgeblendeten Funktionen sind **unbekannt** (Code ist gepackt), nicht ausprobieren.

- **Noise Control:** Aus / ANC / Transparenz / Adaptiv, „Vivid transparent“, ANC-Filter (`ANC_7X_Select`: traffic, Original, meditation).
- **Gedrückt halten (Drucksensor) links/rechts** (`PressSensor_Control_Pro2`): Voice Control, ANC/Tran., ANC/Off/Tran., Off/Tran./Adap., Off/Adap./ANC, Tran./Adap./ANC, Off/Tran., Off/Adap., Off/ANC, Tran./Adap., Adap./ANC, Off/Tran./Adap./ANC.
- **ANC-Taste** (`anc_button_select`): ANC/Off, Transparent/Off, ANC/Transparent, ANC/Off/Transparent.
- **Tippen per Beschleunigungssensor** (G-Sensor) links/rechts: Doppeltippen (Voice Control, Play/Pause, Next, Previous, aus), Dreifach (Noise Control-Varianten bzw. Next/Previous), Fünffach (Game Mode an/aus).
- **Trageerkennung** mit Empfindlichkeit links/rechts (Reset), „Intelligent wearable linkage“ (Sensoren nur im Ohr aktiv).
- **Head Tracking** (ID 20, sonabud verifiziert), Gyro-Kalibrierung, **Kopfgesten** (Nicken = annehmen, Schütteln = ablehnen).
- **Conversation Awareness** (ID 33), **Windgeräusch** (ID 16, Empfindlichkeit ID 22), **Game Mode** (ID 11).
- **EMP (Enhanced Multi Point):** Modus Smart/Normal, „EMP Start“ (zeitlich begrenzt). sonabud: Array-Index 21 = EMP-Modus.
- **Ladecase-Töne** an/aus (wirkt erst nach Herausnehmen und Zurücklegen bei offenem Deckel).
- **Links/rechts automatisch tauschen**, Voice Control (ID 2), Anrufsteuerung (ID 26), Flycc-Popup.
- **Find Me** (`0x2C01 01 01 02` / `00 00 02`, sonabud), Umbenennen (NVKEY `0xF203`, sonabud).
- Nur Over-Ear „Max“: Digital Crown, Farbstil. Engineering-Modus (Passwort, ANC-Dumps, Antennentest): nicht anfassen.

Kandidaten im Array (nur Hypothesen, Zuordnung per Mitschnitt oder Beobachten): Paare L/R wie 0x11/0x12 liegen nebeneinander, also z. B. 4/5, 6/7, 12/13, 14/15, 23/24 für Drucksensor-, G-Sensor- oder Trage-Empfindlichkeit L/R.

## Chip-Erkennung und andere Earbuds (2026-12-04)

- Beim Verbinden liest RaceKit (nur `0x0A00`) NVKEY `0x1002` (Chipname, ASCII, hier `AB1571AM_Earbuds`) und `0xFC06` (Firmware, hier `V310.1.705.59`).
- **Schreiben nur bei verifiziertem Chip:** `ChipInfo.verifiedFamilies = ["AB157"]`. Getestet ist AB1571AM; Flycc (`EQ_Select_AB157X`) und das Airoha-SDK behandeln die AB157x-Familie gleich. Bei anderem oder unlesbarem Chip wirft `BudsSession` vor jedem Schreib-Befehl `BudsError.unverifiedChip`, die App zeigt einen Nur-lesen-Hinweis. Werkskurven (`0xE410+n`) werden dann nicht gelesen.
- Demo: Startargument `-demoChip AB1565` simuliert nicht verifizierte Earbuds.

**Preset-Namen in Flycc Android 2.0.29** (`res/values/arrays.xml`). Die Buds kennen nur Index 0–4, die Namen setzt die App je nach Produkt:

| Tabelle | 0 | 1 | 2 | 3 | 4 |
|---|---|---|---|---|---|
| `EQ_Select` (Standard) | Live Show | Cinema Stereo | Stage Rhythm | Classic | POP |
| `EQ_Select_AB157X` | Z EQ | Pure Voice | Electric Sound | HiFi | Ultra Bass |
| `EQ_Select_SL` (unsere Buds) | SL EQ | Pure Voice | Electric Sound | HiFi | Ultra Bass |
| `EQ_Select_SPEC` | Z EQ | Pure | Stage Rhythm | Classic | POP |
| `EQ_Select_YHZY` | Z EQ | Cinema Stereo | Stage Rhythm | Classic | POP |
| `EQ_Select_FYSX_Gbuds` | X EQ | Cinema Stereo | Stage Rhythm | Classic | POP |
| `EQ_Select_FYSX_Greenbuds` | X EQ | Stage Rhythm | Cinema Stereo | Classic | POP |
| `EQ_Select_UF_Gbuds` | X EQ | Bass | Live | Pure Voice | POP |

Welche Tabelle Flycc wählt, entscheidet der mit 360 Jiagu verschlüsselte Code; statisch nicht lesbar. Vermutlich über die Projekt-/Modell-Bytes der `0x2100/09`-Antwort oder den Gerätenamen.

**Befehle anderer Chips:** Die Befehlslogik von Flycc Android ist verschlüsselt, daraus lässt sich nichts 1:1 übernehmen. Für AB156x gibt es nur statische Analysen des Airoha-SDK (sonabud: `0x0E06` ANC, `0x0CD6` Akku), nie an echter Hardware geprüft. Nach Regel 3 kommen sie erst nach einem Test an solchen Earbuds in die Allowlist.

**Airoha-SDK (AirReps156X, unverschlüsselt) als Quelle für andere Chips:** `com.airoha.sdk` kennt die Chip-Typen AB155x, AB1562 und AB1568 (AB157x/AB158x laufen laut sonabud über den 1568-Zweig) mit je eigener `DeviceControl`-Klasse: ANC, EQ, Touch an/aus, Ohrerkennung an/aus, Auto-Power-Off, Tastenbelegung (Key-Map), Share-Mode. Der 1568-Zweig nutzt dafür `RACE_GET/SET_MMI_COMMON_CONFIG`. Das ist eine brauchbare Quelle für andere Earbuds und für unsere offenen P2-Features (Touch-Belegung). Alles davon ist **nicht an echter Hardware geprüft**. Nach Regel 3 und 6 erst mit Freigabe und CLI-Test.

## Chip-Stufen, Diagnose-Export und SDK-Befehle anderer Chips (2026-12-04)

**Stufen** (`BudsSession.writeAccess`):
- `verified`: Chipname beginnt mit `AB157` (getestet an AB1571AM). Alles freigeschaltet, Werkskurven werden gelesen.
- `experimental`: anderer Chip, aber die `0x2100/0A`-Antwort hat das Flycc-Layout (`DeviceSettings.looksLikeFlycc`: ≥ 34 Byte, Noise Control und EQ-Preset lesbar). Schreiben erlaubt, jede Änderung wird zurückgelesen. Preset-Namen neutral („Preset 1–5“), weil Flycc die Namenstabelle pro Produkt im verschlüsselten Code wählt. Keine Werkskurven (NVKEY-Layout nur für AB157x bekannt).
- `readOnly`: Chip nicht lesbar oder kein Flycc-Layout. Nur anzeigen.

**Diagnose-Export** (`BudsSession.collectDiagnostics`, nur Lese-Befehle): Geräteinfo `09`, Settings `0A`, NVKEYs `0x1002` Chip, `0xFC06` Firmware, `0xF202`/`0xF203` Gerätename, `0xF2F0` Ohrerkennung, `0xF2F3` Touch, `0xF2E7` Tastenbelegung, `0xF2EA` Sprachassistent, `0xE18C` Konfiguration (alle aus dem SDK, AB155x/1562), dazu `0x2C83` GET_MMI_COMMON_CONFIG Module 0/1/2/12 und die letzten 200 Log-Zeilen. JSON `flyeq-diagnose-1`. `0x2C83` ist als Lese-Befehl in beiden Allowlists, `0x2C82` (SET) bleibt gesperrt.

**SDK-Befehle pro Chip** (AirReps156X, statisch gelesen, an keiner Hardware geprüft):

| Chip (SDK) | Funktion | Lesen | Setzen |
|---|---|---|---|
| AB1568 (laut sonabud auch 157x/158x) | Touch an/aus (Modul 0), Auto-Power-Off (1, Wert + Sekunden), Ohrerkennung/Auto-Pause (2), Share-Mode (12) | `0x2C83` Modul u16 → Antwort Status, Modul u16, Wert | `0x2C82` Modul u16 + Wert(e) |
| AB1562 | Ohrerkennung | `0x2C11` | `0x2C10` |
| AB1562 | Tastenbelegung | `RACE_READ_KEY_ACTION_NVKEY_FROM_RAM` | `RACE_SET_KEY_ACTION_NVKEY_TO_RAM` |
| AB155x | Ohrerkennung | NVKEY `0xF2F0` (1 Byte) | RACE `0x000A` + 1 Byte |
| AB155x | Touch an/aus | NVKEY `0xF2F3` (1 Byte) | RACE `0x000E` + 1 Byte |
| AB155x | Low Latency | `RACE_HOSTAUDIO_MMI_GET_ENUM` | `0x1101` |
| AB155x/1562 | Tastenbelegung, weitere Konfiguration | NVKEY lesen | **NVKEY `0x0A01` WRITEFULLKEY + `RECLAIM` (Flash)** |

Plan: Flash-Schreibwege erst freischalten, wenn ein Diagnose-Export von solchen Earbuds zeigt, dass Länge und Aufbau des Keys zum SDK passen. Dann nur: Key sichern, genau das Byte ändern, das das SDK ändert, bei abweichendem Aufbau abbrechen, zurücklesen.

## Chip-Landschaft der Klone (AirReps-Community, Stand 2026-12-05)

Quelle: airpodsreplicas.com (`/useful-apps`, StarFun- und FlyCC-Anleitung, `/introduction/features`). Die Community ordnet Modell-Versionen den Chips und Apps zu. Angaben der Community, nicht von uns geprüft.

| Hersteller / Chip | Modell-Versionen (Community-Namen) | App Android / iOS | Bedeutung für FlyEQ |
|---|---|---|---|
| TigerBuilder (TB), Airoha **1571AM** | Pro 3 V7 TB, Pro 2 V5.3 TB, 4 V3 TB | FlyCC / FlyCC | **verifiziert** (unsere Buds) |
| TigerBuilder, Airoha **1562AE** | Pro 2 V5.2 TB (auch mit **1562E**, BLE-Name `cc ultra`: Issue #1 und eigene Erinnerung des Maintainers, 2026-12-05), Max V3 TB, Pro 1 V4.9 | FlyCC / FlyCC | experimentell (Flycc-Layout erwartet) |
| TigerBuilder, Airoha **1563E / 1562E** | Pro 3 V6 TB, 4 V2 TB, 2 V3E | FlyCC / FlyCC | experimentell; laut Community nur „Standard-EQ, Touch, Firmware“ |
| TigerBuilder, Airoha **1561M / 1562F** | Max V3P, Max V2 Metal, ältere | FlyCC (Max-EQ früher Airoha156x) | experimentell oder nur lesen |
| **HR**-Builds, Airoha 1562AE/E | ältere Pro 2 V5.3 HR / V5.2 HR | BullSuper / G&Link | Airoha-Chip, Einstellungen aber über AT-Text-Befehle auf SPP `0x1101`, nur der EQ über Airoha-SDK (siehe „HR-Builds“) → vermutlich Nur-lesen |
| **Huilian** 247 / 277 / 377 / 377H3 | Pro 3 V7 Huilian (377H3), Pro 3 V6 Huilian (247), Pro 2 V5.4 (377), Pro 2 V5.3 Huilian (277 Pro Max), 4 V2 Huilian (247), 3 V1.2 (A10) | StarFun / StarFun | erkannt (Hinweis + Bericht + Lesetest Android), nicht unterstützt |
| BES | eingestellte Modelle (V4.8, V1.3, Max V2 BES) | – / HBluetooth | unbekannt, nur Bericht |
| Realtek 8763ESE („KKX“) | Max V2.5 | KKX / – | unbekannt, nur Bericht |
| Jieli | Billig-Klone | keine App | keine Steuerung bekannt, nur Bericht |

Weitere Punkte daraus:
- **FlyCC-Funktionen laut Community:** 10-Band-EQ (fest, „Save to Earbuds“ schreibt in den DSP und bleibt nach Gerätewechsel), Drucksensor-Empfindlichkeit 1–5, Belegung von Einfach-/Doppel-/Dreifach-Druck, **ANC-Abgleich links/rechts** (Feedforward-Mikrofone), Head Tracking, OTA. Für 1571AM und 1562AE „voll“, für 1563E/1562E nur „Standard-EQ, Touch, Firmware“. Sensor-Empfindlichkeit und ANC-Abgleich kennen wir noch nicht (Mitschnitt nötig, Regel 3/6).
- **„Save to Earbuds“ haben wir schon:** FlyEQ sendet live über `0x0E03` und speichert eigene EQs wie FlyCC dauerhaft auf Platz 1–4 (NVKEY-Writes, freigegeben und verifiziert 2026-12-05, siehe „Freigegebene Schreib-Befehle“).
- **Huilian speichert eigene EQs ebenfalls in den Buds** („sync directly across to iOS“), passt zu `C0 A4` (eigenen EQ speichern) in der StarFun-APK.
- **iCloud Connect** (Kopplung über alle Apple-Geräte) gibt es laut Community nur bei Huilian-Builds; für Mac-Nutzer sind das die empfohlenen Modelle. Huilian-Support wäre also für die Mac-App besonders interessant.
- **Brick-Gefahr:** „Firmware für einen Airoha-Chip macht ein Huilian-Board sofort unbrauchbar.“ Bestätigt Regel 1: kein OTA, und Befehle nie chipübergreifend wiederverwenden.
- **Modell-Auswahl in FlyEQ (2026-12-05):** Die Tabelle oben liegt als `shared/fixtures/clone-models.json` vor, gespiegelt in `CloneModels.swift` / `CloneModels.kt` (beide Testsuiten prüfen gegen die Datei). Bei nicht verifizierten Buds zeigt FlyEQ die Modelle zum gelesenen Chipnamen (bei Huilian zur Erkennung) plus „Weiß ich nicht“. Die Wahl landet als `model` (`id`, `name`, `builder`, `expected` = laut Community vorhandene Funktionen) im Diagnose-Bericht. Sie schaltet **nie** einen Befehl frei; das entscheidet weiter der gelesene Chip.
- Chip erkennen macht die Community, indem sie FlyCC und StarFun nacheinander probiert. FlyEQ kann das ohne Senden (RACE-Dienst bzw. Huilian-Erkennung) und spart diesen Schritt.

## HR-Builds (BullSuper-App), Airoha mit AT-Befehlen (APK-Analyse 2026-12-05)

BullSuper v1.4.58 (`com.hzm.contro.gearphone`), statisch mit jadx gelesen, nichts ausgeführt, an keiner Hardware geprüft. Der App-Code ist nicht verschlüsselt (anders als Flycc).

**Transport:** zwei Wege nebeneinander.
- **Einstellungen über Text-Befehle (AT)** auf klassischem **SPP `0x1101`** (Bibliothek `akexorcist/bluetoothspp`, `createRfcommSocketToServiceRecord`), Zeilenende `\r\n`. Kein RACE, kein `0x2100`-Kanal wie bei Flycc.
- **Eigener EQ und OTA über das Airoha-SDK** (`com.airoha.sdk`, Zweige 155x/1562/1568) auf den bekannten Airoha-Kanälen: SPP `00000000-0000-0000-0099-AABBCCDDEEFF` bzw. RACE-GATT `5052494D-…`. EQ: `getAirohaEQControl().setEQSetting(101, payload, true, …)` (101 = eigener EQ, dauerhaft), `resetEQSetting(7)`, `getAllEQSettings`.

**Folge für FlyEQ:** HR-Buds haben den Airoha-Kanal, FlyEQ findet sie also. Die Flycc-Settings (`0x2100/0A`) gibt es dort sehr wahrscheinlich nicht → Stufe „Nur lesen“. Ein Diagnose-Export von HR-Buds würde das bestätigen. Der Huilian-Lesetest wird ihnen nicht angeboten (`Huilian.canProbe` verlangt fehlende Airoha-UUID).

**AT-Befehle (Lesen = ohne `=`, Antwort `XX=wert`):**

| Befehl | Bedeutung (aus der App) |
|---|---|
| `AT+CB` | Gesamtstatus beim Verbinden: `CB=<Version>,<…>` plus weitere Zeilen `CA=` Name, `CC=` Akku, `CE=` ANC, `CD=` Ohrerkennung, `CF`/`CG` Lautstärke-/Regler-Werte, `CH=` EQ-Preset (0–6), `CI=` Tastenbelegung (L,R,Modus), `CJ=` Tasten, `CK`, `CL=` Gaming-Modus, `CO`, `CM=` Popup-Symbol, `CN=` EQ-Variante, `VER=`, `PRO=`, `MANU=` |
| `AT+CE=<n>` | ANC setzen: 0 Aus, 1 ANC, 2 Transparenz, 3 Adaptiv (Reihenfolge in der App: 1, 2, 3, 0) |
| `AT+CH=<n>` | EQ-Preset setzen |
| `AT+CD=`, `AT+CL=`, `AT+CK=`, `AT+CO=`, `AT+VAD=` | Ohrerkennung, Gaming-Modus, weitere Schalter, Gesprächserkennung |
| `AT+CJ=<l>,<r>`, `AT+CI=…` | Tastenbelegung links/rechts |
| `AT+HEAD=`, `AT+YES=`, `AT+NO=` | Kopfgesten |
| `AT+CF=`, `AT+CG=` | Regler (Werte 0–n) |

`CB=`-Version: `02`/`04` = ohne ANC-Auswahl, `03`/`05`/`06` = mit; Kennungen `02E`, `03E`, `04E`, `05E`, `06E`, `03M`, `14E` (mit/ohne Gesprächserkennung).

**Nie senden (kommt in keine Allowlist):** `AT+SN=`, `AT+SNL=`, `AT+SNR=` (Seriennummern schreiben), `AT+CA=` (Name), `AT+ICON=` (Popup-Symbol), `AT+EQE=`, alles über `BtOtaManager`/`libfota*`.

**Erkennung ohne Senden:** nicht eindeutig. HR-Buds melden sich nicht von selbst; auch BullSuper erkennt sie erst an der Antwort auf `AT+CB`. Hinweise ohne Senden: Chipname (NVKEY `0x1002`, liest FlyEQ ohnehin) beginnt mit `AB1562`/`AB1563`, und der SDP-Cache enthält `0x1101`. Das passt aber auch auf TigerBuilder-Buds mit demselben Chip.

**HR-Prüfung (`AT+CB`), freigegeben vom User 2026-12-05 (reiner Lese-Befehl, Android):** Nur wenn Chipname und SDP-Cache wie oben passen und die Buds nicht verifiziert sind, zeigt die Übersicht „Auf HR-Build prüfen“. Erst nach Klick und Bestätigung öffnet FlyEQ einen zweiten SPP-Kanal (`0x1101`) zu den verbundenen Buds, sendet genau `AT+CB\r\n` (Guard `HR.Guard`: nur diese Bytes), liest höchstens 3 s und schließt. Die Antwort (`KEY=value`, ohne `SN…`) landet als `hrProbe` im Diagnose-Export; enthält sie `CB=`, erscheint der gelbe Hinweis „HR-Build erkannt, noch nicht unterstützt“. An echten HR-Buds **noch nicht getestet**. iOS/Mac: nicht umgesetzt (Classic-SPP gibt es dort für Apps nicht).

## Pegel des Custom EQ (2026-12-04)

Gemeldet: Custom EQ auf Basis „Electric Sound“ ohne Änderung klang lauter als das Preset. Gemessen (Werkskurve vs. gesendete Koeffizienten, absolut inkl. Master-Gain): +2,2 bis +7,1 dB je Preset. Ursache: Der Fit ignoriert den Gesamtpegel, die Airoha-Bibliothek wählt bei Master-Gain 0 selbst etwa +2 dB, die Werks-Presets liegen bei −4 … 0 dB. Fix: `PEQFit.levelMatchedMaster` misst den Pegel der Koeffizienten bei 0 dB (100 Hz–10 kHz) und setzt den Master-Gain (≤ 0, linear in der Bibliothek) so, dass die Kurve auf dem Pegel von Werkskurve + Nutzerkurve spielt. Test: unveränderter Custom EQ weicht bei allen fünf Presets < 0,5 dB ab. Ohne Basis („Flach“) wird auf 0 dB ausgerichtet.


**Fit-Genauigkeit (2026-12-04):** Die Werks-Stufen lassen sich als Peaking-Bänder zurückrechnen (Frequenz exakt aus dem Nenner, Gain/Q geschätzt, Airohas Filterformel weicht leicht von RBJ ab). `PEQFit.tuned` startet den Fit zusätzlich dort und nimmt das genauere Ergebnis. Unveränderter Custom EQ gegen Werkskurve, RMS: SL 0,19, Pure Voice 0,07, Electric 0,07, HiFi 0,03, Ultra Bass 0,00 dB (vorher bis 0,49 dB RMS und 1,2 dB Spitze).

## Huilian-Earbuds (StarFun), kein RACE (Recherche 2026-12-05)

Andere AirPods-Klone nutzen Chips von **Huilian** (Modellcodes 247, 277, 377, 377H3) und die App **StarFun**. Flycc erkennt sie nicht. Alles hier stammt aus **OpenHuilian** (github.com/spacedouut/OpenHuilian, AGPL-3.0, Stand 2026-11-23), dort am **H3Pro Max3 (377H3)** geprüft, von uns **nie an echter Hardware getestet**. Nur Fakten übernommen, kein Code.

**Transport:** klassisches Bluetooth, **SPP/RFCOMM Kanal 3** (SDP-Name `SL_SPP`). Kanal 1 ist HFP (AT-Befehle). Nur eine SPP-Verbindung gleichzeitig. Android: RFCOMM wie bei Airoha. Mac: SPP über IOBluetooth bzw. `/dev/cu.*-SPP` möglich, nicht umgesetzt. **iOS:** SPP geht dort ohne MFi nicht, StarFun gibt es aber auch für iOS. Die Firmware hat einen eigenen BLE-Host (`task bleh`, eigene `ble_addr`), also nutzt StarFun-iOS sehr wahrscheinlich einen **GATT-Dienst**, den OpenHuilian nicht dokumentiert (vermutlich mit denselben `C0`-Frames, unbestätigt). Der iOS/Mac-Bericht für unbekannte Earbuds listet genau diese GATT-Dienste; der erste Bericht von Huilian-Buds zeigt, welche Characteristic es ist.

**Framing:** Anfrage `C0 <cmd> <payload>`, Antwort `C0 <cmd> <len u8> <payload>`, Werte little-endian. Einstellungen spiegelt die Firmware selbst auf den anderen Bud. Anmeldung `C0 01`/`C0 02` (Challenge, LFSR-verschleiert); für Lese-Befehle laut OpenHuilian (`hl info`) nicht nötig.

**Lesen (für den harmlosen Lesetest freigegeben, nur diese):**

| Befehl | Inhalt |
|---|---|
| `C0 03` | Marketing-Modell (ASCII, z. B. `377H3`, `H3Pro`) |
| `C0 05` | Firmware, 11 Dezimalziffern (ASCII) |
| `C0 09` | Akku, 3 Byte: links, rechts, Case |
| `C0 59` | ANC-Modus (Index in `{0,1,2,5}` = Aus, ANC, Transparenz, Adaptiv) |

Weitere Lese-Befehle laut OpenHuilian, nicht freigegeben: `04` Modell-Literal, `0A` Ohr-Status, `10` antwortender Bud, `12` Link-Status, `52` EQ-Modus, `55` Ohrerkennung, `5A`–`5D` Gesten, `5E` Gaming-Modus. Bewusst nie: `06`/`53` BT-Adresse, `07` Geräte-ID, `51`/`70`/`71` Seriennummern, `54` Name (persönlich).

**Schreiben (nicht freigegeben, erst nach CLI-Test an echten Buds und Freigabe, Regel 3/6):** `69` ANC setzen, `65` Ohrerkennung, `6E` Gaming-Modus, `6A`–`6D` Gesten, `62` EQ-Modus, `64` Name.

**Gefährlich, kommt nie in eine Allowlist:** `C0 83` Flash lesen (ohne Adressprüfung), `C0 61`/`80`/`81` Seriennummern schreiben, `C0 63` BT-Adresse schreiben, `55 AA …` Updater/OTA, Text-Befehle `+test=…` (u. a. `+test=recover` = Werksreset, `+test=pair_…`), `+NTC=` ANC-Gains auf Kanal 1.

**AirPods-Nachahmung:** Die Firmware enthält einen Apple-Accessory-Protocol-Server (SDP-Dienst `74ec2172-0bad-4d01-8f77-997b2be0722a`, L2CAP PSM `0x1001`) und ein Proximity-Pairing-Advertisement. Am iPhone laufen Akku-Popup und evtl. Noise Control deshalb über iOS selbst.

**Erkennung in FlyEQ (ohne Senden):** Android-SDP-Cache enthält SPP (`0x1101`) und den AAP-Dienst, aber nicht die Airoha-SPP-UUID → „vermutlich Huilian“ (`UnknownDevice.guess = "huilian"`). Ob der Cache den AAP-Dienst bei Huilian-Buds wirklich zeigt, ist ungeprüft. Den **Lesetest** bietet der Bericht für jedes Audiogerät mit SPP und ohne Airoha-UUID an: auf Tipp des Nutzers, SPP über die UUID `0x1101`, genau die vier Lese-Befehle oben über `HuilianGuard` (lässt nur `C0 03/05/09/59` ohne Payload durch), je 3 s Zeitlimit (wie StarFun), einer nach dem anderen, Antworten roh (hex) in `unknownDevices.devices[].probe`. Nichts wird geschrieben.

### StarFun-APK (v2.0.7.16, dekompiliert 2026-12-05, nur gelesen)

Statische Analyse mit jadx, nichts ausgeführt. Bestätigt OpenHuilian und ergänzt:

- **SDK:** `com.sjbt` (Log-Tag `SJ_SDK`, Shenju). Android verbindet nur per **SPP**: `createInsecureRfcommSocketToServiceRecord(0x1101)`, also über die UUID, nicht fest Kanal 3. Je Befehl 3 s Zeitlimit, immer nur ein Befehl offen.
- **GATT (vermutlich der iOS-Weg, unbestätigt):** Im SDK stehen GATT-UUIDs, die die Android-App selbst nicht benutzt: Dienst `0000fff0-…` mit Schreib-Characteristic `0000fff1-…` (App → Buds), Lese/Notify `0000fff2-…`, Fehler `0000fff3-…`, außerdem ein Dienst `fff00000-e8a5-bfe5-ae89-e7bb85e8819a` (Buds → App). `FFF0` ist ein generischer Dienst, den viele Geräte haben; allein daran ist ein Huilian-Gerät also nicht zu erkennen. Der iOS/Mac-Bericht listet diese Dienste bereits mit.
- **Handshake:** Die App sendet zuerst `C0 01 3D` + 61 zufällige ASCII-Zeichen, die Buds antworten mit `SL` (`53 4C`) ab Byte 3, danach `C0 02 3D …` als Verschlüsselungs-Prüfung. Damit prüft die App, ob die Buds echt sind (antworten sie nicht mit `SL`, meldet sie „nicht unterstützt“). Erst danach liest sie `C0 11`, `03`, `04`, `05`, `06`, `07`, `08`, `09`. Ob die Firmware Lese-Befehle auch ohne Handshake beantwortet, sagt die APK nicht; OpenHuilian sagt ja. FlyEQ sendet den Handshake **nicht** (kommt im Lesetest nichts zurück, steht dort „keine Antwort“, auch das ist ein Ergebnis).
- **Antwort:** Die App nimmt die Nutzdaten ab Byte 3 und lässt das **letzte Byte** weg (vermutlich Prüfsumme oder Abschluss). Ob `len` dieses Byte mitzählt, ist offen. Der Bericht speichert deshalb die Antwort roh.
- **Akku `C0 09`:** links, rechts, Case; `0xFF` = kein Wert (Bud im Case/aus).
- **Weitere Lese-Befehle aus der App (nicht freigegeben):** `C0 0C` ANC-Unterstützung (`00` keine, `01` ANC, `A1` ANC + Adaptiv), `C0 11` Arbeitsstatus, `C0 17` EQ-Unterstützung, `C0 90` Liste der Werks-EQs, `C0 92`/`93`/`94` eigener EQ (Parameter, Länge, Daten).
- **Schreiben (nicht freigegeben):** `C0 A0 01 <n>` Werks-EQ wählen, `C0 A3 <len> <daten>` eigenen EQ senden, `C0 A4 …` eigenen EQ speichern (vermutlich Flash), EQ-Band = `00 <band> 00 00 <gain float32 LE>`. Huilian-Buds hätten also auch einen frei einstellbaren EQ.
- **Andere Produktlinie im selben SDK:** „BIU“-Frames mit Kopf `0A`, 16 Byte Header (Reihenfolge, Befehl `0x800x`, Teilung, Länge, Offset, CRC8-Maxim) für `metabuds_tws`, `MS7369`, `MS7771`. Nicht Huilian, für FlyEQ uninteressant.
- **Produkttypen (`C0 08`):** TWS-Standardgeräte der 2./3. Generation, „pro“, Eigenformen und `yp3`; Chipnamen u. a. `TWS200`, `TWS200G`, `TWS206`.
