package io.github.janhurn9400.flyeq.race

import io.github.janhurn9400.flyeq.race.MusicLimiterStep.Kind
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test

/** The bass fix on made-up data and simulated headphones. Mirror of RaceKit's MusicLimiterFixTests. */
@OptIn(ExperimentalCoroutinesApi::class)
class MusicLimiterFixTest {
    private val key = MusicLimiter.NVKEY

    /** Made-up data with real limits: the headphones' own file stays out of the repo. */
    private val original = ByteArray(960) { (it * 7).toByte() }.also {
        it[0] = 1
        MusicLimiterFix.known[0].limits.copyInto(it, 0x44)
    }
    private val fixed = original.copyOf().also { for (i in 0 until 16) it[0x44 + i] = if (i % 4 == 3) 8 else 0 }

    @Before fun knowTheTestData() {
        MusicLimiterFix.originals = listOf(MusicLimiterFix.Original(MusicLimiterFix.checksum(original), MusicLimiterFix.known[0].limits))
    }

    @After fun forgetTheTestData() { MusicLimiterFix.originals = MusicLimiterFix.known }

    @Test fun changesOnlyTheLimitsAndGoesBackExactly() {
        assertArrayEquals(fixed, MusicLimiterFix.applied(original))
        assertArrayEquals(original, MusicLimiterFix.restored(fixed))
        assertEquals(-5.0, MusicLimiter.parse(original)!!.limitDB, 0.0)
        assertEquals(0.0, MusicLimiter.parse(fixed)!!.limitDB, 0.0)
        assertEquals(MusicLimiterFix.Cup.ORIGINAL, MusicLimiterFix.cup(original))
        assertEquals(MusicLimiterFix.Cup.FIXED, MusicLimiterFix.cup(fixed))
        listOf(-5.0, -21.9, -28.0, -5.0).zip(MusicLimiterFix.fields).forEach { (db, f) ->
            assertEquals(db, f.levelDB(original)!!, 0.1)
            assertEquals(0.0, f.levelDB(fixed)!!, 0.0)
        }
        // Never twice, and never a backup of the fix as if it were the original.
        assertNull(MusicLimiterFix.applied(fixed))
        assertNull(MusicLimiterFix.restored(original))
    }

    @Test fun anythingElseIsUnknown() {
        for (source in listOf(original, fixed)) for (at in listOf(0, 0x43, 0x44, 0x53, 0x54, 959)) {
            val damaged = source.copyOf().also { it[at] = (it[at].toInt() xor 1).toByte() }
            assertEquals(MusicLimiterFix.Cup.UNKNOWN, MusicLimiterFix.cup(damaged))
            assertNull(MusicLimiterFix.applied(damaged))
            assertNull(MusicLimiterFix.restored(damaged))
        }
        assertEquals(MusicLimiterFix.Cup.UNKNOWN, MusicLimiterFix.cup(original.copyOf(959)))
        assertEquals(MusicLimiterFix.Cup.UNKNOWN, MusicLimiterFix.cup(ByteArray(0)))
        forgetTheTestData()
        assertEquals(MusicLimiterFix.Cup.UNKNOWN, MusicLimiterFix.cup(original))
    }

    @Test fun bothCupsCount() {
        val o = MusicLimiterFix.Cup.ORIGINAL; val f = MusicLimiterFix.Cup.FIXED; val u = MusicLimiterFix.Cup.UNKNOWN
        assertEquals(MusicLimiterFix.State.ORIGINAL, MusicLimiterFix.state(o, o))
        assertEquals(MusicLimiterFix.State.FIXED, MusicLimiterFix.state(f, f))
        assertEquals(MusicLimiterFix.State.MIXED, MusicLimiterFix.state(o, f))
        assertEquals(MusicLimiterFix.State.UNKNOWN, MusicLimiterFix.state(f, u))
        assertEquals(MusicLimiterFix.State.ONE_CUP_MISSING, MusicLimiterFix.state(f, null))
    }

