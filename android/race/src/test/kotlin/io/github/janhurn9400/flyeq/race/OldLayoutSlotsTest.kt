package io.github.janhurn9400.flyeq.race

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Old layout (Max V3 TB, approved 2026-12-15): only slot coefficients, the empty marker and a clean group list. */
class OldLayoutSlotsTest {
    private fun frame(id: Int, payload: ByteArray) = RaceFrame.encode(RaceType.COMMAND, id, payload)
    private val list = hexBytes("0400" + "0100000060f2" + "0100000061f2" + "0100000062f2" + "0100000063f2")!!

    @Test fun groupListAddRemove() {
        val added = OldLayoutSlots.groupList(list, 1)!!
        assertEquals(5, OldLayoutSlots.selectionIndex(added.first, 1))
        assertTrue(OldLayoutSlots.groupListRemoving(added.first, 1)!!.contentEquals(list))
        assertNull(OldLayoutSlots.selectionIndex(list, 1))
        assertTrue(OldLayoutSlots.groupListRemoving(list, 2)!!.contentEquals(list))
        assertNull(OldLayoutSlots.groupListRemoving(hexBytes("0100" + "0100" + "00007cf2")!!, 0)) // would empty the list
    }

    @Test fun guard() {
        val coef = OldLayoutSlots.coefficientData(listOf(PEQBand(80.0, 9.0, 0.8)), -6.0)
        val longer = OldLayoutSlots.groupList(list, 0)!!
        assertEquals(5, longer.second)
        assertNull(OldLayoutSlots.groupList(longer.first, 0))
        val allowed = listOf(
            frame(RaceID.NVKEY_WRITE, le16(0xF27C) + coef),
            frame(RaceID.NVKEY_WRITE, le16(0xF27C) + bytesOf(0)),
            frame(RaceID.NVKEY_WRITE, le16(0xF234) + longer.first),
            frame(RaceID.NVKEY_WRITE, le16(0xF234) + list),
            frame(RaceID.PEQ_GROUP_APPLY, bytesOf(0, 0x7C, 0xF2)),
        )
        for (f in allowed) assertTrue(OutgoingGuard.check(f).reason, OutgoingGuard.check(f).allowed)
        val foreign = list.copyOf().also { it[it.size - 1] = 0xE4.toByte() }
        val refused = listOf(
            frame(RaceID.NVKEY_WRITE, le16(0xF27C) + bytesOf(1, 2, 3)),
            frame(RaceID.NVKEY_WRITE, le16(0xF280) + coef),
            frame(RaceID.NVKEY_WRITE, le16(0xF260) + coef),
            frame(RaceID.NVKEY_WRITE, le16(0xF234) + foreign),
            frame(RaceID.NVKEY_WRITE, le16(0xF233) + hexBytes("0100000034f2")!!),
            frame(RaceID.PEQ_GROUP_APPLY, bytesOf(0, 0x60, 0xF2)),
        )
        for (f in refused) assertFalse(OutgoingGuard.check(f).allowed)
    }
}
