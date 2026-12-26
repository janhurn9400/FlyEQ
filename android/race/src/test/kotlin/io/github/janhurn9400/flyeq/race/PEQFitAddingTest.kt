package io.github.janhurn9400.flyeq.race

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** "Describe a change" on an EQ that is already full: the wish must survive storing. Same cases as RaceKit's. */
class PEQFitAddingTest {
    private val full = listOf(32.0 to -3.9, 64.0 to 4.5, 125.0 to -4.5, 250.0 to -2.5, 500.0 to 2.5, 1000.0 to 0.5, 2000.0 to 1.5,
        4000.0 to 2.5, 8000.0 to 0.3, 16000.0 to 0.2).map { PEQBand(it.first, it.second, 1.4) }
    private val harsh = PEQBand(3600.0, -4.0, 2.0)
    private val sibilance = PEQBand(7000.0, -4.0, 2.2)

    @Test fun appendsWhileThereIsRoom() = assertEquals(full.take(9) + harsh, PEQFit.adding(listOf(harsh), full.take(9)))

    @Test fun idleBandsMakeRoom() =
        assertEquals(full.take(9) + harsh, PEQFit.adding(listOf(harsh), full.take(9) + full[9].copy(gain = 0.0)))

    @Test fun sameWishAgainAddsUp() {
        val twice = PEQFit.adding(listOf(harsh), full.mapIndexed { i, b -> if (i == 7) harsh else b })
        assertEquals(10, twice.size)
        assertEquals(-8.0, twice[7].gain, 0.0)
    }

    @Test fun fullEQKeepsTheWish() {
        for (added in listOf(listOf(harsh), listOf(sibilance), listOf(harsh, sibilance))) {
            val got = PEQFit.adding(added, full)
            assertEquals(10, got.size)
            assertTrue(PEQFit.rmsError(got, PEQFit.targetDB(null, full + added)) < 0.3)
        }
    }
}
