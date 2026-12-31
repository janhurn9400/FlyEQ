package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray

/**
 * Clone models as the AirReps community lists them (airpodsreplicas.com, docs/protocol.md → "Chip landscape of the
 * clones"). Shown so the user can name their model in the diagnostics report; never unlocks a command. Mirror of
 * `CloneModels.swift`, both checked against shared/fixtures/clone-models.json.
 */
data class CloneModel(
    val id: String,
    val name: String,
    /** TigerBuilder, HR, Huilian, Jenny; the chip maker when the builder is unknown (BES). */
    val builder: String,
    /** Chip name prefixes as the buds report them (NVKEY 0x1002). Empty for non-Airoha chips. */
    val chips: List<String>,
    val app: String,
    /** What the community reports; empty when unknown. */
    val features: List<String>,
    /** [UnknownDevice.guess] that leads to this model. */
    val guess: String? = null,
    /** Over-ear headphones (the "Max" replicas): one battery, no case lid. */
    val headphones: Boolean = false,
    /**
     * What Flycc calls the factory presets on this model, by preset index (the buds only report the index and how many
     * there are). Null when unknown; FlyEQ then numbers them.
     */
    val presetNames: List<String>? = null,
    /**
     * The further settings Flycc shows for this model; null = all FlyEQ knows. FlyEQ shows and writes only these, e.g. no
     * stem or head-tracking settings on the Max V3 TB, whose bytes mean something unknown.
     */
    val options: List<BudsOption>? = null,
    /** The noise modes Flycc offers for this model; null = all four. The Max V3 TB has no adaptive mode. */
    val noiseModes: List<NoiseControl>? = null,
    /**
     * Unverified chip whose live custom EQ (`0x0E03`, RAM only) was confirmed by ear in a tester's report: custom EQs
     * play live on it, built on the factory tunings it stores in the old layout (`0xF233` → `0xF234`). Saving to the
     * buds' slots stays off (different keys there).
     */
    val liveEQ: Boolean = false,
    /**
     * Third number of the firmware version (NVKEY `0xFC06`, "V310.1.705.59" → 705): the TigerBuilder project, which tells
     * models of one chip apart (AirReps Studio's `resolveModel`). Empty when unknown.
     */
    val firmwareProjects: List<Int> = listOf(),
    /**
     * First number of the firmware version, where the project number alone is ambiguous: 152.6.230.x is the Max V3P
     * (H230), 130.6.230.x are small earbuds (S230, AirReps Studio). Null when it doesn't matter.
     */
    val firmwareMajor: Int? = null,
    /** Byte 1 of the `0x2100/09` info answer, Flycc's project id (0x81 = the two-mic Max, H25). Empty when unknown. */
    val deviceProjects: List<Int> = listOf(),
    /** How the Bluetooth name of earbuds without RACE starts when it gives the model away. Empty when unknown. */
    val bluetoothNames: List<String> = listOf(),
)

/** The earbuds and case a clone looks like, which picks its 3D model (docs/models.md). [key] as in the fixture. */
enum class EarbudShape(val key: String) {
    /** The "Pro 1" and "Pro 2" replicas, and earbuds whose model is not known. */
    PRO_2("pro2"),
    PRO_3("pro3"),
    /** Without silicone tips: the models named by a bare number ("4 V3 TB"). */
    OPEN("open");

    companion object {
        fun of(model: CloneModel?) = when {
            model == null -> PRO_2
            model.name.first().isDigit() -> OPEN
            model.name.startsWith("Pro 3") -> PRO_3
            else -> PRO_2
        }
    }
}

object CloneModels {
    /** Report value when the user does not know their model. */
    const val UNKNOWN = "unknown"

    /** Feature keys (same strings as the Swift enum and the fixture). */
    object F {
        const val eq = "eq"
        const val customEQ = "customEQ"
        const val anc = "anc"
        const val touch = "touch"
        const val pressureSensitivity = "pressureSensitivity"
        const val headTracking = "headTracking"
        const val ancBalance = "ancBalance"
    }

