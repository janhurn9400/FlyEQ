package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.time.Instant

/** The report for earbuds without RACE: same JSON as RaceKit (shared/fixtures/diagnose-unknown-devices.json). */
class UnknownDevicesTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")

    /** The report the fixture describes. */
    private val sample: Diagnostics
        get() {
            val android = UnknownDevice.fromAndroid(
                name = "Pro 2 Clone", connected = true, deviceClass = 0x240404, type = 3,
                uuids = listOf("0000110B-0000-1000-8000-00805F9B34FB", "0000111e-0000-1000-8000-00805f9b34fb",
                    "1101", "74EC2172-0BAD-4D01-8F77-997B2BE0722A"),
            ).copy(probe = mapOf("C0 05 Firmware" to "no answer", "C0 03 Model" to "C0 03 05 33 37 37 48 33"))
            val apple = UnknownDevice(
                name = "Pro 2 Clone", source = "connected", connected = true, race = false,
                services = listOf(
                    GattService(UnknownDevice.normalizedUUID("180A"), true,
                        listOf(GattCharacteristic(UnknownDevice.normalizedUUID("2A29"), listOf("read")))),
                    GattService(UnknownDevice.normalizedUUID("AE00"), true,
                        listOf(GattCharacteristic(UnknownDevice.normalizedUUID("AE01"), listOf("writeWithoutResponse", "notify")))),
                ),
                deviceInfo = mapOf("pnpId" to "01 5D 00 01 00 01 00", "manufacturer" to "Huilian"),
            )
            val report = UnknownDevicesReport(listOf("bonded", "connected"), listOf(android, apple), "Pro 2, AliExpress")
            return Diagnostics.forUnknownDevices(report, Instant.parse("2026-12-05T10:00:00Z"), "Test")
        }

    @Test
    fun encodesLikeTheSharedFixture() {
        val fixture = Json.parseToJsonElement(File(dir, "diagnose-unknown-devices.json").readText()).jsonObject
        val expected = JsonObject(fixture - "_comment")
        assertEquals(expected, sample.json())
        // Same key order as RaceKit's sorted encoder.
        assertEquals(expected.keys.toList(), sample.json().keys.toList())
    }

    @Test
    fun raceReportsStayUnchanged() {
        val report = Diagnostics(Instant.EPOCH, "AB1571AM", "1.0", "verified")
        assertFalse("unknownDevices" in report.json())
        assertTrue(report.fileName.startsWith("FlyEQ-Diagnostics-AB1571AM-"))
        assertTrue(sample.fileName.startsWith("FlyEQ-Diagnostics-no-RACE-"))
    }

    @Test
    fun marksRaceAndFiltersAudioDevices() {
        val airoha = UnknownDevice.fromAndroid("Buds", false, 0x240404, 1, listOf("00000000-0000-0000-0099-AABBCCDDEEFF"))
        assertTrue(airoha.race)
        assertEquals("classic", airoha.type)
        assertEquals(null, UnknownDevice.fromAndroid("X", false, null, 0, null).uuids)
        // Headphones yes, a keyboard (peripheral 0x0540) only while connected, unknown class yes.
        assertTrue(UnknownDevice.isAudioCandidate(0x240418, connected = false))
        assertFalse(UnknownDevice.isAudioCandidate(0x002540, connected = false))
        assertTrue(UnknownDevice.isAudioCandidate(0x002540, connected = true))
        assertTrue(UnknownDevice.isAudioCandidate(null, connected = false))
    }

    @Test
    fun normalizesUUIDs() {
        assertEquals("0000180a-0000-1000-8000-00805f9b34fb", UnknownDevice.normalizedUUID("180A"))
        assertEquals("0000fe2c-0000-1000-8000-00805f9b34fb", UnknownDevice.normalizedUUID("0000FE2C"))
    }

    /** Reports about headphones FlyEQ can't support open no issue (issues #3, #4, #7, #8). Mirror of ReportGateTests. */
    @Test fun gate() {
        val soundpeats = UnknownDevice.fromAndroid("SOUNDPEATS H3", true, 0x000404, 3,
            listOf("00001101-0000-1000-8000-00805f9b34fb", "0000EB04-D102-11E1-9B23-00025B00A5A5"))
        val tracer = UnknownDevice.fromAndroid("TRACER XtremeBeat Lite", true, 0x000404, 1,
            listOf("0000110b-0000-1000-8000-00805f9b34fb", "0000110e-0000-1000-8000-00805f9b34fb"))
        val raceBuds = UnknownDevice.fromAndroid("Between 3ANC", false, 0x000404, 3,
            listOf("00000000-0000-0000-0099-aabbccddeeff"))
        assertEquals("qualcomm", soundpeats.guess)
        assertEquals(null, tracer.guess)
        val r = UnknownDevicesReport
        assertEquals(UnknownDevicesReport.Gate.OtherChip("qualcomm"),
            r.gate(listOf(soundpeats, raceBuds), UnknownDevicesReport.CloneAnswer.YES, emptySet()))
        assertEquals(UnknownDevicesReport.Gate.Open, r.gate(listOf(soundpeats, tracer), null, emptySet()))
        assertEquals(UnknownDevicesReport.Gate.NotAClone, r.gate(listOf(tracer), UnknownDevicesReport.CloneAnswer.NO, emptySet()))
        assertEquals(UnknownDevicesReport.Gate.Open, r.gate(listOf(tracer), UnknownDevicesReport.CloneAnswer.UNSURE, emptySet()))
        assertEquals(listOf("tracer xtremebeat lite"), r.reportKeys(listOf(tracer, raceBuds)))
        assertEquals(UnknownDevicesReport.Gate.AlreadyReported,
            r.gate(listOf(tracer), UnknownDevicesReport.CloneAnswer.YES, setOf("tracer xtremebeat lite")))
        val unnamed = UnknownDevice(name = null, source = "connected", connected = true)
        assertEquals(UnknownDevicesReport.Gate.Open, r.gate(listOf(unnamed), UnknownDevicesReport.CloneAnswer.YES, emptySet()))
    }

    /** Issue #13 shape: two pairs connected, only "AirPods Pro" answered the Bluetrum reads. */
    private fun multiDeviceReport(): UnknownDevicesReport {
        val answered = UnknownDevice(name = "AirPods Pro", source = "classic", connected = true, guess = "xiaobai",
            probe = mapOf("EQ?# EQ" to "45 51 31 2A 06 00 0C", "ANC? Noise control" to "41 4E 43 2A",
                "C0 03 Model" to "no answer"))
        val silent = UnknownDevice(name = "CsPro2 Hybird", source = "classic", connected = true,
            probe = mapOf("EQ?# EQ" to "no answer", "C0 59 ANC mode" to "no answer"))
        return UnknownDevicesReport(listOf("connected", "classic"), listOf(answered, silent))
    }

    @Test
    fun focusSummaryTiesAnswerToTheRightDevice() {
        val s = multiDeviceReport().focusSummaries()
        val airpods = s.first { it.name == "AirPods Pro" }
        val cspro2 = s.first { it.name == "CsPro2 Hybird" }
        assertTrue(airpods.confirmedByRead)
        assertEquals("xiaobai", airpods.chip)
        assertFalse(cspro2.answered)
        assertFalse(cspro2.confirmedByRead)
        assertTrue(multiDeviceReport().focusSpansMultipleDevices)
    }

    @Test
    fun singleDeviceDoesNotWarn() {
        val one = UnknownDevice(name = "CsPro2 Hyb", source = "classic", connected = true, guess = "bes")
        val report = UnknownDevicesReport(listOf("connected"), listOf(one))
        assertFalse(report.focusSpansMultipleDevices)
        assertTrue(report.focusSummaries().first().guessedFromScanOnly)
    }

    @Test
    fun isHexReplyDistinguishesAnswers() {
        assertTrue(UnknownDevicesReport.isHexReply("45 51 31 2A"))
        assertFalse(UnknownDevicesReport.isHexReply("no answer"))
        assertFalse(UnknownDevicesReport.isHexReply("could not connect: timeout"))
        assertFalse(UnknownDevicesReport.isHexReply(""))
    }

    @Test
    fun deviceSummaryMarkdownWarnsOnMultiplePairs() {
        val md = multiDeviceReport().deviceSummaryMarkdown()
        assertTrue(md.contains("**Devices read:**"))
        assertTrue(md.contains("- AirPods Pro — Bluetrum (XiaoBai), confirmed by read"))
        assertTrue(md.contains("- CsPro2 Hybird — no read answer"))
        assertTrue(md.contains("[!IMPORTANT]"))
        val one = UnknownDevice(name = "Pro 3 SE", source = "classic", connected = true, guess = "xiaobai",
            probe = mapOf("EQ?# EQ" to "45 51 31 2A 06 00 0C"))
        val single = UnknownDevicesReport(listOf("connected"), listOf(one)).deviceSummaryMarkdown()
        assertTrue(single.contains("- Pro 3 SE — Bluetrum (XiaoBai), confirmed by read"))
        assertFalse(single.contains("[!IMPORTANT]"))
    }
}
