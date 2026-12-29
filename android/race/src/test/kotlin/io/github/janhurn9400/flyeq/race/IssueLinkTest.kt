package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.URLDecoder
import java.time.Instant

/** Prefilled GitHub issue for the report on earbuds without RACE (same steps as RaceKit's IssueLinkTests). */
class IssueLinkTest {
    private fun query(link: IssueLink): Map<String, String> =
        link.url.substringAfter('?').split('&').associate {
            val (k, v) = it.split('=', limit = 2)
            k to URLDecoder.decode(v.replace("+", "%2B"), "UTF-8")
        }

    private fun jsonBlock(body: String) = body.substringAfter("```json\n").substringBefore("\n```")

    private fun report(devices: List<UnknownDevice>, earbuds: String? = null) =
        Diagnostics.forUnknownDevices(UnknownDevicesReport(listOf("bonded"), devices, earbuds), Instant.EPOCH, "Test")

    @Test
    fun smallReportGoesInWhole() {
        val d = UnknownDevice.fromAndroid("Pro 2 Clone", true, 0x240404, 3, listOf("110B", "111E"))
        val link = IssueLink.unknownEarbuds(report(listOf(d), "Pro 2, AliExpress"))
        assertFalse(link.shortened)
        assertTrue(link.url.startsWith("https://github.com/janhurn9400/FlyEQ/issues/new?title="))
        assertTrue(link.url.length <= IssueLink.MAX_LENGTH)
        val q = query(link)
        assertEquals("Unknown earbuds: Pro 2, AliExpress", q["title"])
        assertEquals(link.body, q["body"])
        val json = Json.parseToJsonElement(jsonBlock(link.body)).jsonObject
        assertEquals("noRace", json["access"]!!.jsonPrimitive.content)
    }

    @Test
    fun bigReportIsShortenedBelowTheLimit() {
        val chars = (0 until 12).map { GattCharacteristic(UnknownDevice.normalizedUUID("2A%02X".format(it)), listOf("read", "notify")) }
        val services = (0 until 8).map { GattService(UnknownDevice.normalizedUUID("FE%02X".format(it)), true, chars) }
        val devices = (0 until 12).map { UnknownDevice(name = "Device $it", source = "connected", connected = true, services = services) }
        val link = IssueLink.unknownEarbuds(report(devices))
        assertTrue(link.shortened)
        assertTrue(link.url.length <= IssueLink.MAX_LENGTH)
        assertTrue(link.body.contains("attach the saved file `FlyEQ-Diagnostics-no-RACE-"))
        assertEquals(link.body, query(link)["body"])
        val first = Json.parseToJsonElement(jsonBlock(link.body)).jsonObject["unknownDevices"]!!.jsonObject["devices"]!!.jsonArray[0].jsonObject
        assertEquals("Device 0", first["name"]!!.jsonPrimitive.content)
        assertTrue(first["services"]!!.jsonArray[0].jsonObject["characteristics"]!!.jsonArray.isEmpty())
    }

    /** All unread wishes in one issue: once each, on one line, nothing that breaks out of the code block. */
    @Test
    fun unreadWishesInOneIssue() {
        val link = IssueLink.unreadWishes(listOf("mach es\nflauschiger", "```@someone", "Mach es flauschiger", " "), "1.0 (1), Test")
        assertEquals("Describe your sound: 2 wishes not understood", link.title)
        assertEquals("**App:** FlyEQ 1.0 (1), Test\n\nWishes \"Describe your sound\" did not understand:\n\n```text\nmach es flauschiger\n\'\'\'@someone\n```\n", link.body)
        assertEquals(false, link.shortened)
        assertEquals(link.body, query(link)["body"])
        val many = IssueLink.unreadWishes((0 until 60).map { "$it " + "schön ".repeat(30) }, "1.0 (1), Test")
        assertTrue(many.shortened)
        assertTrue(many.url.length <= IssueLink.MAX_LENGTH)
        assertTrue(many.body.contains("\n0 schön") && many.body.contains("older did not fit"))
    }

    @Test
    fun encodesLikeRaceKit() {
        assertEquals("a%20b%26c%2F%C3%A4%3F%23%3D%0A%60", IssueLink.encode("a b&c/ä?#=\n`"))
    }

    /** The issue body carries the per-device summary and, with two pairs connected, the match-by-name warning (#13). */
    @Test
    fun bodyCarriesTheMultiDeviceSummary() {
        val answered = UnknownDevice(name = "AirPods Pro", source = "classic", connected = true, guess = "xiaobai",
            probe = mapOf("EQ?# EQ" to "45 51 31 2A 06 00 0C"))
        val silent = UnknownDevice(name = "CsPro2 Hybird", source = "classic", connected = true,
            probe = mapOf("EQ?# EQ" to "no answer"))
        val link = IssueLink.unknownEarbuds(report(listOf(answered, silent)))
        assertTrue(link.body.contains("**Devices read:**"))
        assertTrue(link.body.contains("- AirPods Pro — Bluetrum (XiaoBai), confirmed by read"))
        assertTrue(link.body.contains("- CsPro2 Hybird — no read answer"))
        assertTrue(link.body.contains("[!IMPORTANT]"))
        assertTrue(link.url.length <= IssueLink.MAX_LENGTH)
    }
}