    val all: List<CloneModel> = listOf(
        CloneModel("tb-pro3-v7", "Pro 3 V7 TB", "TigerBuilder", listOf("AB1571AM"), "FlyCC",
            listOf(F.eq, F.customEQ, F.anc, F.touch, F.pressureSensitivity, F.headTracking, F.ancBalance), firmwareProjects = listOf(865)),
        CloneModel("tb-pro2-v5.3", "Pro 2 V5.3 TB", "TigerBuilder", listOf("AB1571AM"), "FlyCC",
            listOf(F.eq, F.customEQ, F.anc, F.touch, F.pressureSensitivity, F.headTracking, F.ancBalance), firmwareProjects = listOf(705)),
        CloneModel("tb-4-v3", "4 V3 TB", "TigerBuilder", listOf("AB1571AM"), "FlyCC",
            listOf(F.eq, F.customEQ, F.anc, F.touch, F.pressureSensitivity, F.headTracking, F.ancBalance), firmwareProjects = listOf(605)),
        CloneModel("tb-pro2-v5.2", "Pro 2 V5.2 TB", "TigerBuilder", listOf("AB1562AE", "AB1562E", "AB1562F"), "FlyCC",
            listOf(F.eq, F.customEQ, F.anc, F.touch, F.pressureSensitivity, F.headTracking, F.ancBalance), firmwareProjects = listOf(505, 52)),
        CloneModel("tb-max-v3", "Max V3 TB", "TigerBuilder", listOf("AB1562AE", "AB1562E"), "FlyCC",
            listOf(F.eq, F.customEQ, F.anc, F.touch, F.pressureSensitivity, F.headTracking, F.ancBalance), headphones = true,
            presetNames = listOf("Z EQ", "Ultra Bass", "Pure Voice"),
            options = listOf(BudsOption.WEAR_DETECTION, BudsOption.ANC_FILTER, BudsOption.GAME_MODE, BudsOption.WIND_NOISE,
                BudsOption.WIND_SENSITIVITY, BudsOption.END_CALL),
            noiseModes = listOf(NoiseControl.OFF, NoiseControl.ANC, NoiseControl.TRANSPARENCY), liveEQ = true,
            firmwareProjects = listOf(25), deviceProjects = listOf(0x81)),
        CloneModel("tb-pro1-v4.9", "Pro 1 V4.9", "TigerBuilder", listOf("AB1562AE"), "FlyCC",
            listOf(F.eq, F.customEQ, F.anc, F.touch, F.pressureSensitivity, F.headTracking, F.ancBalance)),
        CloneModel("tb-pro3-v6", "Pro 3 V6 TB", "TigerBuilder", listOf("AB1563E", "AB1562E"), "FlyCC",
            listOf(F.eq, F.touch), firmwareProjects = listOf(82)),
        CloneModel("tb-4-v2", "4 V2 TB", "TigerBuilder", listOf("AB1563E", "AB1562E"), "FlyCC",
            listOf(F.eq, F.touch), firmwareProjects = listOf(62, 65)),
        CloneModel("tb-2-v3e", "2 V3E", "TigerBuilder", listOf("AB1563E", "AB1562E"), "FlyCC",
            listOf(F.eq, F.touch), firmwareProjects = listOf(235)),
        CloneModel("tb-max-v3p", "Max V3P", "TigerBuilder", listOf("AB1561M", "AB1562F"), "FlyCC",
            listOf(), headphones = true, firmwareProjects = listOf(230), firmwareMajor = 152),
        CloneModel("tb-max-v2-metal", "Max V2 Metal", "TigerBuilder", listOf("AB1561M", "AB1562F"), "FlyCC",
            listOf(), headphones = true),
        CloneModel("hr-pro2-v5.3", "Pro 2 V5.3 HR", "HR", listOf("AB1562AE", "AB1562E"), "BullSuper",
            listOf()),
        CloneModel("hr-pro2-v5.2", "Pro 2 V5.2 HR", "HR", listOf("AB1562AE", "AB1562E"), "BullSuper",
            listOf()),
        CloneModel("huilian-pro3-v7", "Pro 3 V7 Huilian (377H3)", "Huilian", listOf(), "StarFun",
            listOf(), guess = "huilian"),
        CloneModel("huilian-pro3-v6", "Pro 3 V6 Huilian (247)", "Huilian", listOf(), "StarFun",
            listOf(), guess = "huilian"),
        CloneModel("huilian-pro2-v5.4", "Pro 2 V5.4 Huilian (377)", "Huilian", listOf(), "StarFun",
            listOf(), guess = "huilian"),
        CloneModel("huilian-pro2-v5.3", "Pro 2 V5.3 Huilian (277 Pro Max)", "Huilian", listOf(), "StarFun",
            listOf(), guess = "huilian"),
        CloneModel("huilian-4-v2", "4 V2 Huilian (247)", "Huilian", listOf(), "StarFun",
            listOf(), guess = "huilian"),
        CloneModel("huilian-3-v1.2", "3 V1.2 Huilian (A10)", "Huilian", listOf(), "StarFun",
            listOf(), guess = "huilian"),
        // XiaoBai chip, sold only by Jenny, no companion app (AirReps); recognised by its own GATT service (issue #6).
        CloneModel("jenny-pro3-se", "Pro 3 SE (XiaoBai)", "Jenny", listOf(), "none",
            listOf(), guess = "xiaobai"),
        // Not in the AirReps table: the earbuds of issue #13, "BES" on the box, recognised by their Bluetooth name.
        CloneModel("bes-pro2-cs", "Pro 2 BES2600 (CsPro2 Hyb)", "BES", listOf("BES2600"), "HBluetooth",
            listOf(F.eq, F.customEQ, F.headTracking), guess = "bes",
            options = listOf(BudsOption.WEAR_DETECTION, BudsOption.GAME_MODE),
            noiseModes = listOf(NoiseControl.OFF, NoiseControl.ANC, NoiseControl.TRANSPARENCY), bluetoothNames = listOf("CsPro2")),
    )

