package io.github.janhurn9400.flyeq.race

// Flycc vendor channel inside RACE id 0x2100 (AB1571AM). Mirror of RaceKit/Flycc.swift, see docs/protocol.md.
// Display names live in the app's string resources (German + English); the names here are for the log only.

object RaceID {
    const val VENDOR = 0x2100
    const val NVKEY_READ = 0x0A00
    const val TARGETS = 0x0D00

    /** Airoha DSP_REALTIME_PEQ: custom EQ curve, RAM only (verified 2026-12-03). */
    const val PEQ_REALTIME = 0x0E03

    /** Airoha SDK RACE_GET_MMI_COMMON_CONFIG (AB1568 branch), read only. Payload: module id u16 LE. */
    const val MMI_CONFIG_GET = 0x2C83

    /** Airoha SDK RACE_GET_A2DP_PARAMETER: codec, bit rate, latency of the audio stream (read only, [AudioLink]). */
    const val AUDIO_LINK = 0x0CCF

    /** Airoha SDK RACE_GET_BUILD_VERSION_INFO: board, SDK version, build time (read only, [BuildInfo]). */
    const val BUILD_INFO = 0x1E08

    // Custom EQ slots, as Flycc Android saves them (verified with the CLI 2026-12-05, PeqSlots.kt).
    const val NVKEY_WRITE = 0x0A01
    const val NVKEY_PREPARE = 0x0A03

    /** Relay to the partner bud: partner address (2 bytes from 0x0D00) + inner frame; answer as indication. */
    const val RELAY = 0x0D01
    const val PEQ_GROUP_APPLY = 0x09FD
    const val EQ_SELECT = 0x0900
    const val EQ_CURRENT = 0x0901
}

object VendorSub {
    const val INFO = 0x09
    const val SETTINGS = 0x0A
    const val STATUS = 0x0D
    const val CHALLENGE = 0x0E
    const val SET = 0x0F
}

/** Setting ids used with `0F <id> 00 00 <value>`. */
object SettingID {
    const val WEAR_DETECTION = 0x01
    const val ANC_FILTER = 0x08
    const val NOISE_CONTROL = 0x09
    const val EQ_PRESET = 0x0A
    const val GAME_MODE = 0x0B
    const val WIND_NOISE = 0x10
    const val HEAD_TRACKING = 0x14
    const val CONVERSATION_AWARENESS = 0x21
}

enum class NoiseControl(val raw: Int, val logName: String) {
    OFF(1, "Off"), ANC(2, "ANC"), TRANSPARENCY(3, "Transparency"), ADAPTIVE(4, "Adaptive");

    companion object {
        fun of(raw: Int): NoiseControl? = entries.firstOrNull { it.raw == raw }
    }
}

enum class EQPreset(val raw: Int, val displayName: String) {
    SL_EQ(0, "SL EQ"), PURE_VOICE(1, "Pure Voice"), ELECTRIC_SOUND(2, "Electric Sound"), HIFI(3, "HiFi"),
    ULTRA_BASS(4, "Ultra Bass");

    companion object {
        fun of(raw: Int): EQPreset? = entries.firstOrNull { it.raw == raw }
    }
}

enum class ANCFilter(val raw: Int) {
    TRAFFIC(1), INDOOR(2), MEDITATION(3);

    companion object {
        fun of(raw: Int): ANCFilter? = entries.firstOrNull { it.raw == raw }
    }
}

/**
 * Further Flycc settings (`0F <id> 00 00 <value>`). In the `0A` settings array the value sits at index = setting id
 * (confirmed by the Flycc Android capture 2026-12-05). Writing needs approval per id in [OutgoingGuard].
 */
enum class BudsOption(val raw: Int, val logName: String) {
    WEAR_DETECTION(0x01, "Wear detection"),
    ANC_FILTER(0x08, "ANC filter"),
    GAME_MODE(0x0B, "Low-latency mode"),
    WIND_NOISE(0x10, "Wind noise reduction"),
    HEAD_TRACKING(0x14, "Head Tracking"),
    CONVERSATION_AWARENESS(0x21, "Conversation Awareness"),

    // Flycc Android capture 2026-12-05, verified with the CLI the same day (docs/protocol.md).
    PRESS_SENSITIVITY_LEFT(0x11, "Left stem sensitivity"),
    PRESS_SENSITIVITY_RIGHT(0x12, "Right stem sensitivity"),
    PRESS_TIMING(0x13, "Press timing"),
    WIND_SENSITIVITY(0x16, "Wind sensitivity"),
    END_CALL(0x1A, "End call");

