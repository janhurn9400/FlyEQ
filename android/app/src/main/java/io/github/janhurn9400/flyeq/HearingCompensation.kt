package io.github.janhurn9400.flyeq

import io.github.janhurn9400.flyeq.race.GraphicEQ
import io.github.janhurn9400.flyeq.race.HearingProfile
import io.github.janhurn9400.flyeq.race.PEQBand
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.abs

/**
 * The result of the hearing test (mirror of the Apple `HearingCompensation`): a boost for the pitches heard less
 * well, laid on top of whatever EQ plays, so the user keeps the sound they like. Personal: never shared, never
 * written to a slot; the app adds it live through `0x0E03` while it is connected.
 */
data class HearingCompensation(
    /** Quietest level heard per test frequency ([HearingProfile.frequencies]), dBFS. */
    val left: List<Double>,
    val right: List<Double>,
    /** Test frequencies not heard even at the loudest tone. */
    val notHeard: List<Double> = emptyList(),
    val strength: Double = HearingProfile.DEFAULT_STRENGTH,
    val enabled: Boolean = true,
    val date: Long = System.currentTimeMillis(),
    /** The 1 kHz retest differed by more than 10 dB from the first measurement: the result is uncertain. */
    val inconsistent: Boolean = false,
) {
    /** Ten band gains (0…[HearingProfile.MAX_BOOST] dB). */
    val gains: List<Double> get() = HearingProfile.gains(left, right, strength)

    /** The bands added to the curve (zero bands left out). */
    val bands: List<PEQBand> get() = GraphicEQ.bands(gains).filter { it.gain != 0.0 }

    /** Largest loss at 250/500 Hz when the low pitches were heard clearly worse (their boost stays limited). */
    val lowLoss: Double? get() = HearingProfile.lowLoss(left, right)

    /** Left minus right in dB, when the difference is worth a balance setting (3 dB or more). */
    val balanceHint: Double? get() = HearingProfile.balance(left, right).takeIf { abs(it) >= 3 }

    fun json(): String = JSONObject()
        .put("left", JSONArray(left)).put("right", JSONArray(right)).put("notHeard", JSONArray(notHeard))
        .put("strength", strength).put("enabled", enabled).put("date", date)
        .put("inconsistent", inconsistent).put("math", CURRENT_MATH).toString()

    /** As it travels with "Transfer to another device". */
    fun transferTuning() = io.github.janhurn9400.flyeq.race.PresetLibrary.Tuning(left, right, notHeard, strength, enabled)

    companion object {
        /** Taken over from another device: same thresholds, strength and switch; today's date. */
        fun fromTransfer(t: io.github.janhurn9400.flyeq.race.PresetLibrary.Tuning) =
            HearingCompensation(left = t.left, right = t.right, notHeard = t.notHeard, strength = t.strength, enabled = t.enabled)

        /** Version of the compensation math: none = before 2026-12-06 (default 50 %), 2 = default 30 %, 3 = default 20 %. */
        const val CURRENT_MATH = 3

        fun parse(s: String): HearingCompensation? = runCatching {
            val o = JSONObject(s)
            fun list(k: String) = o.optJSONArray(k)?.let { a -> (0 until a.length()).map { a.getDouble(it) } } ?: emptyList()
            HearingCompensation(list("left"), list("right"), list("notHeard"), strength(o),
                o.optBoolean("enabled", true), o.optLong("date"), o.optBoolean("inconsistent", false))
                .takeIf { it.left.size == HearingProfile.frequencies.size && it.right.size == HearingProfile.frequencies.size }
        }.getOrNull()

        /** Stored strength; the old default of a result from an older math becomes the new default (a picked one stays). */
        private fun strength(o: JSONObject): Double {
            val s = o.optDouble("strength", HearingProfile.DEFAULT_STRENGTH)
            val oldDefault = when (if (o.has("math")) o.optInt("math") else null) {
                null -> 0.5
                2 -> 0.3
                else -> null
            }
            return if (oldDefault != null && abs(s - oldDefault) < 0.001) HearingProfile.DEFAULT_STRENGTH else s
        }
    }
}
