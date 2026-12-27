package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import kotlin.math.abs

/** EQ text import against shared/fixtures/eq-import.json (same cases as RaceKit), shelves, sharing, send path. */
class EQTextImportTest {
    @Test fun sharedCases() {
        val cases = Fixtures.json("eq-import.json").getValue("cases").jsonArray.map { it.jsonObject }
        assertTrue(cases.size >= 9)
        for (c in cases) {
            val label = c.getValue("label").jsonPrimitive.content
            val text = c.getValue("text").jsonPrimitive.content
            val name = (c["name"] as? JsonPrimitive)?.takeIf { it.isString }?.content
            c["error"]?.let { e ->
                try {
                    EQTextImport.parse(text, name)
                    fail("$label: no error")
                } catch (f: EQTextImport.Failure) {
                    assertEquals(label, e.jsonPrimitive.content, f.id)
                }
                return@let
            } ?: run {
                val e = c.getValue("expect").jsonObject
                val r = EQTextImport.parse(text, name)
                assertEquals(label, e.getValue("source").jsonPrimitive.content, r.source.id)
                assertEquals(label, e.getValue("name").jsonPrimitive.content, r.preset.name)
                assertEquals(label, e["base"]?.jsonPrimitive?.int, r.preset.base)
                val pre = e["preamp"]
                assertEquals(label, if (pre == null || pre is JsonNull) null else pre.jsonPrimitive.doubleOrNull, r.preamp)
                assertEquals(label, e.getValue("dropped").jsonPrimitive.int, r.dropped)
                assertEquals(label, e.getValue("unsupported").jsonPrimitive.int, r.unsupported)
                assertEquals(label, e.getValue("switchedOff").jsonPrimitive.int, r.switchedOff)
                val want = e.getValue("bands").jsonArray.map { b ->
                    val x = b.jsonArray
                    PEQBand(x[0].jsonPrimitive.doubleOrNull!!, x[1].jsonPrimitive.doubleOrNull!!, x[2].jsonPrimitive.doubleOrNull!!,
                        PEQBand.Kind.of(x[3].jsonPrimitive.content)!!)
                }
                assertEquals(label, want, (r.preset.curve as SharedPreset.Curve.Parametric).bands)
            }
        }
    }

    @Test fun shelvesShapeTheCurveButNeverReachTheBuds() {
        val shelf = PEQBand(105.0, 6.0, 0.7, PEQBand.Kind.LOW_SHELF)
        val db = AirohaPEQ.responseDB(listOf(shelf), doubleArrayOf(20.0, 105.0, 1000.0, 10000.0))
        assertTrue(abs(db[0] - 6) < 0.3 && abs(db[1] - 3) < 0.3 && abs(db[2]) < 0.3 && abs(db[3]) < 0.05)
        val high = AirohaPEQ.responseDB(listOf(PEQBand(8000.0, -4.0, 0.7, PEQBand.Kind.HIGH_SHELF)), doubleArrayOf(100.0, 20000.0))
        assertTrue(abs(high[0]) < 0.05 && abs(high[1] + 4) < 0.3)
        assertEquals(0.0, AirohaPEQ.responseDB(listOf(PEQBand(1000.0, 9.0, 1.0, enabled = false)), doubleArrayOf(1000.0))[0], 0.0)
        assertTrue(runCatching { AirohaPEQ.realtimePayload(listOf(shelf)) }.exceptionOrNull() is PEQError.Invalid)
        val fitted = PEQFit.fit(PEQFit.targetDB(null, listOf(shelf)), AirohaPEQ.MAX_BANDS)
        assertTrue(fitted.all { it.isPlainPeaking })
        AirohaPEQ.realtimePayload(fitted)
    }

    @Test fun sharingShelves() {
        val bands = listOf(PEQBand(105.0, 5.8, 0.7, PEQBand.Kind.LOW_SHELF), PEQBand(1000.0, 2.0, 1.0, enabled = false),
            PEQBand(10000.0, -1.4, 0.7, PEQBand.Kind.HIGH_SHELF))
        val p = SharedPreset("Shelves", null, null, SharedPreset.Curve.Parametric(bands))
        val back = SharedPreset.fromLink(p.link())
        assertEquals(SharedPreset.Curve.Parametric(listOf(bands[0], bands[2])), back.curve)
        assertEquals(3, p.binary()[0].toInt())
        assertEquals(back, SharedPreset.fromFileData(p.fileData()))
        assertTrue(String(p.fileData()).contains("\"version\": 2"))
        val plain = SharedPreset("Plain", null, null, SharedPreset.Curve.Parametric(listOf(PEQBand(1000.0, 2.0, 1.0))))
        assertEquals(1, plain.binary()[0].toInt())
        val b = p.binary()
        b[b.size - 8] = 7
        b[b.size - 1] = SharedPreset.crc8(b.copyOf(b.size - 1))
        assertEquals(PresetError.Invalid("unknown filter type 7"), runCatching { SharedPreset.fromBinary(b) }.exceptionOrNull())
    }
}
