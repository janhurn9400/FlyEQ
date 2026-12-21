package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject

/**
 * Earbuds without the Airoha RACE channel (e.g. other chips in AirPods clones): what the system knows about them,
 * collected read only, so support for them can be judged later. Holds no commands. Part of the diagnostics JSON
 * (`unknownDevices`); mirror of RaceKit's `UnknownDevicesReport` (shared/fixtures/diagnose-unknown-devices.json).
 */
data class UnknownDevicesReport(
    /** How the devices were found: `connected`, `scan` (Apple) or `bonded` (Android). */
    val methods: List<String>,
    val devices: List<UnknownDevice>,
    /** Optional, typed by the user: model name, where bought. */
    val earbuds: String? = null,
    /** The user's answer to "Are these AirPods-style earbuds?" (`yes`, `unsure`; a `no` opens no issue). */
    val clone: String? = null,
) {
    fun json(): JsonObject = buildJsonObject {
        clone?.let { put("clone", it) }
        putJsonArray("devices") { devices.forEach { add(it.json()) } }
        earbuds?.let { put("earbuds", it) }
        putJsonArray("methods") { methods.forEach { add(JsonPrimitive(it)) } }
    }

    /**
     * One focus device condensed for a human reader: its name, the chip (if any) and whether a serial read actually
     * answered on *this* device. Keeps a co-connected pair's answer tied to the pair it came from.
     */
    data class FocusSummary(val name: String, val chip: String?, val answered: Boolean) {
        /** Identified by an actual read, not just a Bluetooth fingerprint — the strong signal. */
        val confirmedByRead: Boolean get() = answered
        /** A chip was guessed from GATT/advertised UUIDs but no read answered — the weak signal. */
        val guessedFromScanOnly: Boolean get() = !answered && chip != null
    }

    /** Per-device identification for the focus devices, so a report reader never has to guess which earbuds a read
     * answer belongs to (issue #13: a co-connected "AirPods Pro" pair answered while the target BES2600 did not). */
    fun focusSummaries(): List<FocusSummary> = focus(devices).map { d ->
        val answered = d.probe?.values?.any { isHexReply(it) } == true
        val name = d.name?.trim().orEmpty()
        FocusSummary(name.ifEmpty { "(unnamed)" }, d.guess, answered)
    }

    /** True when the focus spans more than one physically distinct pair (by name). */
    val focusSpansMultipleDevices: Boolean
        get() = focus(devices).mapNotNull { it.name?.trim()?.lowercase()?.takeIf(String::isNotEmpty) }.distinct().size > 1

    /** A short markdown block for the GitHub issue body: one line per focus device with how it was identified, plus a
     * warning when several pairs were connected at once. Empty when there are no focus devices. */
    fun deviceSummaryMarkdown(): String {
        val summaries = focusSummaries()
        if (summaries.isEmpty()) return ""
        val lines = mutableListOf("**Devices read:**")
        for (s in summaries) {
            val chip = chipLabel(s.chip)
            val desc = when {
                s.answered && chip != null -> "$chip, confirmed by read"
                s.answered -> "answered a read (chip not identified)"
                chip != null -> "$chip — guessed from the Bluetooth fingerprint, no read answer"
                else -> "no read answer"
            }
            lines.add("- ${s.name} — $desc")
        }
        if (focusSpansMultipleDevices) {
            lines.add("")
            lines.add("> [!IMPORTANT]")
            lines.add("> More than one pair of earbuds was connected. Match each result to its earbuds by name: a read answer belongs to the device listed beside it, not necessarily to the earbuds this report is about.")
        }
        return lines.joinToString("\n") + "\n\n"
    }

    /** The user's answer to "Are these AirPods-style earbuds?" before a report can become an issue. */
    enum class CloneAnswer(val key: String) { YES("yes"), NO("no"), UNSURE("unsure") }

    /**
     * Whether the report may be opened as a GitHub issue. FlyEQ is made for AirPods-style clones with an Airoha chip;
     * reports about brand headphones with other chips (issues #3, #4, #7, #8) can't lead to support. Saving the file
     * stays possible in every case. Mirror of RaceKit's `UnknownDevicesReport.Gate`.
     */
    sealed interface Gate {
        data object Open : Gate
        /** Every device in question has a chip FlyEQ will never control, e.g. `qualcomm`. */
        data class OtherChip(val chip: String) : Gate
        /** The user said these are not AirPods-style earbuds. */
        data object NotAClone : Gate
        /** An issue was already opened for these devices on this phone. */
        data object AlreadyReported : Gate
    }

    companion object {
        /** The devices the report is about: those without RACE, the connected ones if there are any. */
        fun focus(devices: List<UnknownDevice>): List<UnknownDevice> {
            val candidates = devices.filter { !it.race }
            val connected = candidates.filter { it.connected == true }
            return connected.ifEmpty { candidates }
        }

        /** Keys that mark the focus devices as reported: their names, trimmed and lowercased. */
        fun reportKeys(devices: List<UnknownDevice>): List<String> =
            focus(devices).mapNotNull { it.name?.trim()?.lowercase()?.takeIf(String::isNotEmpty) }.distinct()

        /**
         * A probe value that is an actual reply: a non-empty hex string. Excludes "no answer", "could not connect: …"
         * and human-readable labels, so a device only counts as having answered when real bytes came back.
         */
        fun isHexReply(value: String): Boolean {
            val t = value.trim()
            return t.isNotEmpty() && t.all { it.isDigit() || it in 'a'..'f' || it in 'A'..'F' || it == ' ' }
        }

        /** Human-friendly chip name for a `guess` value, or null. */
        fun chipLabel(chip: String?): String? = when (chip) {
            "xiaobai" -> "Bluetrum (XiaoBai)"
            "huilian" -> "Huilian"
            "bes" -> "Bestechnic (BES)"
            "qualcomm" -> "Qualcomm"
            null -> null
            else -> chip
        }

        /** [clone] null = not answered yet; the issue button stays disabled until then, but the gate is still open. */
        fun gate(devices: List<UnknownDevice>, clone: CloneAnswer?, reported: Set<String>): Gate {
            val focus = focus(devices)
            val chip = focus.firstOrNull()?.guess
            if (chip != null && chip in UnknownDevice.FOREIGN_CHIPS && focus.all { it.guess == chip }) return Gate.OtherChip(chip)
            if (clone == CloneAnswer.NO) return Gate.NotAClone
            val keys = reportKeys(devices)
            if (keys.isNotEmpty() && keys.all { it in reported }) return Gate.AlreadyReported
            return Gate.Open
        }
    }
}

