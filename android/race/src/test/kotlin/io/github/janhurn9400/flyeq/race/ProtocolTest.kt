package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.File

/** Shared test vectors (shared/fixtures/), the same files the Python CLI and RaceKit use. */
object Fixtures {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")
    fun json(name: String): JsonObject = Json.parseToJsonElement(File(dir, name).readText()).jsonObject
    val flycc by lazy { json("flycc-ios-2026-12-03.json") }
}

fun hex(s: String): ByteArray = hexBytes(s)!!
fun JsonObject.str(k: String) = getValue(k).jsonPrimitive.content

class FramingTest {
    private val frames = Fixtures.flycc.getValue("frames").jsonArray.map { it.jsonObject }

    @Test fun decodesAndReencodesEveryCapturedFrame() {
        for (f in frames) {
            val raw = hex(f.str("hex"))
            val p = RaceFrame.decode(raw)
            assertArrayEquals(f.str("time"), hex(f.str("payload")), p.payload)
            assertEquals("0x%04X".format(p.id), f.str("id"))
            assertEquals(p.type.shortName, f.str("type"))
            assertArrayEquals(raw, p.bytes)
        }
    }

    @Test fun reassemblesSplitAndPackedFrames() {
        val a = hex(frames[1].str("hex"))
        val b = hex(frames[3].str("hex"))
        val all = a + b
        val s = RaceStream()
        val items = s.feed(all.copyOfRange(0, 5)) + s.feed(all.copyOfRange(5, a.size + 3)) +
            s.feed(all.copyOfRange(a.size + 3, all.size))
        assertEquals(2, items.size)
        assertTrue(items.all { it is StreamItem.Packet })
    }

    @Test fun flushesIncompleteFrameOnNewHeader() {
        val s = RaceStream()
        val a = RaceFrame.encode(RaceType.RESPONSE, 0x2100, ByteArray(30))
        val items = s.feed(a.copyOfRange(0, 10)) + s.feed(RaceFrame.encode(RaceType.RESPONSE, 0x2100, bytesOf(0x0D, 0x04, 0x00)))
        assertEquals(2, items.size)
        assertTrue(items[0] is StreamItem.Incomplete && items[1] is StreamItem.Packet)
    }

    @Test fun rejectsGarbage() {
        assertNull(RaceFrame.decodeOrNull(bytesOf(1, 2, 3)))
        try {
            RaceFrame.decode(FlyccCommand.requestSettings() + bytesOf(0))
            fail()
        } catch (e: RaceFrameError.LengthMismatch) {
            assertEquals(RaceFrameError.LengthMismatch(3, 4), e)
        }
    }
}

class FlyccTest {
    private val f = Fixtures.flycc
    private val reads = f.getValue("readRequests").jsonArray.map { it.jsonObject }

    @Test fun readRequestsMatchFlycc() {
        assertArrayEquals(hex(reads[0].str("hex")), FlyccCommand.requestInfo())
        assertArrayEquals(hex(reads[1].str("hex")), FlyccCommand.requestSettings())
        assertArrayEquals(hex(reads[2].str("hex")), FlyccCommand.requestNVKey(0x1002))
    }

    @Test fun setCommandsMatchFlycc() {
        for (c in f.getValue("setSetting").jsonArray.map { it.jsonObject }) {
            val setting = c.getValue("setting").jsonPrimitive.int
            val value = c.getValue("value").jsonPrimitive.int
            assertArrayEquals(c.str("time"), hex(c.str("hex")), FlyccCommand.set(setting, value))
            if (setting == SettingID.NOISE_CONTROL) assertArrayEquals(hex(c.str("hex")), FlyccCommand.set(NoiseControl.of(value)!!))
            if (setting == SettingID.EQ_PRESET) assertArrayEquals(hex(c.str("hex")), FlyccCommand.set(EQPreset.of(value)!!))
        }
    }

    @Test fun decodesBatteryPush() {
        for (s in f.getValue("statusPush").jsonArray.map { it.jsonObject }) {
            val msg = FlyccMessage.of(RaceFrame.decode(hex(s.str("hex"))))
            val b = (msg as FlyccMessage.BatteryMsg).battery
            val e = s.getValue("expect").jsonObject
            assertEquals(e.getValue("leftPercent").jsonPrimitive.int, b.left.percent)
            assertEquals(e.getValue("rightPercent").jsonPrimitive.int, b.right.percent)
            assertEquals(e.getValue("leftCharging").jsonPrimitive.boolean, b.left.charging)
            assertEquals(Level(e.getValue("caseRaw").jsonPrimitive.int), b.case)
            assertEquals(e.getValue("lidOpen").jsonPrimitive.boolean, b.lidOpen)
        }
    }

