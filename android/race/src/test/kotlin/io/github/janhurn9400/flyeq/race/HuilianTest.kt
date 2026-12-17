package io.github.janhurn9400.flyeq.race

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Huilian recognition and the read-only test (docs/protocol.md → "Huilian earbuds"). */
class HuilianTest {
    private val spp = "00001101-0000-1000-8000-00805f9b34fb"

    @Test
    fun guardLetsOnlyTheFourReadsThrough() {
        for ((cmd, _) in Huilian.probeReads) assertTrue(Huilian.Guard.check(Huilian.readFrame(cmd)))
        // Flash read, serial and address writes, name write, ANC set, OTA, text commands: never.
        val blocked = listOf(
            byteArrayOf(0xC0.toByte(), 0x83.toByte(), 0, 0, 0, 0, 0x10, 0, 0, 0),
            byteArrayOf(0xC0.toByte(), 0x83.toByte()),
            byteArrayOf(0xC0.toByte(), 0x61), byteArrayOf(0xC0.toByte(), 0x63), byteArrayOf(0xC0.toByte(), 0x64),
            byteArrayOf(0xC0.toByte(), 0x69, 1), byteArrayOf(0xC0.toByte(), 0x06), byteArrayOf(0xC0.toByte(), 0x51),
            byteArrayOf(0xC0.toByte(), 0x05, 0), byteArrayOf(0x55, 0xAA.toByte(), 0x80.toByte()),
            "+test=recover".toByteArray(), byteArrayOf(0xC0.toByte()), byteArrayOf(),
        )
        for (f in blocked) assertFalse(f.joinToString(" ") { "%02X".format(it) }, Huilian.Guard.check(f))
    }

    @Test
    fun recognisesHuilianOnlyWithoutAiroha() {
        assertTrue(Huilian.looksLikeHuilian(listOf("1101", Huilian.AAP_UUID, "110B")))
        assertTrue(Huilian.canProbe(listOf(spp, "110B")))
        assertFalse(Huilian.looksLikeHuilian(listOf(spp, "110B")))
        assertFalse(Huilian.canProbe(listOf(spp, "00000000-0000-0000-0099-AABBCCDDEEFF")))
        assertFalse(Huilian.canProbe(listOf("110B", "111E")))
        assertFalse(Huilian.canProbe(null))
    }

    @Test
    fun readsRepliesFromAStream() {
        val r = Huilian.ReplyReader()
        // Noise, an unrelated reply, then the wanted one split over two reads.
        assertNull(r.feed(byteArrayOf(0x41, 0xC0.toByte(), 0x0A, 1, 1, 0xC0.toByte(), 0x05, 0x0B, 0x32), 0x05))
        val payload = r.feed("607061716".toByteArray() + byteArrayOf(0x36), 0x05)
        assertArrayEquals("2607061716".toByteArray() + byteArrayOf(0x36), payload)
    }

    @Test
    fun describesAnswers() {
        assertEquals("377H3", Huilian.describe(0x03, "377H3".toByteArray()))
        // C0 09 is right, left, case (StarFun via AirReps Studio); bit 7 = charging.
        assertEquals("L 80 %, R 75 %, Case 40 %", Huilian.describe(0x09, byteArrayOf(75, 80, 40)))
        assertEquals("L 80 % (charging), R –, Case 40 %", Huilian.describe(0x09, byteArrayOf(0xFF.toByte(), 0xD0.toByte(), 40)))
        assertEquals("Transparency", Huilian.describe(0x59, byteArrayOf(2)))
        assertNull(Huilian.describe(0x05, byteArrayOf(0, 1)))
    }
}
