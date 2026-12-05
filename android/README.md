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

## Stand

1. ✅ Transport (RFCOMM), Protokollmodul mit Tests, Akku + Noise Control (+ ANC-Filter, Conversation Awareness,
   Low Latency in der Übersicht). **An den Buds geprüft 2026-12-05** (Android 16, AB1571AM): RFCOMM verbindet,
   Chip, Akku, Noise Control und ANC-Filter gelesen, Umschalten mit Zurücklesen ohne Fehler.
2. Settings und Werks-Presets
3. Eigene EQs (Einfach, 10 Bänder, Parametrisch)
4. Speicherplätze auf den Buds
5. Teilen, Import, Übertragung
6. Feinschliff, Release
