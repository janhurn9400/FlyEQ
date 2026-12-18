package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Find My Sound's blind final check, same vectors as RaceKit (shared/fixtures/blind-confirmation.json). */
class BlindConfirmationTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")
    private val fixture = Json.parseToJsonElement(File(dir, "blind-confirmation.json").readText()).jsonObject

    @Test fun matchesFixture() {
        assertEquals(BlindConfirmation.ROUNDS, fixture["rounds"]!!.jsonPrimitive.int)
        for (c in fixture["cases"]!!.jsonArray.map { it.jsonObject }) {
            val check = BlindConfirmation(listOf(true, false, true))
            for (a in c["answers"]!!.jsonArray) {
                check.answer(BlindConfirmation.Choice.entries.first { it.key == a.jsonPrimitive.content })
            }
            assertEquals(c.toString(), c["counted"]!!.jsonPrimitive.int, check.round)
            val expected = c["verdict"]!!.let { if (it is JsonNull) null else it.jsonPrimitive.content }
            assertEquals(c.toString(), expected, check.verdict?.key)
        }
    }

    @Test fun sidesAndUndo() {
        val check = BlindConfirmation(listOf(false, true, true))
        assertFalse(check.currentFoundOnA)
        check.answer(BlindConfirmation.Choice.FOUND)
        assertTrue(check.currentFoundOnA)
        check.answer(BlindConfirmation.Choice.FOUND)
        assertTrue(check.isFinished)
        check.undo()
        assertNull(check.verdict)
        assertEquals(1, check.round)
    }
}
