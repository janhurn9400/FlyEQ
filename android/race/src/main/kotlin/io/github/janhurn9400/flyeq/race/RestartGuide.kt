package io.github.janhurn9400.flyeq.race

/**
 * The Max V3 TB use a new music limiter only after a restart, and they restart in their case. This leads through it: put
 * them in, wait, take them out, then look at what they hold. The steps follow the connection, so nobody has to say what
 * they did. Times in milliseconds. Mirror of RestartGuide.swift.
 */
data class RestartGuide(
    /** The bass fix was written; false: the factory values. */
    val fixed: Boolean,
    val step: Step,
    /** They came back before the time was over, so it starts again. */
    val tooEarly: Boolean = false,
) {
    enum class Result {
        /** Restarted, and both cups hold what was written. */
        ACTIVE,
        /** Restarted, but they hold something else. */
        MISSING,
        /** Only one of the two cups holds it. */
        ONE_CUP,
        /** Restarted, but they did not say what they hold. */
        UNREAD,
    }

    sealed interface Step {
        data object PutIn : Step
        /** They are gone, so they lie in the case. */
        data class Waiting(val until: Long) : Step
        data object TakeOut : Step
        data object Checking : Step
        data class Done(val result: Result) : Step
    }

    constructor(fixed: Boolean, connected: Boolean, now: Long) :
        this(fixed, if (connected) Step.PutIn else Step.Waiting(now + WAIT))

    /** The connection came or went, or time passed. Harmless to call with nothing new. */
    fun update(connected: Boolean, now: Long): RestartGuide = when {
        step == Step.PutIn && !connected -> copy(step = Step.Waiting(now + WAIT), tooEarly = false)
        step is Step.Waiting && now >= step.until -> copy(step = if (connected) Step.Checking else Step.TakeOut)
        step is Step.Waiting && connected -> copy(step = Step.PutIn, tooEarly = true)
        step == Step.TakeOut && connected -> copy(step = Step.Checking)
        (step == Step.Checking || step == UNREAD) && !connected -> copy(step = Step.TakeOut)
        else -> this
    }

    /** What both cups hold, read after the restart; null: they did not answer. A reading from before it does not count. */
    fun read(state: MusicLimiterFix.State?): RestartGuide {
        if (step != Step.Checking && step != UNREAD) return this
        return copy(step = Step.Done(when (state) {
            MusicLimiterFix.State.FIXED -> if (fixed) Result.ACTIVE else Result.MISSING
            MusicLimiterFix.State.ORIGINAL -> if (fixed) Result.MISSING else Result.ACTIVE
            MusicLimiterFix.State.MIXED -> Result.ONE_CUP
            MusicLimiterFix.State.UNKNOWN -> Result.MISSING
            MusicLimiterFix.State.ONE_CUP_MISSING, null -> Result.UNREAD
        }))
    }

    companion object {
        /** How long they stay in the case. Chosen by the maintainer, not measured: they are gone at once, but may need a moment to switch off. */
        const val WAIT = 20_000L
        private val UNREAD = Step.Done(Result.UNREAD)
    }
}