    /** Only the two known values pass, straight and through the relay; the key is never open for anything else. */
    @Test fun onlyTheKnownValuesMayBeWritten() {
        fun allowed(value: ByteArray, k: Int = key): List<Boolean> {
            val write = RaceFrame.encode(RaceType.COMMAND, RaceID.NVKEY_WRITE, le16(k) + value)
            val relayed = RaceFrame.encode(RaceType.COMMAND, RaceID.RELAY, bytesOf(5, 7) + write)
            return listOf(OutgoingGuard.check(write).allowed, OutgoingGuard.check(relayed).allowed)
        }
        val yes = listOf(true, true); val no = listOf(false, false)
        for (value in listOf(original, fixed)) {
            assertEquals(yes, allowed(value))
            assertEquals(no, allowed(value, 0xE107))
            assertEquals(no, allowed(value.copyOf(959)))
            assertEquals(no, allowed(value.copyOf().also { it[0] = 0 }))
        }
        forgetTheTestData()
        assertEquals(no, allowed(original))
        assertEquals(no, allowed(fixed))
    }

    // ---- Writing

    private suspend fun TestScope.buds(agent: ByteArray = original, partner: ByteArray? = original, chip: String = "AB1562E"): Pair<BudsSession, DemoBuds> {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val scope = CoroutineScope(dispatcher + SupervisorJob())
        val b = DemoBuds(scope, replyDelayMillis = 20, chipName = chip).apply {
            splitReplies = true
            firmware = "V310.6.25.13"
            settings = settings.copyOf(12).also { it[10] = 0x30 }
            info = info.copyOf().also { it[1] = 0x81.toByte() }
            targets = if (partner == null) bytesOf(0, 0) else bytesOf(0, 0, 2, 8, 5, 7, 3, 5)
            store(key, agent, 0)
            partner?.let { store(key, it, 1) }
        }
        val s = BudsSession(b, scope, keepAliveMillis = 0, requestTimeoutMillis = 300, compute = dispatcher)
        s.setLiveEQUnlocked(true)
        runCurrent()
        s.refresh()
        return s to b
    }

    private fun writes(b: DemoBuds) = b.written.count { frame ->
        val p = RaceFrame.decode(frame)
        p.id == RaceID.NVKEY_WRITE || p.id == RaceID.RELAY && RaceFrame.decode(p.payload.copyOfRange(2, p.payload.size)).id == RaceID.NVKEY_WRITE
    }

    private fun assertHolds(b: DemoBuds, agent: ByteArray, partner: ByteArray) {
        assertArrayEquals(agent, b.value(key, 0))
        assertArrayEquals(partner, b.value(key, 1))
    }

    private suspend fun fails(reason: MusicLimiterException.Reason, block: suspend () -> Unit) {
        try { block(); fail("expected $reason") } catch (e: MusicLimiterException) { assertEquals(reason, e.reason) }
    }

    @Test fun thereAndBack() = runTest {
        val (s, b) = buds()
        var saved: MusicLimiterReading? = null
        val steps = mutableListOf<MusicLimiterStep>()
        val after = s.setMusicLimiter(true, backup = { saved = it; assertEquals(0, writes(b)) }) { steps += it }
        assertEquals(MusicLimiterFix.State.FIXED, after.state)
        assertEquals(MusicLimiterFix.State.ORIGINAL, saved!!.state)
        assertHolds(b, fixed, fixed)
        assertEquals(listOf(MusicLimiterStep(Kind.READING), MusicLimiterStep(Kind.BACKED_UP), MusicLimiterStep(Kind.WRITING, false),
            MusicLimiterStep(Kind.READ_BACK, false), MusicLimiterStep(Kind.WRITING, true), MusicLimiterStep(Kind.READ_BACK, true),
            MusicLimiterStep(Kind.FINISHED)), steps)
        // Again: nothing to do, nothing written.
        val n = writes(b)
        s.setMusicLimiter(true, backup = {})
        assertEquals(n, writes(b))
        assertEquals(MusicLimiterFix.State.ORIGINAL, s.setMusicLimiter(false, backup = {}).state)
        assertHolds(b, original, original)
    }

