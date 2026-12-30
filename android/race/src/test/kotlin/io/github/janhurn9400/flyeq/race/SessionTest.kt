package io.github.janhurn9400.flyeq.race

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class SessionTest {
    private fun TestScope.make(configure: DemoBuds.() -> Unit = {}): Pair<BudsSession, DemoBuds> {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val scope = CoroutineScope(dispatcher + SupervisorJob())
        val buds = DemoBuds(scope, replyDelayMillis = 20).apply { splitReplies = true }.apply(configure)
        val s = BudsSession(buds, scope, keepAliveMillis = 0, requestTimeoutMillis = 300, compute = dispatcher)
        runCurrent()
        return s to buds
    }

    private fun DemoBuds.sent(hex: String) = written.any { it.contentEquals(hex(hex)) }

    @Test fun refreshReadsChipBatteryAndSettings() = runTest {
        val (s, buds) = make()
        s.refresh()
        val st = s.state.value
        assertEquals(100, st.battery!!.right.percent)
        assertEquals(95, st.battery!!.left.percent)
        assertTrue(st.battery!!.left.charging)
        assertEquals(NoiseControl.ANC, st.noiseControl)
        assertEquals(EQPreset.ULTRA_BASS, st.eqPreset)
        assertEquals("AB1571AM", st.chip!!.shortName)
        assertEquals(WriteAccess.VERIFIED, st.writeAccess)
        assertTrue(buds.written.any { it.contentEquals(FlyccCommand.requestInfo()) })
    }

    @Test fun setNoiseControlSendsFlyccBytesAndVerifies() = runTest {
        val (s, buds) = make()
        s.setNoiseControl(NoiseControl.TRANSPARENCY)
        assertTrue(buds.sent("055a070000210f09000003"))
        assertEquals(NoiseControl.TRANSPARENCY, s.state.value.noiseControl)
    }

    @Test fun setEQPresetVerifiesIndex10() = runTest {
        val (s, buds) = make()
        s.setEQPreset(EQPreset.PURE_VOICE)
        assertTrue(buds.sent("055a070000210f0a000001"))
        assertEquals(EQPreset.PURE_VOICE, s.state.value.eqPreset)
        assertEquals(0x51, s.state.value.settings!!.byte(10))
    }

    @Test fun reportsWhenSettingIsNotApplied() = runTest {
        val (s, _) = make { ignoreSets = true }
        try {
            s.setNoiseControl(NoiseControl.OFF)
            fail()
        } catch (_: BudsError.VerificationFailed) {}
    }

    @Test fun timesOutWhenBudsAreSilent() = runTest {
        val (s, _) = make { silent = true }
        try {
            s.readSettings()
            fail()
        } catch (_: BudsError.Timeout) {}
    }

    @Test fun silentBudsAreReportedAndRecover() = runTest {
        val (s, buds) = make { silent = true }
        var connected = 0
        s.onConnected = { connected++ }
        advanceTimeBy(10_000)
        runCurrent()
        assertTrue(s.state.value.isSilent)
        assertEquals(0, connected)
        // The other device lets go: the next answer ends the silence and everything is read.
        buds.silent = false
        buds.push(hex("0d005e5fe385"))
        advanceTimeBy(2_000)
        runCurrent()
        assertFalse(s.state.value.isSilent)
        assertTrue(s.state.value.settings != null)
        assertEquals(1, connected)
    }

    @Test fun answeringBudsAreNotSilent() = runTest {
        val (s, _) = make()
        advanceTimeBy(2_000)
        runCurrent()
        assertTrue(s.state.value.settings != null)
        assertFalse(s.state.value.isSilent)
    }

    @Test fun unverifiedChipStaysReadOnlyUnlessFlyccLayout() = runTest {
        val (s, buds) = make { chipName = "AB1565_X"; settings = hex("0a0100") }
        runCatching { s.refresh() }
        assertEquals(WriteAccess.READ_ONLY, s.state.value.writeAccess)
        try {
            s.setNoiseControl(NoiseControl.OFF)
            fail()
        } catch (_: BudsError.UnverifiedChip) {}
        assertFalse(buds.written.any { RaceFrame.decode(it).payload.let { p -> p.size == 5 && p.u8(0) == VendorSub.SET } })
    }

    @Test fun customEQIsSentAndAPresetReplacesIt() = runTest {
        val (s, buds) = make()
        s.refresh()
        s.setCustomEQ(listOf(PEQBand(100.0, 9.0, 0.7)))
        assertArrayEquals(FlyccCommand.realtimePEQ(listOf(PEQBand(100.0, 9.0, 0.7))), buds.written.last())
        assertEquals(1, s.state.value.customEQ!!.size)
        // same preset as before: switches via a neighbour so the firmware reloads the curve
        s.setEQPreset(EQPreset.ULTRA_BASS)
        assertTrue(buds.sent("055a070000210f0a000000"))
        assertTrue(buds.sent("055a070000210f0a000004"))
        assertEquals(null, s.state.value.customEQ)
    }

    @Test fun pushFromTheBudRereadsSettings() = runTest {
        val (s, buds) = make()
        s.refresh()
        buds.settings[DeviceSettings.NOISE_CONTROL_INDEX] = 1
        buds.push(bytesOf(0x0D, 0x08, 0x01))
        testScheduler.advanceUntilIdle()
        assertEquals(NoiseControl.OFF, s.state.value.noiseControl)
    }

    /** A link that breaks while the chip is being read says nothing about the chip: the next connection reads it anew. */
    @Test fun brokenLinkDuringChipReadDoesNotLockTheNextConnection() = runTest {
        for (cut in listOf(10L, 30L, 50L)) { // before the name, between name and firmware, during the firmware
            val (s, buds) = make()
            advanceTimeBy(cut)
            buds.disconnect()
            runCurrent()
            advanceTimeBy(200)
            assertEquals(null, s.state.value.chip)
            assertFalse(s.state.value.chipUnknown)
            buds.chipName = "AB1562E_Headset"
            buds.reconnect()
            advanceTimeBy(3_000)
            assertEquals("AB1562E_Headset", s.state.value.chip?.name)
            assertFalse(s.state.value.chipUnknown)
        }
    }

    /** Dropped and back within the first read: the app hears "connected" once. */
    @Test fun quickReconnectReportsConnectedOnce() = runTest {
        val (s, buds) = make()
        var connected = 0
        s.onConnected = { connected++ }
        advanceTimeBy(10)
        buds.disconnect()
        buds.reconnect()
        advanceTimeBy(5_000)
        assertEquals(1, connected)
        assertTrue(s.state.value.chip != null)
    }

    /** Other earbuds must not be judged (or shown) by the settings of the ones before. */
    @Test fun otherEarbudsDoNotInheritSettings() = runTest {
        val (s, buds) = make()
        advanceTimeBy(2_000)
        assertTrue(s.state.value.settingsCurrent && s.state.value.batteryCurrent)
        buds.disconnect()
        runCurrent()
        assertTrue(s.state.value.settings != null) // the same pair usually comes right back
        assertFalse(s.state.value.settingsCurrent)
        buds.chipName = "AB1562E_Headset"
        buds.settings = bytesOf(0x0A)
        buds.info = bytesOf(0x09)
        buds.reconnect()
        advanceTimeBy(5_000)
        assertEquals("AB1562E_Headset", s.state.value.chip?.name)
        assertEquals(null, s.state.value.battery)
        assertEquals(WriteAccess.READ_ONLY, s.state.value.writeAccess)
        try {
            s.setNoiseControl(NoiseControl.ANC)
            fail()
        } catch (_: BudsError) {}
    }

    @Test fun disconnectFailsPendingRequestsAndForgetsChip() = runTest {
        val (s, buds) = make()
        s.refresh()
        buds.disconnect()
        runCurrent()
        assertFalse(s.state.value.isReady)
        assertEquals(null, s.state.value.chip)
        try {
            s.readSettings()
            fail()
        } catch (_: BudsError.NotConnected) {}
    }

    @Test fun saveSelectAndResetSlotOnBothBuds() = runTest {
        val (s, buds) = make()
        s.refresh()
        val slots = s.readSlots()
        assertTrue(slots.all { it.content == CustomSlotContent.Empty })

        val bands = listOf(PEQBand(100.0, 6.0, 1.0), PEQBand(3000.0, -2.5, 2.0))
        s.saveSlot(1, bands, masterGain = -3.0)
        val saved = s.state.value.customSlots!!.first { it.index == 1 }
        assertEquals(CustomSlotContent.Bands(bands), saved.content)
        assertEquals(6, saved.selection)
        assertEquals(6, s.state.value.eqSelection)
        assertEquals(null, s.state.value.eqPreset)
        // Partner first (relay), every NVKEY read back from both buds.
        assertTrue(buds.written.any { RaceFrame.decodeOrNull(it)?.id == RaceID.RELAY })
        assertEquals(0x65, s.state.value.settings!!.byte(10)) // 6 groups, group 6 selected

        s.setEQPreset(EQPreset.HIFI)
        assertEquals(0x63, s.state.value.settings!!.byte(10))
        s.selectSlot(1)
        assertEquals(6, s.state.value.eqSelection)

        s.setEQPreset(EQPreset.HIFI)
        s.resetSlot(1)
        assertEquals(CustomSlotContent.Flat, s.state.value.customSlots!!.first { it.index == 1 }.content)
        assertEquals(EQPreset.HIFI, s.state.value.eqPreset) // reset keeps the selection
    }

    @Test fun saveSlotWithOneBud() = runTest {
        val (s, buds) = make { single = true }
        s.refresh()
        s.readSlots()
        s.saveSlot(0, PEQSlots.flatBands.map { it.copy(gain = 2.0) })
        assertFalse(buds.written.any { RaceFrame.decodeOrNull(it)?.id == RaceID.RELAY })
        assertEquals(6, s.state.value.eqSelection)
    }

    /** The name the user gave the earbuds stays out of the log and the diagnostics report. Mirror of RaceKit. */
    /** Earbuds not recognised yet (or another profile shown): nothing is written, reads go on. */
    @Test fun noWritesWhileTheAppHoldsThemBack() = runTest {
        val (s, buds) = make()
        s.refresh()
        s.writesAllowed = { false }
        buds.written.clear()
        try {
            s.setNoiseControl(NoiseControl.TRANSPARENCY)
            fail("written")
        } catch (e: BudsError.Blocked) {
            assertTrue(e.reason.contains("not recognised"))
        }
        try { s.setEQPreset(EQPreset.PURE_VOICE); fail("written") } catch (_: BudsError.Blocked) {}
        assertTrue(buds.written.isEmpty())
        s.readSettings()
        assertFalse(buds.written.isEmpty())
    }

    @Test fun userDeviceNameIsHiddenInReportAndLog() = runTest {
        val name = "Anna's Buds".toByteArray()
        val (s, _) = make { nvkeys = mapOf(0xF203 to name) }
        s.refresh()
        val d = s.collectDiagnostics(platform = "Test")
        assertEquals("set, ${name.size} bytes (content hidden)", d.nvkeys["0xF203 Device name (user)"])
        val hexName = name.hex()
        assertTrue(s.log.value.none { it.bytes.hex().contains(hexName) })
        assertTrue(s.log.value.any { it.text.contains("content hidden (${name.size} bytes)") })
    }

    @Test fun diagnosticsOnlyReadAndRecordAnswers() = runTest {
        val (s, buds) = make()
        s.refresh()
        buds.written.clear()
        val d = s.collectDiagnostics(platform = "Test")
        assertEquals("AB1571AM", d.chip!!.substringBefore('_'))
        assertEquals("verified", d.access)
        assertTrue(d.settings != null)
        assertEquals(Diagnostics.nvKeys.size, d.nvkeys.size)
        assertEquals(Diagnostics.mmiModules.size, d.mmiConfig.size)
        // Nothing but reads went out, and every frame passed the guard.
        assertTrue(buds.written.isNotEmpty())
        for (f in buds.written) {
            val id = RaceFrame.decodeOrNull(f)!!.id
            assertTrue("%04X".format(id), id in setOf(RaceID.VENDOR, RaceID.NVKEY_READ, RaceID.MMI_CONFIG_GET, RaceID.BUILD_INFO, RaceID.AUDIO_LINK))
            assertTrue(OutgoingGuard.check(f).allowed)
        }
        val json = String(d.jsonData())
        assertTrue(json.contains("\"format\": \"flyeq-diagnose-1\""))
        assertTrue(d.fileName.startsWith("FlyEQ-Diagnostics-AB1571AM-"))
    }
}

