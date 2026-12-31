package io.github.janhurn9400.flyeq.race

import io.github.janhurn9400.flyeq.race.BatteryPopup.Heard
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Earbuds in pairing mode next to the phone. */
class IntroductionTest {
    private fun signal(hex: String) = ProximitySignal.parse(ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() })!!
    private fun short(model: String = "1420", last: String = "CC") = "070F00${model}020000AABB${last}353535643900"
    private fun heard(hex: String, times: Int, rssi: Int = -40) = List(times) { Heard("x", rssi, signal(hex)) }
    private val address = "02:00:00:AA:BB:CC"
    private val nobody = { _: String -> false }

    @Test fun nearAndAgainAndAgain() {
        val f = Introduction.find(heard(short(), 3), nobody)!!
        assertEquals(address, f.address)
        assertEquals("Pro 2", f.model)
        assertEquals(EarbudShape.PRO_2, f.shape)
        assertFalse(f.headphones)
    }

    @Test fun singleSignalsAndFarOnesDoNotCount() {
        assertNull(Introduction.find(heard(short(), 2), nobody))
        assertNull(Introduction.find(heard(short(), 40, rssi = -60), nobody))
        assertNull("no address in it", Introduction.find(heard("071901142075AAB73100040064E45D000000000000000000000000", 20), nobody))
    }

    @Test fun knownOnesAreLeftOut() {
        assertNull(Introduction.find(heard(short(), 9)) { it == address })
        val f = Introduction.find(heard(short(), 9) + heard(short(last = "DD"), 4, -50)) { it == address }
        assertEquals("02:00:00:AA:BB:DD", f?.address)
    }

    @Test fun theNearestAndTheUsualModel() {
        val f = Introduction.find(heard(short(last = "DD"), 9, -54) + heard(short("0A20"), 5, -35) + heard(short("1420"), 1, -35), nobody)!!
        assertEquals(address, f.address)
        assertTrue("the Max now and then names the Pro 2", f.headphones)
        assertEquals(EarbudShape.PRO_3, Introduction.find(heard(short("2720"), 3), nobody)?.shape)
        assertEquals(EarbudShape.OPEN, Introduction.find(heard(short("1920"), 3), nobody)?.shape)
        assertNull("a model FlyEQ does not know", Introduction.find(heard(short("9999"), 3), nobody)?.model)
    }

    @Test fun offeredOnceADay() {
        val m = Introduction.offered(null, address, 1_000)
        assertTrue(Introduction.wasOffered(m, address.lowercase(), 2_000))
        assertFalse(Introduction.wasOffered(m, "02:00:00:AA:BB:DD", 2_000))
        assertFalse(Introduction.wasOffered(m, address, 1_000 + Introduction.AGAIN_MS))
        assertFalse("the clock was set back", Introduction.wasOffered(m, address, 500))
        assertEquals("only a code of the address is kept", 8, m.substringBefore(':').length)
        var many: String? = null
        for (i in 0 until 60) many = Introduction.offered(many, "02:00:00:00:00:%02X".format(i), 1_000)
        assertEquals(20, many!!.split(',').size)
        assertFalse(Introduction.wasOffered("rubbish,1:2:3,x:y", address, 0))
    }
}
