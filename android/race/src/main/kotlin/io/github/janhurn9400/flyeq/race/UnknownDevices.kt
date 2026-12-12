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
) {
    fun json(): JsonObject = buildJsonObject {
        putJsonArray("devices") { devices.forEach { add(it.json()) } }
        earbuds?.let { put("earbuds", it) }
        putJsonArray("methods") { methods.forEach { add(JsonPrimitive(it)) } }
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