    /** Allowed values. For on/off options the first value is "off", the second "on". */
    /** Same spelling as the Swift case and shared/fixtures/clone-models.json, e.g. `wearDetection`. */
    val key: String
        get() = name.lowercase().split('_').let { p -> p.first() + p.drop(1).joinToString("") { it.replaceFirstChar(Char::uppercase) } }

    val values: List<Int>
        get() = when (this) {
            WEAR_DETECTION, GAME_MODE, WIND_NOISE -> listOf(0, 1)
            ANC_FILTER -> ANCFilter.entries.map { it.raw }
            HEAD_TRACKING -> listOf(1, 2, 3)
            // 01 = on (capture: set to 01, read back 01). 02 stood there before it was switched on: off, unconfirmed.
            CONVERSATION_AWARENESS -> listOf(2, 1)
            PRESS_SENSITIVITY_LEFT, PRESS_SENSITIVITY_RIGHT -> PRESS_SENSITIVITY_RANGE.toList()
            PRESS_TIMING -> (0..2).flatMap { long -> (0..2).map { speed -> pressTiming(speed, long) } }
            WIND_SENSITIVITY -> listOf(0, 1, 2)
            END_CALL -> listOf(0, 1)
        }

    val isToggle: Boolean get() = this in setOf(WEAR_DETECTION, GAME_MODE, WIND_NOISE, CONVERSATION_AWARENESS)
    val onValue: Int? get() = if (isToggle) values[1] else null
    val offValue: Int? get() = if (isToggle) values[0] else null

    companion object {
        fun of(raw: Int): BudsOption? = entries.firstOrNull { it.raw == raw }

        /** Default of the press sensitivity ("Reset" in Flycc). */
        const val PRESS_SENSITIVITY_DEFAULT = 75

        /** Range the press sensitivity was seen and tested in (Flycc's slider, 50–100 %). */
        val PRESS_SENSITIVITY_RANGE = 50..100

        /** Press timing byte: low nibble press speed, high nibble long press, each 0 (faster/shorter) … 2. */
        fun pressTiming(speed: Int, longPress: Int): Int = (longPress shl 4) or speed
    }
}

data class Level(val percent: Int, val charging: Boolean) {
    constructor(byte: Int) : this(byte and 0x7F, byte and 0x80 != 0)
}

data class Battery(val left: Level, val right: Level, val case: Level, val lidOpen: Boolean) {
    companion object {
        /** From `<right> <left> <case> <flags>`. */
        fun of(right: Int, left: Int, case: Int, flags: Int) =
            Battery(Level(left), Level(right), Level(case), flags and 0x80 != 0)
    }
}

/** The settings array returned by `0x2100 / 0A` (payload incl. the leading 0A). */
class DeviceSettings(val raw: ByteArray) {
    val noiseControl: NoiseControl? get() = byte(NOISE_CONTROL_INDEX)?.let { NoiseControl.of(it) }
    val ancFilter: ANCFilter? get() = byte(ANC_FILTER_INDEX)?.let { ANCFilter.of(it) }
    val eqPreset: EQPreset?
        get() = eqSelection?.let { if (it <= EQPreset.entries.size) EQPreset.of(it - 1) else null }

    /** The selected EQ group as `0x0900` counts it: 1–5 factory presets, 6+ custom slots. */
    val eqSelection: Int?
        get() {
            val b = byte(EQ_PRESET_INDEX) ?: return null
            val groups = b shr 4
            val index = b and 0x0F
            // The Max V3 TB leaves its hidden fourth factory group out of the count: with a custom slot playing it
            // reports 0x44 (4 groups, index 4; tester's report 2026-12-25), so an index equal to the count is valid.
            if (groups !in GROUP_RANGE || index > groups) return null
            return index + 1
        }

    /** How many factory presets the buds have (high nibble of the EQ byte, at most the five FlyEQ knows). */
    val eqPresetCount: Int?
        get() {
            val groups = (byte(EQ_PRESET_INDEX) ?: return null) shr 4
            return if (groups in GROUP_RANGE) minOf(groups, EQPreset.entries.size) else null
        }

    /** Layout of the Flycc settings answer as on AB1571AM. Used to allow experimental writes on other chips. */
    val looksLikeFlycc: Boolean
        get() = raw.size > EQ_PRESET_INDEX && raw.u8(0) == VendorSub.SETTINGS && noiseControl != null && eqSelection != null