    @Test fun decodesLiveSettings() {
        // live 2026-12-03 21:56: ANC, Traffic, Ultra Bass
        val live = "055b290000210a0100000201020201025400010101010164642001000100000000ffffff01ffff0100ffff00ff"
        val s = (FlyccMessage.of(RaceFrame.decode(hex(live))) as FlyccMessage.Settings).settings
        assertEquals(NoiseControl.ANC, s.noiseControl)
        assertEquals(ANCFilter.TRAFFIC, s.ancFilter)
        assertEquals(EQPreset.ULTRA_BASS, s.eqPreset)
        val pureVoice = s.with(10, 0x51)
        assertEquals(EQPreset.PURE_VOICE, pureVoice.eqPreset)
        assertEquals(listOf(DeviceSettings.Change(10, 0x54, 0x51)), s.diff(pureVoice))
        assertTrue(s.looksLikeFlycc)
    }

    @Test fun decodesAcksPushesAndInfo() {
        assertEquals(FlyccMessage.SetAck(9, true), FlyccMessage.of(RaceFrame.decode(hex("055b070000210f0901 0000"))))
        assertEquals(FlyccMessage.NoiseControlChanged(NoiseControl.OFF), FlyccMessage.of(RaceFrame.decode(hex("055b050000210d0801"))))
        assertEquals(FlyccMessage.StatusEvent(4), FlyccMessage.of(RaceFrame.decode(hex("055b050000210d0400"))))
        val info = FlyccMessage.of(RaceFrame.decode(hex("055b0f0000210991ad63632178 1b0064644b85"))) as FlyccMessage.Info
        val b = FlyccMessage.batteryFromInfo(info.data)!!
        assertTrue(b.left.percent == 100 && b.right.percent == 100 && b.case.percent == 75 && b.lidOpen)
    }

    @Test fun firmwareVersionFromNVKey() {
        val fr = f.getValue("frames").jsonArray.map { it.jsonObject }
            .first { it.str("dir") == "RX" && it.str("payload").startsWith("0d00563331") }
        val v = (FlyccMessage.of(RaceFrame.decode(hex(fr.str("hex")))) as FlyccMessage.NvkeyValue).value
        assertEquals("V310.1.705.59", String(v))
    }
}

class GuardTest {
    private val f = Fixtures.flycc

    @Test fun allowsReadRequests() {
        for (r in f.getValue("readRequests").jsonArray.map { it.jsonObject }) {
            assertTrue(r.str("command"), OutgoingGuard.check(hex(r.str("hex"))).allowed)
        }
    }

    @Test fun allowsOnlyApprovedWrites() {
        for (c in f.getValue("setSetting").jsonArray.map { it.jsonObject }) {
            val expected = OutgoingGuard.approvedSettings[c.getValue("setting").jsonPrimitive.int] != null
            assertEquals(c.str("time"), expected, OutgoingGuard.check(hex(c.str("hex"))).allowed)
        }
        NoiseControl.entries.forEach { assertTrue(OutgoingGuard.check(FlyccCommand.set(it)).allowed) }
        EQPreset.entries.forEach { assertTrue(OutgoingGuard.check(FlyccCommand.set(it)).allowed) }
        BudsOption.entries.forEach { assertTrue(it.name, OutgoingGuard.isApproved(it)) }
    }

    @Test fun blocksEverythingElse() {
        val bad = listOf(
            FlyccCommand.set(0x09, 5),
            FlyccCommand.set(0x0A, 5),
            FlyccCommand.set(0x01, 2), // wear detection: bad value
            FlyccCommand.set(0x30, 1), // unknown id
            // A name write with a control character in it: the name keys are open for valid names only (DeviceName).
            RaceFrame.encode(RaceType.COMMAND, 0x0A01, bytesOf(0x03, 0xF2, 0x41, 0x01)),
            RaceFrame.encode(RaceType.COMMAND, 0x2100, bytesOf(0x0F, 0x09, 0, 0, 2, 0)),
            RaceFrame.encode(RaceType.RESPONSE, 0x2100, bytesOf(0x0A)),
            bytesOf(1, 2, 3),
        )
        bad.forEach { assertFalse(it.hex(), OutgoingGuard.check(it).allowed) }
    }
}

