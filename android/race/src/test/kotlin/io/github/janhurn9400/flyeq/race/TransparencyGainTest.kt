package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Transparency level, same vectors as RaceKit (shared/fixtures/transparency-gain.json, real AB1571AM frames). */
class TransparencyGainTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")
    private val fixture = Json.parseToJsonElement(File(dir, "transparency-gain.json").readText()).jsonObject

    private fun bytes(hex: String) = ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }

    @Test fun framesMatchTheCLI() {
        for (c in fixture["set"]!!.jsonArray.map { it.jsonObject }) {
            assertArrayEquals(bytes(c["frame"]!!.jsonPrimitive.content), TransparencyGain.setFrame(c["gain"]!!.jsonPrimitive.int))
        }
        assertArrayEquals(bytes(fixture["read"]!!.jsonPrimitive.content), TransparencyGain.readFrame())
    }

    @Test fun guardAllowsOnlyTheRange() {
        assertTrue(OutgoingGuard.check(TransparencyGain.readFrame()).allowed)
        for (g in fixture["allowed"]!!.jsonArray.map { it.jsonPrimitive.int }) {
            assertTrue("$g", OutgoingGuard.check(TransparencyGain.setFrame(g)).allowed)
        }
        for (g in fixture["refused"]!!.jsonArray.map { it.jsonPrimitive.int }) {
            assertFalse("$g", OutgoingGuard.check(TransparencyGain.setFrame(g)).allowed)
        }
        for (h in fixture["refusedPayloads"]!!.jsonArray.map { it.jsonPrimitive.content }) {
            assertFalse(h, OutgoingGuard.check(RaceFrame.encode(RaceType.COMMAND, TransparencyGain.ANC_ID, bytes(h))).allowed)
        }
        assertTrue(OutgoingGuard.check(RaceFrame.encode(RaceType.COMMAND, RaceID.EQ_CURRENT, bytesOf(0, 0))).allowed)
        assertFalse(OutgoingGuard.check(RaceFrame.encode(RaceType.COMMAND, RaceID.EQ_CURRENT, bytesOf(0x0B, 0))).allowed)
    }

    @Test fun parsesAnswers() {
        for (c in fixture["readAnswers"]!!.jsonArray.map { it.jsonObject }) {
            val e = c["expect"]!!
            assertEquals(c["name"]!!.jsonPrimitive.content, if (e is JsonNull) null else e.jsonPrimitive.int,
                TransparencyGain.parseRead(bytes(c["payload"]!!.jsonPrimitive.content)))
        }
        for (c in fixture["setAnswers"]!!.jsonArray.map { it.jsonObject }) {
            val e = c["expect"]!!
            assertEquals(c["name"]!!.jsonPrimitive.content, if (e is JsonNull) null else e.jsonPrimitive.int,
                TransparencyGain.parseSetAnswer(bytes(c["payload"]!!.jsonPrimitive.content)))
        }
    }

    @Test fun supportedChips() {
        assertTrue(TransparencyGain.isSupported(ChipInfo("AB1571AM_Earbuds"), null))
        for (info in listOf(null, bytesOf(9), bytesOf(9, 0x80), bytesOf(9, 0x45))) {
            assertFalse(TransparencyGain.isSupported(ChipInfo("AB1562E"), info))
        }
        assertTrue(TransparencyGain.isSupported(ChipInfo("AB1562E"), bytesOf(9, 0x81)))
        assertFalse(TransparencyGain.forgetsLevel(ChipInfo("AB1571AM_Earbuds"), bytesOf(9, 0x81)))
        assertFalse(TransparencyGain.isSupported(null, bytesOf(9, 0x81)))
        assertEquals("+3 dB", TransparencyGain.label(300))
        assertEquals("-6 dB", TransparencyGain.label(-600))
    }

    @Test fun setsAForgottenLevelAgain() {
        val on = NoiseControl.TRANSPARENCY
        assertEquals(300, TransparencyGain.toRestore(300, 0, on))
        assertEquals(null, TransparencyGain.toRestore(300, 300, on))
        assertEquals(null, TransparencyGain.toRestore(300, null, on))
        assertEquals(null, TransparencyGain.toRestore(null, 300, on))
        assertEquals(null, TransparencyGain.toRestore(50, 0, on))
        for (mode in NoiseControl.entries - on + null) assertEquals(null, TransparencyGain.toRestore(300, 0, mode))
    }
}
