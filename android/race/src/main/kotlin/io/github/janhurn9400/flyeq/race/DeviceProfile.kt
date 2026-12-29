package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import java.util.UUID

/**
 * One pair of earbuds the app has been connected to: its own EQs, Personal Tuning and factory tunings live under its
 * id (the app keeps them), and what it can do is remembered, so its profile can be opened and edited offline.
 * Mirror of `DeviceProfile` in RaceKit. On Android the link id is the earbuds' Bluetooth address (`bt:…`).
 */
data class DeviceProfile(
    val id: String = UUID.randomUUID().toString().uppercase(),
    /** Shown in the profile menu; the Bluetooth name until the user renames it. */
    val name: String,
    val nameIsAuto: Boolean = true,
    /** Link identifiers this pair was seen with: one per transport and device, kept local. */
    val linkIDs: List<String> = emptyList(),
    /** What the earbuds called themselves last time (Bluetooth name). */
    val bluetoothName: String? = null,
    /** Chip name and firmware as read (NVKEY `0x1002` / `0xFC06`). */
    val chip: String? = null,
    val firmware: String? = null,
    /** Factory presets the buds have (null = all five). */
    val presetCount: Int? = null,
    val hasSlots: Boolean = false,
    /** The model the earbuds gave away themselves (`CloneModels.detect`), for their controls offline. */
    val detectedModel: String? = null,
    /** Milliseconds since 1970. */
    val lastSeen: Long? = null,
    /** Headphones: the colour the user picked ([HeadsetColor] id), and the one they reported last. */
    val color: String? = null,
    val reportedColor: String? = null,
    /** The colour stored in the headphones before FlyEQ first wrote another one. */
    val originalColor: String? = null,
) {
    /** Made from the data of an app version without profiles, not yet tied to earbuds. */
    val isUnclaimed: Boolean get() = linkIDs.isEmpty()

    fun toJson(): JsonObject = JsonObject(buildMap {
        put("id", JsonPrimitive(id))
        put("name", JsonPrimitive(name))
        put("nameIsAuto", JsonPrimitive(nameIsAuto))
        put("linkIDs", JsonArray(linkIDs.map(::JsonPrimitive)))
        bluetoothName?.let { put("bluetoothName", JsonPrimitive(it)) }
        chip?.let { put("chip", JsonPrimitive(it)) }
        firmware?.let { put("firmware", JsonPrimitive(it)) }
        presetCount?.let { put("presetCount", JsonPrimitive(it)) }
        put("hasSlots", JsonPrimitive(hasSlots))
        detectedModel?.let { put("detectedModel", JsonPrimitive(it)) }
        lastSeen?.let { put("lastSeen", JsonPrimitive(it)) }
        color?.let { put("color", JsonPrimitive(it)) }
        reportedColor?.let { put("reportedColor", JsonPrimitive(it)) }
        originalColor?.let { put("originalColor", JsonPrimitive(it)) }
    })

    companion object {
        /** Tolerant of older or partial entries; null when id or name is missing. */
        fun fromJson(e: JsonElement): DeviceProfile? {
            val o = e as? JsonObject ?: return null
            fun s(k: String) = (o[k] as? JsonPrimitive)?.takeIf { it.isString }?.content
            return DeviceProfile(
                id = s("id") ?: return null,
                name = s("name") ?: return null,
                nameIsAuto = (o["nameIsAuto"] as? JsonPrimitive)?.booleanOrNull ?: false,
                linkIDs = (o["linkIDs"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content } ?: emptyList(),
                bluetoothName = s("bluetoothName"),
                chip = s("chip"),
                firmware = s("firmware"),
                presetCount = (o["presetCount"] as? JsonPrimitive)?.intOrNull,
                hasSlots = (o["hasSlots"] as? JsonPrimitive)?.booleanOrNull ?: false,
                detectedModel = s("detectedModel"),
                lastSeen = (o["lastSeen"] as? JsonPrimitive)?.longOrNull,
                color = s("color"),
                reportedColor = s("reportedColor"),
                originalColor = s("originalColor"),
            )
        }

        fun listToJson(list: List<DeviceProfile>): String = JsonArray(list.map { it.toJson() }).toString()

        fun listFromJson(text: String?): List<DeviceProfile> =
            runCatching { kotlinx.serialization.json.Json.parseToJsonElement(text ?: return emptyList()).jsonArray }
                .getOrNull()?.mapNotNull(::fromJson) ?: emptyList()
    }
}

/** Which profile connected earbuds belong to. Mirror of `ProfileMatch` in RaceKit, same fixture. */
sealed interface ProfileMatch {
    /** Seen before with this link: that profile. */
    data class Known(val id: String) : ProfileMatch
    /** The profile made from older data that no earbuds have claimed yet, and these earbuds have its chip. */
    data class Adopt(val id: String) : ProfileMatch
    /** Same chip and Bluetooth name over a kind of link the profile never used: asked once, never merged silently. */
    data class Ask(val id: String) : ProfileMatch
    /** New earbuds: a profile of their own. */
    data object New : ProfileMatch

    companion object {
        /** The kind of a link id ("ble", "bt"): ids of one kind identify one physical pair on this device. */
        fun kind(linkID: String): String = linkID.substringBefore(':')

        fun find(linkID: String, name: String, chip: String?, profiles: List<DeviceProfile>): ProfileMatch {
            profiles.firstOrNull { linkID in it.linkIDs }?.let { return Known(it.id) }
            // Older data goes to the earbuds it was made with: same chip, or any when it never saw one.
            profiles.firstOrNull { it.isUnclaimed && (it.chip == null || it.chip == chip) }?.let { return Adopt(it.id) }
            // A profile that already knows an id of this kind belongs to other earbuds (an identical second pair).
            val kind = kind(linkID)
            if (chip != null) {
                profiles.firstOrNull { p ->
                    p.chip == chip && p.bluetoothName == name && p.linkIDs.none { kind(it) == kind }
                }?.let { return Ask(it.id) }
            }
            return New
        }

        /**
         * Profiles new earbuds may be assigned to ("Already Added", e.g. after the phone forgot them), best first.
         * Only the same chip, and the same model when both are known: a Max profile never goes onto in-ears. A
         * profile whose chip was never read fits only earbuds whose chip cannot be read either.
         */
        fun candidates(
            name: String, chip: String?, model: String?, profiles: List<DeviceProfile>,
            models: Map<String, String> = emptyMap(),
        ): List<DeviceProfile> {
            val fitting = profiles.filter { p ->
                p.chip == chip && !(model != null && models[p.id] != null && models[p.id] != model)
            }
            fun score(p: DeviceProfile) = (if (p.bluetoothName == name) 2 else 0) + (if (model != null && models[p.id] == model) 1 else 0)
            return fitting.sortedByDescending(::score)  // stable: equal scores keep the order
        }
    }
}
