package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Hearing test math, same vectors as RaceKit (shared/fixtures/hearing-profile.json). */
class HearingProfileTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")
    private val fixture = Json.parseToJsonElement(File(dir, "hearing-profile.json").readText()).jsonObject

    private fun list(e: kotlinx.serialization.json.JsonElement?) = e!!.jsonArray.map { it.jsonPrimitive.double }

    @Test fun casesMatchFixture() {
        for (c in fixture["cases"]!!.jsonArray.map { it.jsonObject }) {
            val name = c["name"]!!.jsonPrimitive.content
            val left = list(c["left"])
            val right = list(c["right"])
            val gains = HearingProfile.gains(left, right, c["strength"]!!.jsonPrimitive.double)
            assertEquals(name, list(c["gains"]), gains)
            val balance = (HearingProfile.balance(left, right) * 10).whole() / 10
            assertEquals(name, c["balance"]!!.jsonPrimitive.double, balance, 1e-9)
        }
    }

    @Test fun searchesMatchFixture() {
        for (s in fixture["searches"]!!.jsonArray.map { it.jsonObject }) {
            val name = s["name"]!!.jsonPrimitive.content
            val search = HearingSearch(s["catch"]!!.jsonPrimitive.boolean)
            for (e in s["events"]!!.jsonPrimitive.content) if (e == 'h') search.tap() else search.timeout()
            val expected = s["threshold"]?.takeIf { it != JsonNull }?.jsonPrimitive?.double
            assertEquals(name, expected, search.threshold)
            assertEquals(name, list(s["runs"]), search.runs)
            assertEquals(name, s["falseTaps"]!!.jsonPrimitive.int, search.falseTaps)
            assertEquals(name, s["done"]!!.jsonPrimitive.boolean, search.done)
        }
    }

    @Test fun lowPitchesAreLimited() {
        val left = listOf(-70.0, -65.0, -72.5, -75.0, -75.0, -85.0, -80.0, -75.0)
        val right = listOf(-65.0, -60.0, -72.5, -80.0, -80.0, -85.0, -80.0, -70.0)
        val g = HearingProfile.gains(left, right, 1.0)
        assertTrue(g.take(5).all { it <= HearingProfile.LOW_BOOST_LIMIT })
        // Below 250 Hz (not tested) the 250 Hz boost carries on instead of cutting the bass.
        assertTrue(g[0] > 0 && g[1] > 0 && g[2] > 0)
        assertTrue((HearingProfile.lowLoss(left, right) ?: 0.0) > 15)
        val normal = HearingProfile.reference.map { it - 90 }
        assertEquals(null, HearingProfile.lowLoss(normal, normal))
    }

    // Plausibility, not just consistency (mirror of the RaceKit tests).

    /** The same level heard everywhere (normal ears, uncalibrated earbuds) must not become a treble boost. */
    @Test fun equalThresholdsGiveAlmostNothing() {
        val flat = List(8) { -90.0 }
        assertTrue(HearingProfile.gains(flat, flat).all { it <= 1 })
    }

    /** A typical mild age-related loss gets a few dB in the treble, nothing below 2 kHz. */
    @Test fun mildTrebleLossGetsAFewDB() {
        val loss = listOf(0.0, 0.0, 0.0, 5.0, 10.0, 15.0, 20.0, 25.0)
        val t = HearingProfile.reference.indices.map { HearingProfile.reference[it] - 100 + loss[it] }
        val g = HearingProfile.gains(t, t)
        assertTrue(g[8] in 2.0..4.0)
        assertTrue(g.take(6).all { it == 0.0 })
    }

    /** A large loss never goes past the cap, even at full strength. */
    @Test fun largeLossStaysCapped() {
        val loss = listOf(10.0, 10.0, 15.0, 30.0, 45.0, 55.0, 60.0, 70.0)
        val t = HearingProfile.reference.indices.map { HearingProfile.reference[it] - 100 + loss[it] }
        val g = HearingProfile.gains(t, t, 1.0)
        assertTrue(g.max() == HearingProfile.MAX_BOOST && g.all { it >= 0 })
    }

    @Test fun normalHearingGivesFlatCurve() {
        val normal = HearingProfile.reference.map { it - 90 }
        assertTrue(HearingProfile.gains(normal, normal).all { it == 0.0 })
    }

    @Test fun coarseThenFineRun() {
        val s = HearingSearch(catchTrial = true, startLevel = -80.0)
        s.timeout() // -80
        assertEquals(null, s.currentLevel) // catch step in the coarse run
        s.timeout()
        assertEquals(-75.0, s.currentLevel)
        s.tap() // coarse: heard at -75, counts -77.5
        assertEquals(-82.5, s.currentLevel) // fine run 7.5 dB below
        s.timeout(); s.timeout(); s.tap() // fine: heard at -77.5, counts -78.75
        assertEquals(listOf(-77.5, -78.75), s.runs)
        assertTrue(s.done)
        assertEquals(-78.125, s.threshold!!, 1e-9)
    }

    @Test fun runsFarApartNeedAThird() {
        val s = HearingSearch(catchTrial = false, startLevel = -60.0)
        s.timeout(); s.tap() // coarse: -55 -> -57.5
        repeat(7) { s.timeout() } // fine from -62.5: not heard up to -45 (a lapse)
        s.tap() // -45 -> -46.25
        assertEquals(-65.0, s.currentLevel) // third run below both
        s.timeout(); s.timeout(); s.tap() // -60 -> -61.25
        assertEquals(3, s.runs.size)
        assertEquals(-57.5, s.threshold!!, 1e-9)
    }

    @Test fun tapAtFirstToneRestartsLower() {
        val s = HearingSearch(catchTrial = false, startLevel = -70.0)
        s.tap() // heard right away: not counted
        assertTrue(s.runs.isEmpty())
        assertEquals(-80.0, s.currentLevel)
        s.timeout(); s.tap() // -75 -> -77.5
        assertEquals(listOf(-77.5), s.runs)
        val f = HearingSearch(catchTrial = false, startLevel = HearingSearch.START)
        f.tap() // at the floor nothing lower is possible: counts
        assertEquals(listOf(HearingSearch.START), f.runs)
    }

    @Test fun tapAtSilenceRestartsLower() {
        val s = HearingSearch(catchTrial = true, startLevel = -60.0)
        s.timeout() // -60, then silence
        s.tap() // false tap
        assertEquals(1, s.falseTaps)
        assertEquals(-65.0, s.currentLevel)
        s.timeout(); s.tap() // -60 heard -> -62.5
        assertEquals(listOf(-62.5), s.runs)
    }

    @Test fun orientationRunIsCoarseAndNotCounted() {
        val s = HearingSearch(catchTrial = false, orient = true)
        repeat(2) { s.timeout() } // -90, -80
        assertEquals(-70.0, s.currentLevel)
        s.tap() // orientation: not counted, the coarse run starts at -85
        assertTrue(s.runs.isEmpty())
        assertEquals(-85.0, s.currentLevel)
        s.timeout(); s.timeout(); s.tap() // -75 -> -77.5
        assertEquals(listOf(-77.5), s.runs)
    }

    @Test fun notHeardEndsAfterTheCoarseRun() {
        val s = HearingSearch(catchTrial = false, startLevel = -30.0)
        repeat(3) { s.timeout() } // -30, -25, -20
        assertTrue(s.done && s.notHeard)
        assertEquals(HearingSearch.CEILING + HearingSearch.STEP, s.threshold!!, 0.0)
    }

    @Test fun nearestMeasuredFrequency() {
        val v = MutableList<Double?>(8) { null }
        assertEquals(null, HearingProfile.nearestMeasured(1, v))
        v[2] = -80.0; v[7] = -60.0 // 1 kHz and 8 kHz measured
        assertEquals(-80.0, HearingProfile.nearestMeasured(1, v)) // 500 Hz starts from 1 kHz, not from 8 kHz
        assertEquals(-60.0, HearingProfile.nearestMeasured(6, v))
    }

    @Test fun lowPitchesDoNotSetTheReference() {
        val t = HearingProfile.reference.map { it - 80 }.toMutableList()
        t[0] -= 15; t[1] -= 15 // bass heard much better (bass-heavy earbuds, tight seal)
        assertTrue(HearingProfile.gains(t, t).all { it == 0.0 })
    }

    @Test fun startsBelowEstimate() {
        assertEquals(HearingSearch.START, HearingSearch.startLevel(null), 0.0)
        assertEquals(-80.0, HearingSearch.startLevel(-70.0), 0.0)
        assertEquals(HearingSearch.START, HearingSearch.startLevel(-95.0), 0.0)
        assertEquals(HearingSearch.CEILING, HearingSearch.startLevel(5.0), 0.0)
        assertEquals(-80.0, HearingSearch(false, startLevel = -80.0).currentLevel)
    }
}
