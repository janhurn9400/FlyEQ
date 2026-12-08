package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Where a shared preset was made, same vectors as RaceKit (shared/fixtures/preset-origin.json). */
class PresetOriginTest {
    private val fx = Fixtures.json("preset-origin.json")
    private val stockPresets = Fixtures.json("stock-presets-ab1571.json").getValue("presets").jsonArray.map { it.jsonObject }
    private val stock = (0 until 5).associate { EQPreset.of(it)!! to StockCurve.parse(hex(stockPresets[it].str("payload")))!! }
    private fun preset(i: Int) = SharedPreset.fromFileData(
        fx.getValue("presets").jsonArray[i].jsonObject.getValue("file").toString().toByteArray())

    @Test fun fingerprintsOfTheRealTunings() {
        val prints = fx.getValue("fingerprints").jsonObject
        for (i in 0 until 5) {
            assertEquals("preset $i", prints.getValue("$i").jsonPrimitive.content, "%08x".format(stock.getValue(EQPreset.of(i)!!).fingerprint))
        }
    }

    @Test fun fileAndLinkCarryTheOrigin() {
        fx.getValue("presets").jsonArray.indices.forEach { i ->
            val p = preset(i)
            val link = fx.getValue("presets").jsonArray[i].jsonObject.str("link")
            assertNotNull(p.origin)
            assertEquals(link, p.link())
            assertEquals(p, SharedPreset.fromLink(link))
            assertEquals(p, SharedPreset.fromFileData(p.fileData()))
        }
    }

    @Test fun comparesWithTheUsersTuning() {
        val made = preset(0)
        assertEquals(SharedPreset.TuningMatch.SAME, made.tuningMatch(stock))
        val other = fx.getValue("match").jsonObject.str("other").toLong(16)
        assertEquals(SharedPreset.TuningMatch.DIFFERENT, made.copy(origin = made.origin!!.copy(tuning = other)).tuningMatch(stock))
        assertEquals(SharedPreset.TuningMatch.UNKNOWN, made.tuningMatch(emptyMap()))
        assertEquals(SharedPreset.TuningMatch.UNKNOWN, preset(1).tuningMatch(stock))
        assertEquals(SharedPreset.TuningMatch.FLAT, preset(2).tuningMatch(stock))
        assertNull(preset(2).origin!!.tuning)
    }

    @Test fun filtersByModelOrTuning() {
        val model = fx.getValue("match").jsonObject.str("model")
        val made = preset(0)
        assertEquals(model, made.origin!!.model)
        // Same model counts even before the user's tuning is read; same tuning counts without a picked model.
        assertTrue(made.isMadeFor(model, emptyMap()))
        assertTrue(made.isMadeFor(null, stock))
        assertFalse(made.isMadeFor("tb-pro3-v6", emptyMap()))
        val other = fx.getValue("match").jsonObject.str("other").toLong(16)
        assertFalse(made.copy(origin = made.origin!!.copy(tuning = other)).isMadeFor("tb-pro3-v6", stock))
        // Model ids are cleaned, not checked against the table.
        val odd = SharedPreset("x", base = null, curve = SharedPreset.Curve.Basic(listOf(0, 0, 0)),
            origin = SharedPreset.Origin("B", null, " TB-Pro9 X!"))
        assertEquals("tb-pro9x", odd.validated().origin!!.model)
    }

    @Test fun withoutOriginOlderAppsStillReadIt() {
        val p = SharedPreset("x", base = 0, curve = SharedPreset.Curve.Basic(listOf(1, 0, 0)))
        assertEquals(1, p.binary()[0].toInt())
        assertNull(p.copy(origin = SharedPreset.Origin("  ", 5)).validated().origin)
        val q = SharedPreset.fromFileData(
            """{"format":"flyeq-preset","version":1,"name":"x","mode":"basic","tone":[0,0,0],"base":0,"device":"Buds","tuning":"zz"}""".toByteArray())
        assertEquals(SharedPreset.Origin("Buds", null), q.origin)
    }
}
