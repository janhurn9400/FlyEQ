package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * Bluetrum read-only decoding (Pro 3 SE / XiaoBai, issue #11), same vectors as RaceKit
 * (shared/fixtures/bluetrum-reads.json). Ported from AirReps Studio; not verified on real Bluetrum buds.
 */
class BluetrumTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")
    private val bt = Json.parseToJsonElement(File(dir, "bluetrum-reads.json").readText()).jsonObject["bluetrum"]!!.jsonObject

    private fun bytes(hex: String) = ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
    private fun obj(key: String) = bt[key]!!.jsonObject
    private fun stream(key: String) = bytes(obj(key)["stream"]!!.jsonPrimitive.content)

    @Test fun guardAllowsOnlyTheFourQueries() {
        for (f in bt["allowedFrames"]!!.jsonArray) assertTrue(f.jsonPrimitive.content, Bluetrum.Guard.check(bytes(f.jsonPrimitive.content)))
        for (f in bt["blockedFrames"]!!.jsonArray) assertFalse(f.jsonPrimitive.content, Bluetrum.Guard.check(bytes(f.jsonPrimitive.content)))
        assertTrue(Bluetrum.probeReads.all { Bluetrum.Guard.check(it.first) })
    }

    @Test fun fotMagicIsNeverAllowed() {
        assertFalse(Bluetrum.Guard.check(Bluetrum.FOT_AUTH_MAGIC))
    }

    @Test fun crcMatchesTheDocumentedReplies() {
        assertTrue(Bluetrum.verifyCrc16(stream("eq")))
        assertTrue(Bluetrum.verifyCrc16(stream("drc")))
        val bad = stream("eq"); bad[6] = (bad[6].toInt() xor 0xFF).toByte()
        assertFalse(Bluetrum.verifyCrc16(bad))
    }

    @Test fun parsesEqCaps() {
        val eq = obj("eq")
        val caps = Bluetrum.parseEqCaps(stream("eq"))
        assertNotNull(caps)
        assertEquals(eq["maxBands"]!!.jsonPrimitive.int, caps!!.maxBands)
        assertEquals(eq["ancEqSupported"]!!.jsonPrimitive.booleanOrNull, caps.ancEqSupported)
        assertEquals(eq["protocolVersion"]!!.jsonPrimitive.int, caps.protocolVersion)
    }

    @Test fun parsesDrcCaps() {
        val caps = Bluetrum.parseDrcCaps(stream("drc"))
        assertNotNull(caps)
        assertEquals(obj("drc")["bands"]!!.jsonPrimitive.int, caps!!.bands)
    }

    @Test fun detectsAncPresence() {
        assertTrue(Bluetrum.ancPresent(stream("anc")))
        assertFalse(Bluetrum.ancPresent(byteArrayOf(0, 0, 0, 0)))
    }

    @Test fun parsesAec() {
        val aec = obj("aec")
        val a = Bluetrum.parseAec(stream("aec"))
        assertNotNull(a)
        assertEquals(aec["micAnalogGain"]!!.jsonPrimitive.int, a!!.micAnalogGain)
        assertEquals(aec["micDigitalGain"]!!.jsonPrimitive.int, a.micDigitalGain)
    }

    /**
     * 2026-12-21: a real Bluetrum pair (it surfaced in the #13 report under the generic classic name "AirPods Pro",
     * most likely the Pro 3 SE; the BES2600 "CsPro2" in that report answered nothing) floods the SPP debug endpoint
     * with CSV telemetry, so each reply frame arrives at a non-zero offset. The parsers must scan past the noise and
     * still decode it, and reject a buffer that is noise only.
     */
    @Test fun parsesFramesBuriedInDebugFlood() {
        val noisy = bt["hardwareNoisy"]!!.jsonObject
        fun nObj(key: String) = noisy[key]!!.jsonObject
        fun nStream(key: String) = bytes(nObj(key)["stream"]!!.jsonPrimitive.content)

        val eq = Bluetrum.parseEqCaps(nStream("eq"))
        assertNotNull(eq)
        assertEquals(nObj("eq")["maxBands"]!!.jsonPrimitive.int, eq!!.maxBands)
        assertEquals(nObj("eq")["ancEqSupported"]!!.jsonPrimitive.booleanOrNull, eq.ancEqSupported)
        assertEquals(nObj("eq")["protocolVersion"]!!.jsonPrimitive.int, eq.protocolVersion)

        val drc = Bluetrum.parseDrcCaps(nStream("drc"))
        assertNotNull(drc)
        assertEquals(nObj("drc")["bands"]!!.jsonPrimitive.int, drc!!.bands)

        assertTrue(Bluetrum.ancPresent(nStream("anc")))

        val aec = Bluetrum.parseAec(nStream("aec"))
        assertNotNull(aec)
        assertEquals(nObj("aec")["micAnalogGain"]!!.jsonPrimitive.int, aec!!.micAnalogGain)

        // One pure telemetry line, no frame: every parser must reject it.
        val noise = bytes(noisy["noiseOnly"]!!.jsonPrimitive.content)
        assertNull(Bluetrum.parseEqCaps(noise))
        assertNull(Bluetrum.parseDrcCaps(noise))
        assertFalse(Bluetrum.ancPresent(noise))
        assertNull(Bluetrum.parseAec(noise))
    }
}

private val kotlinx.serialization.json.JsonPrimitive.int: Int get() = content.toInt()