    @Test fun asksAgainForMissingAnswers() = runTest {
        for ((connected, other, cut) in listOf(Triple(0, 0, 0), Triple(1, 0, 0), Triple(0, 2, 0), Triple(0, 0, 2), Triple(1, 1, 0))) {
            val (s, b) = buds()
            b.losesLimiter[0] = connected; b.losesLimiter[1] = other; b.cutsLimiter = cut
            var retries = 0
            assertEquals(MusicLimiterFix.State.ORIGINAL, s.readMusicLimiterBothCups(3) { retries += 1 }.state)
            assertEquals(connected + other + cut, retries)
            // What was read stays.
            assertEquals(connected + 1, b.written.count { it.contentEquals(FlyccCommand.requestNVKey(key)) })
            assertEquals(0, writes(b))
        }
        // Three times nothing: that is the end of it.
        val (s, b) = buds()
        b.losesLimiter[1] = 9
        var retries = 0
        try { s.readMusicLimiterBothCups(3) { retries += 1 }; fail() } catch (_: BudsError.Timeout) {}
        assertEquals(2, retries)
        assertEquals(6, b.losesLimiter[1])
    }

    /** The limit Clean Bass works with: a lost answer must not leave the app with an old value. */
    @Test fun limitIsAskedForAgain() = runTest {
        val (s, b) = buds()
        b.losesLimiter[0] = 2
        assertEquals(-5.0, s.readMusicLimiter()!!.limitDB, 0.0)
        b.losesLimiter[0] = 3
        try { s.readMusicLimiter(); fail() } catch (_: BudsError.Timeout) {}
    }

    @Test fun repairsOneCup() = runTest {
        for (wanted in listOf(true, false)) {
            val (s, b) = buds(original, fixed)
            assertEquals(MusicLimiterFix.State.MIXED, s.readMusicLimiterBothCups().state)
            val after = s.setMusicLimiter(wanted, backup = {})
            assertEquals(if (wanted) MusicLimiterFix.State.FIXED else MusicLimiterFix.State.ORIGINAL, after.state)
            assertEquals(1, writes(b))
        }
    }

    @Test fun writesNothingWhenUnsure() = runTest {
        val unknown = original.copyOf().also { it[300] = (it[300].toInt() xor 1).toByte() }
        buds(partner = unknown).let { (s, b) ->
            fails(MusicLimiterException.Reason.UNKNOWN_DATA) { s.setMusicLimiter(true, backup = {}) }
            assertEquals(0, writes(b))
        }
        buds(partner = null).let { (s, b) ->
            fails(MusicLimiterException.Reason.CUP_MISSING) { s.setMusicLimiter(true, backup = {}) }
            assertEquals(0, writes(b))
        }
        buds().let { (s, b) ->
            try { s.setMusicLimiter(true, backup = { error("no space") }); fail() } catch (_: IllegalStateException) {}
            assertEquals(0, writes(b))
        }
        // Another chip, even with the same data (the Max V3P with AB1562F or AB1561M really has it).
        for (chip in listOf("AB1571AM_Earbuds", "AB1562F_Headphone", "AB1561M_Headphone")) buds(chip = chip).let { (s, b) ->
            try { s.setMusicLimiter(true, backup = {}); fail() } catch (_: BudsError) {}
            assertEquals(0, writes(b))
        }
    }

    @Test fun undoesAfterAFailure() = runTest {
        for (break_ in listOf<DemoBuds.() -> Unit>({ failWritesTo = key }, { failPartnerWritesTo = key }, { garbleWritesTo = key })) {
            val (s, b) = buds()
            b.break_()
            fails(MusicLimiterException.Reason.UNDONE) { s.setMusicLimiter(true, backup = {}) }
            assertHolds(b, original, original)
        }
    }

