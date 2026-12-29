package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.pow

/** The same cases as RaceKit's EQChangeLogTests, BassRoomTests and MusicHeadroomTests. */
class EQChangeLogTest {
    private fun change(text: String, strength: Double = 1.0) = EQChange(text = text, edits = EQTuner.parse(text).edits, strength = strength)
    private val mine = listOf(PEQBand(500.0, 3.0, 1.0), PEQBand(4000.0, -2.0, 1.4))
    private fun graphic(vararg gains: Double) = GraphicEQ.frequencies.zip(gains) { f, g -> PEQBand(f, g, 1.4) }
    private fun response(b: List<PEQBand>) = PEQFit.targetDB(null, b)
    private fun distance(a: List<PEQBand>, b: List<PEQBand>) = response(a).zip(response(b)) { x, y -> abs(x - y) }.max()
    private fun List<EQChange>.with(i: Int, f: (EQChange) -> EQChange) = mapIndexed { j, c -> if (i == j) f(c) else c }

    @Test fun turningOffGivesTheOldCurveBackExactly() {
        val treble = change("much less treble")
        val one = EQChangeLog(mine).update(mine) { it + change("a bit more bass") }
        val two = one.update(one.result) { it + treble }
        assertEquals(4, two.result.size)
        assertFalse(two.isEditedByHand(two.result))
        // The older one alone, then both.
        val onlyTreble = two.update(two.result) { l -> l.with(0) { it.copy(isOn = false) } }
        assertEquals(mine + treble.bands, onlyTreble.result)
        val none = onlyTreble.update(onlyTreble.result) { l -> l.with(1) { it.copy(isOn = false) } }
        assertEquals(mine, none.result)
        assertFalse(none.hasActive)
        assertEquals(two.result, none.update(none.result) { l -> l.map { it.copy(isOn = true) } }.result)
    }

    @Test fun strengthScalesOnlyThatChange() {
        val one = EQChangeLog(mine).update(mine) { it + change("more bass") }
        val softer = one.update(one.result) { l -> l.with(0) { it.copy(strength = 0.5) } }.result
        assertEquals(mine, softer.take(2))
        assertEquals(one.result[2].gain / 2, softer[2].gain, 0.06)
    }

    @Test fun theUsersOwnEditsStay() {
        val log = EQChangeLog(mine).update(mine) { it + change("more bass") }
        var bands = log.result.with0(6.0) // the user's own band
        assertTrue(log.isEditedByHand(bands))
        val expected = mine.with0(6.0)
        val off = log.update(bands) { l -> l.with(0) { it.copy(isOn = false) } }
        assertEquals(expected, off.result)
        val on = off.update(off.result) { l -> l.with(0) { it.copy(isOn = true) } }
        assertEquals(bands, on.result)
        // Also when the user moved the described band itself: its share is balanced, on and off again changes nothing.
        bands = bands.dropLast(1) + bands.last().let { it.copy(gain = it.gain + 1) }
        val without = on.update(bands) { l -> l.with(0) { it.copy(isOn = false) } }
        assertTrue(distance(without.result, expected + bands[2].copy(gain = 1.0)) < 0.25)
        assertEquals(bands, without.update(without.result) { l -> l.with(0) { it.copy(isOn = true) } }.result)
    }

    private fun List<PEQBand>.with0(gain: Double) = listOf(first().copy(gain = gain)) + drop(1)

    @Test fun aFullEQStaysWithinTenBandsAndComesBack() {
        val full = graphic(4.0, 3.0, 1.0, 0.0, -1.0, -2.0, 1.0, 2.0, 3.0, 2.0)
        var log = EQChangeLog(full)
        for (wish in listOf("a bit more bass", "less harsh", "warmer")) log = log.update(log.result) { it + change(wish) }
        assertTrue(log.result.size <= AirohaPEQ.MAX_BANDS)
        assertEquals(full, log.update(log.result) { emptyList() }.result)
    }

