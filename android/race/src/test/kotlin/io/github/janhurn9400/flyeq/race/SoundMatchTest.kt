package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** "Best match" in the gallery, same vectors as RaceKit (shared/fixtures/sound-match.json), plus the real buds' tunings. */
class SoundMatchTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")
    private val fixture = Json.parseToJsonElement(File(dir, "sound-match.json").readText()).jsonObject

    @Test fun frequenciesAndDistances() {
        val fr = fixture["frequencies"]!!.jsonObject
        assertEquals(fr["count"]!!.jsonPrimitive.int, SoundMatch.frequencies.size)
        assertEquals(fr["first"]!!.jsonPrimitive.double, SoundMatch.frequencies[0], 1e-9)
        assertEquals(fr["tenth"]!!.jsonPrimitive.double, SoundMatch.frequencies[9], 1e-6)
        assertEquals(fr["last"]!!.jsonPrimitive.double, SoundMatch.frequencies.last(), 1e-6)
        assertEquals(fixture["close"]!!.jsonPrimitive.double, SoundMatch.CLOSE, 0.0)
        for (d in fixture["distances"]!!.jsonArray.map { it.jsonObject }) {
            val a = d["a"]!!.jsonArray.map { it.jsonPrimitive.double }.toDoubleArray()
            val b = d["b"]!!.jsonArray.map { it.jsonPrimitive.double }.toDoubleArray()
            assertEquals(d["name"]!!.jsonPrimitive.content, d["expect"]!!.jsonPrimitive.double, SoundMatch.distance(a, b), 1e-5)
        }
    }

    @Test fun ranksGallery() {
        val r = fixture["ranking"]!!.jsonObject
        val gallery = Json.parseToJsonElement(File(dir, "gallery.json").readText()).jsonObject
        val g = PresetGallery.parse(gallery["index"]!!.toString().toByteArray())
        val distances = r["distances"]!!.jsonObject.mapValues { it.value.jsonPrimitive.double }
        assertEquals(r["expect"]!!.jsonArray.map { it.jsonPrimitive.content }, g.ranked(distances).map { it.id })
    }

    @Test fun comparesWhatIsHeard() {
        val presets = Json.parseToJsonElement(File(dir, "stock-presets-ab1571.json").readText()).jsonObject["presets"]!!.jsonArray
        val stock = (0 until 5).associate { i ->
            EQPreset.of(i)!! to StockCurve.parse(hexBytes(presets[i].jsonObject["payload"]!!.jsonPrimitive.content))!!
        }
        val bass = listOf(PEQBand(100.0, 5.0, 0.8))
        val a = SoundMatch.Sound(bass, EQPreset.of(0))
        assertTrue(SoundMatch.distance(a, a, stock)!! < 1e-9)
        assertTrue(SoundMatch.distance(a, SoundMatch.Sound(bass, EQPreset.of(4)), stock)!! > 0.5)
        assertNull(SoundMatch.distance(a, SoundMatch.Sound(bass, EQPreset.of(4)), emptyMap()))
        assertTrue(SoundMatch.distance(a, SoundMatch.Sound(emptyList(), EQPreset.of(0)), emptyMap())!! > 1)
        assertNotNull(SoundMatch.distance(SoundMatch.Sound(bass, null), a, stock))
    }

    private fun hexBytes(s: String): ByteArray {
        val clean = s.filter { it.isLetterOrDigit() }
        return ByteArray(clean.length / 2) { clean.substring(2 * it, 2 * it + 2).toInt(16).toByte() }
    }
}
