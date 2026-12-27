package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.log10

/** Factory tuning read from the real buds (shared/fixtures/stock-presets-ab1571.json) and the fit on top of it. */
class StockTuningTest {
    private val presets = Fixtures.json("stock-presets-ab1571.json").getValue("presets").jsonArray.map { it.jsonObject }
    private fun curve(i: Int) = StockCurve.parse(hex(presets[i].str("payload")))!!

    @Test fun parsesAllPresets() {
        assertEquals(listOf(10, 10, 9, 7, 2), (0 until 5).map { curve(it).stages.size })
        assertEquals(48000.0, curve(0).sampleRate, 0.0)
        assertTrue(abs(20 * log10(curve(0).gain) - -4.0) < 0.1)
    }

    @Test fun demoBudsCarryTheSameCurves() {
        for (i in 0 until 5) assertEquals(curve(i), StockCurve.parse(DemoStock.nvkeys.getValue(0xE410 + i)))
    }

    @Test fun slEQShape() {
        // SL EQ cuts bass/low mids against the treble by about 10 dB (decoded on 2026-12-04).
        val r = curve(0).responseDB(doubleArrayOf(200.0, 10000.0))
        assertTrue(r[1] - r[0] > 9 && r[1] - r[0] < 13)
    }

    @Test fun rejectsGarbage() {
        assertNull(StockCurve.parse(bytesOf(0, 0, 0)))
        assertNull(StockCurve.parse(bytesOf(1, 0, 0, 0, 2, 0, 50, 0)))
    }

    @Test fun fitsFactoryTuning() {
        for (i in 0 until 5) {
            val target = curve(i).responseDB(PEQFit.grid)
            val bands = PEQFit.fit(target, 10)
            assertEquals(10, bands.size)
            assertTrue("Preset $i", PEQFit.rmsError(bands, target) < 0.6)
            AirohaPEQ.validate(bands)
        }
    }

    @Test fun tunedWithUserCurveIsSendableAndLevelMatched() {
        val gains = listOf(5.0, 5.0, 3.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
        val user = PEQSlots.flatBands.mapIndexed { i, b -> PEQBand(b.frequency, gains[i], 1.4) }
        val base = curve(0)
        val bands = PEQFit.tuned(base, user)
        val target = PEQFit.targetDB(base, user)
        assertTrue(PEQFit.rmsError(bands, target) < 0.8)
        assertTrue(OutgoingGuard.check(FlyccCommand.realtimePEQ(bands)).allowed)
        val master = PEQFit.levelMatchedMaster(bands, target)
        assertTrue(master in AirohaPEQ.MASTER_MIN..AirohaPEQ.MASTER_MAX)
    }

    /** The closest fit of these EQs needs a master gain below the library's −12 dB and played up to 5 dB too loud. */
    @Test fun levelStaysReachable() {
        val cases = listOf(
            2 to listOf(1.0, -3.0, -6.0, 4.0, 3.0, 5.0, -3.0, -4.0, -6.0, 5.0),
            1 to listOf(3.0, -1.0, -6.0, 3.0, 3.0, -3.0, -4.0, -1.0, -6.0, 1.0),
            1 to listOf(2.0, 4.0, -3.0, 5.0, 4.0, 3.0, -1.0, 1.0, 4.0, 5.0),
            2 to listOf(-2.0, 2.0, -3.0, -4.0, -6.0, -5.0, -4.0, -2.0, -2.0, 0.0),
        )
        for ((preset, gains) in cases) {
            val user = PEQSlots.flatBands.mapIndexed { i, b -> PEQBand(b.frequency, gains[i], 1.4) }
            val base = curve(preset)
            val target = PEQFit.targetDB(base, user)
            val bands = PEQFit.tuned(base, user)
            assertTrue(PEQFit.levelMiss(bands, target) <= 0.5)
            assertTrue(PEQFit.rmsError(bands, target) < 0.9)
        }
    }

    /** An unchanged custom EQ plays like its preset: shape and level within 0.5 dB (docs/protocol.md, "Custom EQ level"). */
    @Test fun unchangedCustomEQMatchesItsPreset() {
        for (i in 0 until 5) {
            val base = curve(i)
            val bands = PEQFit.tuned(base, PEQSlots.flatBands)
            val target = PEQFit.targetDB(base, PEQSlots.flatBands)
            val master = PEQFit.levelMatchedMaster(bands, target)
            val payload = AirohaPEQ.realtimePayload(bands, master)
            val sent = StockCurve.parse(payload.copyOfRange(1, payload.size))!!.responseDB(PEQFit.grid)
            val mid = PEQFit.grid.indices.filter { PEQFit.grid[it] in 100.0..10000.0 }
            val level = mid.sumOf { sent[it] - target[it] } / mid.size
            assertTrue("Preset $i level $level", abs(level) < 0.5)
        }
    }
}
