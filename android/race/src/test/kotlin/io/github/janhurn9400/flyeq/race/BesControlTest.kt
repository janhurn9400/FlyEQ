package io.github.janhurn9400.flyeq.race

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** BES2600 earbuds behind [BudsSession], against simulated earbuds. Mirror of RaceKit's BESControlTests and BESReadsTests. */
class BesControlTest {
    private val fixture = Json.parseToJsonElement(
        File(File(System.getProperty("fixtures") ?: "../../shared/fixtures"), "bes-reads.json").readText()).jsonObject["bes"]!!.jsonObject["eq"]!!.jsonObject

    private fun bytes(key: String) = hex(fixture[key]!!.jsonPrimitive.content)
    private val custom get() = bytes("custom")

    /** The tester's reply (issue #13, 2026-12-28): everything at 100 %, noise off, wear detection on, game mode off. */
    private val stateReply = hex("A5001105020100000ABD64646400000100016098")

    private fun changes(vararg gains: Double) =
        listOf(32.0, 64.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0).zip(gains.toList()).map { (f, g) -> PEQBand(f, g, 1.4) }

    private fun crc(b: ByteArray) = b + Bes.crc8Maxim(b).toByte()

    /** A reply with single float32 values replaced (payload offset: 0/4 total gain, 12 + 16n: type, gain, frequency, Q). */
    private fun patched(reply: ByteArray, vararg values: Pair<Int, Float>): ByteArray {
        val r = reply.copyOf(reply.size - 1)
        val b = ByteBuffer.wrap(r).order(ByteOrder.LITTLE_ENDIAN)
        for ((at, v) in values) b.putInt(9 + at, v.toRawBits())
        return crc(r)
    }

    private inner class Earbuds(private val test: TestScope) : RaceTransport {
        private val dispatcher = StandardTestDispatcher(test.testScheduler)
        val scope = CoroutineScope(dispatcher + SupervisorJob())
        private var listener: RaceTransport.Listener? = null
        override var bes: BesControl? = null
        override val isReady get() = bes != null
        override fun attach(listener: RaceTransport.Listener) { this.listener = listener }
        val race = mutableListOf<ByteArray>()
        override fun write(frame: ByteArray) { race += frame }

        var eq = custom
        var state = stateReply
        val settings = mutableListOf<ByteArray>()
        var ignoresSettings = false
        var mute = false
        var writes = 0
        var lost = emptySet<Int>()       // these writes do nothing
        var goneAfterWrite: Int? = null  // the connection drops after this write
        var clampWrite: Int? = null      // after this write they hold another gain than sent
        var stored: BesEQ.Backup? = null
        var canStore = true

        fun connect(vararg writable: Bes.Setting = arrayOf(Bes.Setting.NOISE)): BudsSession {
            val s = session ?: BudsSession(this, scope, keepAliveMillis = 0, compute = dispatcher).also { session = it }
            bes = BesControl(writable.toSet(), stored, { if (canStore) stored = it; canStore }, dispatcher) { answer(it) }
            listener?.onReady()
            test.advanceUntilIdle()
            return s
        }
        private var session: BudsSession? = null

        fun disconnect() { bes = null; listener?.onDisconnect(); test.advanceUntilIdle() }

        private fun answer(frame: ByteArray): BesEQ.Reply {
            if (mute) return BesEQ.Reply(null, null)
            when (frame[3].toInt()) {
                0x05 -> return BesEQ.Reply(state, true)
                0x32 -> return BesEQ.Reply(eq, true)
                0x33 -> {
                    assertTrue("never a write without a backup", stored != null)
                    writes++
                    if (goneAfterWrite == writes) mute = true
                    if (writes in lost) return BesEQ.Reply(null, false)
                    eq = crc(eq.copyOf(9) + frame.copyOfRange(8, frame.size - 1))
                    if (clampWrite == writes) eq = patched(eq, 16 to -1.5f)
                    return BesEQ.Reply(hex("A50007330215000000FB"), true)
                }
            }
            settings += frame
            if (!ignoresSettings && frame[3].toInt() == 0x12) {
                state = state.copyOf().also { it[13] = frame[8] }.let { crc(it.copyOf(it.size - 1)) }
            }
            return BesEQ.Reply(hex("A5"), true)
        }
    }