    @Test fun brokenLinkCanBeRepaired() = runTest {
        val (s, b) = buds()
        b.dropAfterWriteTo = key
        fails(MusicLimiterException.Reason.UNFINISHED) { s.setMusicLimiter(true, backup = {}) }
        assertHolds(b, original, fixed)
        b.dropAfterWriteTo = null
        b.reconnect()
        runCurrent()
        s.refresh()
        assertEquals(MusicLimiterFix.State.ORIGINAL, s.setMusicLimiter(false, backup = {}).state)
        // Even data that was cut up can be replaced, but only with the known factory value handed in.
        val torn = fixed.copyOf().also { it.fill(-1, 500, 960) }
        val (s2, b2) = buds(partner = torn)
        fails(MusicLimiterException.Reason.UNKNOWN_DATA) { s2.setMusicLimiter(false, recovery = torn, backup = {}) }
        assertEquals(0, writes(b2))
        assertEquals(MusicLimiterFix.State.ORIGINAL, s2.setMusicLimiter(false, recovery = original, backup = {}).state)
    }

    @Test fun nothingElseIsSentMeanwhile() = runTest {
        val (s, b) = buds()
        s.setExclusive(true)
        val n = b.written.size
        try { s.setNoiseControl(NoiseControl.OFF); fail() } catch (_: BudsError.Blocked) {}
        try { s.setCustomEQ(listOf(PEQBand(100.0, 3.0, 1.0))); fail() } catch (_: BudsError.Blocked) {}
        assertEquals(n, b.written.size)
        assertEquals(MusicLimiterFix.State.FIXED, s.setMusicLimiter(true, backup = {}).state)
        s.setExclusive(false)
        s.setCustomEQ(listOf(PEQBand(100.0, 3.0, 1.0)))
    }

    @Test fun onlyTheSameHeadphonesAreRepaired() {
        val torn = fixed.copyOf().also { it[700] = (it[700].toInt() xor 0xFF).toByte() }
        fun recovery(agent: ByteArray, partner: ByteArray?, on: String?, backup: ByteArray = original) =
            MusicLimiterFix.recovery(MusicLimiterReading(backup, backup), "bt:1", MusicLimiterReading(agent, partner), on)
        assertArrayEquals(original, recovery(torn, torn, "bt:1"))
        assertNull(recovery(torn, torn, "bt:2"))
        assertNull(recovery(torn, torn, null))
        // Paired again: the cup that was not being written proves it.
        assertArrayEquals(original, recovery(torn, original, "bt:2"))
        assertArrayEquals(original, recovery(fixed, torn, "bt:2"))
        assertNull(recovery(torn, null, "bt:1"))
        assertNull(recovery(torn, torn, "bt:1", backup = torn))
    }

    @Test fun theWriteItselfChecksTheModel() {
        fun fits(chip: String?, firmware: String?) = MusicLimiterFix.fits(chip, firmware, null)
        assertTrue(fits("AB1562E", "V310.6.25.13"))
        assertTrue(fits("AB1562AE_Headphone", "V310.6.25.13"))
        assertTrue(fits("AB1562E", null))
        assertFalse(fits("AB1562E", "V310.6.505.1")) // Pro 2 V5.2 TB on the same chip
        assertFalse(fits("AB1562F", "V152.6.230.5")) // Max V3P
        assertFalse(fits("AB1561M", "V152.6.230.5"))
        assertFalse(fits(null, null))
    }

