package io.github.janhurn9400.flyeq.race

import kotlin.math.log10
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.round
import kotlin.math.truncate

/**
 * "Find my sound": a short A/B search over the three tone controls (bass, vocals, treble, ±6 dB; the app maps them to a curve) while the user's own
 * music plays. Mirror of RaceKit's `PreferenceSearch`, same vectors (shared/fixtures/preference-search.json, from
 * tools/make_preference_fixture.py).
 *
 * Every comparison puts the current setting (`first`) against one change (`second`), so a step is only taken when
 * it sounds better than what plays (−3 against +3 dB made people flee an overdone side). The first step of each
 * direction is a full 6 dB, so A and B clearly differ (3 dB steps were too close to hear). Per control at most four
 * comparisons, interleaved: 0 against +6 dB; if 0 won, 0 against +3; otherwise 0 against −6; if 0 won, 0 against
 * −3. Once a full step won, 6 against 3 dB ("no difference" keeps 6). Then up to two consistency checks: the first two comparisons that moved a control,
 * again with the sides swapped; a different answer halves that control toward 0. Both sides of a pair must play
 * equally loud: [levelTrims].
 *
 * [sides]: side assignment per comparison (true: swapped, side A plays `second`), random in the app.
 */
class PreferenceSearch(val sides: List<Boolean>) {
    /** SKIP: cannot tell with what plays right now; asked again later (once per control, then it counts as SAME). */
    enum class Choice(val key: String) { FIRST("first"), SECOND("second"), SAME("same"), SKIP("skip") }

    data class Pair(
        val axis: Int,
        val first: List<Double>,
        val second: List<Double>,
        val isCheck: Boolean,
        val swapped: Boolean,
    )

    private sealed interface Stage {
        /** Comparisons this control may still take. */
        val remaining: Int
        /** The change this stage plays against the current setting. */
        val change: Double

        /** 0 against ±6 dB. */
        data class Full(val sign: Double) : Stage {
            override val remaining get() = if (sign > 0) 4 else 2
            override val change get() = 6 * sign
        }
        /** 0 against ±3 dB, after the full step lost. */
        data class Gentle(val sign: Double) : Stage {
            override val remaining get() = if (sign > 0) 3 else 1
            override val change get() = 3 * sign
        }
        /** 6 against 3 dB in the chosen direction. */
        data class Refine(val sign: Double) : Stage {
            override val remaining get() = 1
            override val change get() = 3 * sign
        }
        data object Done : Stage {
            override val remaining = 0
            override val change = 0.0
        }
    }

    private data class Answered(val pair: Pair, val choice: Choice)

    private val toneValues = doubleArrayOf(0.0, 0.0, 0.0)
    private val checkList = mutableListOf<Boolean>()
    private val choiceList = mutableListOf<Choice>()
    private val stages = MutableList<Stage>(AXES) { Stage.Full(1.0) }
    private val answeredPerAxis = IntArray(AXES)
    private val skipsLeft = IntArray(AXES) { SKIPS_PER_AXIS }
    /** The comparisons that moved a control away from 0, in order: what the checks play again. */
    private val moves = mutableListOf<Answered>()

    /** The current tone setting: the answers so far, and the result once finished. */
    val tone: List<Double> get() = toneValues.toList()
    /** Outcome of each consistency check so far (true: same answer as the first time). */
    val checks: List<Boolean> get() = checkList.toList()
    val choices: List<Choice> get() = choiceList.toList()
    val answered: Int get() = choiceList.size
    val isFinished: Boolean get() = current == null

    /** Upper bound of the comparisons still to come (for the progress bar). */
    val remainingAtMost: Int
        get() {
            val perAxis = stages.indices.sumOf { stages[it].remaining + if (stages[it] == Stage.Done) 0 else skipsLeft[it] }
            val open = stages.count { it is Stage.Full || it is Stage.Gentle }
            val possibleChecks = min(CHECK_COUNT, moves.size + open)
            return perAxis + maxOf(0, possibleChecks - checkList.size)
        }

    /** The comparison playing now may be set aside ("hard to hear right now"); not for the checks. */
    val canSkip: Boolean
        get() {
            val pair = current ?: return false
            return !pair.isCheck && skipsLeft[pair.axis] > 0
        }

    /** The comparison to play now; null when finished. */
    val current: Pair?
        get() {
            val step = choiceList.size
            val swapped = sides.getOrElse(step) { false }
            // Next control: the one with the fewest answers (ties: bass, vocals, treble).
            val axis = (0 until AXES).filter { stages[it] != Stage.Done }.minByOrNull { answeredPerAxis[it] }
            if (axis != null) {
                return Pair(axis, tone, with(axis, stages[axis].change), isCheck = false, swapped = swapped)
            }
            if (checkList.size >= min(CHECK_COUNT, moves.size)) return null
            val original = moves[checkList.size].pair
            return original.copy(isCheck = true, swapped = !original.swapped)
        }