    private suspend inline fun <reified E : Throwable> fails(crossinline block: suspend () -> Unit) {
        try { block() } catch (e: Throwable) { if (e is E) return; throw e }
        throw AssertionError("no ${E::class.simpleName}")
    }

    @Test fun stateOfTheTestersEarbuds() {
        val s = Bes.State.parse(stateReply)!!
        assertEquals(listOf(100, 100, 100), listOf(s.battery.left.percent, s.battery.right.percent, s.battery.case.percent))
        assertEquals(Bes.State(s.battery, NoiseControl.OFF, wearDetection = true, gameMode = false), s)
        assertNull(Bes.State.parse(stateReply.copyOf(stateReply.size - 1) + 0))
        assertNull(Bes.State.parse(ByteArray(0)))
        assertNull(Bes.State.parse(Bes.Read.SupportedFunctions.frame))
    }

    @Test fun settingFramesAndGuard() {
        assertArrayEquals(hex("A5000712013900010092"), Bes.Setting.NOISE.frame(0))
        assertArrayEquals(hex("A50007120139000101CC"), Bes.Setting.NOISE.frame(1))
        assertArrayEquals(hex("A500071201390001022E"), Bes.Setting.NOISE.frame(2))
        assertEquals(listOf(0, 1, 2), (0..255).filter { Bes.Guard.checkSetting(Bes.Setting.NOISE.frame(it)) })
        // Waiting for approval.
        for (s in listOf(Bes.Setting.WEAR_DETECTION, Bes.Setting.GAME_MODE)) assertTrue((0..255).none { Bes.Guard.checkSetting(s.frame(it)) })
        assertFalse(Bes.Guard.allows(hex("A500063101140000CC"), null))
    }

    @Test fun writeBackIsOnlyTheirOwnEQ() {
        val frame = Bes.setFrame(custom)!!
        assertArrayEquals(bytes("writeBack"), frame)
        assertTrue(Bes.Guard.checkWriteBack(frame, custom) && !Bes.Guard.check(frame))
        for (i in 0 until frame.size - 1) {
            val other = frame.copyOf(frame.size - 1).also { it[i] = (it[i].toInt() xor 1).toByte() }
            assertFalse(Bes.Guard.checkWriteBack(crc(other), custom))
        }
        assertNull(Bes.setFrame(bytes("normal")))
        assertNull(Bes.setFrame(hex("A500092101000003646464E7")))
        assertFalse(Bes.Guard.checkWriteBack(ByteArray(0), ByteArray(0)))
    }

    @Test fun eqGuardHoldsEveryLimit() {
        fun allowed(vararg v: Pair<Int, Float>) = Bes.setFrame(patched(custom, *v))?.let { Bes.Guard.checkEQ(it, custom) } ?: false
        assertTrue(allowed() && allowed(16 to -11f, 32 to -11f) && allowed(16 to -12f))
        assertFalse(allowed(16 to -12.1f))
        // Loud bands need a lower total gain; more than 12 dB is refused even then.
        assertTrue(!allowed(16 to 6f) && allowed(0 to -5f, 4 to -5f, 16 to 6f))
        assertFalse(allowed(0 to -5f, 4 to -5f, 48 to 12.1f))
        // Total gain, one side only.
        assertFalse(allowed(0 to 2.1f, 4 to 2.1f, 16 to -12f) || allowed(0 to -5.1f, 4 to -5.1f) || allowed(0 to 1f))
        assertTrue(!allowed(20 to 19f) && !allowed(20 to 20001f) && allowed(20 to 20f))
        assertTrue(!allowed(24 to 0.29f) && !allowed(24 to 5.1f) && allowed(24 to 0.3f))
        assertFalse(allowed(16 to Float.NaN) || allowed(20 to Float.POSITIVE_INFINITY))
        assertFalse(allowed(12 to Float.fromBits(0)) || allowed(12 to Float.fromBits(2))) // other filter types
        assertFalse(allowed(8 to Float.fromBits(9)))                                      // band count
        val frame = Bes.setFrame(custom)!!
        for (i in 0 until 8) {
            val other = frame.copyOf(frame.size - 1).also { it[i] = (it[i].toInt() xor 1).toByte() }
            assertFalse(Bes.Guard.checkEQ(crc(other), custom))
        }
        assertFalse(Bes.Guard.checkEQ(frame.copyOf().also { it[180] = (it[180].toInt() xor 1).toByte() }, custom))
        assertFalse(Bes.Guard.checkEQ(ByteArray(0), custom) || Bes.Guard.checkEQ(frame, ByteArray(0)))
        assertNull(Bes.tunable(patched(custom, 16 to 13f)))
        assertNull(Bes.tunable(bytes("normal")))
    }

