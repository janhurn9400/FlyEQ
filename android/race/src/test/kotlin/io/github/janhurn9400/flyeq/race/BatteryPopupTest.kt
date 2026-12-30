package io.github.janhurn9400.flyeq.race

import io.github.janhurn9400.flyeq.race.BatteryPopup.Heard
import io.github.janhurn9400.flyeq.race.BatteryPopup.Memory
import io.github.janhurn9400.flyeq.race.BatteryPopup.Step
import io.github.janhurn9400.flyeq.race.ProximitySignal.Batteries
import io.github.janhurn9400.flyeq.race.ProximitySignal.Level
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The battery pop-up shows for one's own earbuds only, once, and never with a battery it cannot trust. */
class BatteryPopupTest {
    private fun bytes(hex: String) = ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
    private fun signal(hex: String) = ProximitySignal.parse(bytes(hex))!!

    private val max = "0719011F2002098081134002171700E90000000000000047C78707"
    private val maxScrambled = "0719011F200209808154401122334455667788A9BACBDCEDFE0F01"
    private val pro = "071901142075AAB73100040064E45D000000000000000000000000"
    private val short = "070F000A20020000AABBCC02171764050F"
    private val mine = DeviceProfile(id = "A", name = "Max", linkIDs = listOf("bt:02:00:00:aa:bb:cc"))

    private fun BatteryPopup.Filter.matches(d: ByteArray) =
        d.size >= data.size && data.indices.all { (d[it].toInt() xor data[it].toInt()) and mask[it].toInt() == 0 }

    @Test fun theFilterLetsOnlyOwnEarbudsThrough() {
        val f = BatteryPopup.ownFilter("02:00:00:aa:bb:cc")!!
        assertTrue(f.matches(bytes(short)))
        assertTrue("another model name", f.matches(bytes("070F001420020000AABBCC353535643900")))
        assertFalse("other earbuds", f.matches(bytes("070F000A20020000AABBCD02171764050F")))
        assertFalse(f.matches(bytes(max)))
        for (bad in listOf("", "02:00:00:aa:bb", "02:00:00:aa:bb:xx", "2:0:0:a:b:c", "CB-UUID")) assertNull(bad, BatteryPopup.ownFilter(bad))
        assertTrue(BatteryPopup.statusFilter.matches(bytes(max)))
        assertTrue("short length", BatteryPopup.statusFilter.matches(bytes("071301142075AA723900006FE4E493300030303030")))
        assertFalse(BatteryPopup.statusFilter.matches(bytes(short)))
    }

    @Test fun findsTheProfile() {
        assertEquals(setOf("02:00:00:aa:bb:cc"), BatteryPopup.addresses(listOf(mine, DeviceProfile(name = "Old"))))
        assertEquals(mine, BatteryPopup.owner(signal(short).address, listOf(mine)))
        assertNull(BatteryPopup.owner("02:00:00:AA:BB:CD", listOf(mine)))
        assertNull(BatteryPopup.owner(null, listOf(mine)))
    }

    @Test fun believesOnlyRealBatteries() {
        assertEquals(Batteries(headphones = Level(23, false)), BatteryPopup.batteries(signal(max)))
        assertEquals(Batteries(headphones = Level(23, false)), BatteryPopup.batteries(signal(short)))
        assertNull("always says 90 %", BatteryPopup.batteries(signal(maxScrambled)))
        assertNull("default values", BatteryPopup.batteries(signal("070F001420020000AABBCC353535643900")))
        assertEquals("no case", Batteries(left = Level(100, false), right = Level(90, false)),
            BatteryPopup.batteries(signal("07190114202B9A8F0100040F261AC42BFA2FB9B608CD60CBDF75AB")))
    }

    @Test fun picksTheReading() {
        val here = Heard("a", -45, signal(max))
        val battery = Batteries(headphones = Level(23, false))
        assertEquals(battery, BatteryPopup.reading(listOf(here), true))
        assertEquals("kind unknown", battery, BatteryPopup.reading(listOf(here), null))
        assertEquals("earbuds next to it", battery, BatteryPopup.reading(listOf(here, Heard("b", -45, signal(pro))), true))
        assertNull("wrong kind", BatteryPopup.reading(listOf(here), false))
        assertNull("too far away", BatteryPopup.reading(listOf(Heard("a", -80, signal(max))), true))
        assertNull("nothing heard", BatteryPopup.reading(emptyList(), true))
        val other = "0719011F20020980815440022B2B00E90000000000000047C78707"
        assertNull("two pairs of the same kind", BatteryPopup.reading(listOf(here, Heard("b", -50, signal(other))), true))
        assertEquals("the newest of one sender", 43, BatteryPopup.reading(listOf(here, Heard("a", -50, signal(other))), true)?.headphones?.percent)
        assertEquals("then scrambled", battery, BatteryPopup.reading(listOf(here, Heard("a", -45, signal(maxScrambled))), true))
    }

    @Test fun showsOncePerTimeOutOfTheCase() {
        val (first, m1) = BatteryPopup.noticed(Memory(), 1_000_000)
        assertEquals(Step.SHOW, first)
        // Shown: keeps quiet while the signal goes on, however long.
        var m = m1.copy(shown = true)
        for (i in 1..20) BatteryPopup.noticed(m, 1_000_000L + i * 50_000).let { (step, next) -> assertEquals(Step.IGNORE, step); m = next }
        assertEquals(Step.SHOW, BatteryPopup.noticed(m, m.seen + BatteryPopup.SILENCE_MS).first)
    }

    @Test fun triesAgainWithoutABattery() {
        val m = BatteryPopup.noticed(Memory(), 1_000_000).second
        assertEquals(Step.IGNORE, BatteryPopup.noticed(m, 1_005_000).first)
        assertEquals(Step.SHOW, BatteryPopup.noticed(BatteryPopup.noticed(m, 1_010_000).second, 1_020_000).first)
        assertEquals("clock set back", Step.SHOW, BatteryPopup.noticed(m.copy(shown = true), 5_000).first)
    }
}
