package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/**
 * Read-only snapshot for a bug report or for unlocking other earbuds: chip, firmware, raw answers and log.
 * Holds no RACE commands, only what the buds answered. Same JSON as RaceKit's `Diagnostics` (format
 * `flyeq-diagnose-1`), so reports from every platform read alike.
 */
data class Diagnostics(
    val created: Instant,
    val chip: String?,
    val firmware: String?,
    /** verified / experimental / readOnly (RaceKit's raw values). */
    val access: String,
    /** `0x2100 / 09` answer (hex). */
    val info: String? = null,
    /** `0x2100 / 0A` settings array (hex). */
    val settings: String? = null,
    /** NVKEY → value (hex), "leer" or "keine Antwort". */
    val nvkeys: Map<String, String> = emptyMap(),
    /** `0x2C83` module → answer payload (hex) or "keine Antwort". */
    val mmiConfig: Map<String, String> = emptyMap(),
    val log: List<String> = emptyList(),
    /** Where the report was made, e.g. "Android 16, Pixel 9". */
    val platform: String? = null,
    /** Earbuds that do not speak RACE (read only); set instead of the RACE fields when no RACE buds were found. */
    val unknownDevices: UnknownDevicesReport? = null,
    /** HR check (`AT+CB` on SPP 0x1101, user's tap): answer keys → values without serials, or "AT+CB" → reason. */
    val hrProbe: Map<String, String>? = null,
    /** The model the user picked from [CloneModels] (id or [CloneModels.UNKNOWN]); null when not asked. */
    val model: String? = null,
) {
    fun json(): JsonObject = buildJsonObject {
        // Sorted keys like RaceKit's encoder.
        put("access", access)
        chip?.let { put("chip", it) }
        put("created", DateTimeFormatter.ISO_INSTANT.format(created.truncatedTo(java.time.temporal.ChronoUnit.SECONDS)))
        firmware?.let { put("firmware", it) }
        put("format", FORMAT)
        hrProbe?.let { p -> putJsonObject("hrProbe") { p.toSortedMap().forEach { (k, v) -> put(k, v) } } }
        info?.let { put("info", it) }
        putJsonArray("log") { log.forEach { add(JsonPrimitive(it)) } }
        putJsonObject("mmiConfig") { mmiConfig.toSortedMap().forEach { (k, v) -> put(k, v) } }
        model?.let { put("model", CloneModels.report(it)) }
        putJsonObject("nvkeys") { nvkeys.toSortedMap().forEach { (k, v) -> put(k, v) } }
        platform?.let { put("platform", it) }
        settings?.let { put("settings", it) }
        unknownDevices?.let { put("unknownDevices", it.json()) }
    }

    fun jsonData(): ByteArray = pretty.encodeToString(JsonObject.serializer(), json()).toByteArray()

    /** File name like `FlyEQ-Diagnose-AB1571AM-2026-12-04.json`. */
    val fileName: String
        get() {
            val chipPart = chip?.substringBefore('_') ?: if (unknownDevices != null) "ohne-RACE" else "unbekannt"
            val day = DateTimeFormatter.ISO_LOCAL_DATE.format(created.atZone(ZoneId.systemDefault()))
            return "FlyEQ-Diagnose-$chipPart-$day.json"
        }

    companion object {
        const val FORMAT = "flyeq-diagnose-1"
        /** `access` of a report for earbuds without RACE. */
        const val NO_RACE_ACCESS = "noRace"

        /** Report for earbuds without RACE: no chip, only [unknownDevices]. */
        fun forUnknownDevices(report: UnknownDevicesReport, created: Instant, platform: String?) =
            Diagnostics(created = created, chip = null, firmware = null, access = NO_RACE_ACCESS, platform = platform,
                unknownDevices = report)
        private val pretty = Json { prettyPrint = true }

        /**
         * NVKEYs read for the export: chip and firmware, plus the keys the Airoha SDK uses for settings on
         * AB155x/AB1562 (from AirReps156X `libmmi`), so their layout can be checked before anything is ever written.
         * Mirror of `BudsSession.diagnosticNVKeys` in RaceKit.
         */
        val nvKeys: List<Pair<Int, String>> = listOf(
            ChipInfo.NAME_KEY to "Chip",
            ChipInfo.FIRMWARE_KEY to "Firmware",
            0xF202 to "Gerätename (Standard)",
            0xF203 to "Gerätename (Nutzer)",
            0xF2F0 to "Ohrerkennung (SDK AB155x)",
            0xF2F3 to "Touch an/aus (SDK AB155x)",
            0xF2E7 to "Tastenbelegung (SDK AB155x)",
            0xF2EA to "Sprachassistent (SDK AB155x/1562)",
            0xE18C to "Konfiguration (SDK AB155x)",
        )

        /** Module ids for `0x2C83` GET_MMI_COMMON_CONFIG (SDK AB1568 branch). Mirror of RaceKit. */
        val mmiModules: List<Pair<Int, String>> = listOf(
            0 to "Touch an/aus", 1 to "Auto-Power-Off", 2 to "Ohrerkennung / Auto-Pause", 12 to "Share-Mode",
        )
    }
}

internal val WriteAccess.rawName: String
    get() = when (this) {
        WriteAccess.VERIFIED -> "verified"
        WriteAccess.EXPERIMENTAL -> "experimental"
        WriteAccess.READ_ONLY -> "readOnly"
    }