    @Test fun aFlatStartLeavesNoEmptyBandsAndOldChangesMergeIntoTheStart() {
        val flat = graphic(*DoubleArray(10))
        var log = EQChangeLog(flat).update(flat) { it + change("more bass") }
        assertEquals(1, log.result.size)
        repeat(EQChangeLog.MAX_CHANGES) { log = log.update(log.result) { it + change("a touch more treble") } }
        assertEquals(EQChangeLog.MAX_CHANGES, log.changes.size)
        assertEquals(listOf(60.0), log.update(log.result) { emptyList() }.result.map { it.frequency })
    }

    // ---- "More bass" with Clean Bass on

    /** The gallery's "Clean Punch": a narrow peak at 64 Hz. */
    private val cleanPunch = graphic(-3.9, 4.5, -4.5, -2.5, 2.5, 0.5, 1.5, 2.5, 0.3, 0.0)
    private val room = BassRoom(null, emptyList(), 0.0)
    private fun trim(b: List<PEQBand>) = MusicHeadroom.trim(PEQFit.targetDB(null, b), 0.0)

    /** Bass energy against the mids, the way the wish is meant. */
    private fun bass(b: List<PEQBand>): Double {
        val db = PEQFit.targetDB(null, b)
        fun mean(r: ClosedRange<Double>) = 10 * log10(db.indices.filter { PEQFit.grid[it] in r }.map { 10.0.pow(db[it] / 10) }.average())
        return mean(30.0..125.0) - mean(300.0..6000.0)
    }

    @Test fun asMuchBassForLessLevel() {
        for (wish in listOf("a bit more bass", "more bass", "a lot more bass")) {
            val plain = EQChangeLog(cleanPunch).update(cleanPunch) { it + change(wish) }
            val smart = EQChangeLog(cleanPunch).update(cleanPunch, room) { it + change(wish) }
            assertNotNull(smart.changes[0].fill)
            assertTrue(distance(cleanPunch + smart.changes[0].bands, smart.result) < 0.5)
            assertTrue(smart.result.size <= AirohaPEQ.MAX_BANDS)
            assertTrue(trim(smart.result) > trim(plain.result) + 0.8)
            assertTrue(bass(smart.result) > bass(plain.result) - 0.5)
            // And back exactly.
            assertEquals(cleanPunch, smart.update(smart.result) { emptyList() }.result)
        }
        assertTrue(trim(EQChangeLog(cleanPunch).update(cleanPunch, room) { it + change("a bit more bass") }.result) > trim(cleanPunch) - 0.5)
    }

