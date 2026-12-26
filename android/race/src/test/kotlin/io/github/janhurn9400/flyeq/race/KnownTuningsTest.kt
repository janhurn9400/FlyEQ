package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Carrying an EQ over to other earbuds, same cases and numbers as RaceKit's KnownTuningsTests. */
class KnownTuningsTest {
    private val pro = KnownTunings.stock("tb-pro2-v5.3")
    private val max = KnownTunings.stock("tb-max-v3")
    private val bands = listOf(32.0 to -3.9, 64.0 to 4.5, 125.0 to -4.5, 250.0 to -2.5, 500.0 to 2.5, 1000.0 to 0.5, 2000.0 to 1.5,
        4000.0 to 2.5, 8000.0 to 0.3).map { PEQBand(it.first, it.second, 1.4) }

    private fun preset(base: Int?, on: String?, tuning: Long? = null) =
        SharedPreset("Test", "someone", base, SharedPreset.Curve.Parametric(bands), 3, origin = SharedPreset.Origin("Other", tuning, on))

    @Test fun tablesMatchTheDumps() {
        val dumps = Fixtures.json("stock-presets-ab1571.json").getValue("presets").jsonArray.map { it.jsonObject.str("payload") }
        assertEquals(5, pro.size)
        assertEquals(3, max.size)
        for (i in 0 until 5) assertEquals(StockCurve.parse(hex(dumps[i]))!!.fingerprint, pro.getValue(EQPreset.of(i)!!).fingerprint)
        assertTrue(KnownTunings.stock("tb-pro3-v7").isEmpty() && KnownTunings.stock(null).isEmpty())
    }

    @Test fun flatPresetKeepsItsChange() {
        val toPro = preset(null, "tb-max-v3").adaptedTo("tb-pro2-v5.3", pro)!!
        assertEquals(SharedPreset.Curve.Graphic(listOf(-10, 4, 1, -1, 0, 0, 1, 1, 2, 1)), toPro.curve)
        assertEquals(0, toPro.base)
        assertNull(toPro.origin)
        val toMax = preset(null, "tb-pro2-v5.3").adaptedTo("tb-max-v3", max)!!
        assertEquals(SharedPreset.Curve.Graphic(listOf(-4, 6, -1, 1, 2, -1, -2, 4, -2, -4)), toMax.curve)
    }

    /** Preset 1 is "Pure Voice" on the Pro 2 but "Ultra Bass" on the Max: the index alone would pick the wrong sound. */
    @Test fun presetBasesAreTranslated() {
        val voice = pro.getValue(EQPreset.of(1)!!).fingerprint
        assertNotNull(preset(1, "tb-pro2-v5.3", voice).adaptedTo("tb-max-v3", max))
        assertNull(preset(1, "tb-pro2-v5.3", 1).adaptedTo("tb-max-v3", max))
    }

    @Test fun nothingToAdapt() {
        assertNull(preset(null, "tb-max-v3").adaptedTo("tb-max-v3", max))
        assertNull(preset(0, "tb-max-v3", 5).adaptedTo("tb-pro2-v5.3", pro))
        assertNull(preset(null, "tb-pro3-v7").adaptedTo("tb-max-v3", max))
        assertNull(preset(null, null).adaptedTo("tb-max-v3", max))
        assertNull(preset(null, "tb-max-v3").adaptedTo("tb-pro2-v5.3", emptyMap()))
    }
}
