package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** "Find my sound" search, same vectors as RaceKit (shared/fixtures/preference-search.json). */
class PreferenceSearchTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")
    private val fixture = Json.parseToJsonElement(File(dir, "preference-search.json").readText()).jsonObject

    private fun choice(key: String) = PreferenceSearch.Choice.entries.first { it.key == key }

    @Test fun matchesFixture() {
        val cases = fixture["cases"]!!.jsonArray.map { it.jsonObject }
        assertTrue(cases.size >= 4)
        for (c in cases) {
            val name = c["name"]!!.jsonPrimitive.content
            val s = PreferenceSearch(List(20) { false })
            val answers = c["answers"]!!.jsonArray.map { choice(it.jsonPrimitive.content) }
            val pairs = c["pairs"]!!.jsonArray.map { it.jsonArray }
            assertEquals(name, pairs.size, answers.size)
            for ((row, answer) in pairs.zip(answers)) {
                val p = s.current!!
                assertEquals(name, row[0].jsonPrimitive.int, p.axis)
                assertEquals(name, row[1].jsonArray.map { it.jsonPrimitive.double }, p.first)
                assertEquals(name, row[2].jsonArray.map { it.jsonPrimitive.double }, p.second)
                assertEquals(name, row[3].jsonPrimitive.boolean, p.isCheck)
                s.answer(answer)
            }
            assertTrue(name, s.isFinished)
            assertEquals(name, c["tone"]!!.jsonArray.map { it.jsonPrimitive.double }, s.tone)
            assertEquals(name, c["checks"]!!.jsonArray.map { it.jsonPrimitive.boolean }, s.checks)
            assertEquals(name, 0, s.remainingAtMost)
        }
    }

    @Test fun checksSwapTheSides() {
        val s = PreferenceSearch(listOf(true) + List(7) { false })
        assertTrue(s.current!!.swapped)
        repeat(2) { s.answer(PreferenceSearch.Choice.SECOND) }
        s.answer(PreferenceSearch.Choice.SAME)
        repeat(2) { s.answer(PreferenceSearch.Choice.SECOND) }
        val first = s.current!!
        assertTrue(first.isCheck && first.axis == 0 && !first.swapped)
        s.answer(PreferenceSearch.Choice.SECOND)
        assertTrue(s.current!!.isCheck && s.current!!.axis == 1 && s.current!!.swapped)
        s.answer(PreferenceSearch.Choice.SECOND)
        assertTrue(s.isFinished)
        assertEquals(listOf(3.0, 3.0, 0.0), s.tone)
    }

    @Test fun neverMoreThanTheMaximumAndAlwaysInRange() {
        val options = PreferenceSearch.Choice.entries
        for (seed in 0 until 3000) {
            var rng = seed
            val s = PreferenceSearch(emptyList())
            var steps = 0
            while (!s.isFinished) {
                val before = s.remainingAtMost
                assertTrue(before >= 1)
                s.answer(options[rng % 4])
                rng = rng / 4 + seed * 7 + steps
                steps++
                assertTrue(s.remainingAtMost <= before - 1)
            }
            assertTrue(steps <= PreferenceSearch.MAX_COMPARISONS)
            assertTrue(s.tone.all { it in PreferenceSearch.MIN..PreferenceSearch.MAX && it == Math.rint(it) })
        }
    }

    @Test fun firstStepIsAFullSixDecibels() {
        val s = PreferenceSearch(emptyList())
        assertEquals(listOf(6.0, 0.0, 0.0), s.current!!.second)
        assertEquals(PreferenceSearch.MAX_COMPARISONS, s.remainingAtMost)
    }

    @Test fun undoReplays() {
        val s = PreferenceSearch(listOf(false, true, false))
        s.answer(PreferenceSearch.Choice.SECOND)
        s.answer(PreferenceSearch.Choice.FIRST)
        val u = s.undone()
        assertEquals(listOf(PreferenceSearch.Choice.SECOND), u.choices)
        assertEquals(listOf(6.0, 0.0, 0.0), u.tone)
        assertEquals(0, u.undone().undone().answered)
    }

    @Test fun levelTrimsMatchTheQuieterSide() {
        val n = PEQFit.grid.size
        val t = PreferenceSearch.levelTrims(DoubleArray(n) { 2.0 }, DoubleArray(n))
        assertEquals(-2.0, t.first, 1e-9)
        assertEquals(0.0, t.second, 1e-9)
        val level = fixture["loudness"]!!.jsonArray.map { it.jsonObject }
        assertTrue(level.size >= 4)
        for (v in level) {
            val name = v["name"]!!.jsonPrimitive.content
            val curve = v["curve"]!!.jsonArray.map { it.jsonPrimitive.double }.toDoubleArray()
            val trims = v["trims"]!!.jsonArray.map { it.jsonPrimitive.double }
            assertEquals(name, v["loudness"]!!.jsonPrimitive.double, PreferenceSearch.loudness(curve), 1e-4)
            val u = PreferenceSearch.levelTrims(curve, DoubleArray(n))
            assertEquals(name, trims[0], u.first, 1e-9)
            assertEquals(name, trims[1], u.second, 1e-9)
        }
    }

    @Test
    fun skipOncePerControlNotOnChecks() {
        val s = PreferenceSearch(emptyList())
        assertTrue(s.canSkip)
        s.answer(PreferenceSearch.Choice.SKIP) // bass set aside: mids come first
        assertEquals(1, s.current?.axis)
        s.answer(PreferenceSearch.Choice.SECOND) // mids +6
        s.answer(PreferenceSearch.Choice.SAME) // treble neutral
        assertEquals(listOf(6.0, 6.0, 0.0), s.current?.second)
        assertFalse(s.canSkip)
        s.answer(PreferenceSearch.Choice.SAME) // bass neutral
        s.answer(PreferenceSearch.Choice.SAME) // mids: 6 kept
        assertTrue(s.current?.isCheck == true && !s.canSkip)
    }
}