    /**
     * The full AB1571AM layout (every known setting index present, 5 or more EQ groups). Custom EQ on unverified chips
     * needs it; a shorter layout such as the Max V3 TB's (31 bytes, 3 groups) only gets noise, presets and options.
     */
    val hasFullFlyccLayout: Boolean
        get() = looksLikeFlycc && raw.size > BudsOption.CONVERSATION_AWARENESS.raw && (eqPresetCount ?: 0) >= 5

    /** Raw value of a further setting (index = setting id). */
    fun value(option: BudsOption): Int? = byte(option.raw)

    /** On/off state of a switch option; null if unknown or not a switch. */
    fun isOn(option: BudsOption): Boolean? {
        val v = value(option) ?: return null
        val on = option.onValue ?: return null
        return v == on
    }

    data class Change(val index: Int, val before: Int, val after: Int)

    /** Every byte that differs. */
    fun diff(other: DeviceSettings): List<Change> =
        (0 until maxOf(raw.size, other.raw.size)).mapNotNull { i ->
            val a = byte(i) ?: -1
            val b = other.byte(i) ?: -1
            if (a == b) null else Change(i, a, b)
        }

    fun byte(i: Int): Int? = if (i < raw.size) raw.u8(i) else null

    /** A copy with one byte changed (demo buds, tests). */
    fun with(index: Int, value: Int): DeviceSettings =
        DeviceSettings(raw.copyOf().also { it[index] = value.toByte() })

    override fun equals(other: Any?) = other is DeviceSettings && other.raw.contentEquals(raw)
    override fun hashCode() = raw.contentHashCode()

    companion object {
        /** BES2600 earbuds have no such array: their switches in the places Flycc has them, the rest unknown (FF). */
        internal fun of(state: Bes.State): DeviceSettings {
            val raw = ByteArray(12) { 0xFF.toByte() }
            raw[0] = VendorSub.SETTINGS.toByte()
            state.wearDetection?.let { raw[BudsOption.WEAR_DETECTION.raw] = if (it) 1 else 0 }
            state.noise?.let { raw[NOISE_CONTROL_INDEX] = it.raw.toByte() }
            state.gameMode?.let { raw[BudsOption.GAME_MODE.raw] = if (it) 1 else 0 }
            return DeviceSettings(raw)
        }

        const val NOISE_CONTROL_INDEX = 9
        const val ANC_FILTER_INDEX = 8

        /**
         * High nibble: number of EQ groups (5 factory presets, +1 per custom slot ever saved), low nibble: the
         * selected group, 0-based.
         */
        const val EQ_PRESET_INDEX = 10
        /** EQ groups the settings byte announces: AB1571AM 5 + 4 custom slots, the Max V3 TB (AB1562E) only 3. */
        val GROUP_RANGE = 3..9
    }
}

/** Everything we understand about a received frame. */
sealed class FlyccMessage {
    data class BatteryMsg(val battery: Battery) : FlyccMessage()
    data class Settings(val settings: DeviceSettings) : FlyccMessage()
    data class SetAck(val setting: Int, val ok: Boolean) : FlyccMessage()
    data class NoiseControlChanged(val value: NoiseControl) : FlyccMessage()
    data class GameModeChanged(val on: Boolean) : FlyccMessage()
    data class StatusEvent(val event: Int) : FlyccMessage()
    class Info(val data: ByteArray) : FlyccMessage()
    class NvkeyValue(val value: ByteArray) : FlyccMessage()

    /** Answer to `0x0E03`: status 00 = accepted. */
    data class PeqAck(val ok: Boolean) : FlyccMessage()
    data class Other(val packet: RacePacket) : FlyccMessage()

