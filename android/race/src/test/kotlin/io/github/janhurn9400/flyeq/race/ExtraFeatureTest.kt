package io.github.janhurn9400.flyeq.race

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/** The four writable "More from the Earbuds" feature toggles on simulated headphones. */
@OptIn(ExperimentalCoroutinesApi::class)
class ExtraFeatureTest {
    private fun TestScope.make(configure: DemoBuds.() -> Unit = {}): Pair<BudsSession, DemoBuds> {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val scope = CoroutineScope(dispatcher + SupervisorJob())
        val buds = DemoBuds(scope, replyDelayMillis = 20).apply { splitReplies = true }.apply(configure)
        val s = BudsSession(buds, scope, keepAliveMillis = 0, requestTimeoutMillis = 300, compute = dispatcher)
        runCurrent()
        return s to buds
    }

    @Test fun writeValuesFollowTheFlyccMap() {
        assertEquals(1, ExtraSetting.HEY_SIRI.writeValue(0, true))
        assertEquals(0, ExtraSetting.HEY_SIRI.writeValue(1, false))
        assertEquals(1, ExtraSetting.CASE_CHIME.writeValue(0, true))
        assertEquals(0, ExtraSetting.CASE_CHIME.writeValue(1, false))
        // The pop-up is inverted (Flycc's id is "popup off"): on writes 0.
        assertEquals(0, ExtraSetting.CONNECTION_POPUP.writeValue(1, true))
        assertEquals(1, ExtraSetting.CONNECTION_POPUP.writeValue(0, false))
        // Head gestures toggle bit 0x10 and keep the low nibble (nod/shake choice).
        assertEquals(0x11, ExtraSetting.HEAD_GESTURES.writeValue(0x01, true))
        assertEquals(0x01, ExtraSetting.HEAD_GESTURES.writeValue(0x11, false))
        assertEquals(0x10, ExtraSetting.HEAD_GESTURES.writeValue(0x10, true))
        // Everything else stays read only.
        for (s in ExtraSetting.entries - ExtraSetting.TOGGLES) assertNull(s.key, s.writeValue(0, true))
    }

    /** Only the four toggles, only with their bytes; the other extra settings stay closed. */
    @Test fun guardOpensOnlyTheFourToggles() {
        fun allowed(setting: Int, value: Int) = OutgoingGuard.check(FlyccCommand.set(setting, value)).allowed
        for (id in listOf(ExtraSetting.HEY_SIRI.index, ExtraSetting.CONNECTION_POPUP.index, ExtraSetting.CASE_CHIME.index)) {
            assertTrue(allowed(id, 0)); assertTrue(allowed(id, 1)); assertFalse(allowed(id, 2))
        }
        for (v in listOf(0x00, 0x01, 0x10, 0x11)) assertTrue(allowed(ExtraSetting.HEAD_GESTURES.index, v))
        assertFalse(allowed(ExtraSetting.HEAD_GESTURES.index, 0x12))
        assertFalse(allowed(ExtraSetting.ADAPTIVE_ANC.index, 1))
        assertFalse(allowed(ExtraSetting.TOUCH_WHILE_WORN.index, 1))
        assertFalse(allowed(ExtraSetting.MULTIPOINT_SWITCHING.index, 1))
    }

    /** The demo buds start as the fixture says: Hey Siri off, pop-up on, case sound off, head gestures off (raw 0x00). */
    @Test fun togglesWriteAndReadBack() = runTest {
        val (s, buds) = make()
        s.setExtraFeature(ExtraSetting.HEY_SIRI, true)
        assertEquals(1, buds.settings[ExtraSetting.HEY_SIRI.index].toInt())
        s.setExtraFeature(ExtraSetting.CONNECTION_POPUP, false)
        assertEquals(1, buds.settings[ExtraSetting.CONNECTION_POPUP.index].toInt())
        s.setExtraFeature(ExtraSetting.CASE_CHIME, true)
        assertEquals(1, buds.settings[ExtraSetting.CASE_CHIME.index].toInt())
        s.setExtraFeature(ExtraSetting.HEAD_GESTURES, true)
        assertEquals(0x10, buds.settings[ExtraSetting.HEAD_GESTURES.index].toInt())
        s.setExtraFeature(ExtraSetting.HEAD_GESTURES, false)
        assertEquals(0x00, buds.settings[ExtraSetting.HEAD_GESTURES.index].toInt())
        val readings = ExtraSetting.read(buds.settings, buds.info)
        assertEquals(ExtraSetting.Value.Off, readings.first { it.setting == ExtraSetting.HEAD_GESTURES }.value)
        assertEquals(ExtraSetting.Value.On, readings.first { it.setting == ExtraSetting.CASE_CHIME }.value)
    }

    @Test fun readOnlySettingsAreRefused() = runTest {
        val (s, _) = make()
        try {
            s.setExtraFeature(ExtraSetting.ADAPTIVE_ANC, true)
            fail()
        } catch (_: BudsError.Rejected) {}
    }

    @Test fun unappliedTogglesAreReported() = runTest {
        val (s, _) = make { ignoreSets = true }
        try {
            s.setExtraFeature(ExtraSetting.CASE_CHIME, true)
            fail()
        } catch (_: BudsError.VerificationFailed) {}
    }
}
