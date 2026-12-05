# FlyEQ für Android

Native Android-App (Kotlin, Jetpack Compose, Material 3 Expressive) mit derselben Logik wie die iOS-/Mac-App.
Läuft ab Android 12 (API 31).

## Aufbau

- `race/` – RACE-Protokoll als reines Kotlin/JVM-Modul, Spiegel von `RaceKit`: Framing (`Frame.kt`), Flycc-Kanal
  (`Flycc.kt`), Allowlist (`OutgoingGuard.kt`), Airoha-PEQ-Bibliothek (`AirohaPeq.kt`, bitgenau gegen
  `shared/fixtures/airoha-peq-vectors.json`, mit `StrictMath`, damit JVM-Tests und Handy dieselben Bits rechnen),
  Speicherplätze (`PeqSlots.kt`), Session (`Session.kt`) und Demo-Buds.
- `app/` – Android-App: RFCOMM-Verbindung (`bt/SppLink.kt`), `AppModel` (ViewModel), Compose-Oberfläche.

## Verbindung

Flycc Android spricht RACE über **RFCOMM/SPP**, nicht über GATT (HCI-Snoop 2026-12-05, `docs/protocol.md`).
FlyEQ öffnet den Airoha-SPP-Dienst `00000000-0000-0000-0099-AABBCCDDEEFF` auf den bereits gekoppelten und fürs Audio
verbundenen Buds. Kein Scan, keine Standort-Berechtigung, nur „Geräte in der Nähe“ (`BLUETOOTH_CONNECT`).
Der Kanal ist exklusiv: Flycc darf nicht gleichzeitig verbunden sein.

Alles Ausgehende läuft zweimal durch `OutgoingGuard` (Session und Socket).

## Bauen und testen

```bash
cd android
./gradlew :race:test          # Protokoll-Tests gegen shared/fixtures
./gradlew :app:assembleDebug  # app/build/outputs/apk/debug/app-debug.apk
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

Demo-Modus ohne Bluetooth (nur Debug-Build):

```bash
adb shell am start -n io.github.janhurn9400.flyeq.debug/io.github.janhurn9400.flyeq.MainActivity --ez demo true
```

Der Debug-Build hat die Paket-ID `io.github.janhurn9400.flyeq.debug` und kann neben einem Release installiert sein.
Das Debug-Log (Terminal-Symbol oben rechts) zeigt jeden gesendeten und empfangenen Frame.

## Release

`scripts/release.sh` (Repo-Wurzel) baut DMG, IPA und **APK** in einem Lauf. Die Version kommt für alle Plattformen aus
`FlyEQ/project.yml` (`MARKETING_VERSION` → `versionName`, `CURRENT_PROJECT_VERSION` → `versionCode`).

Signiert wird mit einem eigenen Release-Schlüssel, der **nicht** im Repo liegt: `~/.android/flyeq-release.jks`
(RSA 4096, Alias `flyeq`, angelegt 2026-12-05). `~/.android/flyeq-release.properties` nennt ihn (alternativ
`android/keystore.properties`, gitignored):

```properties
storeFile=/Users/<du>/.android/flyeq-release.jks
storePassword=…
keyAlias=flyeq
keyPassword=…
```

Jede Version muss mit **demselben** Schlüssel signiert sein, sonst lässt Android das Update nicht über die alte App
installieren. Den Keystore und die Passwörter also sicher aufheben (Passwort-Manager, Backup). Ohne die Datei baut
`./gradlew :app:assembleRelease` eine unsignierte APK, und `release.sh` bricht ab.

SHA-256 des Signaturzertifikats (zum Prüfen einer heruntergeladenen APK mit `apksigner verify --print-certs`):

```
EE:14:3F:06:6B:5E:AB:2F:69:E2:7C:A4:24:45:A1:72:16:63:E1:BE:D1:19:7C:60:F6:79:2C:34:61:3C:17:F4
```

## Stand

1. ✅ Transport (RFCOMM), Protokollmodul mit Tests, Akku + Noise Control (+ ANC-Filter, Conversation Awareness,
   Low Latency in der Übersicht). **An den Buds geprüft 2026-12-05** (Android 16, AB1571AM): RFCOMM verbindet,
   Chip, Akku, Noise Control und ANC-Filter gelesen, Umschalten mit Zurücklesen ohne Fehler.
2. ✅ Settings und Werks-Presets
3. ✅ Eigene EQs (Einfach, 10 Bänder, Parametrisch)
4. ✅ Speicherplätze auf den Buds
5. ✅ Teilen, Import, Übertragung
6. ✅ Feinschliff: Diagnose-Export (nur lesen, gleiches JSON wie iOS/Mac), GitHub-Link mit Version, Sprachwahl erst ab
   Android 13 (Android 12 stürzte dort ab), FlyEQ nicht mehr als eigenes Teilen-Ziel, Lint ohne Fehler.
   Release-Signatur und APK in `scripts/release.sh`.

7. ✅ Homescreen-Widget (Glance) und Schnelleinstellungs-Kachel für Noise Control (ANC → Transparenz → Aus).
   Ein Tipp startet `BudsActionService` (Vordergrund, `connectedDevice`, nur für die paar Sekunden), verbindet bei
   Bedarf, schaltet über `AppModel` (Allowlist, Zurücklesen) und gibt den Kanal danach wieder frei, damit Flycc ihn
   nutzen kann. Ausnahme: Spielt ein EQ nur aus der App (RAM), bleibt die Verbindung wie bisher bestehen. Ohne
   Bluetooth-Berechtigung öffnen Widget und Kachel die App. `AppModel` gehört dazu jetzt dem Prozess (`FlyEQApp`),
   nicht mehr einer Activity. Im Emulator (Demo) geprüft, an echten Buds noch nicht.

Noch nicht auf Android: geführter Funktionstest.
