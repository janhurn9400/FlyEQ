package io.github.janhurn9400.flyeq.race

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Hearing test → EQ. Mirror of RaceKit's `HearingProfile`, both checked against
 * `shared/fixtures/hearing-profile.json`.
 *
 * The earbuds are not calibrated, so the test cannot measure absolute hearing levels. It measures the quietest
 * level heard per frequency (in dBFS, at a fixed media volume) and compares the *shape* with normal hearing:
 * frequencies heard worse than the others get boosted. Not a medical test.
 */
object HearingProfile {
    /** Test frequencies in Hz (audiometric, 250 Hz–8 kHz). */
    val frequencies = doubleArrayOf(250.0, 500.0, 1000.0, 2000.0, 3000.0, 4000.0, 6000.0, 8000.0)
    /** Order the test plays them in: 1 kHz first (easy to hear, gets the user used to the task). */
    val order = intArrayOf(2, 3, 4, 5, 6, 7, 1, 0)
    /** Normal hearing threshold in dB SPL at [frequencies] (ISO 389-7, free field). */
    val reference = doubleArrayOf(11.4, 4.4, 2.4, -1.3, -5.8, -5.4, 4.3, 12.6)

    /** The ten graphic EQ bands the result is built from (same as the app's 10-band EQ). */
    val bandFrequencies = GraphicEQ.frequencies
    const val MAX_BOOST = 12.0
    /** Default share of the measured loss that is compensated (hearing aid fittings use about half). */
    const val DEFAULT_STRENGTH = 0.5

    /** Loss per test frequency relative to the two best-hearing frequencies, from one ear's thresholds in dBFS. */
    fun relativeLoss(thresholds: List<Double>): List<Double> {
        require(thresholds.size == frequencies.size)
        val rel = thresholds.indices.map { thresholds[it] - reference[it] }
        val best = rel.sorted().take(2)
        val floor = best.sum() / best.size
        return rel.map { max(0.0, it - floor) }
    }

    /** Loss of both ears per test frequency (mean of left and right): the buds play one curve for both ears. */
    fun combinedLoss(left: List<Double>, right: List<Double>): List<Double> =
        relativeLoss(left).zip(relativeLoss(right)).map { (l, r) -> (l + r) / 2 }

    /** How much more the left ear needs than the right, in dB (mean over 500 Hz–4 kHz; negative = right). */
    fun balance(left: List<Double>, right: List<Double>): Double {
        val diff = (1..5).map { left[it] - right[it] }
        return diff.sum() / diff.size
    }

    /** Target boost per band: loss within the band's octave × strength; none below 250 Hz, half of 8 kHz at 16 kHz. */
    fun target(loss: List<Double>, strength: Double): List<Double> {
        require(loss.size == frequencies.size)
        val s = strength.coerceIn(0.0, 1.0)
        fun octave(f: Double): Double {
            val inside = frequencies.indices.filter { frequencies[it] >= f / sqrt(2.0) && frequencies[it] < f * sqrt(2.0) }
            return inside.sumOf { loss[it] } / max(inside.size, 1)
        }
        return bandFrequencies.map { f ->
            val value = when {
                f < 250 -> 0.0
                f == 16000.0 -> octave(8000.0) / 2
                else -> octave(f)
            }
            min(value * s, MAX_BOOST)
        }
    }

    /** Whole-dB gains for the ten bands whose summed response matches [target]. */
    fun gains(target: List<Double>): List<Double> {
        fun bands(g: List<Double>) = bandFrequencies.mapIndexed { i, f -> PEQBand(f, g[i], GraphicEQ.Q) }
        var g = target
        repeat(12) {
            val now = AirohaPEQ.responseDB(bands(g), bandFrequencies)
            g = g.indices.map { i -> (g[i] + 0.7 * (target[i] - now[i])).coerceIn(-MAX_BOOST, MAX_BOOST) }
        }
        return g.map { min(max(0.0, it.whole()), MAX_BOOST) }  // max() also turns -0.0 into 0.0
    }

    /** The whole chain: thresholds of both ears (dBFS) → ten band gains. */
    fun gains(left: List<Double>, right: List<Double>, strength: Double = DEFAULT_STRENGTH): List<Double> =
        gains(target(combinedLoss(left, right), strength))
}

/**
 * One threshold search, mirror of RaceKit's `HearingSearch`: the tone starts inaudibly quiet and gets louder in
 * 5 dB steps until the user taps. Two runs within 10 dB give the threshold (their mean), otherwise a third decides.
 * A silent catch step can start the second run; a tap there discards the run.
 */
class HearingSearch(catchTrial: Boolean, startLevel: Double = START, orient: Boolean = false) {
    companion object {
        const val START = -100.0
        const val STEP = 5.0
        /** Loudest test tone; beyond it the frequency counts as not heard (threshold CEILING + STEP). */
        const val CEILING = -20.0
        /** Step of the orientation run: coarse, to find the region fast. */
        const val ORIENT_STEP = 10.0
        /** How far below an estimate (the neighbouring frequency's threshold) a search starts. */
        const val BELOW_ESTIMATE = 20.0

        /** Start level for a frequency whose neighbour's threshold is [estimate] (null = unknown). */
        fun startLevel(estimate: Double?): Double =
            if (estimate == null) START else (estimate - BELOW_ESTIMATE).coerceIn(START, CEILING)
    }

    val heard = mutableListOf<Double>()
    private var level = startLevel.coerceIn(START, CEILING)
    /** The orientation run is going on: coarse steps, its tap only sets where the counted runs start. */
    private var orienting = orient
    private var silentLeft = 0
    private var catchPending = catchTrial
    var falseTaps = 0
        private set

    /** Level of the step to play now in dBFS (null = silent catch step); [done] when the threshold is known. */
    val currentLevel: Double? get() = if (silentLeft > 0) null else level
    val done: Boolean get() = threshold != null

    val threshold: Double?
        get() = when (heard.size) {
            0, 1 -> null
            2 -> if (abs(heard[0] - heard[1]) <= 10) (heard[0] + heard[1]) / 2 else null
            else -> {
                val s = heard.take(3).sorted()
                if (s[1] - s[0] <= s[2] - s[1]) (s[0] + s[1]) / 2 else (s[1] + s[2]) / 2
            }
        }

    val notHeard: Boolean get() = heard.any { it > CEILING }

    fun tap() {
        if (done) return
        if (silentLeft > 0) {
            falseTaps++
            silentLeft = 0
            restart()
            return
        }
        if (orienting) { // only orientation: the counted runs start a little below
            orienting = false
            level = max(START, level - 15)
            return
        }
        heard += level
        restart()
    }

    fun timeout() {
        if (done) return
        if (silentLeft > 0) { silentLeft--; return }
        level += if (orienting) ORIENT_STEP else STEP
        if (level > CEILING) {
            orienting = false
            heard += CEILING + STEP
            restart()
        }
    }

    private fun restart() {
        if (done) return
        val last = heard.lastOrNull() ?: return
        level = max(START, min(last, CEILING) - 15)
        if (catchPending) { catchPending = false; silentLeft = 1 }
    }
}