    /** Against the maintainer's real files, local only: `E106_DIR=<folder> ./gradlew :race:test`. */
    @Test fun realFiles() {
        val dir = System.getenv("E106_DIR") ?: return
        forgetTheTestData()
        fun file(name: String) = hexBytes(java.io.File(dir, name).readText().filter { it.isLetterOrDigit() })!!
        val o = file("E106_BACKUP_original.txt"); val f = file("E106_WRITE_mid0.txt")
        assertArrayEquals(f, MusicLimiterFix.applied(o))
        assertArrayEquals(o, MusicLimiterFix.restored(f))
        for (other in listOf("flat", "flat_old", "flat_v2", "mid", "v2full", "v2off", "byte0_00")) {
            assertEquals(MusicLimiterFix.Cup.UNKNOWN, MusicLimiterFix.cup(file("E106_WRITE_$other.txt")))
        }
    }

    // ---- The headphones' colour

    private suspend fun TestScope.max(color: Int, project: Int = 0x81): Pair<BudsSession, DemoBuds> {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val scope = CoroutineScope(dispatcher + SupervisorJob())
        val b = DemoBuds(scope, replyDelayMillis = 20, chipName = "AB1562E").apply {
            info = bytesOf(0x09, project, 0xAF, 0x63, 0x63, 0x05, 0x00, 0x5C, 0x00, 0x4E, 0x5D, 0x00, 0x00)
            settings[27] = color.toByte()
        }
        val s = BudsSession(b, scope, keepAliveMillis = 0, requestTimeoutMillis = 300, compute = dispatcher)
        runCurrent()
        s.refresh()
        return s to b
    }

    @Test fun writesTheRealColour() = runTest {
        val (s, b) = max(7)
        assertTrue(s.state.value.canSetHeadsetColor)
        val before = b.settings.copyOf()
        s.setHeadsetColor(HeadsetColor.STARLIGHT)
        assertTrue(b.written.any { it.contentEquals(hex("055a070000210f1b000006")) }) // the CLI's frame
        assertEquals(listOf(27), before.indices.filter { before[it] != b.settings[it] })
        assertEquals(HeadsetColor.STARLIGHT, HeadsetColor.read(s.state.value.settings!!.raw, s.state.value.deviceInfo))
        b.ignoreSets = true
        try { s.setHeadsetColor(HeadsetColor.ORANGE); fail() } catch (_: BudsError.VerificationFailed) {}
    }

    @Test fun neverAcrossTheTwoModels() = runTest {
        for ((color, project) in listOf(2 to 0x81, 0xFF to 0x81, 7 to 0x80, 7 to 0x91)) {
            val (s, b) = max(color, project)
            assertFalse(s.state.value.canSetHeadsetColor)
            try { s.setHeadsetColor(HeadsetColor.STARLIGHT); fail() } catch (_: BudsError.Rejected) {}
            assertFalse(b.written.any { it.size > 7 && it[6].toInt() == 0x0F })
        }
        val (s, _) = max(7)
        try { s.setHeadsetColor(HeadsetColor.GREEN); fail() } catch (_: BudsError.Rejected) {}
        for (v in 0..255) assertEquals(v in 5..9, OutgoingGuard.check(FlyccCommand.set(27, v)).allowed)
    }

    // ---- The transparency level

    @Test fun transparencyLevelOnlyInTransparency() = runTest {
        val (s, b) = max(7)
        b.settings[DeviceSettings.NOISE_CONTROL_INDEX] = 3
        s.refresh()
        assertTrue(s.state.value.forgetsTransparencyGain)
        s.setTransparencyGain(-300)
        assertEquals(-300, s.state.value.transparencyGain)
        assertTrue(b.written.any { it.contentEquals(hex("055a0700060e000fd4fe02")) })
        // Switched to noise cancelling on the headphones, which the session has not heard yet: nothing goes out.
        b.settings[DeviceSettings.NOISE_CONTROL_INDEX] = 2
        val before = b.written.size
        try { s.setTransparencyGain(600); fail() } catch (_: BudsError.Rejected) {}
        assertFalse(b.written.drop(before).any { it[4].toInt() == 0x06 && it[5].toInt() == 0x0E })
    }
}