/**
 * One device. Android fills [deviceClass], [type] and [uuids] (SDP cache of the system); iOS/macOS fill [services]
 * (GATT), [deviceInfo] and the advertisement fields. No addresses or identifiers.
 */
data class UnknownDevice(
    val name: String?,
    /** `connected`, `scan` or `bonded`. */
    val source: String,
    val connected: Boolean? = null,
    /** The device offers the Airoha RACE service (GATT) or SPP UUID. */
    val race: Boolean = false,
    /** Bluetooth class of device as hex, e.g. `0x240404`. */
    val deviceClass: String? = null,
    /** `classic`, `le`, `dual` or `unknown`. */
    val type: String? = null,
    val uuids: List<String>? = null,
    val services: List<GattService>? = null,
    val deviceInfo: Map<String, String>? = null,
    val manufacturerData: String? = null,
    val rssi: Int? = null,
    val error: String? = null,
    /** Chip family guessed without sending anything, e.g. `huilian`. */
    val guess: String? = null,
    /** Harmless read test (Huilian `C0` reads): command → answer hex, or "no answer". */
    val probe: Map<String, String>? = null,
) {
    fun json(): JsonObject = buildJsonObject {
        // Sorted keys like RaceKit's encoder.
        connected?.let { put("connected", it) }
        deviceClass?.let { put("deviceClass", it) }
        deviceInfo?.let { info -> putJsonObject("deviceInfo") { info.toSortedMap().forEach { (k, v) -> put(k, v) } } }
        error?.let { put("error", it) }
        guess?.let { put("guess", it) }
        manufacturerData?.let { put("manufacturerData", it) }
        name?.let { put("name", it) }
        probe?.let { p -> putJsonObject("probe") { p.toSortedMap().forEach { (k, v) -> put(k, v) } } }
        put("race", race)
        rssi?.let { put("rssi", it) }
        services?.let { list -> putJsonArray("services") { list.forEach { add(it.json()) } } }
        put("source", source)
        type?.let { put("type", it) }
        uuids?.let { list -> putJsonArray("uuids") { list.forEach { add(JsonPrimitive(it)) } } }
    }

    companion object {
        /** Own service of the XiaoBai earbuds (Jenny Pro 3 SE, issue #6): no RACE, no companion app, not supported. */
        const val XIAOBAI_SERVICE = "4715650b-5e9d-4ac2-b898-a4fc0aa5df78"

        /**
         * Qualcomm (formerly CSR) UUIDs all end in this base, e.g. the GAIA control service `00001100-d102-…` and the
         * `eb04…eb07` services of the SOUNDPEATS H3 (issues #3, #4). Airoha clones don't have them.
         */
        const val QUALCOMM_BASE = "-d102-11e1-9b23-00025b00a5a5"

        /** Chip families FlyEQ will never control: a report about them opens no issue. */
        val FOREIGN_CHIPS: Set<String> = setOf("qualcomm")

        /** Airoha RACE GATT service and Airoha SPP UUID, normalized. */
        val raceUUIDs: Set<String> = setOf(
            normalizedUUID("5052494D-2DAB-0341-6972-6F6861424C45"),
            normalizedUUID("00000000-0000-0000-0099-AABBCCDDEEFF"),
        )

        /** Lowercase 128-bit form; 16- and 32-bit short forms are expanded with the Bluetooth base UUID. */
        fun normalizedUUID(s: String): String {
            val lower = s.lowercase()
            return when (lower.length) {
                4 -> "0000$lower-0000-1000-8000-00805f9b34fb"
                8 -> "$lower-0000-1000-8000-00805f9b34fb"
                else -> lower
            }
        }

        /** Major device class Audio/Video (headphones, headsets, speakers). */
        private const val MAJOR_AUDIO_VIDEO = 0x0400

        /**
         * Whether a paired device belongs in the report: connected for audio right now, an audio device by its class,
         * or one whose class the system does not know. Keyboards, phones and watches stay out.
         */
        fun isAudioCandidate(deviceClass: Int?, connected: Boolean): Boolean =
            connected || deviceClass == null || deviceClass and 0x1F00 == MAJOR_AUDIO_VIDEO

        /**
         * An Android device from what the system has cached: [type] is `BluetoothDevice.getType()` (0 unknown,
         * 1 classic, 2 LE, 3 dual), [uuids] the cached SDP UUIDs (null when the system never queried them).
         */
        fun fromAndroid(name: String?, connected: Boolean, deviceClass: Int?, type: Int, uuids: List<String>?): UnknownDevice {
            val normalized = uuids?.map(::normalizedUUID)
            return UnknownDevice(
                name = name,
                source = "bonded",
                connected = connected,
                race = normalized?.any { it in raceUUIDs } == true,
                deviceClass = deviceClass?.let { "0x%06X".format(it) },
                type = when (type) {
                    1 -> "classic"
                    2 -> "le"
                    3 -> "dual"
                    else -> "unknown"
                },
                uuids = normalized,
                guess = when {
                    Huilian.looksLikeHuilian(normalized) -> "huilian"
                    normalized?.contains(XIAOBAI_SERVICE) == true -> "xiaobai"
                    normalized?.any { it.endsWith(QUALCOMM_BASE) } == true -> "qualcomm"
                    else -> null
                },
            )
        }
    }
}

data class GattService(val uuid: String, val primary: Boolean, val characteristics: List<GattCharacteristic>) {
    fun json(): JsonObject = buildJsonObject {
        putJsonArray("characteristics") { characteristics.forEach { add(it.json()) } }
        put("primary", primary)
        put("uuid", uuid)
    }
}

data class GattCharacteristic(val uuid: String, val properties: List<String>) {
    fun json(): JsonObject = buildJsonObject {
        putJsonArray("properties") { properties.forEach { add(JsonPrimitive(it)) } }
        put("uuid", uuid)
    }
}
