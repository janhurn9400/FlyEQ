package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The natural-language EQ Tuner against shared/fixtures/eq-tuner.json — the same graded cases RaceKit checks, so the
 * Kotlin and Swift engines agree. Verifies mode, the base name for build mode, lowConfidence, the exact set of
 * target:direction edits, and the intensity/gentle that each case pins.
 */
class EQTunerTest {
    private val cases = Fixtures.json("eq-tuner.json").getValue("cases").jsonArray.map { it.jsonObject }

    @Test fun gradedFixtures() {
        assertTrue("fixture count", cases.size >= 60)
        for (c in cases) {
            val text = c.getValue("text").jsonPrimitive.content
            val presets = (c["presets"] as? JsonArray)?.map { it.jsonPrimitive.content }
            val intent = EQTuner.parse(text, presets.orEmpty())
            if (presets != null) assertEquals("base: $text", c.getValue("base").jsonPrimitive.contentOrNull, intent.base)

            val expectedMode = (c["mode"] as? JsonPrimitive)?.content ?: "edit"
            assertEquals("mode: $text", expectedMode, intent.mode.id)

            (c["baseContains"] as? JsonPrimitive)?.let {
                assertNotNull("base must not be null: $text", intent.base)
                assertTrue("base \"$text\" => ${intent.base}",
                    intent.base!!.contains(it.content, ignoreCase = true))
            }
            (c["lowConfidence"] as? JsonPrimitive)?.let {
                assertEquals("lowConfidence: $text", it.boolean, intent.lowConfidence)
            }
            (c["limitation"] as? JsonPrimitive)?.let {
                assertEquals("limitation: $text", it.content, intent.limitation?.id)
            }

            (c["asks"] as? JsonPrimitive)?.let { assertEquals("asks: $text", it.content, intent.asksDirection?.id) }

            val want = c.getValue("edits").jsonArray.map { it.jsonObject }
            val gotSet = intent.edits.map { "${it.target.id}:${it.direction.id}" }.toSet()
            val wantSet = want.map {
                "${it.getValue("target").jsonPrimitive.content}:${it.getValue("direction").jsonPrimitive.content}"
            }.toSet()
            assertEquals("edits (target:direction): $text", wantSet, gotSet)

            (c["holds"] as? JsonArray)?.let { holds ->
                val wantHolds = holds.map { it.jsonPrimitive.content }.toSet()
                val gotHolds = intent.holds.map { it.target.id }.toSet()
                assertEquals("holds: $text", wantHolds, gotHolds)
            }

            for (w in want) {
                val tgt = w.getValue("target").jsonPrimitive.content
                val e = intent.edits.firstOrNull { it.target.id == tgt } ?: continue
                (w["intensity"] as? JsonPrimitive)?.let {
                    assertEquals("intensity $tgt: $text", it.content, e.intensity.id)
                }
                (w["gentle"] as? JsonPrimitive)?.let {
                    assertEquals("gentle $tgt: $text", it.boolean, e.gentle)
                }
            }
        }
    }

    /** The answer to "more or less?" completes the wish, and only then. */
    @Test fun anAssumedDirectionAnswersTheQuestion() {
        val wish = "a subtle change to the bass"
        assertTrue(EQTuner.parse(wish).edits.isEmpty())
        val less = EQTuner.parse(wish, assuming = EQTuner.Direction.REDUCE).edits.single()
        assertEquals(EQTuner.Target.BASS, less.target)
        assertEquals(EQTuner.Direction.REDUCE, less.direction)
        assertEquals(EQTuner.Direction.BOOST, EQTuner.parse("more bass", assuming = EQTuner.Direction.REDUCE).edits.first().direction)
    }

    /** "a bit" and "more" are highlighted too, not only "bass". */
    @Test fun amountAndDirectionAreHighlighted() {
        val text = "i would like a bit more bass"
        val edit = EQTuner.parse(text).edits.first()
        assertEquals(listOf("a bit", "more", "bass"), (edit.cues + edit.span!!).map { text.substring(it.start, it.start + it.length) })
    }

    /** Whole words, and the "less" in front of a word that already means less. */
    @Test fun wholeWordsAreHighlighted() {
        val text = "a bit more bass, less harsh S sounds and a bitt less vocals"
        val words = EQTuner.parse(text).edits.map { e -> (e.cues + e.span!!).map { text.substring(it.start, it.start + it.length) } }
        assertEquals(listOf(listOf("a bit", "more", "bass"), listOf("less", "harsh S sounds"), listOf("a bitt", "less", "vocals")), words)
    }

    @Test fun spansPointAtRealSubstrings() {
        for (c in cases) {
            val text = c.getValue("text").jsonPrimitive.content
            for (e in EQTuner.parse(text).edits) {
                val s = e.span ?: continue
                assertTrue("span in range: $text", s.start >= 0 && s.start + s.length <= text.length)
                assertTrue("span not blank: $text", text.substring(s.start, s.start + s.length).isNotBlank())
            }
        }
    }

    @Test fun suggestedBandsCarryTargetAndSign() {
        val intent = EQTuner.parse("die Vocals sind mir zu schrill, vor allem das S")
        val bands = intent.suggestedBands()
        assertEquals(intent.edits.size, bands.size)
        assertTrue(bands.isNotEmpty())
        for ((e, b) in intent.edits.zip(bands)) {
            assertEquals("band at target centre", e.target.centerHz, b.frequency, 0.0)
            assertEquals("gain sign matches direction", e.direction == EQTuner.Direction.REDUCE, b.gain < 0)
        }
        assertEquals(-4.7, EQTuner.parse("viel zu basslastig").edits.first().gainDB, 0.0)   // broad bass band scaled down
        assertEquals(2.0, EQTuner.parse("etwas mehr Wärme").edits.first().gainDB, 0.0)       // broad warmth band scaled down
        assertTrue(EQTuner.parse("die Bühne ist zu klein").suggestedBands().isEmpty())
    }
}
