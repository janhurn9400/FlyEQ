package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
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
            val intent = EQTuner.parse(text)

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

            val want = c.getValue("edits").jsonArray.map { it.jsonObject }
            val gotSet = intent.edits.map { "${it.target.id}:${it.direction.id}" }.toSet()
            val wantSet = want.map {
                "${it.getValue("target").jsonPrimitive.content}:${it.getValue("direction").jsonPrimitive.content}"
            }.toSet()
            assertEquals("edits (target:direction): $text", wantSet, gotSet)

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
}