class PEQLibraryTest {
    @Test fun coefficientsMatchTheLibraryBitForBit() {
        val cases = Fixtures.json("airoha-peq-vectors.json").getValue("cases").jsonArray.map { it.jsonObject }
        assertTrue(cases.size >= 30)
        for ((i, c) in cases.withIndex()) {
            val bands = c.getValue("bands").jsonArray.map { b ->
                val v = b.jsonArray.map { it.jsonPrimitive.double }
                Triple(v[0], v[1], v[2])
            }
            val (code, shorts) = AirohaPEQ.coefficients(
                c.getValue("fs").jsonPrimitive.double, bands, c.getValue("master").jsonPrimitive.double,
            )
            assertEquals("case $i", c.getValue("code").jsonPrimitive.int, code)
            val expected = c["shorts"]?.takeIf { it !is kotlinx.serialization.json.JsonNull }
                ?.jsonArray?.map { it.jsonPrimitive.int.toShort() }
            assertEquals("case $i", expected, shorts?.toList())
        }
    }

    /** The exact frame verified on the buds on 2026-12-03 (race_cli.py peq-realtime, docs/protocol.md). */
    @Test fun buildsTheFrameVerifiedOnTheBuds() {
        val frame = FlyccCommand.realtimePEQ(listOf(PEQBand(100.0, 9.0, 0.7)))
        assertEquals(
            "05 5A 43 00 03 0E 00 02 00 00 00 01 00 0D 00 01 00 90 6B 00 22 41 96 00 26 F3 67 00 11 C8 80 00 BE 75 7E 00 21 CF 04 00 E9 02 00 0D 00 01 00 90 6B 00 22 1B 96 00 BA 3D 68 00 0F B8 80 00 46 95 7E 00 09 CE 04 00 D5",
            frame.hex(),
        )
    }

    @Test fun rejectsValuesOutsideTheLimits() {
        val bad = listOf(
            emptyList(),
            listOf(PEQBand(100.0, 13.0, 1.0)),
            listOf(PEQBand(10.0, 3.0, 1.0)),
            listOf(PEQBand(100.0, 3.0, 20.0)),
            List(11) { PEQBand(100.0, 3.0, 1.0) },
        )
        for (bands in bad) {
            try { FlyccCommand.realtimePEQ(bands); fail("$bands") } catch (_: PEQError) {}
        }
        try { FlyccCommand.realtimePEQ(listOf(PEQBand(100.0, 3.0, 1.0)), 2.0); fail() } catch (_: PEQError) {}
    }

    @Test fun clampsIntoRange() {
        assertEquals(PEQBand(20.0, 12.0, 10.0), PEQBand(5.0, 20.0, 50.0).clamped)
    }

    @Test fun displayResponsePeaksAtTheBand() {
        val r = AirohaPEQ.responseDB(listOf(PEQBand(1000.0, 12.0, 4.0)), doubleArrayOf(100.0, 1000.0, 6000.0))
        assertEquals(12.0, r[1], 0.01)
        assertTrue(Math.abs(r[0]) < 0.1 && Math.abs(r[2]) < 0.1)
    }

    @Test fun guardAllowsWellFormedAndRefusesMalformedCurves() {
        assertTrue(OutgoingGuard.check(FlyccCommand.realtimePEQ(listOf(PEQBand(100.0, 9.0, 0.7)))).allowed)
        val ten = (1..10).map { PEQBand(it * 1000.0, 1.0, 1.0) }
        assertTrue(OutgoingGuard.check(FlyccCommand.realtimePEQ(ten)).allowed)
        val good = AirohaPEQ.realtimePayload(listOf(PEQBand(100.0, 9.0, 0.7)))
        val wrongRate = good.copyOf().also { it[5] = 7 }
        val wrongCount = good.copyOf().also { it[9] = 2 }
        for (p in listOf(wrongRate, wrongCount, good.copyOf(good.size - 1), good + bytesOf(0), bytesOf(1) + good.copyOfRange(1, good.size))) {
            assertFalse(OutgoingGuard.check(RaceFrame.encode(RaceType.COMMAND, RaceID.PEQ_REALTIME, p)).allowed)
        }
        assertFalse(OutgoingGuard.check(RaceFrame.encode(RaceType.COMMAND_NO_RESPONSE, RaceID.PEQ_REALTIME, good)).allowed)
    }
}

class PEQSlotTest {
    private val nvkeys: Map<Int, ByteArray> by lazy {
        Fixtures.json("custom-slots-ab1571.json").getValue("nvkeys").jsonObject.entries.associate { (k, v) ->
            val b = hex(v.jsonPrimitive.content)
            k.removePrefix("0x").toInt(16) to b.copyOfRange(2, b.size) // strip the length prefix
        }
    }

