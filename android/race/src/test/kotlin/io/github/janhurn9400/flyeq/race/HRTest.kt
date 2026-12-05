package io.github.janhurn9400.flyeq.race

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** HR builds: only `AT+CB` may pass, answers parse without serial numbers (docs/protocol.md → "HR-Builds"). */
class HRTest {
    @Test
    fun guardLetsOnlyTheStatusReadThrough() {
        assertTrue(HR.Guard.check("AT+CB\r\n".toByteArray()))
        for (s in listOf("AT+CB", "AT+CB=1\r\n", "AT+SN=123\r\n", "AT+SNL=1\r\n", "AT+CA=Name\r\n", "AT+ICON=2\r\n",
            "AT+CE=1\r\n", "AT+EQE=1\r\n", "at+cb\r\n", "")) {
            assertFalse(s, HR.Guard.check(s.toByteArray()))
        }
    }

    @Test
    fun parsesTheStatusAndDropsSerials() {
        val a = HR.parse("CB=03E,1\r\nCC=80,75,40\r\nCE=1\r\nSN=ABC123\r\nSNL=X\r\nVER=1.2.3\r\nOK\r\n")
        assertEquals(mapOf("CB" to "03E,1", "CC" to "80,75,40", "CE" to "1", "VER" to "1.2.3"), a)
        assertTrue(HR.isHR(a))
        assertEquals("L 80 %, R 75 %, Case –", HR.battery(mapOf("CC" to "80,75,255")))
        assertNull(HR.battery(mapOf("CC" to "80")))
        assertFalse(HR.isHR(HR.parse("ERROR\r\n")))
    }

    @Test
    fun offersTheCheckOnlyWithSpp() {
        assertTrue(HR.canProbe(listOf("1101", "00000000-0000-0000-0099-AABBCCDDEEFF")))
        assertFalse(HR.canProbe(listOf("00000000-0000-0000-0099-AABBCCDDEEFF", "110B")))
        assertTrue(HR.canProbe(null))
    }

    @Test fun mightBeHROnlyFor1562And1563WithSPP() {
        val spp = listOf("00001101-0000-1000-8000-00805F9B34FB")
        assertTrue(HR.mightBeHR("AB1562AE_Earbuds", spp))
        assertTrue(HR.mightBeHR("ab1563e", null))
        assertFalse(HR.mightBeHR("AB1571AM_Earbuds", spp))
        assertFalse(HR.mightBeHR(null, spp))
        assertFalse(HR.mightBeHR("AB1562AE", listOf("0000110b-0000-1000-8000-00805f9b34fb")))
    }
}
