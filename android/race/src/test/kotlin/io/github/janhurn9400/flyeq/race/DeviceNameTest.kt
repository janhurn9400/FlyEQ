package io.github.janhurn9400.flyeq.race

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/** Renaming the earbuds (Flycc's rename, docs/protocol.md) on made-up data and simulated headphones. */
@OptIn(ExperimentalCoroutinesApi::class)
class DeviceNameTest {
    private fun TestScope.make(configure: DemoBuds.() -> Unit = {}): Pair<BudsSession, DemoBuds> {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val scope = CoroutineScope(dispatcher + SupervisorJob())
        val buds = DemoBuds(scope, replyDelayMillis = 20).apply { splitReplies = true }
        buds.nvkeys = DemoStock.nvkeys
        buds.apply(configure)
        val s = BudsSession(buds, scope, keepAliveMillis = 0, requestTimeoutMillis = 300, compute = dispatcher)
        runCurrent()
        return s to buds
    }

    @Test fun namesFollowTheFlyccRules() {
        assertArrayEquals("AirPods Pro".toByteArray(), DeviceName.encode("AirPods Pro"))
        assertEquals("AirPods Pro", DeviceName.decode("AirPods Pro".toByteArray()))
        assertNull(DeviceName.encode(""))
        assertNull(DeviceName.encode(" leading"))
        assertNull(DeviceName.encode("trailing "))
        assertNull(DeviceName.encode("bad\u0001name"))
        assertNull(DeviceName.encode("bad\u007Fname"))
        // The limit counts UTF-8 bytes, not characters: 15 × 2 bytes fit, 16 do not.
        assertTrue(DeviceName.encode("é".repeat(15)) != null)
        assertNull(DeviceName.encode("é".repeat(16)))
        assertNull(DeviceName.encode("a".repeat(31)))
        assertTrue(DeviceName.encode("a".repeat(30)) != null)
        // Stored values that are no name (empty, a lone 00, other data) read as none.
        assertNull(DeviceName.decode(ByteArray(0)))
        assertNull(DeviceName.decode(bytesOf(0)))
        assertNull(DeviceName.decode(bytesOf(0xFF, 0xFE)))
    }

    /** Only a valid name may be written to a name key, straight and through the relay; nothing else opens. */
    @Test fun onlyValidNamesMayBeWritten() {
        fun allowed(key: Int, value: ByteArray): List<Boolean> {
            val prep = RaceFrame.encode(RaceType.COMMAND, RaceID.NVKEY_PREPARE, le16(value.size))
            val write = RaceFrame.encode(RaceType.COMMAND, RaceID.NVKEY_WRITE, le16(key) + value)
            val relayed = RaceFrame.encode(RaceType.COMMAND, RaceID.RELAY, bytesOf(5, 4) + write)
            return listOf(OutgoingGuard.check(prep).allowed, OutgoingGuard.check(write).allowed, OutgoingGuard.check(relayed).allowed)
        }
        val yes = listOf(true, true, true); val no = listOf(true, false, false)
        val name = "FlyEQ Test".toByteArray()
        for (key in DeviceName.KEYS) assertEquals(yes, allowed(key, name))
        assertEquals(no, allowed(0xE430, name)) // a name is no licence for other keys
        assertEquals(no, allowed(DeviceName.MAIN_KEY, " leading".toByteArray()))
        assertEquals(no, allowed(DeviceName.MAIN_KEY, ByteArray(31) { 'a'.code.toByte() }))
        assertEquals(no, allowed(DeviceName.EXTRA_KEY, ByteArray(34) { 'a'.code.toByte() }))
        assertEquals(yes, allowed(DeviceName.EXTRA_KEY, ByteArray(33) { 'a'.code.toByte() }))
        assertFalse(OutgoingGuard.check(RaceFrame.encode(RaceType.COMMAND, RaceID.NVKEY_WRITE, le16(0xFB05) + name)).allowed)
    }

    @Test fun renameWritesEveryCopyOnBothBudsAndReadsBack() = runTest {
        val (s, buds) = make()
        assertEquals("Demo Buds", s.readDeviceName())
        s.renameDevice("FlyEQ Test")
        for (key in DeviceName.KEYS) for (bud in 0..1) {
            assertArrayEquals("key 0x%04X bud %d".format(key, bud), "FlyEQ Test".toByteArray(), buds.value(key, bud))
        }
        assertEquals("FlyEQ Test", s.readDeviceName())
    }

    @Test fun renameWorksWithOneBud() = runTest {
        val (s, buds) = make { single = true }
        s.renameDevice("Solo Bud")
        for (key in DeviceName.KEYS) assertArrayEquals("Solo Bud".toByteArray(), buds.value(key, 0))
    }

    @Test fun aCopyThatDoesNotTakeTheNameIsRestored() = runTest {
        val (s, buds) = make { garbleWritesTo = DeviceName.MAIN_KEY }
        try {
            s.renameDevice("FlyEQ Test")
            fail()
        } catch (_: BudsError.VerificationFailed) {}
        for (key in DeviceName.KEYS) for (bud in 0..1) {
            assertArrayEquals("Demo Buds".toByteArray(), buds.value(key, bud))
        }
    }

    @Test fun budsWithoutAStoredNameRefuse() = runTest {
        val (s, _) = make { nvkeys = emptyMap() }
        try {
            s.renameDevice("FlyEQ Test")
            fail()
        } catch (_: BudsError.VerificationFailed) {}
    }
}
