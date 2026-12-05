package io.github.janhurn9400.flyeq.race

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CustomEQTest {
    @Test fun toneBandsAreGraphicAndFitBack() {
        for (t in listOf(listOf(0.0, 0.0, 0.0), listOf(5.0, -2.0, 3.0), listOf(-6.0, 6.0, -6.0))) {
            val b = ToneEQ.bands(t)
            assertTrue(GraphicEQ.matches(b))
            // Rounding makes the fit ambiguous (hence the stored tone values); it lands within 1 dB.
            ToneEQ.fit(b).zip(t).forEach { (f, x) -> assertEquals(x, f, 1.0) }
        }
    }

    @Test fun newIsFlatBasic() {
        val eq = CustomEQ.new("A", EQPreset.HIFI)
        assertEquals(EQMode.BASIC, eq.mode)
        assertTrue(eq.bands.all { it.gain == 0.0 })
        assertEquals(eq, eq.sanitized)
    }

    @Test fun modeSwitches() {
        val basic = CustomEQ.new("A").withTone(0, 4.4)
        assertEquals(4.0, basic.tone[0], 0.0)
        assertTrue(basic.switchIsLossless(EQMode.GRAPHIC))
        val graphic = basic.withMode(EQMode.GRAPHIC)
        assertEquals(basic.bands, graphic.bands)
        assertEquals(basic.tone, graphic.withMode(EQMode.BASIC).tone)

        val para = graphic.withMode(EQMode.PARAMETRIC).copy(bands = listOf(PEQBand(1000.0, 6.0, 2.0)))
        assertFalse(para.switchIsLossless(EQMode.GRAPHIC))
        val back = para.withMode(EQMode.GRAPHIC)
        assertTrue(GraphicEQ.matches(back.bands))
        assertTrue(back.bands[5].gain > 3) // 1 kHz carries the boost
    }

    @Test fun sanitizeClampsAndFixesMode() {
        val wild = CustomEQ(name = "X", bands = List(14) { PEQBand(10.0, 40.0, 50.0) }, mode = EQMode.BASIC, tone = listOf(9.0))
        val s = wild.sanitized
        assertEquals(AirohaPEQ.MAX_BANDS, s.bands.size)
        assertEquals(EQMode.PARAMETRIC, s.mode)
        assertEquals(listOf(6.0, 0.0, 0.0), s.tone)
        AirohaPEQ.validate(s.bands)
    }

    @Test fun nextBandFillsWidestGap() {
        val b = CustomEQ.nextBand(listOf(PEQBand(100.0, 0.0, 1.0)))
        assertTrue(b.frequency > 1000)
    }
}
