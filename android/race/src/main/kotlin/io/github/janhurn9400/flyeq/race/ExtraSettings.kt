package io.github.janhurn9400.flyeq.race

/**
 * Settings in Flycc's `0A` settings array; value at index = setting id. Most are shown read only; the
 * four feature toggles in [TOGGLES] are written (see [writeValue] for their reverse-engineering basis).
 * Ids and value names from AirReps Studio (MIT), which cites Flycc's `SettingFragment`. `0xFF` = the
 * model does not have it; the capability bits of the `0x2100/09` info answer hide more, like Flycc does.
 * Mirror of RaceKit/Sources/RaceKit/ExtraSettings.swift, checked against
 * shared/fixtures/extra-settings.json.
 */
enum class ExtraSetting(val key: String, val index: Int, val group: Group) {
    DOUBLE_TAP_LEFT("doubleTapLeft", 4, Group.CONTROLS),
    DOUBLE_TAP_RIGHT("doubleTapRight", 5, Group.CONTROLS),
    PRESS_AND_HOLD_LEFT("pressAndHoldLeft", 6, Group.CONTROLS),
    PRESS_AND_HOLD_RIGHT("pressAndHoldRight", 7, Group.CONTROLS),
    TRIPLE_TAP_LEFT("tripleTapLeft", 12, Group.CONTROLS),
    TRIPLE_TAP_RIGHT("tripleTapRight", 13, Group.CONTROLS),
    FIVE_TAPS_LEFT("fiveTapsLeft", 14, Group.CONTROLS),
    FIVE_TAPS_RIGHT("fiveTapsRight", 15, Group.CONTROLS),
    TOUCH_WHILE_WORN("touchWhileWorn", 30, Group.CONTROLS),
    IN_EAR_SENSITIVITY_LEFT("inEarSensitivityLeft", 31, Group.CONTROLS),
    IN_EAR_SENSITIVITY_RIGHT("inEarSensitivityRight", 32, Group.CONTROLS),
    HEY_SIRI("heySiri", 2, Group.FEATURES),
    CONNECTION_POPUP("connectionPopup", 3, Group.FEATURES),
    CASE_CHIME("caseChime", 23, Group.FEATURES),
    HEAD_GESTURES("headGestures", 34, Group.FEATURES),
    MULTIPOINT("multipoint", 36, Group.FEATURES),
    MULTIPOINT_SWITCHING("multipointSwitching", 21, Group.FEATURES),
    ADAPTIVE_ANC("adaptiveANC", 28, Group.FEATURES),
    VIVID_TRANSPARENCY("vividTransparency", 29, Group.FEATURES),
    DIGITAL_CROWN("digitalCrown", 24, Group.HEADPHONES),
    ANC_BUTTON("ancButton", 25, Group.HEADPHONES);

    enum class Group { CONTROLS, FEATURES, HEADPHONES }

    /** The value as read. Names are English keys from Flycc's lists (the app localizes them). */
    sealed interface Value {
        data object On : Value
        data object Off : Value
        data class Named(val name: String) : Value
        data class Percent(val percent: Int) : Value
        data class Raw(val value: Int) : Value
    }

    data class Reading(val setting: ExtraSetting, val value: Value) {
        /** Whether a toggle reading means on (head gestures read as a named on-value, e.g. "On, nod to accept"). */
        val isOn: Boolean get() = value == Value.On || value is Value.Named

        /** For tests and the diagnostics export: "On", "Off", "42 %", the name, or "value 7". */
        val text: String
            get() = when (value) {
                Value.On -> "On"
                Value.Off -> "Off"
                is Value.Named -> value.name
                is Value.Percent -> "${value.percent} %"
                is Value.Raw -> "value ${value.value}"
            }
    }

    /**
     * The byte to write for on/off, or null when FlyEQ does not write this setting. Values from AirReps
     * Studio's Flycc reverse engineering (Flycc's `SettingFragment`, MIT): Hey Siri and case chime are
     * 1/0, the connection pop-up is inverted (its Flycc id is "popup off": 0 = on, 1 = off), and head
     * gestures toggle bit `0x10` and keep the rest (the low nibble picks nod/shake). None of the four is
     * ACK-only in the 865.10 SET_SETTING jump table, and Studio ships all four as working toggles; the
     * case chime was also flipped and read back on real buds by Studio's parity harvest (2026-12-29).
     */
    fun writeValue(raw: Int, on: Boolean): Int? = when (this) {
        HEY_SIRI, CASE_CHIME -> if (on) 1 else 0
        CONNECTION_POPUP -> if (on) 0 else 1
        HEAD_GESTURES -> if (on) raw or 0x10 else raw and 0x10.inv()
        else -> null
    }

