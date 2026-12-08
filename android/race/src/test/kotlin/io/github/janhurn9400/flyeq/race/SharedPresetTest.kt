package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.pow

/** Phase 5: export → import gives the same preset; broken and manipulated input is rejected or clamped. */
class SharedPresetTest {
    private val samples = listOf(
        SharedPreset("Warm Vocals", "u/beispiel", 2, SharedPreset.Curve.Basic(listOf(2, 1, -1)), 3),
        SharedPreset("Bass Boost", null, null, SharedPreset.Curve.Graphic(listOf(6, 6, 4, 0, 0, 0, 0, 0, -3, -3)), 0),
        SharedPreset("Präzise Höhen 🎧", null, 0, SharedPreset.Curve.Parametric(listOf(
            PEQBand(120.0, 4.5, 0.8), PEQBand(3150.0, -2.3, 2.25), PEQBand(12000.0, 1.0, 0.7),
        )), 7),
    )

    private fun json(s: String) = s.toByteArray()

    @Test fun linkRoundTrip() {
        for (p in samples) {
            val link = p.link()
            assertTrue(link.startsWith("flyeq://preset?d="))
            assertEquals(p, SharedPreset.fromLink(link))
        }
    }

    /** A long emoji name is cut between characters in the link (120 bytes), never inside one. */
    @Test fun longNameCutsBetweenCharacters() {
        val p = SharedPreset("🎧".repeat(40), null, null, SharedPreset.Curve.Basic(listOf(1, 0, 0)), 0)
        assertEquals("🎧".repeat(30), SharedPreset.fromLink(p.link()).name)
    }

    @Test fun fileRoundTrip() {
        for (p in samples) assertEquals(p, SharedPreset.fromFileData(p.fileData()))
    }

    /** The same links and files as RaceKit (shared/fixtures/shared-presets.json, checked by both test suites). */
    @Test fun matchesSwiftVectors() {
        val fx = Fixtures.json("shared-presets.json")
        for (v in fx.getValue("presets").jsonArray.map { it.jsonObject }) {
            val fromFile = SharedPreset.fromFileData(v.getValue("file").jsonObject.toString().toByteArray())
            assertEquals(v.getValue("link").jsonPrimitive.content, fromFile.link())
            assertEquals(fromFile, SharedPreset.fromLink(v.getValue("link").jsonPrimitive.content))
        }
        val lib = fx.getValue("library").jsonObject
        val fromFile = PresetLibrary.fromFileData(lib.getValue("file").jsonObject.toString().toByteArray())
        assertEquals(lib.getValue("link").jsonPrimitive.content, fromFile.link())
        assertEquals(fromFile, PresetLibrary.fromLink(lib.getValue("link").jsonPrimitive.content))
    }

    @Test fun largestLinkStaysSmall() {
        val bands = (0 until 10).map { PEQBand(20 * 1000.0.pow(it / 9.0), -11.9, 9.99) }
        val p = SharedPreset("W".repeat(40), null, 4, SharedPreset.Curve.Parametric(bands), 5)
        assertTrue(p.link().length < 180)
    }

    @Test fun rejectsTamperedLink() {
        val bytes = samples[0].binary()
        bytes[5] = (bytes[5].toInt() xor 1).toByte()
        assertThrows(PresetError.Checksum::class.java) { SharedPreset.fromBinary(bytes) }
        assertThrows(PresetError.NotAPreset::class.java) { SharedPreset.fromLink("flyeq://preset?d=%%%") }
        assertThrows(PresetError.NotAPreset::class.java) { SharedPreset.fromLink("https://example.com/preset?d=AAAA") }
    }

    @Test fun rejectsWrongVersionAndCounts() {
        val bytes = samples[0].binary()
        bytes[0] = 3
        bytes[bytes.size - 1] = SharedPreset.crc8(bytes.copyOf(bytes.size - 1))
        assertEquals(PresetError.UnsupportedVersion(3), runCatching { SharedPreset.fromBinary(bytes) }.exceptionOrNull())
        assertEquals(PresetError.Invalid("10-band needs 10 values, not 3"), runCatching {
            SharedPreset.fromFileData(json("""{"format":"flyeq-preset","version":1,"name":"x","mode":"graphic","gains":[1,2,3]}"""))
        }.exceptionOrNull())
        assertEquals(PresetError.Invalid("0 bands (1–10 allowed)"), runCatching {
            SharedPreset.fromFileData(json("""{"format":"flyeq-preset","version":1,"name":"x","mode":"parametric","bands":[]}"""))
        }.exceptionOrNull())
        assertEquals(PresetError.NotAPreset, runCatching { SharedPreset.fromFileData(json("{}")) }.exceptionOrNull())
        assertEquals(PresetError.UnsupportedVersion(2), runCatching {
            SharedPreset.fromFileData(json("""{"format":"flyeq-preset","version":2,"name":"x","mode":"basic","tone":[0,0,0]}"""))
        }.exceptionOrNull())
    }

    @Test fun clampsOutOfRangeValuesAndCleansNames() {
        val p = SharedPreset.fromFileData(json("""{"format":"flyeq-preset","version":1,"name":"  Loud\u0007 ","mode":"parametric","base":null,"bands":[{"frequency":5,"gain":40,"q":99}]}"""))
        assertEquals("Loud", p.name)
        assertEquals(null, p.base)
        assertEquals(SharedPreset.Curve.Parametric(listOf(PEQBand(20.0, 12.0, 10.0))), p.curve)
        val basic = SharedPreset.fromFileData(json("""{"format":"flyeq-preset","version":1,"name":"b","mode":"basic","tone":[9,-9,3]}"""))
        assertEquals(SharedPreset.Curve.Basic(listOf(6, -6, 3)), basic.curve)
    }

    @Test fun rawRaceBytesHaveNoPlaceInTheFormat() {
        val p = SharedPreset.fromFileData(json("""{"format":"flyeq-preset","version":1,"name":"x","mode":"basic","tone":[0,0,0],"race":"055a0600000a0100"}"""))
        assertEquals(SharedPreset.Curve.Basic(listOf(0, 0, 0)), p.curve)
        assertFalse(String(p.fileData()).contains("race"))
    }

    @Test fun otherChipIsFlagged() {
        val p = SharedPreset.fromFileData(json("""{"format":"flyeq-preset","version":1,"chip":"AB1562","name":"x","mode":"basic","tone":[0,0,0]}"""))
        assertFalse(p.matchesChip)
    }

    @Test fun libraryRoundTrip() {
        val lib = PresetLibrary(samples)
        assertEquals(lib, PresetLibrary.fromLink(lib.link()))
        assertEquals(lib, PresetLibrary.fromFileData(lib.fileData()))
        assertTrue(PresetLibrary.isLibraryLink(lib.link()))
        assertThrows(PresetError.Invalid::class.java) { PresetLibrary(emptyList()).binary() }
    }

    @Test fun customEQRoundTrip() {
        val eq = CustomEQ.new("Mein EQ", EQPreset.HIFI).withTone(0, 4.0).withTone(2, -2.0)
        val back = CustomEQ.from(eq.shared("me"))
        assertEquals(eq.bands, back.bands)
        assertEquals(eq.tone, back.tone)
        assertEquals(eq.mode, back.mode)
        assertEquals(eq.base, back.base)
    }
}