    @Test fun withRoomLeftTheLiftStaysPlain() {
        val quiet = graphic(-8.0, -8.0, -8.0, -2.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
        val log = EQChangeLog(quiet).update(quiet, room) { it + change("a bit more bass") }
            .let { l -> l.update(l.result, room) { it + change("less bass") + change("more treble") } }
        assertTrue(log.changes.all { it.fill == null })
    }

    @Test fun onlyATouchedChangeIsWorkedOutAgain() {
        val one = EQChangeLog(cleanPunch).update(cleanPunch) { it + change("a bit more bass") }
        assertNull(one.changes[0].fill) // Clean Bass was off
        val off = one.update(one.result, room) { l -> l.map { it.copy(isOn = false) } }
        assertEquals(one.result, off.update(off.result, room) { l -> l.map { it.copy(isOn = true) } }.result)
        val stronger = one.update(one.result, room) { l -> l.map { it.copy(strength = 1.25) } }
        assertNotNull(stronger.changes[0].fill)
        val none = stronger.update(stronger.result, room) { l -> l.map { it.copy(isOn = false) } }
        assertEquals(cleanPunch, none.result)
        assertEquals(stronger.result, none.update(none.result, room) { l -> l.map { it.copy(isOn = true) } }.result)
    }

    private val maxTunings = listOf("0xF260", "0xF261", "0xF262").map {
        StockCurve.parse(hex(Fixtures.json("stock-presets-ab1562e.json").getValue("nvkeys").jsonObject.str(it)))!!
    }

    /** On the Max V3 TB's own factory tunings: never quieter than the plain lift. */
    @Test fun neverWorseOnTheFactoryTunings() {
        for (base in maxTunings) for (wish in listOf("a bit more bass", "more bass", "a lot more bass")) {
            fun level(b: List<PEQBand>) = MusicHeadroom.trim(PEQFit.targetDB(base, b), 0.0)
            val plain = EQChangeLog(emptyList()).update(emptyList()) { it + change(wish) }
            val smart = EQChangeLog(emptyList()).update(emptyList(), BassRoom(base, emptyList(), 0.0)) { it + change(wish) }
            assertTrue(level(smart.result) >= level(plain.result) - 0.05)
        }
    }

    // ---- The limiter and the level below it

    private fun key(threshold: Double, output: Double, on: Int = 1, count: Int = 960) = ByteArray(count).also { v ->
        v[0] = on.toByte()
        for ((at, db) in listOf(0x44 to threshold, 0x50 to output)) {
            val raw = Math.round(134_217_728 * 10.0.pow(db / 20))
            for (i in 0 until 4) v[at + i] = (raw shr (8 * i)).toByte()
        }
    }

    @Test fun readsTheLimit() {
        assertEquals(-5.0, MusicLimiter.parse(key(-5.0, -5.0))!!.limitDB, 0.0)
        assertEquals(0.0, MusicLimiter.parse(key(0.0, 0.0))!!.limitDB, 0.0)
        // No limit reached: full scale stays the ceiling.
        assertEquals(0.0, MusicLimiter.parse(key(6.0, 6.0))!!.limitDB, 0.0)
        for (bad in listOf(key(-5.0, -5.0, on = 0), key(-5.0, -5.0, count = 264), ByteArray(960), ByteArray(0))) assertNull(MusicLimiter.parse(bad))
        // Only ever read on Android: a write of the key never gets out.
        val write = RaceFrame.encode(RaceType.COMMAND, RaceID.NVKEY_WRITE, bytesOf(0x06, 0xE1) + key(0.0, 0.0))
        assertFalse(OutgoingGuard.check(write).allowed)
    }

    @Test fun headroom() {
        // Tuned by ear on the headphones to fit under a limit of 0 dB: nothing may be added.
        val final = graphic(-4.4, 1.3, -4.6, -5.0, -0.3, -1.4, -1.3, 0.1, -2.9, -3.9)
        assertEquals(0.0, MusicHeadroom.trim(final, 0.0, 0.0), 0.0)
        assertTrue(MusicHeadroom.trim(final, 0.0, -5.0) in -5.5..-4.0)
        assertEquals(0.0, MusicHeadroom.trim(final, -6.0, -5.0), 0.0)
        assertTrue(MusicHeadroom.trim(cleanPunch, 0.0, 0.0) in -4.0..-2.8)
        // Treble alone only has to stay below full scale, whatever the limit is.
        assertTrue(MusicHeadroom.trim(listOf(PEQBand(4000.0, 6.0, 1.0)), 0.0, 0.0) in -7.0..-5.0)
        for (base in maxTunings) {
            val fitted = PEQFit.tuned(base, emptyList())
            val master = PEQFit.levelMatchedMaster(fitted, PEQFit.targetDB(base, emptyList()))
            val raised = MusicHeadroom.trim(fitted, master, 0.0)
            assertTrue(raised < -3 && MusicHeadroom.trim(fitted, master, -5.0) < raised - 3)
        }
    }

    // ---- Colour of the Max headphones

    private fun color(c: Int, project: Int = 0x81, flags2: Int = 0x5C): HeadsetColor? {
        val raw = ByteArray(37).also { it[0] = 0x0A; it[27] = c.toByte() }
        return HeadsetColor.read(raw, bytesOf(0x09, project, 0xAF, 0x63, 0x63, 0x05, 0x00, flags2))
    }

    @Test fun headsetColour() {
        assertEquals(HeadsetColor.STARLIGHT, color(6)) // both seen on real headphones
        assertEquals(HeadsetColor.BLUE, color(7))
        assertEquals(HeadsetColor.entries.toList(), (0..9).map { color(it) })
        assertNull(color(10)); assertNull(color(0xFF))
        assertNull(color(6, project = 0x05)) // in-ears
        assertNull(color(0, flags2 = 0x1C))
        assertEquals(HeadsetColor.GREEN, color(2, flags2 = 0x1C))
        assertNull(HeadsetColor.read(null, null))
    }
}