    fun answer(choice: Choice) {
        val pair = current ?: return
        choiceList.add(choice)
        val axis = pair.axis
        if (pair.isCheck) {
            // A skipped check is not judged: no evidence against the first answer.
            val consistent = choice == Choice.SKIP || moves[checkList.size].choice == choice
            checkList.add(consistent)
            if (!consistent) toneValues[axis] = truncate(toneValues[axis] / 2) + 0.0
            return
        }
        answeredPerAxis[axis]++
        var choice = choice
        if (choice == Choice.SKIP) {
            // Set aside: the others go first (more answers = later), the stage stays as it is.
            if (skipsLeft[axis] > 0) { skipsLeft[axis]--; return }
            choice = Choice.SAME
        }
        when (val s = stages[axis]) {
            is Stage.Full -> when (choice) {
                Choice.SECOND -> {
                    toneValues[axis] = 6 * s.sign; stages[axis] = Stage.Refine(s.sign); moves.add(Answered(pair, choice))
                }
                Choice.FIRST -> stages[axis] = Stage.Gentle(s.sign)
                // Not even 6 dB made a difference: the control stays where it is.
                Choice.SAME, Choice.SKIP -> stages[axis] = Stage.Done
            }
            is Stage.Gentle -> when {
                choice == Choice.SECOND -> {
                    toneValues[axis] = 3 * s.sign; stages[axis] = Stage.Done; moves.add(Answered(pair, choice))
                }
                s.sign > 0 -> stages[axis] = Stage.Full(-1.0)
                else -> stages[axis] = Stage.Done
            }
            is Stage.Refine -> {
                if (choice == Choice.SECOND) toneValues[axis] = 3 * s.sign
                stages[axis] = Stage.Done
            }
            Stage.Done -> {}
        }
    }

    /** A new search with the last answer taken back. */
    fun undone(): PreferenceSearch {
        val replay = PreferenceSearch(sides)
        choiceList.dropLast(1).forEach(replay::answer)
        return replay
    }

    /** A copy with the same answers (Compose state needs a new object per change). */
    fun copy(): PreferenceSearch {
        val replay = PreferenceSearch(sides)
        choiceList.forEach(replay::answer)
        return replay
    }

    private fun with(axis: Int, value: Double): List<Double> = toneValues.toList().toMutableList().also { it[axis] = value }

    companion object {
        const val AXES = 3
        const val MIN = -6.0
        const val MAX = 6.0
        const val CHECK_COUNT = 2
        /** How often each control's comparison may be set aside. */
        const val SKIPS_PER_AXIS = 1
        /** Most comparisons a search can take: four per control, the skips, plus the checks. */
        const val MAX_COMPARISONS = (4 + SKIPS_PER_AXIS) * AXES + CHECK_COUNT

        /**
         * How much a frequency counts for loudness (power, on [PEQFit.grid]): K-weighting as in ITU-R BS.1770 (the
         * high-pass below ~40 Hz and the +4 dB shelf above ~1.7 kHz, as analog curves) times a music-like long-term
         * spectrum (pink, first-order roll-off above 4 kHz). Mirror of the Swift version.
         */
        val loudnessWeights: DoubleArray = DoubleArray(PEQFit.grid.size) { i ->
            val f = PEQFit.grid[i]
            val x = f / 38.13547
            val q = 0.500327
            val highPass = 10 * log10(x.pow(4) / ((1 - x * x).pow(2) + (x / q).pow(2)))
            val y = (f / 1681.97).pow(2)
            val shelf = 3.99984 * y / (1 + y)
            val music = -10 * log10(1 + (f / 4000).pow(2))
            10.0.pow((highPass + shelf + music) / 10)
        }

        /** Loudness change of a curve (dB response on [PEQFit.grid]): the weighted power mean, in dB. */
        fun loudness(responseDB: DoubleArray): Double {
            var power = 0.0
            for (i in responseDB.indices) power += loudnessWeights[i] * 10.0.pow(responseDB[i] / 10)
            return 10 * log10(power / loudnessWeights.sum())
        }

        /** Extra master gain (≤ 0 dB) for each side so both play at the level of the quieter one. */
        fun levelTrims(firstDB: DoubleArray, secondDB: DoubleArray): kotlin.Pair<Double, Double> {
            val a = loudness(firstDB)
            val b = loudness(secondDB)
            val floor = minOf(a, b)
            fun round2(x: Double) = round(x * 100) / 100 + 0.0
            return round2(floor - a) to round2(floor - b)
        }
    }
}
