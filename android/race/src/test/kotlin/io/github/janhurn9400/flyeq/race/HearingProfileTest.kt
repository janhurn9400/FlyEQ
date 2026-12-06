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
            assertEquals(name, list(s["heard"]), search.heard)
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

    @Test fun normalHearingGivesFlatCurve() {
        val normal = HearingProfile.reference.map { it - 90 }
        assertTrue(HearingProfile.gains(normal, normal).all { it == 0.0 })
    }

    @Test fun searchTakesFirstLevelHeard() {
        val s = HearingSearch(catchTrial = true, startLevel = -80.0)
        s.timeout() // -80
        assertEquals(null, s.currentLevel) // catch step after the first counted step
        s.timeout()
        assertEquals(-75.0, s.currentLevel)
        s.tap()
        assertEquals(-75.0, s.threshold)
        assertEquals(0, s.falseTaps)
    }

    @Test fun tapAtSilenceRestartsLower() {
        val s = HearingSearch(catchTrial = true, startLevel = -60.0)
        s.timeout() // -60, then silence
        s.tap() // false tap
        assertEquals(1, s.falseTaps)
        assertEquals(-65.0, s.currentLevel)
        s.timeout(); s.tap() // -60 heard
        assertEquals(-60.0, s.threshold)
    }

    @Test fun orientationRunIsCoarseAndNotCounted() {
        val s = HearingSearch(catchTrial = false, orient = true)
        repeat(2) { s.timeout() } // -90, -80
        assertEquals(-70.0, s.currentLevel)
        s.tap() // orientation: not counted, the counted run starts at -85
        assertTrue(s.heard.isEmpty())
        assertEquals(-85.0, s.currentLevel)
        s.timeout(); s.timeout(); s.tap() // -75
        assertEquals(-75.0, s.threshold)
    }

    @Test fun startsBelowEstimate() {
        assertEquals(HearingSearch.START, HearingSearch.startLevel(null), 0.0)
        assertEquals(-80.0, HearingSearch.startLevel(-70.0), 0.0)
        assertEquals(HearingSearch.START, HearingSearch.startLevel(-95.0), 0.0)
        assertEquals(HearingSearch.CEILING, HearingSearch.startLevel(5.0), 0.0)
        assertEquals(-80.0, HearingSearch(false, startLevel = -80.0).currentLevel)
    }
}