    /** Models that use the chip the buds reported (e.g. "AB1562AE_Earbuds"), in table order. */
    fun candidates(chipName: String?): List<CloneModel> {
        val short = chipName?.substringBefore('_')?.uppercase()?.takeIf { it.isNotEmpty() } ?: return emptyList()
        return all.filter { m -> m.chips.any { short.startsWith(it) } }
    }

    /** Models for earbuds without RACE, from the detection guess (e.g. "huilian"). */
    fun candidatesForGuess(guess: String?): List<CloneModel> = if (guess == null) emptyList() else all.filter { it.guess == guess }

    fun model(id: String?): CloneModel? = all.firstOrNull { it.id == id }

    /**
     * The model the buds give away themselves, among the chip's candidates: Flycc's project id in the info answer first,
     * else the project number in the firmware version. Null unless exactly one model fits; the user's own pick always
     * wins. Read data only, it unlocks nothing a picked model would not.
     */
    fun detect(chipName: String?, firmware: String?, info: ByteArray?): CloneModel? {
        val candidates = candidates(chipName)
        if (info != null && info.size > 1 && info[0].toInt() == VendorSub.INFO) {
            candidates.filter { (info[1].toInt() and 0xFF) in it.deviceProjects }.singleOrNull()?.let { return it }
        }
        val (major, project) = firmwareVersion(firmware) ?: return null
        return candidates.filter { project in it.firmwareProjects && (it.firmwareMajor ?: major) == major }.singleOrNull()
    }

    /** The model of earbuds without RACE, from the Bluetooth name. Other earbuds with the same chip get none. */
    fun detect(device: UnknownDevice): CloneModel? {
        val name = device.name?.takeIf { !device.race } ?: return null
        return all.firstOrNull { m ->
            (device.guess == null || device.guess == m.guess) && m.bluetoothNames.any { name.startsWith(it, ignoreCase = true) }
        }
    }

    /** "V310.1.705.59" → 310 to 705: the first and third of four dotted numbers (major, project). */
    fun firmwareVersion(firmware: String?): Pair<Int, Int>? {
        val m = firmware?.let { Regex("""V?(\d+)\.(\d+)\.(\d+)\.(\d+)""").find(it) } ?: return null
        return (m.groupValues[1].toIntOrNull() ?: return null) to (m.groupValues[3].toIntOrNull() ?: return null)
    }

    /** The report entry for the user's choice (an id from the table or [UNKNOWN]), same keys as RaceKit's `ModelReport`. */
    fun report(id: String): JsonObject = buildJsonObject {
        val m = model(id)
        if (m == null) { put("id", UNKNOWN); return@buildJsonObject }
        put("builder", m.builder)
        if (m.features.isNotEmpty()) putJsonArray("expected") { m.features.forEach { add(JsonPrimitive(it)) } }
        put("id", m.id)
        put("name", m.name)
    }
}
