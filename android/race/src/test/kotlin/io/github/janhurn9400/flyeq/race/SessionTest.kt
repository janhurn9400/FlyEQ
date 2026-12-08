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
