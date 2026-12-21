package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * Bluetrum custom-EQ math (`EQ0#` frame builder), same golden vectors as RaceKit and tools
 * (shared/fixtures/bluetrum-eq-vectors.json, generated from AirReps Studio's own code). Byte-for-byte parity.
 * Reference/un-armed: on no allowlist, never sent.
 */
class BluetrumPeqTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")
    private val data = Json.parseToJsonElement(File(dir, "bluetrum-eq-vectors.json").readText()).jsonObject
    private val sampleRate = data["sampleRate"]!!.jsonPrimitive.int

    private fun band(o: kotlinx.serialization.json.JsonObject) = BluetrumPeq.EqBand(
        freq = o["freq"]!!.jsonPrimitive.double,
        gain = o["gain"]!!.jsonPrimitive.double,
        q = o["q"]!!.jsonPrimitive.double,
        type = BluetrumPeq.BandType.from(o["type"]!!.jsonPrimitive.content),
        enabled = o["enabled"]!!.jsonPrimitive.booleanOrNull ?: true,
    )

    private fun ByteArray.hex() = joinToString("") { "%02x".format(it.toInt() and 0xFF) }

    @Test fun biquadsMatchStudio() {
        val cases = data["biquads"]!!.jsonArray
        assertTrue(cases.size >= 20)
        for (el in cases) {
            val o = el.jsonObject
            val pv = o["protocolVersion"]!!.jsonPrimitive.int
            val words = BluetrumPeq.encodeBiquad(band(o), sampleRate, pv)
            val expected = o["words"]!!.jsonArray.map { it.jsonPrimitive.int }.toIntArray()
            assertEquals(
                "${o["type"]} ${o["freq"]}Hz ${o["gain"]}dB pv$pv",
                expected.toList(), words.toList(),
            )
        }
    }

    @Test fun framesMatchStudio() {
        for (el in data["frames"]!!.jsonArray) {
            val f = el.jsonObject
            val bands = f["bands"]!!.jsonArray.map { band(it.jsonObject) }
            val opts = f["opts"]!!.jsonObject
            val frame = BluetrumPeq.buildEqFrame(
                bands,
                protocolVersion = opts["protocolVersion"]?.jsonPrimitive?.intOrNull ?: 1,
                maxBands = opts["maxBands"]?.jsonPrimitive?.intOrNull ?: 12,
                preGainDb = opts["preGainDb"]?.jsonPrimitive?.doubleOrNull,
                sampleRate = opts["sampleRate"]?.jsonPrimitive?.intOrNull ?: BluetrumPeq.SAMPLE_RATE,
                bandNum = opts["bandNum"]?.jsonPrimitive?.intOrNull ?: 0,
            )
            assertEquals(f["name"]!!.jsonPrimitive.content, f["frame"]!!.jsonPrimitive.content, frame.hex())
        }
    }

    @Test fun jsRoundSemantics() {
        assertEquals(-2L, BluetrumPeq.jsRound(-2.5))
        assertEquals(3L, BluetrumPeq.jsRound(2.5))
        assertEquals(1L, BluetrumPeq.jsRound(0.5))
        assertEquals(0L, BluetrumPeq.jsRound(-0.5))
    }

    @Test fun disabledBandIsPassthrough() {
        assertEquals(
            listOf(1 shl 27, 0, 0, 0, 0),
            BluetrumPeq.encodeBiquad(BluetrumPeq.EqBand(1000.0, 6.0, 1.41, enabled = false), BluetrumPeq.SAMPLE_RATE, 1).toList(),
        )
        assertEquals(
            listOf(1 shl 23, 0, 0, 0, 0),
            BluetrumPeq.encodeBiquad(BluetrumPeq.EqBand(1000.0, 6.0, 1.41, enabled = false), BluetrumPeq.SAMPLE_RATE, 0).toList(),
        )
    }
}

private val kotlinx.serialization.json.JsonPrimitive.int: Int get() = content.toInt()
private val kotlinx.serialization.json.JsonPrimitive.double: Double get() = content.toDouble()