    @Test fun tunedEQFollowsTheSlidersAndStaysInside() {
        val was = Bes.tunable(custom)!!
        assertArrayEquals(custom, Bes.tuned(custom, emptyList())!!.reply)
        assertArrayEquals(custom, Bes.tuned(custom, changes(*DoubleArray(10)))!!.reply)
        for (gains in listOf(doubleArrayOf(-6.0, -6.0), doubleArrayOf(3.0, 3.0), doubleArrayOf(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 3.0, 3.0),
            doubleArrayOf(4.0, 2.0, 0.0, -2.0, -3.0, -2.0, 0.0, 2.0, 4.0, 5.0), doubleArrayOf(6.0, 6.0))) {
            val t = Bes.tuned(custom, changes(*gains))!!
            assertTrue(Bes.Guard.checkEQ(Bes.setFrame(t.reply)!!, custom) && t.share == 1.0)
            // Same shape as asked for, whatever the overall level.
            val got = Bes.parseEq(t.reply)!!.responseDB
            val add = AirohaPEQ.responseDB(changes(*gains), PEQFit.grid)
            val diff = PEQFit.grid.indices.filter { PEQFit.grid[it] in 30.0..16000.0 }.map { got[it] - was.responseDB[it] - add[it] }
            assertTrue("${gains.toList()}", diff.max() - diff.min() < 2.5)
        }
        // Everything up, down and alternating: always sendable, never louder than before, and honest about the cut.
        for (g in listOf<(Int) -> Double>({ 12.0 }, { -12.0 }, { if (it % 2 == 0) 12.0 else -12.0 }, { if (it % 2 == 0) -12.0 else 12.0 })) {
            val t = Bes.tuned(custom, changes(*DoubleArray(10, g)))!!
            assertTrue(Bes.Guard.checkEQ(Bes.setFrame(t.reply)!!, custom))
            if (g(0) == 12.0) assertTrue(t.share < 1)
        }
    }

    @Test fun connectsReadsAndSwitchesNoise() = runTest {
        val buds = Earbuds(this)
        val s = buds.connect()
        val st = s.state.value
        assertTrue(st.isBES && st.writeAccess == WriteAccess.EXPERIMENTAL && st.allowsCustomEQ && st.battery!!.right.percent == 100)
        assertEquals(NoiseControl.OFF, st.noiseControl)
        assertEquals(listOf(1, 0), listOf(st.settings!!.value(BudsOption.WEAR_DETECTION), st.settings!!.value(BudsOption.GAME_MODE)))
        assertEquals(listOf(1, EQPreset.SL_EQ, 1, null), listOf(st.eqSelection, st.eqPreset, st.eqPresetCount, st.customSlots))
        s.setNoiseControl(NoiseControl.ANC)
        assertEquals(NoiseControl.ANC, s.state.value.noiseControl)
        assertArrayEquals(Bes.Setting.NOISE.frame(1), buds.settings.single())
        fails<BudsError.Rejected> { s.setNoiseControl(NoiseControl.ADAPTIVE) }
        fails<BudsError.Blocked> { s.setOption(BudsOption.GAME_MODE, 1) }
        assertEquals(1, buds.settings.size)
        buds.ignoresSettings = true
        fails<BudsError.VerificationFailed> { s.setNoiseControl(NoiseControl.OFF) }
        assertEquals(NoiseControl.ANC, s.state.value.noiseControl)
        assertTrue(buds.race.isEmpty())  // never a RACE frame
        assertEquals(0, buds.writes)     // connecting writes nothing
    }

    @Test fun switchesNotReleasedStayLocked() = runTest {
        val buds = Earbuds(this)
        val s = buds.connect(*emptyArray())
        fails<BudsError.Blocked> { s.setNoiseControl(NoiseControl.ANC) }
        assertTrue(buds.settings.isEmpty())
        // Not even when a build asks for a switch that is not approved.
        assertTrue(BesControl(setOf(Bes.Setting.GAME_MODE), null, { true }) { BesEQ.Reply(null, null) }.writable.isEmpty())
    }