/** Max V3 TB (AB1562E): factory tunings from the old-layout keys, live EQ once the model unlocks it (shared fixture). */
@OptIn(ExperimentalCoroutinesApi::class)
class OldLayoutSessionTest {
    private val fixture = kotlinx.serialization.json.Json.parseToJsonElement(
        java.io.File(System.getProperty("fixtures") ?: "../../shared/fixtures", "stock-presets-ab1562e.json").readText(),
    ).let { it as kotlinx.serialization.json.JsonObject }

    private fun str(o: kotlinx.serialization.json.JsonElement?) = (o as kotlinx.serialization.json.JsonPrimitive).content

    /** The function test's save trial on the Max V3 TB: slot 1 written, appended as group 5, selected, then undone. */
    @Test fun oldLayoutSaveTrial() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val scope = CoroutineScope(dispatcher + SupervisorJob())
        val keys = (fixture["nvkeys"] as kotlinx.serialization.json.JsonObject).mapKeys { it.key.removePrefix("0x").toInt(16) }
            .mapValues { hexBytes(str(it.value))!! }
        val buds = DemoBuds(scope, replyDelayMillis = 20, chipName = "AB1562E", nvkeys = keys).apply {
            settings = hexBytes(str(fixture["settings"]))!!
        }
        val s = BudsSession(buds, scope, keepAliveMillis = 0, requestTimeoutMillis = 300, compute = dispatcher)
        runCurrent()
        s.refresh()
        val list = keys.getValue(0xF234)
        assertTrue(runCatching { s.prepareOldLayoutTrial() }.exceptionOrNull() is BudsError.Rejected) // no model picked
        s.setLiveEQUnlocked(true)
        val bands = listOf(PEQBand(80.0, 9.0, 0.8))
        val trial = s.prepareOldLayoutTrial()
        assertEquals(5, trial.group)
        assertTrue(trial.coef.contentEquals(bytesOf(0)) && trial.groupList.contentEquals(list))
        s.oldLayoutTrialSave(trial, bands, -6.0)
        assertTrue(s.readNVKey(0xF27C).contentEquals(OldLayoutSlots.coefficientData(bands, -6.0)))
        assertEquals(0xF27C, PEQSlots.parseGroupList(s.readNVKey(0xF234))!!.last().first().key)
        assertFalse(buds.written.any { RaceFrame.decodeOrNull(it)?.id == RaceID.RELAY })
        assertTrue(runCatching { s.prepareOldLayoutTrial() }.isFailure) // slot 1 is in the list now
        s.undoOldLayoutTrial(trial)
        assertTrue(s.readNVKey(0xF234).contentEquals(list))
        assertTrue(s.readNVKey(0xF27C).contentEquals(bytesOf(0)))
    }

    /** The Max V3 TB as measured: two cups with their own stores, prepare status 2, EQ byte 0x44 with a slot playing. */
    private suspend fun TestScope.max(configure: DemoBuds.() -> Unit = {}): Pair<BudsSession, DemoBuds> {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val scope = CoroutineScope(dispatcher + SupervisorJob())
        val keys = (fixture["nvkeys"] as kotlinx.serialization.json.JsonObject).mapKeys { it.key.removePrefix("0x").toInt(16) }
            .mapValues { hexBytes(str(it.value))!! }
        val buds = DemoBuds(scope, replyDelayMillis = 20, chipName = "AB1562E", nvkeys = keys).apply {
            settings = hexBytes(str(fixture["settings"]))!!
            targets = hexBytes("000005070305")
        }.apply(configure)
        val s = BudsSession(buds, scope, keepAliveMillis = 0, requestTimeoutMillis = 300, compute = dispatcher)
        s.setLiveEQUnlocked(true)
        runCurrent()
        s.refresh()
        return s to buds
    }

    private suspend fun BudsSession.group() = readEQGroup()

    /** The real old-layout "Save to earbuds" on both cups. Everything must stay writable while a slot plays. */
    @Test fun oldLayoutSaveReadSelectReset() = runTest {
        val (s, buds) = max()
        val list0 = s.readNVKey(0xF234)
        val groups0 = PEQSlots.parseGroupList(list0)!!.size
        assertEquals(3, s.state.value.eqPresetCount)
        val bands = listOf(PEQBand(80.0, 9.0, 0.8))
        val coef = OldLayoutSlots.coefficientData(bands, -6.0)

        s.saveOldLayoutSlot(2, bands, -6.0)
        assertArrayEquals(coef, buds.value(0xF27E, 0))
        assertArrayEquals(coef, buds.value(0xF27E, 1))
        assertArrayEquals(buds.value(0xF234, 0), buds.value(0xF234, 1))
        assertEquals(groups0 + 1, s.group())
        assertEquals(0x44, s.state.value.settings!!.byte(10))
        // The slot must not lock the app, nor show up as a fourth factory preset.
        s.state.value.let {
            assertTrue(it.writeAccess == WriteAccess.EXPERIMENTAL && it.allowsCustomEQ)
            assertTrue(it.eqSelection == groups0 + 1 && it.eqPreset == null && it.eqPresetCount == 3)
            val slots = it.customSlots!!
            assertTrue(slots[2].content == CustomSlotContent.Unknown && slots[2].selection == groups0 + 1)
            assertArrayEquals(coef, slots[2].coef)
            assertTrue(listOf(0, 1, 3).all { i -> slots[i].content == CustomSlotContent.Empty && slots[i].coef == null })
        }

        // Back to a factory preset and to the slot again.
        s.setEQPreset(EQPreset.SL_EQ)
        assertTrue(s.group() == 1 && s.state.value.eqPreset == EQPreset.SL_EQ)
        assertTrue(runCatching { s.setEQPreset(EQPreset.entries[3]) }.exceptionOrNull() is BudsError.Rejected)
        s.selectOldLayoutSlot(2)
        assertEquals(groups0 + 1, s.group())

        s.resetOldLayoutSlot(2)
        for (cup in 0..1) {
            assertArrayEquals(bytesOf(0), buds.value(0xF27E, cup))
            assertArrayEquals(list0, buds.value(0xF234, cup))
        }
        assertTrue(s.group() == 1 && s.state.value.eqPresetCount == 3)
        assertEquals(CustomSlotContent.Empty, s.state.value.customSlots!![2].content)
    }

    /** Without the second cup nothing is written: one cup alone would play another EQ than the other. */
    @Test fun oldLayoutWritesNothingToOneCupAlone() = runTest {
        val (s, buds) = max()
        s.saveOldLayoutSlot(0, listOf(PEQBand(80.0, 3.0, 1.0)))
        buds.targets = bytesOf(0, 0)
        val keys = listOf(0xF234, 0xF27C, 0xF27D)
        val before = keys.map { buds.value(it, 0)?.toList() }
        for (write in listOf<suspend () -> Unit>({ s.saveOldLayoutSlot(1, listOf(PEQBand(80.0, 6.0, 1.0))) }, { s.resetOldLayoutSlot(0) })) {
            assertTrue(runCatching { write() }.exceptionOrNull() is BudsError.VerificationFailed)
        }
        assertEquals(before, keys.map { buds.value(it, 0)?.toList() })
        assertEquals(5, s.group())
    }

    /** Freeing a slot moves the groups behind it up: the slot that was playing plays on under its new number. */
    @Test fun oldLayoutResetKeepsLaterSlotPlaying() = runTest {
        val (s, _) = max()
        s.saveOldLayoutSlot(0, listOf(PEQBand(80.0, 3.0, 1.0)))
        s.saveOldLayoutSlot(1, listOf(PEQBand(80.0, 6.0, 1.0)))
        assertTrue(s.group() == 6 && s.state.value.eqPresetCount == 3 && s.state.value.writeAccess == WriteAccess.EXPERIMENTAL)
        s.resetOldLayoutSlot(0)
        assertTrue(s.group() == 5 && s.state.value.customSlots!![1].selection == 5 && s.state.value.eqSelection == 5)
    }

    /** The second saved slot plays, but the settings answer names the first preset: `0x0901` decides. */
    @Test fun oldLayoutSecondSlotIsShownAsPlaying() = runTest {
        val (s, buds) = max()
        s.saveOldLayoutSlot(0, listOf(PEQBand(80.0, 3.0, 1.0)))
        s.saveOldLayoutSlot(1, listOf(PEQBand(80.0, 6.0, 1.0)))
        assertTrue(buds.settings.u8(10) == 0x50 && s.state.value.settings!!.eqPreset == EQPreset.SL_EQ)
        assertTrue(s.state.value.let { it.eqSelection == 6 && it.eqPreset == null && it.eqPresetCount == 3 })
        s.selectOldLayoutSlot(0)
        assertTrue(s.state.value.let { it.eqSelection == 5 && it.eqPreset == null })
        s.selectOldLayoutSlot(1)
        assertEquals(6, s.state.value.eqSelection)
        s.setEQPreset(EQPreset.SL_EQ)
        assertTrue(s.group() == 1 && s.state.value.let { it.eqSelection == 1 && it.eqPreset == EQPreset.SL_EQ })
        // To another preset, also with a live curve over the slot.
        s.selectOldLayoutSlot(1)
        s.setCustomEQ(listOf(PEQBand(80.0, 3.0, 1.0)))
        s.setEQPreset(EQPreset.entries[2])
        assertTrue(s.group() == 3 && s.state.value.let { it.eqPreset == EQPreset.entries[2] && it.customEQ == null })
    }

    /** A cup that refuses the write, or stores something else: an error, the preset keeps playing. */
    @Test fun oldLayoutSaveStopsWhenACupFails() = runTest {
        for (fail in listOf<DemoBuds.() -> Unit>({ failPartnerWritesTo = 0xF27C }, { failWritesTo = 0xF27C }, { garbleWritesTo = 0xF27C })) {
            val (s, buds) = max(fail)
            assertTrue(runCatching { s.saveOldLayoutSlot(0, listOf(PEQBand(80.0, 3.0, 1.0))) }.exceptionOrNull() is BudsError)
            assertEquals(1, s.group())
            assertFalse(buds.written.any { RaceFrame.decode(it).id == RaceID.EQ_SELECT })
        }
    }

    /** Never without the model's confirmed live EQ, and never on earbuds with the AB157x keys. */
    @Test fun oldLayoutSaveNeedsTheUnlockedModel() = runTest {
        val (s, _) = max()
        s.setLiveEQUnlocked(false)
        assertTrue(runCatching { s.saveOldLayoutSlot(0, listOf(PEQBand(80.0, 3.0, 1.0))) }.exceptionOrNull() is BudsError.UnverifiedChip)
        val dispatcher = StandardTestDispatcher(testScheduler)
        val scope = CoroutineScope(dispatcher + SupervisorJob())
        val buds = DemoBuds(scope, replyDelayMillis = 20)
        val v = BudsSession(buds, scope, keepAliveMillis = 0, requestTimeoutMillis = 300, compute = dispatcher)
        runCurrent()
        v.refresh()
        assertTrue(runCatching { v.saveOldLayoutSlot(0, listOf(PEQBand(80.0, 3.0, 1.0))) }.exceptionOrNull() is BudsError.UnverifiedChip)
        assertFalse(buds.written.any { RaceFrame.decode(it).id == RaceID.NVKEY_WRITE })
    }

    @Test fun readsFactoryTuningsAndUnlocksLiveEQ() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val scope = CoroutineScope(dispatcher + SupervisorJob())
        val keys = (fixture["nvkeys"] as kotlinx.serialization.json.JsonObject).mapKeys { it.key.removePrefix("0x").toInt(16) }
            .mapValues { hexBytes(str(it.value))!! }
        val buds = DemoBuds(scope, replyDelayMillis = 20, chipName = "AB1562E", nvkeys = keys).apply {
            settings = hexBytes(str(fixture["settings"]))!!
        }
        val s = BudsSession(buds, scope, keepAliveMillis = 0, requestTimeoutMillis = 300, compute = dispatcher)
        runCurrent()
        s.refresh()
        assertEquals(WriteAccess.EXPERIMENTAL, s.state.value.writeAccess)
        assertFalse(s.state.value.allowsCustomEQ)
        s.setLiveEQUnlocked(true)
        assertTrue(s.state.value.allowsCustomEQ)

        val presets = fixture["presets"] as kotlinx.serialization.json.JsonArray
        for (p in presets) {
            val o = p as kotlinx.serialization.json.JsonObject
            val curve = s.readStockCurve(EQPreset.of(str(o["index"]).toInt())!!)
            assertEquals(str(o["stages"]).toInt(), curve.stages.size)
            assertEquals(StockCurve.parse(keys.getValue(str(o["nvkey"]).removePrefix("0x").toInt(16))), curve)
        }
        // Only the three presets the settings announce.
        try {
            s.readStockCurve(EQPreset.HIFI); fail("read a fourth preset")
        } catch (_: BudsError.Rejected) {}
        // Ultra Bass lifts the low end most, Pure Voice leans towards the presence range.
        val f = doubleArrayOf(32.0, 2000.0)
        val bass = s.readStockCurve(EQPreset.of(1)!!).responseDB(f)
        val voice = s.readStockCurve(EQPreset.of(2)!!).responseDB(f)
        assertTrue(bass[0] > voice[0] && voice[1] - voice[0] > bass[1] - bass[0])

        s.setCustomEQ(listOf(PEQBand(80.0, 9.0, 0.8)), masterGain = -6.0)
        // Slots stay locked: other keys on this layout.
        try {
            s.saveSlot(1, listOf(PEQBand(80.0, 9.0, 0.8))); fail("wrote a slot")
        } catch (_: BudsError.UnverifiedChip) {}
    }
}
