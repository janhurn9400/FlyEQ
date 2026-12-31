package io.github.janhurn9400.flyeq.race

/**
 * Finds out why one side is quieter, one question after the other: rule out the device and the fit first, and only then
 * blame the headphones. "I don't know" never counts against anything. The order and the idea of turning the headphones
 * around come from the checkup of AirReps Studio. Mirror of RaceKit's `SideCheck`.
 */
data class SideCheck(
    val left: Heard? = null, val right: Heard? = null, val louder: Louder? = null, val balance: Balance? = null,
    val elsewhere: Elsewhere? = null, val turned: Turned? = null,
) {
    enum class Side { LEFT, RIGHT }
    /** Where a tone sent to one side was heard. */
    enum class Heard { LEFT, RIGHT, BOTH, NOWHERE, UNSURE }
    enum class Louder { LEFT, RIGHT, SAME, UNSURE }
    enum class Balance { MIDDLE, MOVED, UNSURE }
    enum class Elsewhere { ALSO_THERE, ONLY_HERE, UNSURE }
    /** With the headphones on the other way round: is the quieter side at the other ear now, or at the same one? */
    enum class Turned { OTHER_EAR, SAME_EAR, UNSURE }

    enum class Question { HEAR_LEFT, HEAR_RIGHT, LOUDER, BALANCE, ELSEWHERE, TURNED }

    sealed interface Verdict {
        /** Both sides play, equally loud. */
        data object Fine : Verdict
        data object Mono : Verdict
        data object Swapped : Verdict
        data object Balance : Verdict
        /** Only with this device. */
        data object Device : Verdict
        /** The quiet stays at the same ear. */
        data object Ear : Verdict
        data class QuietCup(val side: Side) : Verdict
        data class SilentCup(val side: Side) : Verdict
        data object Silent : Verdict
        data object Unclear : Verdict
    }

    sealed interface Next {
        data class Ask(val question: Question) : Next
        data class Done(val verdict: Verdict) : Next
    }

    val next: Next get() {
        val left = left ?: return Next.Ask(Question.HEAR_LEFT)
        val right = right ?: return Next.Ask(Question.HEAR_RIGHT)
        when {
            left == Heard.UNSURE || right == Heard.UNSURE -> return Next.Done(Verdict.Unclear)
            left == Heard.NOWHERE && right == Heard.NOWHERE -> return Next.Done(Verdict.Silent)
            left == Heard.RIGHT && right == Heard.LEFT -> return Next.Done(Verdict.Swapped)
            left == Heard.BOTH && right == Heard.BOTH -> return Next.Done(Verdict.Mono)
            left == Heard.LEFT && right == Heard.RIGHT -> {}
            left == Heard.NOWHERE && right == Heard.RIGHT -> return device(Verdict.SilentCup(Side.LEFT))
            left == Heard.LEFT && right == Heard.NOWHERE -> return device(Verdict.SilentCup(Side.RIGHT))
            else -> return Next.Done(Verdict.Unclear)
        }
        when (louder ?: return Next.Ask(Question.LOUDER)) {
            Louder.SAME -> return Next.Done(Verdict.Fine)
            Louder.UNSURE -> return Next.Done(Verdict.Unclear)
            else -> {}
        }
        device(Verdict.Fine).let { if (it != Next.Done(Verdict.Fine)) return it }
        return when (turned ?: return Next.Ask(Question.TURNED)) {
            Turned.SAME_EAR -> Next.Done(Verdict.Ear)
            Turned.UNSURE -> Next.Done(Verdict.Unclear)
            // Blames the cup only when nothing before was left open.
            Turned.OTHER_EAR -> Next.Done(if (balance == Balance.MIDDLE && elsewhere == Elsewhere.ALSO_THERE)
                Verdict.QuietCup(if (louder == Louder.LEFT) Side.RIGHT else Side.LEFT) else Verdict.Unclear)
        }
    }

    /** The device's own reasons; [verdict] once they are ruled out. */
    private fun device(verdict: Verdict): Next {
        val balance = balance ?: return Next.Ask(Question.BALANCE)
        if (balance == Balance.MOVED) return Next.Done(Verdict.Balance)
        val elsewhere = elsewhere ?: return Next.Ask(Question.ELSEWHERE)
        if (elsewhere == Elsewhere.ONLY_HERE) return Next.Done(Verdict.Device)
        if (verdict is Verdict.SilentCup && (balance == Balance.UNSURE || elsewhere == Elsewhere.UNSURE)) return Next.Done(Verdict.Unclear)
        return Next.Done(verdict)
    }
}

/**
 * What the two ear cups of the Max V3 TB hold, side by side. Each cup keeps its own copy of the EQs and of the music
 * limiter, and nothing but a comparison shows when they went apart. Read with [BudsSession.compareSides].
 */
data class SidesReport(val findings: Map<Part, Finding> = emptyMap()) {
    enum class Part { REACHABLE, FIRMWARE, EQUALIZERS, BASS_FIX }
    enum class Finding {
        SAME, DIFFERENT,
        /** No answer, or the headphones do not say (the maintainer's Max leaves its firmware number empty). */
        UNREAD,
    }

    operator fun get(part: Part): Finding? = findings[part]
    fun with(part: Part, finding: Finding) = SidesReport(findings + (part to finding))

    val isDifferent get() = Finding.DIFFERENT in findings.values || findings[Part.REACHABLE] == Finding.UNREAD
    /** Everything FlyEQ can compare was read. A firmware number that is not there says nothing. */
    val isComplete get() = listOf(Part.REACHABLE, Part.EQUALIZERS, Part.BASS_FIX).all { findings[it].let { f -> f != null && f != Finding.UNREAD } }
}
