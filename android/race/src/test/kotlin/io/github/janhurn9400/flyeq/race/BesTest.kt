package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * BES2600 read-only decoding (HBluetooth, issue #13), same vectors as RaceKit (shared/fixtures/bes-reads.json).
 * Everything here is checked against the documented bytes; none of it is verified on real BES buds.
 */
class BesTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")
    private val bes = Json.parseToJsonElement(File(dir, "bes-reads.json").readText()).jsonObject["bes"]!!.jsonObject

    private fun bytes(hex: String) = ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }

    @Test fun guardAllowsOnlyTheFiveGetters() {
        for (f in bes["allowedFrames"]!!.jsonArray) assertTrue(f.jsonPrimitive.content, Bes.Guard.check(bytes(f.jsonPrimitive.content)))
        for (f in bes["blockedFrames"]!!.jsonArray) assertFalse(f.jsonPrimitive.content, Bes.Guard.check(bytes(f.jsonPrimitive.content)))
        assertTrue(Bes.Read.entries.all { Bes.Guard.check(it.frame) })
    }

    @Test fun getterFramesMatchTheDocumentedBytes() {
        val allowed = bes["allowedFrames"]!!.jsonArray.map { it.jsonPrimitive.content.uppercase() }.toSet()
        val built = Bes.Read.entries.map { it.frame.joinToString("") { b -> "%02X".format(b) } }.toSet()
        assertEquals(allowed, built)
        // Spot-check one by hand: battery query A5 00 06 0F 01 27 00 00 + CRC-8/MAXIM D0.
        assertTrue(Bes.Read.Battery.frame.contentEquals(bytes("A500060F01270000D0")))
    }

    @Test fun crc8MaximMatchesTheRealReply() {
        // Linde's real BES2600IHC battery reply (issue #13): last byte E7 is the CRC of the rest.
        val reply = bytes("A500092101000003646464E7")
        assertEquals(0xE7, Bes.crc8Maxim(reply.copyOf(reply.size - 1)))
        assertTrue(Bes.replyCrcValid(reply))
        assertFalse(Bes.replyCrcValid(reply.copyOf(reply.size - 1) + byteArrayOf(0x00)))
        assertTrue(Bes.Read.entries.all { Bes.replyCrcValid(it.frame) })
    }

    @Test fun framingLengthIsBodyPlusOne() {
        val body = byteArrayOf(0x12, 0x01, 0x39, 0x00, 0x01)
        val framed = Bes.frame(body)
        assertEquals(0xA5.toByte(), framed[0])
        assertEquals(0x00.toByte(), framed[1])
        assertEquals((body.size + 1).toByte(), framed[2])
        assertTrue(framed.copyOfRange(3, framed.size).contentEquals(body))
    }

    @Test fun eqParserReadsTheRealReplies() {
        val f = bes["eq"]!!.jsonObject
        for (key in listOf("normal", "custom")) {
            val reply = bytes(f[key]!!.jsonPrimitive.content)
            val eq = Bes.parseEq(reply)!!
            assertEquals(2f, eq.gainLeft)
            assertEquals(2f, eq.gainRight)
            val want = f["bands"]!!.jsonArray.map { it.jsonObject }.map { b ->
                fun v(k: String) = b[k]!!.jsonPrimitive.content.toFloat()
                Bes.EqBand(1, v("gain"), v("frequency"), v("q"))
            }
            assertEquals(want, eq.bands)
            assertNull(Bes.parseEq(reply.copyOf(reply.size - 1)))
            assertNull(Bes.parseEq(reply.copyOf().also { it[40] = (it[40].toInt() xor 1).toByte() }))
            val count = reply.copyOf(reply.size - 1).also { it[17] = 11 }
            assertNull(Bes.parseEq(count + Bes.crc8Maxim(count).toByte()))
        }
        assertNull(Bes.parseEq(bytes("A500092101000003646464E7")))
        assertNull(Bes.parseEq(ByteArray(0)))
    }

    @Test fun batteryParserMasksTopBit() {
        for (b in bes["battery"]!!.jsonArray.map { it.jsonObject }) {
            val bat = Bes.parseBattery(bytes(b["stream"]!!.jsonPrimitive.content))!!
            assertEquals(b["left"]!!.jsonPrimitive.content.toInt(), bat.left.percent)
            assertEquals(b["right"]!!.jsonPrimitive.content.toInt(), bat.right.percent)
            assertEquals(b["case"]!!.jsonPrimitive.content.toInt(), bat.case.percent)
        }
    }

    @Test fun batteryParserReportsOutOfRangeAsUnknown() {
        val v = bes["batteryUnknownCase"]!!.jsonObject
        val bat = Bes.parseBattery(bytes(v["stream"]!!.jsonPrimitive.content))!!
        assertNull(bat.case.percent)   // 0x7F = 127 is out of range
        assertEquals(75, bat.left.percent)
        assertEquals(80, bat.right.percent)
    }

    @Test fun batteryParserRejectsShortFrames() {
        assertNull(Bes.parseBattery(bytes("A500060F01270000")))
    }

    @Test fun detectionSpotsTheBESService() {
        assertTrue(Bes.canProbe(listOf(Bes.SERVICE_UUID)))
        assertFalse(Bes.canProbe(listOf("180A")))
        assertFalse(Bes.canProbe(null))
    }
}