    private fun frame(id: Int, payload: ByteArray) = RaceFrame.encode(RaceType.COMMAND, id, payload)

    @Test fun flyccSlotsRoundTrip() {
        for (slot in 0..1) {
            val k = PEQSlots.keys(slot)
            val ui = nvkeys.getValue(k.ui)
            val bands = PEQSlots.decodeUI(ui)!!
            assertArrayEquals(ui, PEQSlots.uiData(bands))
            assertArrayEquals(nvkeys.getValue(k.extra), PEQSlots.extraData(slot, bands.size))
            assertArrayEquals(nvkeys.getValue(k.coef), PEQSlots.coefficientData(bands))
        }
    }

    @Test fun emptySlotsDecodeAsEmpty() {
        assertNull(PEQSlots.decodeUI(nvkeys.getValue(0xEF02)))
    }

    @Test fun groupList() {
        val list = nvkeys.getValue(PEQSlots.GROUP_LIST)
        assertEquals(7, PEQSlots.parseGroupList(list)!!.size)
        assertEquals(6, PEQSlots.selectionIndex(list, 0))
        assertEquals(7, PEQSlots.selectionIndex(list, 1))
        assertNull(PEQSlots.selectionIndex(list, 2))
        assertArrayEquals(list, PEQSlots.groupList(list, 1))
        val added = PEQSlots.groupList(list, 2)!!
        assertEquals(8, PEQSlots.selectionIndex(added, 2))
        assertEquals(list.size + 6, added.size)
        assertNull(PEQSlots.parseGroupList(list.copyOf(list.size - 1)))
    }

    @Test fun guardAllowsSlotFrames() {
        val bands = PEQSlots.flatBands.mapIndexed { i, b -> PEQBand(b.frequency, if (i == 5) 4.0 else 0.0, 2.0) }
        val k = PEQSlots.keys(3)
        val list = PEQSlots.groupList(nvkeys.getValue(PEQSlots.GROUP_LIST), 3)!!
        val writes = listOf(
            frame(RaceID.NVKEY_WRITE, le16(k.ui) + PEQSlots.uiData(bands)),
            frame(RaceID.NVKEY_WRITE, le16(k.extra) + PEQSlots.extraData(3, 10)),
            frame(RaceID.NVKEY_WRITE, le16(k.coef) + PEQSlots.coefficientData(bands)),
            frame(RaceID.NVKEY_WRITE, le16(PEQSlots.GROUP_LIST) + list),
        )
        for (w in writes) {
            assertTrue(OutgoingGuard.check(w).allowed)
            assertTrue(OutgoingGuard.check(frame(RaceID.RELAY, bytesOf(5, 6) + w)).allowed)
        }
        assertTrue(OutgoingGuard.check(frame(RaceID.NVKEY_PREPARE, bytesOf(0xB9, 0))).allowed)
        assertTrue(OutgoingGuard.check(frame(RaceID.PEQ_GROUP_APPLY, bytesOf(0, 0x2F, 0xE4))).allowed)
        assertTrue(OutgoingGuard.check(frame(RaceID.EQ_SELECT, bytesOf(0, 0, 9))).allowed)
        assertTrue(OutgoingGuard.check(frame(RaceID.EQ_CURRENT, bytesOf(0, 0))).allowed)
        assertTrue(OutgoingGuard.check(frame(RaceID.RELAY, bytesOf(5, 6) + FlyccCommand.requestNVKey(0xEF00))).allowed)
    }

