package io.github.janhurn9400.flyeq.race

import kotlin.math.min
import kotlin.math.round
import kotlin.math.truncate

/**
 * "Find my sound": a short A/B search over the three tone controls (bass, mids, treble, ±6 dB) while the user's own
 * music plays. Mirror of RaceKit's `PreferenceSearch`, same vectors (shared/fixtures/preference-search.json).
 *
 * Per control at most three comparisons, interleaved over the controls: direction (−3 against +3 dB), amount
 * (3 against 6 dB, "no difference" = 4), and only when 3 won, 3 against 1 dB ("no difference" = 2). Then up to two
 * consistency checks: the first two answered direction pairs again with the sides swapped; a different answer
 * halves that control toward 0. Both sides of a pair must play equally loud: [levelTrims].
 *
 * [sides]: side assignment per comparison (true: swapped, side A plays `second`), random in the app.
 */
class PreferenceSearch(val sides: List<Boolean>) {
    enum class Choice(val key: String) { FIRST("first"), SECOND("second"), SAME("same") }

    data class Pair(
        val axis: Int,
        val first: List<Double>,
        val second: List<Double>,
        val isCheck: Boolean,
        val swapped: Boolean,
    )

    private sealed interface Stage {
        data object Direction : Stage
        data class Amount(val sign: Double) : Stage
        data class Refine(val sign: Double) : Stage
        data object Done : Stage
    }

    private data class Answered(val pair: Pair, val choice: Choice)

    private val toneValues = doubleArrayOf(0.0, 0.0, 0.0)
    private val checkList = mutableListOf<Boolean>()
    private val choiceList = mutableListOf<Choice>()
    private val stages = MutableList<Stage>(AXES) { Stage.Direction }
    private val answeredPerAxis = IntArray(AXES)
    private val directions = mutableListOf<Answered>()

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
            val perAxis = stages.sumOf {
                when (it) {
                    Stage.Direction -> 3
                    is Stage.Amount -> 2
                    is Stage.Refine -> 1
                    Stage.Done -> 0
                }.toInt()
            }
            val open = stages.count { it == Stage.Direction }
            val possibleChecks = min(CHECK_COUNT, directions.size + open)
            return perAxis + maxOf(0, possibleChecks - checkList.size)
        }

    /** The comparison to play now; null when finished. */
    val current: Pair?
        get() {
            val step = choiceList.size
            val swapped = sides.getOrElse(step) { false }
            // Next control: the one with the fewest answers (ties: bass, mids, treble).
            val axis = (0 until AXES).filter { stages[it] != Stage.Done }.minByOrNull { answeredPerAxis[it] }
            if (axis != null) {
                val (a, b) = when (val s = stages[axis]) {
                    Stage.Direction -> -3.0 to 3.0
                    is Stage.Amount -> 3 * s.sign to 6 * s.sign
                    is Stage.Refine -> 3 * s.sign to 1 * s.sign
                    Stage.Done -> 0.0 to 0.0
                }
                return Pair(axis, with(axis, a), with(axis, b), isCheck = false, swapped = swapped)
            }
            if (checkList.size >= min(CHECK_COUNT, directions.size)) return null
            val original = directions[checkList.size].pair
            return original.copy(isCheck = true, swapped = !original.swapped)
        }

    fun answer(choice: Choice) {
        val pair = current ?: return
        choiceList.add(choice)
        val axis = pair.axis
        if (pair.isCheck) {
            val consistent = directions[checkList.size].choice == choice
            checkList.add(consistent)
            if (!consistent) toneValues[axis] = truncate(toneValues[axis] / 2) + 0.0
            return
        }
        answeredPerAxis[axis]++
        when (val s = stages[axis]) {
            Stage.Direction -> {
                when (choice) {
                    Choice.FIRST -> { toneValues[axis] = -3.0; stages[axis] = Stage.Amount(-1.0) }
                    Choice.SECOND -> { toneValues[axis] = 3.0; stages[axis] = Stage.Amount(1.0) }
                    Choice.SAME -> { toneValues[axis] = 0.0; stages[axis] = Stage.Done }
                }
                if (choice != Choice.SAME) directions.add(Answered(pair, choice))
            }
            is Stage.Amount -> {
                when (choice) {
                    Choice.FIRST -> { toneValues[axis] = 3 * s.sign; stages[axis] = Stage.Refine(s.sign) }
                    Choice.SECOND -> { toneValues[axis] = 6 * s.sign; stages[axis] = Stage.Done }
                    Choice.SAME -> { toneValues[axis] = 4 * s.sign; stages[axis] = Stage.Done }
                }
            }
            is Stage.Refine -> {
                toneValues[axis] = when (choice) {
                    Choice.FIRST -> 3 * s.sign
                    Choice.SECOND -> 1 * s.sign
                    Choice.SAME -> 2 * s.sign
                }
                stages[axis] = Stage.Done
            }
            Stage.Done -> Unit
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
        /** Most comparisons a search can take: three per control plus the checks. */
        const val MAX_COMPARISONS = 3 * AXES + CHECK_COUNT

        /** Rough loudness of a curve (dB on [PEQFit.grid]): its mean over 100 Hz … 10 kHz. */
        fun loudness(responseDB: DoubleArray): Double {
            val values = PEQFit.grid.indices.filter { PEQFit.grid[it] in 100.0..10000.0 }.map { responseDB[it] }
            return values.sum() / maxOf(values.size, 1)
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