    internal fun decode(v: Int): Value? {        fun name(list: List<String>): Value = list.getOrNull(v)?.let { Value.Named(it) } ?: Value.Raw(v)
        return when (this) {
            DOUBLE_TAP_LEFT, DOUBLE_TAP_RIGHT -> name(DOUBLE_TAP)
            PRESS_AND_HOLD_LEFT, PRESS_AND_HOLD_RIGHT -> name(PRESS_AND_HOLD)
            TRIPLE_TAP_LEFT, TRIPLE_TAP_RIGHT -> name(TRIPLE_TAP)
            FIVE_TAPS_LEFT, FIVE_TAPS_RIGHT -> name(FIVE_TAPS)
            ANC_BUTTON -> name(ANC_BUTTON_NAMES)
            DIGITAL_CROWN -> if (v <= 1) name(DIGITAL_CROWN_NAMES) else Value.Raw(v)
            CONNECTION_POPUP -> if (v == 0) Value.On else Value.Off
            HEY_SIRI, CASE_CHIME, TOUCH_WHILE_WORN -> when (v) { 1 -> Value.On; 0 -> Value.Off; else -> Value.Raw(v) }
            ADAPTIVE_ANC, VIVID_TRANSPARENCY -> if (v != 0) Value.On else Value.Off
            IN_EAR_SENSITIVITY_LEFT, IN_EAR_SENSITIVITY_RIGHT -> if (v <= 100) Value.Percent(v) else null
            HEAD_GESTURES -> if (v and 0x10 == 0) Value.Off
                else Value.Named(if (v and 0x0F == 1) "On, shake to accept" else "On, nod to accept")
            MULTIPOINT -> when (v) { 1 -> Value.On; 2 -> Value.Off; else -> null }
            MULTIPOINT_SWITCHING -> when (v) { 0 -> Value.Named("Smart"); 1 -> Value.Named("Normal"); else -> null }
        }
    }

    companion object {
        /** The settings FlyEQ writes as on/off switches (see [writeValue]); everything else stays read only. */
        val TOGGLES = listOf(HEY_SIRI, CONNECTION_POPUP, CASE_CHIME, HEAD_GESTURES)

        val PRESS_AND_HOLD = listOf("Voice Control", "ANC / Transparency", "ANC / Off / Transparency",
            "Off / Transparency / Adaptive", "Off / Adaptive / ANC", "Transparency / Adaptive / ANC", "Off / Transparency",
            "Off / Adaptive", "Off / ANC", "Transparency / Adaptive", "Adaptive / ANC", "Off / Transparency / Adaptive / ANC")
        val DOUBLE_TAP = listOf("Voice Control", "Play / Pause", "Next Track", "Previous Track", "Off")
        val TRIPLE_TAP = listOf("Off", "ANC / Transparency", "ANC / Off / Transparency")
        val FIVE_TAPS = listOf("Off", "Low-latency mode on/off")
        val ANC_BUTTON_NAMES = listOf("ANC / Off", "Transparency / Off", "ANC / Transparency", "ANC / Off / Transparency")
        val DIGITAL_CROWN_NAMES = listOf("Back to Front", "Front to Back")

        /** What the buds report, in display order; settings the model does not have are left out. */
        fun read(settings: ByteArray, info: ByteArray?): List<Reading> {
            val raw = settings.map { it.toInt() and 0xFF }
            if (raw.size <= 10 || raw[0] != VendorSub.SETTINGS || raw[3] > 1) return emptyList()
            val caps = Capabilities(info)
            return entries.mapNotNull { s ->
                val v = raw.getOrNull(s.index) ?: return@mapNotNull null
                if (v == 0xFF || !caps.allows(s)) return@mapNotNull null
                s.decode(v)?.let { Reading(s, it) }
            }
        }
    }

    internal class Capabilities(info: ByteArray?) {
        val project: Int?
        val flags1: Int?
        val flags2: Int?

        init {
            val i = info?.map { it.toInt() and 0xFF }
            if (i != null && i.size >= 3 && i[0] == VendorSub.INFO) {
                project = i[1]; flags1 = i[2]
                flags2 = if (i.size > 7 && (i[1] != 0 || i[7] != 0)) i[7] else null
            } else { project = null; flags1 = null; flags2 = null }
        }

        val isMax get() = project == 0x80 || project == 0x81

        fun allows(s: ExtraSetting): Boolean = when (s) {
            DIGITAL_CROWN, ANC_BUTTON -> isMax
            DOUBLE_TAP_LEFT, DOUBLE_TAP_RIGHT, PRESS_AND_HOLD_LEFT, PRESS_AND_HOLD_RIGHT, TRIPLE_TAP_LEFT, TRIPLE_TAP_RIGHT,
            IN_EAR_SENSITIVITY_RIGHT -> !isMax
            FIVE_TAPS_LEFT, FIVE_TAPS_RIGHT -> !isMax && (flags1 == null || flags1 and 0x10 != 0)
            HEY_SIRI -> flags1 == null || flags1 and 0x01 != 0
            CONNECTION_POPUP -> flags2 == null || flags2 and 0x10 != 0
            MULTIPOINT_SWITCHING -> flags2 == null || flags2 and 0x04 != 0
            else -> true
        }
    }
}