    @Test fun guardRefusesEverythingElse() {
        // The rename feature's one opening here: a valid name written to the main name key.
        val rename = frame(RaceID.NVKEY_WRITE, le16(DeviceName.MAIN_KEY) + bytesOf(0x41, 0x42))
        assertTrue(OutgoingGuard.check(rename).allowed)
        val bad = listOf(
            frame(RaceID.NVKEY_WRITE, le16(0xE430) + nvkeys.getValue(0xE430)), // "slot 5"
            frame(RaceID.NVKEY_WRITE, le16(0xE410) + nvkeys.getValue(0xE42C)), // factory preset
            frame(RaceID.NVKEY_WRITE, le16(DeviceName.MAIN_KEY) + bytesOf(0x41, 0x01)), // name with a control character
            frame(RaceID.NVKEY_WRITE, le16(DeviceName.MAIN_KEY) + ByteArray(31) { 'a'.code.toByte() }), // name too long
            frame(RaceID.NVKEY_WRITE, le16(0xFB05) + bytesOf(0x41, 0x42)), // a valid name is no licence for another key
            frame(RaceID.NVKEY_WRITE, le16(0xEF00) + bytesOf(1, 0, 0, 0)), // truncated UI data
            frame(RaceID.NVKEY_WRITE, le16(0xEF10) + PEQSlots.extraData(1, 10)),
            frame(RaceID.PEQ_GROUP_APPLY, bytesOf(0, 0x30, 0xE4)),
            frame(RaceID.EQ_SELECT, bytesOf(0, 0, 10)),
            frame(RaceID.NVKEY_PREPARE, bytesOf(0, 0)),
            frame(RaceID.RELAY, bytesOf(5, 6) + frame(RaceID.EQ_SELECT, bytesOf(0, 0, 6))),
            frame(RaceID.RELAY, bytesOf(5, 6) + frame(RaceID.RELAY, bytesOf(5, 6) + frame(RaceID.EQ_CURRENT, bytesOf(0, 0)))),
            frame(RaceID.RELAY, bytesOf(5, 6) + frame(RaceID.VENDOR, bytesOf(0x0F, 0x09, 0, 0, 1))),
        )
        bad.forEach { assertFalse(it.hex(), OutgoingGuard.check(it).allowed) }
        val list = nvkeys.getValue(PEQSlots.GROUP_LIST).copyOf()
        list[list.size - 2] = 0x00; list[list.size - 1] = 0xF0.toByte()
        assertFalse(OutgoingGuard.check(frame(RaceID.NVKEY_WRITE, le16(PEQSlots.GROUP_LIST) + list)).allowed)
        assertNotNull(PEQSlots.check(RaceID.EQ_SELECT, bytesOf(0, 0, 6), relayed = true))
    }
}

/** shared/fixtures/status-pushes.json: status pushes of several chips, as received. */
class StatusPushTest {
    @Test fun decodesEveryPush() {
        val pushes = Fixtures.json("status-pushes.json").getValue("pushes").jsonArray.map { it.jsonObject }
        for (p in pushes) {
            val source = p.str("source")
            val msg = FlyccMessage.of(RaceFrame.decode(hex(p.str("hex"))))
            val e = p.getValue("expect").jsonObject
            when {
                "noise" in e -> assertEquals(source, FlyccMessage.NoiseControlChanged(NoiseControl.of(e.getValue("noise").jsonPrimitive.int)!!), msg)
                "status" in e -> assertEquals(source, FlyccMessage.StatusEvent(e.getValue("status").jsonPrimitive.int), msg)
                else -> {
                    val b = (msg as? FlyccMessage.BatteryMsg)?.battery ?: return fail("no battery: $source")
                    val want = e.getValue("battery").jsonArray.map { it.jsonPrimitive.int }
                    assertEquals(source, want.take(3), listOf(b.right.percent, b.left.percent, b.case.percent))
                }
            }
        }
    }
}

/** The Max V3 TB (AB1562E) settings answer from a tester's report: shorter, 3 EQ groups. */
class ShortLayoutTest {
    @Test fun maxCountsAsFlyccWithoutCustomEQ() {
        val max = DeviceSettings(hex("0A01000002010202010130000101010101" + "4B4B000100010100020005FFFF01"))
        assertTrue(max.looksLikeFlycc)
        assertFalse(max.hasFullFlyccLayout)
        assertEquals(3, max.eqPresetCount)
        assertEquals(EQPreset.SL_EQ, max.eqPreset)
        assertNull(max.value(BudsOption.CONVERSATION_AWARENESS))
    }
}

/** The function test result in the report: same keys as RaceKit's `FunctionTestReport`. */
class FunctionTestReportTest {
    @Test fun reportCarriesTheTest() {
        val test = FunctionTestReport(
            steps = listOf(FunctionTestReport.Step("noise.2", "Noise Control: ANC", "ok", "yes"),
                FunctionTestReport.Step("caseLid", "Open and close the case", "skipped")),
            restored = true,
        )
        val json = Diagnostics(java.time.Instant.EPOCH, "AB1562E", null, "experimental", functionTest = test).json()
        val ft = json.getValue("functionTest").jsonObject
        assertEquals(listOf("restored", "steps"), ft.keys.toList())
        val first = ft.getValue("steps").jsonArray[0].jsonObject
        assertEquals(listOf("answer", "id", "result", "title"), first.keys.toList())
        assertEquals("ok", first.str("result"))
        assertFalse("answer" in ft.getValue("steps").jsonArray[1].jsonObject)
    }
}