    /** Earbuds not recognised yet, or another profile shown: nothing of any kind is written. */
    @Test fun nothingIsWrittenWithoutTheAppsYes() = runTest {
        val buds = Earbuds(this)
        val s = buds.connect()
        s.writesAllowed = { false }
        fails<BudsError.Blocked> { s.setNoiseControl(NoiseControl.ANC) }
        fails<BudsError.Blocked> { s.setBesEQ(changes(-6.0)) }
        fails<BudsError.Blocked> { s.setEQPreset(EQPreset.SL_EQ) }
        assertFalse(s.adoptBesEQ())
        assertTrue(buds.settings.isEmpty() && buds.writes == 0)
    }

    @Test fun ownEQAndBack() = runTest {
        val buds = Earbuds(this)
        val s = buds.connect()
        s.setBesEQ(changes(-6.0, -6.0))
        assertEquals(listOf(BesEQ.Opened.CHANGED, null, 6), s.state.value.let { listOf(it.besEQ, it.eqPreset, it.eqSelection) })
        assertFalse(buds.eq.contentEquals(custom))
        // The same EQ again writes nothing, also on a new connection.
        val writes = buds.writes
        buds.disconnect()
        assertTrue(!s.state.value.isReady && s.state.value.besEQ == null)
        buds.connect()
        assertEquals(BesEQ.Opened.CHANGED, s.state.value.besEQ)
        s.setBesEQ(changes(-6.0, -6.0))
        assertEquals(writes, buds.writes)
        s.setEQPreset(EQPreset.SL_EQ)
        assertEquals(EQPreset.SL_EQ, s.state.value.eqPreset)
        assertArrayEquals(custom, buds.eq)
    }

    @Test fun lostAndOddWritesAreHandled() = runTest {
        val buds = Earbuds(this)
        val s = buds.connect()
        buds.lost = setOf(1)                        // the first try is lost, the second one counts
        s.setBesEQ(changes(-3.0))
        assertEquals(2, buds.writes)
        buds.lost = setOf(3, 4)
        fails<BudsError.VerificationFailed> { s.setBesEQ(changes(-6.0)) }
        assertEquals(BesEQ.Opened.CHANGED, s.state.value.besEQ)
        buds.clampWrite = 5                         // other values than sent: undone at once
        fails<BudsError.VerificationFailed> { s.setBesEQ(changes(-6.0)) }
        assertArrayEquals(custom, buds.eq)
        assertEquals(BesEQ.Opened.ORIGINAL, s.state.value.besEQ)
        buds.goneAfterWrite = 7                     // the connection drops: recognised as ours next time
        fails<BudsError.Timeout> { s.setBesEQ(changes(-6.0)) }
        buds.disconnect(); buds.mute = false; buds.connect()
        assertEquals(BesEQ.Opened.CHANGED, s.state.value.besEQ)
        buds.canStore = false                       // no backup, no write
        val writes = buds.writes
        fails<BudsError.Rejected> { s.setBesEQ(changes(4.0)) }
        assertEquals(writes, buds.writes)
    }

    @Test fun noEQWithoutABackup() = runTest {
        val buds = Earbuds(this)
        buds.canStore = false
        val s = buds.connect()
        assertTrue(s.state.value.besEQ == BesEQ.Opened.NOT_SAVED && !s.state.value.allowsCustomEQ && s.state.value.eqPresetCount == 0)
        fails<BudsError.NotConnected> { s.setBesEQ(changes(-6.0)) }
        fails<BudsError.VerificationFailed> { s.setEQPreset(EQPreset.SL_EQ) }
        assertEquals(0, buds.writes)
    }

    @Test fun eqFromAnotherApp() = runTest {
        val buds = Earbuds(this)
        val s = buds.connect()
        buds.disconnect()
        val foreign = patched(custom, 16 to -4f)
        buds.eq = foreign
        buds.connect()
        assertEquals(listOf(BesEQ.Opened.OTHER_EQ, null, null), s.state.value.let { listOf(it.besEQ, it.eqPreset, it.eqSelection) })
        assertEquals(0, buds.writes)
        s.setBesEQ(changes(-6.0))
        assertEquals(BesEQ.Opened.CHANGED, s.state.value.besEQ)
        assertEquals(listOf(foreign.key()), buds.stored!!.replaced)
        assertEquals(custom.key(), buds.stored!!.original)
        buds.disconnect()
        buds.eq = foreign
        buds.connect()
        assertTrue(s.adoptBesEQ() && s.state.value.besEQ == BesEQ.Opened.ORIGINAL)
        assertEquals(foreign.key(), buds.stored!!.original)
        assertTrue(custom.key() in buds.stored!!.replaced)
    }

