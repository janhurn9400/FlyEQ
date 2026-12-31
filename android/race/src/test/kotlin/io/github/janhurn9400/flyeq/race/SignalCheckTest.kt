package io.github.janhurn9400.flyeq.race

import io.github.janhurn9400.flyeq.race.BatteryPopup.Heard
import io.github.janhurn9400.flyeq.race.ProximitySignal.Batteries
import io.github.janhurn9400.flyeq.race.ProximitySignal.Level
import io.github.janhurn9400.flyeq.race.SignalCheck.Field
import io.github.janhurn9400.flyeq.race.SignalCheck.Result
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Teaching the pop-up one pair's signals. */
class SignalCheckTest {
    private fun signal(hex: String) = ProximitySignal.parse(ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() })!!
    private fun heard(hex: String, sender: String = "a", rssi: Int = -45) = Heard(sender, rssi, signal(hex))

    // 100/100 in 10 % steps, 100/93 (case) in 1 % steps.
    private val pro = "071901142075AAB73100040064E45D000000000000000000000000"
    // The same pair with 40/40 % in 1 % steps, still 100/100 in 10 % steps.
    private val stuck = "071901142075AAB73100040028285D000000000000000000000000"
    private val max = "0719011F2002098081134002171700E90000000000000047C78707"
    private val maxShort = "070F000A20020000AABBCC02171764050F"
    private val proShort = "070F001420020000AABBCC353535643900"
    private val own = setOf("02:00:00:aa:bb:cc")

    private fun earbuds(left: Int, right: Int) = Batteries(left = Level(left, false), right = Level(right, false), case = Level(50, false))

    @Test fun namedAndWithABattery() {
        val f = SignalCheck.evaluate(listOf(heard(proShort), heard(pro)), own, false, null)
        assertEquals(Result.OPENS, f.result)
        assertEquals(100, f.battery?.left?.percent)
        assertEquals("the battery sits in the short form", Result.OPENS, SignalCheck.evaluate(listOf(heard(maxShort)), own, true, null).result)
    }

    @Test fun aBatteryAloneHasToWaitForTheConnection() {
        assertEquals(Result.CONNECTS, SignalCheck.evaluate(listOf(heard(pro)), own, false, null).result)
        assertEquals("somebody else's name", Result.CONNECTS, SignalCheck.evaluate(listOf(heard(proShort), heard(pro)), setOf("02:00:00:00:00:01"), false, null).result)
        assertEquals("no address known", Result.CONNECTS, SignalCheck.evaluate(listOf(heard(proShort), heard(pro)), emptySet(), false, null).result)
    }

    @Test fun nothingUsable() {
        assertEquals(Result.NOTHING, SignalCheck.evaluate(emptyList(), own, false, null).result)
        assertEquals("named, but no battery", Result.NOTHING, SignalCheck.evaluate(listOf(heard(proShort)), own, false, null).result)
        assertEquals("other kind", Result.NOTHING, SignalCheck.evaluate(listOf(heard(max)), own, false, null).result)
        assertEquals("too far", Result.NOTHING, SignalCheck.evaluate(listOf(heard(pro, rssi = -80)), own, false, null).result)
        assertEquals("two pairs", Result.NOTHING, SignalCheck.evaluate(listOf(heard(pro), heard(stuck, "b")), own, false, null).result)
    }

    @Test fun findsTheFieldThatTellsTheTruth() {
        assertEquals(Field.FINE, SignalCheck.evaluate(listOf(heard(stuck)), own, false, earbuds(42, 41)).field)
        val coarse = SignalCheck.evaluate(listOf(heard(stuck)), own, false, earbuds(97, 100))
        assertEquals(Field.COARSE, coarse.field)
        assertEquals(100, coarse.battery?.left?.percent)
        assertNull("both fit", SignalCheck.evaluate(listOf(heard(pro)), own, false, earbuds(100, 100)).field)
        assertNull("neither fits", SignalCheck.evaluate(listOf(heard(stuck)), own, false, earbuds(70, 70)).field)
        assertNull("not connected before", SignalCheck.evaluate(listOf(heard(stuck)), own, false, null).field)
        assertNull("whose signal is it", SignalCheck.evaluate(listOf(heard(stuck), heard(stuck, "b")), own, false, earbuds(42, 41)).field)
        assertNull("headphones never update the 10 % steps", SignalCheck.evaluate(listOf(heard(max)), own, true, Batteries(headphones = Level(90, false))).field)
    }

    @Test fun thePopupUsesWhatWasFound() {
        assertEquals(40, BatteryPopup.batteries(signal(stuck))?.left?.percent)
        assertEquals(100, BatteryPopup.batteries(signal(stuck), Field.COARSE)?.left?.percent)
        assertNull("never for headphones", BatteryPopup.batteries(signal("0719011F200209808154401122334455667788A9BACBDCEDFE0F01"), Field.COARSE))
    }
}
