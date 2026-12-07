package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/** "Transfer to another device" with Personal Tuning, same vector as RaceKit (shared-presets.json › libraryWithTuning). */
class LibraryTuningTest {
    private val v = Fixtures.json("shared-presets.json").getValue("libraryWithTuning").jsonObject

    @Test fun fileAndLinkCarryTheTuning() {
        val l = PresetLibrary.fromFileData(v.getValue("file").jsonObject.toString().toByteArray())
        val t = l.tuning!!
        assertTrue(t.notHeard == listOf(8000.0) && t.enabled && t.strength == 0.3 && t.left[0] == -62.5)
        assertEquals(v.getValue("link").jsonPrimitive.content, l.link())
        assertEquals(l, PresetLibrary.fromLink(l.link()))
        assertEquals(l, PresetLibrary.fromFileData(l.fileData()))
        assertEquals(1, PresetLibrary(l.presets).binary()[0].toInt())
        assertEquals(2, l.binary()[0].toInt())
    }

    @Test fun rejectsBrokenTuning() {
        val l = PresetLibrary.fromFileData(v.getValue("file").jsonObject.toString().toByteArray())
        assertThrows(PresetError::class.java) { l.copy(tuning = l.tuning!!.copy(left = listOf(-60.0))).binary() }
        assertThrows(PresetError::class.java) { l.copy(tuning = l.tuning!!.copy(strength = 2.0)).fileData() }
        val b = l.binary()
        val flag = b.size - 1 - (4 + 2 * HearingProfile.frequencies.size) + 1
        b[flag] = 7
        assertThrows(PresetError::class.java) { PresetLibrary.fromBinary(b) }
        b[b.size - 1] = SharedPreset.crc8(b.copyOf(b.size - 1))
        assertThrows(PresetError::class.java) { PresetLibrary.fromBinary(b) }
    }
}