    @Test fun flatTakesTheirOwnEQOut() = runTest {
        val buds = Earbuds(this)
        val s = buds.connect()
        s.setBesEQ(emptyList(), flat = true)
        val now = Bes.parseEq(buds.eq)!!.responseDB
        val ear = PEQFit.grid.indices.filter { PEQFit.grid[it] in 60.0..12000.0 }.map { now[it] }
        assertTrue(ear.max() - ear.min() < 2)
    }

    @Test fun silentUntilTheyAnswer() = runTest {
        val buds = Earbuds(this)
        buds.mute = true
        val s = buds.connect()
        assertTrue(s.state.value.let { it.isSilent && it.writeAccess == WriteAccess.READ_ONLY && !it.allowsCustomEQ })
        buds.mute = false
        s.readSettings()
        testScheduler.advanceUntilIdle()
        assertTrue(!s.state.value.isSilent && s.state.value.allowsCustomEQ)
    }

    @Test fun changeOnTheEarbudsIsRead() = runTest {
        val buds = Earbuds(this)
        val s = buds.connect()
        buds.state = buds.state.copyOf().also { it[13] = 2 }.let { crc(it.copyOf(it.size - 1)) }
        buds.bes!!.received(hex("A5000722010000000000"))
        testScheduler.advanceUntilIdle()
        assertEquals(NoiseControl.TRANSPARENCY, s.state.value.noiseControl)
    }

    @Test fun theirEQAsFactoryTuning() = runTest {
        val buds = Earbuds(this)
        val s = buds.connect()
        val eq = Bes.parseEq(buds.eq)!!
        Bes.parseEq(s.besOriginalEQ()!!)!!.stockCurve.responseDB(PEQFit.grid).zip(eq.responseDB).forEach { (a, b) -> assertEquals(b + eq.gainLeft, a, 0.01) }
        val report = s.collectDiagnostics()
        assertEquals("BES2600", report.chip)
        assertTrue(report.queries!!["BES EQ original"] != "none" && buds.race.isEmpty())
    }

    // ---- The channel

    @Test fun channelAssemblesRepliesAndUnmasks() = runTest {
        val get = Bes.Read.CustomEq.frame
        val set = Bes.setFrame(custom)!!
        val sent = mutableListOf<ByteArray>()
        var key = 0
        val pushes = mutableListOf<ByteArray>()
        lateinit var c: BesChannel
        fun say(frame: ByteArray) = Bes.masked(frame, key).toList().chunked(20).forEach { c.receive(it.toByteArray()) }
        c = BesChannel(100) { frame ->
            sent += frame
            launch { say(if (frame[3].toInt() == 0x32) custom else hex("A50007330215000000FB")) }
        }
        c.onPush = { pushes += it }
        assertNull(c.exchange(set))                 // no write before a getter was answered
        assertTrue(sent.isEmpty())
        assertArrayEquals(custom, c.exchange(get))
        assertTrue(c.exchange(set) != null && c.key == 0)
        assertTrue(sent.last().contentEquals(set))
        // A masked battery report of the tester: understood, while commands still go out plain.
        key = 0
        c.receive(hex("8A2F260E2E2F2F2C76727F46"))
        assertEquals(0x2F, c.key)
        assertEquals(89, Bes.parseBattery(pushes.single())!!.left.percent)
        assertArrayEquals(custom, c.exchange(get))
        assertTrue(sent.last().contentEquals(get))
        c.close()
        val count = sent.size
        assertNull(c.exchange(get))
        assertEquals(count, sent.size)
    }

    @Test fun channelIgnoresOtherMessages() = runTest {
        val c = BesChannel(50) {}
        for (raw in listOf("48534312", "58494F4E4733", "A500092101000003595D5068", "A50001", "A5000100", "A5")) c.receive(hex(raw))
        assertEquals(0, c.key)
        assertNull(c.exchange(Bes.Read.Battery.frame)) // silent earbuds: given up after the reply time
    }
}
