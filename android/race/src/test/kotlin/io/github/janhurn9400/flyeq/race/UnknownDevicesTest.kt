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
            ).copy(probe = mapOf("C0 05 Firmware" to "keine Antwort", "C0 03 Modell" to "C0 03 05 33 37 37 48 33"))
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
        assertTrue(report.fileName.startsWith("FlyEQ-Diagnose-AB1571AM-"))
        assertTrue(sample.fileName.startsWith("FlyEQ-Diagnose-ohne-RACE-"))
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
}
