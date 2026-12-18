package io.github.janhurn9400.flyeq.race

/**
 * The final check of "Find my sound": the found sound against the factory tuning it was found on, blind (sides
 * random, both equally loud via [PreferenceSearch.levelTrims]). It ends as soon as one side has won twice, after
 * three rounds at most, so the result page can say honestly whether the found sound is really better.
 * Mirror of RaceKit's `BlindConfirmation`; vectors in shared/fixtures/blind-confirmation.json.
 */
class BlindConfirmation(
    /** Per round: the found sound plays on side A (true) or B (false). Random in the app, fixed in tests. */
    val foundOnA: List<Boolean>,
) {
    enum class Choice(val key: String) { FOUND("found"), FACTORY("factory"), SAME("same") }

    enum class Verdict(val key: String) {
        /** The found sound won twice. */
        CONFIRMED("confirmed"),
        /** The factory tuning won twice: the found sound is probably no improvement. */
        FACTORY_PREFERRED("factoryPreferred"),
        /** Neither won twice: the two are hard to tell apart. */
        UNCLEAR("unclear"),
    }

    private val _choices = mutableListOf<Choice>()
    val choices: List<Choice> get() = _choices

    val found: Int get() = _choices.count { it == Choice.FOUND }
    val factory: Int get() = _choices.count { it == Choice.FACTORY }
    val round: Int get() = _choices.size
    val isFinished: Boolean get() = found >= WINS || factory >= WINS || _choices.size >= ROUNDS
    /** Rounds still possible (for the progress bar). */
    val remainingAtMost: Int get() = if (isFinished) 0 else ROUNDS - _choices.size
    /** Side of the found sound in the round playing now. */
    val currentFoundOnA: Boolean get() = foundOnA.getOrElse(round) { true }

    /** null until finished. */
    val verdict: Verdict?
        get() = when {
            !isFinished -> null
            found >= WINS -> Verdict.CONFIRMED
            factory >= WINS -> Verdict.FACTORY_PREFERRED
            else -> Verdict.UNCLEAR
        }

    fun answer(choice: Choice) {
        if (!isFinished) _choices.add(choice)
    }

    /** A copy with the same answers (Compose state is replaced, not mutated). */
    fun copy(): BlindConfirmation = BlindConfirmation(foundOnA).also { it._choices.addAll(_choices) }

    fun undo() {
        if (_choices.isNotEmpty()) _choices.removeAt(_choices.lastIndex)
    }

    companion object {
        const val ROUNDS = 3
        private const val WINS = 2
    }
}
