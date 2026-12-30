package io.github.janhurn9400.flyeq.race

import io.github.janhurn9400.flyeq.race.RestartGuide.Result
import io.github.janhurn9400.flyeq.race.RestartGuide.Step
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class RestartGuideTest {
    @Test fun leadsThroughTheRestart() {
        var g = RestartGuide(fixed = true, connected = true, now = 0).update(true, 60_000)
        assertEquals(Step.PutIn, g.step)
        g = g.read(MusicLimiterFix.State.FIXED) // from before the restart: proves nothing
        assertEquals(Step.PutIn, g.step)
        g = g.update(false, 61_000)
        assertEquals(Step.Waiting(81_000), g.step)
        g = g.update(false, 80_000)
        assertEquals(Step.Waiting(81_000), g.step)
        g = g.update(false, 81_000)
        assertEquals(Step.TakeOut, g.step)
        g = g.update(true, 90_000)
        assertEquals(Step.Checking, g.step)
        g = g.read(MusicLimiterFix.State.FIXED).update(false, 99_000)
        assertEquals(Step.Done(Result.ACTIVE), g.step)
    }

    @Test fun tooEarlyStartsAgain() {
        var g = RestartGuide(fixed = true, connected = true, now = 0).update(false, 1_000).update(true, 5_000)
        assertTrue(g.step == Step.PutIn && g.tooEarly)
        g = g.update(false, 9_000)
        assertTrue(g.step == Step.Waiting(29_000) && !g.tooEarly)
        // The app slept through the end and wakes up with them connected.
        g = g.update(true, 40_000)
        assertEquals(Step.Checking, g.step)
        assertEquals(Step.TakeOut, g.update(false, 41_000).step)
    }

    @Test fun saysWhatTheyHold() {
        fun result(fixed: Boolean, state: MusicLimiterFix.State?) =
            (RestartGuide(fixed, connected = false, now = 0).update(true, 20_000).read(state).step as Step.Done).result
        assertEquals(Result.ACTIVE, result(true, MusicLimiterFix.State.FIXED))
        assertEquals(Result.ACTIVE, result(false, MusicLimiterFix.State.ORIGINAL))
        assertEquals(Result.MISSING, result(true, MusicLimiterFix.State.ORIGINAL))
        assertEquals(Result.MISSING, result(false, MusicLimiterFix.State.FIXED))
        assertEquals(Result.ONE_CUP, result(true, MusicLimiterFix.State.MIXED))
        assertEquals(Result.MISSING, result(true, MusicLimiterFix.State.UNKNOWN))
        assertEquals(Result.UNREAD, result(true, null))
        val again = RestartGuide(true, connected = false, now = 0).update(true, 20_000).read(null).read(MusicLimiterFix.State.FIXED)
        assertEquals(Step.Done(Result.ACTIVE), again.step)
    }
}
