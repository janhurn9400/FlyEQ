package io.github.janhurn9400.flyeq.race

import kotlin.math.abs
import kotlin.math.ln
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
    /**
     * Normal hearing threshold in dB SPL at [frequencies]: mean of the free-field curve (ISO 389-7, open ear with the
     * 3–4 kHz canal resonance) and the insert-earphone curve (ISO 389-2, occluded-ear simulator IEC 60318-4, deep
     * foam tip). Earbuds seal shallower than a foam tip; no standard covers them, so this is an estimate.
     */
    val reference = doubleArrayOf(14.45, 6.95, 3.95, 5.1, 3.6, 4.8, 10.15, 14.05)

    /** The ten graphic EQ bands the result is built from (same as the app's 10-band EQ). */
    val bandFrequencies = GraphicEQ.frequencies
    /** Most boost per band: the EQ is static and also lifts loud passages (SoundPeats' static adaptive EQ stops at +6). */
    const val MAX_BOOST = 6.0
    /**
     * Most boost at the low pitches (250 and 500 Hz bands). In-ear thresholds there mostly measure the seal and
     * masking (body noise under a sealed tip, noise-cancelling hiss), not hearing.
     */
    const val LOW_BOOST_LIMIT = 3.0
    /** Combined loss at 250/500 Hz from which the result mentions the limit (heard clearly worse there). */
    const val LOW_LOSS_NOTE = 10.0
    /**
     * Loss in dB that counts as normal and is not compensated (the test's step size and the scatter between two runs
     * are of that order). Without it measurement noise only ever turns into boost.
     */
    const val NORMAL_RANGE = 5.0
    /** Default share of the remaining loss that is compensated; well below the half-gain rule since there is no compression. */
    const val DEFAULT_STRENGTH = 0.2

    /**
     * Loss per test frequency relative to the two best-hearing frequencies from 1 kHz up, from one ear's thresholds
     * in dBFS. The low pitches do not set the reference: in-ear thresholds there depend on the seal and the earbuds'
     * bass, and a good value there would raise every other band (a bass cut in effect).
     */
    fun relativeLoss(thresholds: List<Double>): List<Double> {
        require(thresholds.size == frequencies.size)
        val rel = thresholds.indices.map { thresholds[it] - reference[it] }
        val best = rel.slice(REFERENCE_RANGE).sorted().take(2)
        val floor = best.sum() / best.size
        return rel.map { max(0.0, it - floor) }
    }

    /** Test frequencies that set the reference level (1–8 kHz). */
    val REFERENCE_RANGE = 2 until 8

    /** Threshold of the measured test frequency closest to [index] (in octaves); null when nothing is measured. */
    fun nearestMeasured(index: Int, values: List<Double?>): Double? =
        values.indices.filter { values[it] != null && it != index }
            .minByOrNull { abs(ln(frequencies[it] / frequencies[index])) }
            ?.let { values[it] }

    /** Loss of both ears per test frequency (mean of left and right): the buds play one curve for both ears. */
    fun combinedLoss(left: List<Double>, right: List<Double>): List<Double> =
        relativeLoss(left).zip(relativeLoss(right)).map { (l, r) -> (l + r) / 2 }

    /** Largest combined loss at 250/500 Hz in dB when at least [LOW_LOSS_NOTE] (for the result note), else null. */
    fun lowLoss(left: List<Double>, right: List<Double>): Double? {
        val loss = combinedLoss(left, right)
        return max(loss[0], loss[1]).takeIf { it >= LOW_LOSS_NOTE }
    }

    /** How much more the left ear needs than the right, in dB (mean over 500 Hz–4 kHz; negative = right). */
    fun balance(left: List<Double>, right: List<Double>): Double {
        val diff = (1..5).map { left[it] - right[it] }
        return diff.sum() / diff.size
    }

    /**
     * Target boost per band: loss beyond [NORMAL_RANGE] within the band's octave × strength; below 250 Hz (not tested) the 250 Hz value
     * carries on, so the bass is not cut once the level is matched; at most [LOW_BOOST_LIMIT] up to 500 Hz, half of
     * 8 kHz at 16 kHz.
     */
    fun target(loss: List<Double>, strength: Double): List<Double> {
        require(loss.size == frequencies.size)
        val s = strength.coerceIn(0.0, 1.0)
        fun octave(f: Double): Double {
            val inside = frequencies.indices.filter { frequencies[it] >= f / sqrt(2.0) && frequencies[it] < f * sqrt(2.0) }
            return inside.sumOf { max(0.0, loss[it] - NORMAL_RANGE) } / max(inside.size, 1)
        }
        return bandFrequencies.map { f ->
            val value = when {
                f < 250 -> octave(250.0)
                f == 16000.0 -> octave(8000.0) / 2
                else -> octave(f)
            }
            min(value * s, if (f <= 500) LOW_BOOST_LIMIT else MAX_BOOST)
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
 * One threshold search, mirror of RaceKit's `HearingSearch` (ascending method as in audiometry): every run starts
 * below the threshold and gets louder until the user taps. A coarse run in 5 dB steps finds the region, a fine run in
 * 2.5 dB steps from 7.5 dB below it measures it again. Each run counts the middle between the level heard and the
 * step before. Two runs that agree within [AGREEMENT] are averaged; otherwise a third fine run decides (median).
 *
 * A tap at the first tone of a run does not count (it did not start below the threshold): it starts again 10 dB
 * lower. With [catchTrial] one step of the coarse run is silent; a tap there counts as a false tap and restarts the
 * run 10 dB lower. Without an estimate an uncounted orientation run in 10 dB steps comes first. A coarse run past
 * [CEILING] ends the search: not heard.
 */
class HearingSearch(catchTrial: Boolean, startLevel: Double = START, orient: Boolean = false) {
    companion object {
        /** Where a search without an estimate starts (inaudible at the test volume for normal hearing); the floor. */
        const val START = -90.0
        const val STEP = 5.0
        const val FINE_STEP = 2.5
        /** Loudest test tone; beyond it the frequency counts as not heard (threshold CEILING + STEP). */
        const val CEILING = -20.0
        /** Step of the orientation run: coarse, to find the region fast. */
        const val ORIENT_STEP = 10.0
        /** How far below an estimate (the nearest measured frequency) a search starts: two silent steps. */
        const val BELOW_ESTIMATE = 10.0
        /** How far below the coarse result a fine run starts. */
        const val FINE_BELOW = 7.5
        /** Two runs further apart than this (dB) need a third. */
        const val AGREEMENT = 7.5
        /** How much lower a run starts again after a false tap or a tap at its first tone. */
        const val RESTART_BELOW = 10.0

        /** Start level for a frequency whose nearest measured threshold is [estimate] (null = unknown). */
        fun startLevel(estimate: Double?): Double =
            if (estimate == null) START else (estimate - BELOW_ESTIMATE).coerceIn(START, CEILING)
    }

    private enum class Run { ORIENT, COARSE, FINE }

    /** The result of each counted run in dBFS. */
    val runs = mutableListOf<Double>()
    private var finished = false
    private var level = startLevel.coerceIn(START, CEILING)
    private var run = if (orient) Run.ORIENT else Run.COARSE
    private var firstTone = true
    private var silentLeft = 0
    private var catchPending = catchTrial
    var falseTaps = 0
        private set

    /** Level of the step to play now in dBFS (null = silent catch step); [done] when the threshold is known. */
    val currentLevel: Double? get() = if (silentLeft > 0) null else level
    val done: Boolean get() = finished

    /** Threshold in dBFS once done: mean of two runs, median of three. */
    val threshold: Double?
        get() = if (!finished) null else if (runs.size == 3) runs.sorted()[1] else runs.sum() / runs.size

    val notHeard: Boolean get() = (threshold ?: Double.NEGATIVE_INFINITY) > CEILING

    private val stepSize: Double
        get() = when (run) {
            Run.ORIENT -> ORIENT_STEP
            Run.COARSE -> STEP
            Run.FINE -> FINE_STEP
        }

    private fun restart(at: Double) {
        level = max(START, at)
        firstTone = true
        silentLeft = 0
    }

    fun tap() {
        if (finished) return
        if (silentLeft > 0) { // tapped at silence
            falseTaps++
            restart(level - RESTART_BELOW)
            return
        }
        if (firstTone && level > START) { // heard right away: the run did not start below the threshold
            restart(level - RESTART_BELOW)
            return
        }
        when (run) {
            Run.ORIENT -> { run = Run.COARSE; restart(level - 15) }
            Run.COARSE -> { runs += result(level); run = Run.FINE; restart(level - FINE_BELOW) }
            Run.FINE -> endFineRun(result(level))
        }
    }

    fun timeout() {
        if (finished) return
        if (silentLeft > 0) { silentLeft--; return }
        firstTone = false
        level += stepSize
        if (level > CEILING) {
            if (run == Run.FINE) {
                endFineRun(CEILING + STEP) // heard in the coarse run, not in this one up to the loudest tone
            } else {
                runs.clear(); runs += CEILING + STEP
                finished = true
            }
            return
        }
        if (run == Run.COARSE && catchPending) {
            catchPending = false
            silentLeft = 1
        }
    }

    /** Two runs that agree are enough; otherwise a third one starts below both. */
    private fun endFineRun(value: Double) {
        runs += value
        if (runs.size == 3 || abs(runs[0] - runs[1]) <= AGREEMENT) finished = true
        else restart(min(runs[0], runs[1]) - FINE_BELOW)
    }

    /** The threshold lies between the level heard and the step before; at the floor, the floor. */
    private fun result(heard: Double): Double = if (heard <= START) heard else heard - stepSize / 2
}