    companion object {
        fun of(p: RacePacket): FlyccMessage {
            val d = p.payload
            if (p.type == RaceType.COMMAND || p.type == RaceType.COMMAND_NO_RESPONSE) return Other(p)
            if (p.id == RaceID.PEQ_REALTIME) return PeqAck(d.isNotEmpty() && d.u8(0) == 0)
            if (p.id == RaceID.NVKEY_READ) return NvkeyValue(if (d.size > 2) d.copyOfRange(2, d.size) else ByteArray(0))
            if (p.id != RaceID.VENDOR || d.isEmpty()) return Other(p)
            return when (d.u8(0)) {
                VendorSub.STATUS -> when {
                    d.size >= 6 && (d.u8(1) == 0x00 || d.u8(1) == 0x05) ->
                        BatteryMsg(Battery.of(d.u8(2), d.u8(3), d.u8(4), d.u8(5)))
                    d.size >= 3 && d.u8(1) == 0x08 ->
                        NoiseControl.of(d.u8(2))?.let { NoiseControlChanged(it) } ?: StatusEvent(d.u8(1))
                    // AB1562E (Max V3 TB): 0D 01 <R> <L> <case> <flags> <mode> 00; Off is not pushed.
                    d.size >= 7 && d.u8(1) == 0x01 ->
                        NoiseControl.of(d.u8(6))?.let { NoiseControlChanged(it) } ?: StatusEvent(d.u8(1))
                    d.size >= 3 && d.u8(1) == 0x07 -> GameModeChanged(d.u8(2) != 0)
                    d.size >= 2 -> StatusEvent(d.u8(1))
                    else -> Other(p)
                }
                VendorSub.SETTINGS -> if (d.size > DeviceSettings.EQ_PRESET_INDEX) Settings(DeviceSettings(d)) else Other(p)
                VendorSub.SET -> if (d.size >= 5) SetAck(d.u8(1), d.u8(2) == 1 && d.u8(3) == 0 && d.u8(4) == 0) else Other(p)
                VendorSub.INFO -> Info(d)
                else -> Other(p)
            }
        }

        /** The battery part at the end of the `09` info answer has the same layout as the status push. */
        fun batteryFromInfo(d: ByteArray): Battery? {
            if (d.isEmpty() || d.u8(0) != VendorSub.INFO || d.size < 12) return null
            val n = d.size
            return Battery.of(d.u8(n - 4), d.u8(n - 3), d.u8(n - 2), d.u8(n - 1))
        }
    }
}

/** Frames the app sends. Every one of them must pass [OutgoingGuard]. */
object FlyccCommand {
    /** `0x2100 / 09`: device info. Flycc on iOS sends prj = 0x45. */
    fun requestInfo(prj: Int = 0x45): ByteArray =
        RaceFrame.encode(RaceType.COMMAND, RaceID.VENDOR, bytesOf(VendorSub.INFO, 0x44, prj, 0x56, 0x49, 0x43, prj))

    /** `0x2100 / 0A`: read all settings. Starts the 0D status push. */
    fun requestSettings(): ByteArray = RaceFrame.encode(RaceType.COMMAND, RaceID.VENDOR, bytesOf(VendorSub.SETTINGS))

    /** `0x0A00`: read an NVKEY (read only). */
    fun requestNVKey(key: Int, maxLength: Int = 1000): ByteArray =
        RaceFrame.encode(RaceType.COMMAND, RaceID.NVKEY_READ, le16(key) + le16(maxLength))

    fun set(noise: NoiseControl): ByteArray = set(SettingID.NOISE_CONTROL, noise.raw)
    fun set(preset: EQPreset): ByteArray = set(SettingID.EQ_PRESET, preset.raw)
    fun set(option: BudsOption, value: Int): ByteArray = set(option.raw, value)

    /** `0x2C83`: read one MMI config module (SDK AB1568 branch, read only). */
    fun requestMMIConfig(module: Int): ByteArray = RaceFrame.encode(RaceType.COMMAND, RaceID.MMI_CONFIG_GET, le16(module))

    /** `0x0CCF`: audio stream info (read only, no payload). */
    fun requestAudioLink(): ByteArray = RaceFrame.encode(RaceType.COMMAND, RaceID.AUDIO_LINK, ByteArray(0))

    /** `0x1E08`: firmware build info (read only, no payload). */
    fun requestBuildInfo(): ByteArray = RaceFrame.encode(RaceType.COMMAND, RaceID.BUILD_INFO, ByteArray(0))

    /**
     * `0x0E03`: custom EQ curve (DSP realtime PEQ, RAM only). Coefficients for 44.1 and 48 kHz.
     * Replaces the active preset curve until a preset is selected again.
     */
    fun realtimePEQ(bands: List<PEQBand>, masterGain: Double = 0.0): ByteArray =
        RaceFrame.encode(RaceType.COMMAND, RaceID.PEQ_REALTIME, AirohaPEQ.realtimePayload(bands, masterGain))

    /** `0x2100 / 0F <setting> 00 00 <value>`, byte layout exactly as Flycc. */
    internal fun set(setting: Int, value: Int): ByteArray =
        RaceFrame.encode(RaceType.COMMAND, RaceID.VENDOR, bytesOf(VendorSub.SET, setting, 0, 0, value))
}
