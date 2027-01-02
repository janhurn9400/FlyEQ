package io.github.janhurn9400.flyeq.race

// Custom EQ slots stored on the buds ("Customize 1–4"), the way Flycc Android 2.0.29 saves them.
// HCI capture 2026-12-05, verified with tools/race_cli.py peq-save on both buds (docs/protocol.md).
// Mirror of RaceKit/PEQSlots.swift and tools/peq_slots.py.
//
// Per slot n (0…3), each NVKEY first to the partner bud (relay 0x0D01), then to the agent, every write preceded
// by 0x0A03 <data length>:
//   0xEF00+n  UI data (the bands as the editor shows them)
//   0xEF10+n  extra: 0x65+n, group 6+n, 44100, band count
//   0xE42C+n  coefficients: the 0x0E03 payload without its leading 00, 48 kHz block first
// A slot not yet in the PEQ group list 0xE402 is appended there. Then 0x09FD 00 <key> and 0x0900 00 00 <index>.
// 0xE430 ("slot 5") holds a flat system curve and is never written.

/** Swift's `rounded()`: half away from zero. */
internal fun roundHalfAway(v: Double): Double = if (v < 0) -Math.floor(-v + 0.5) else Math.floor(v + 0.5)

data class SlotKeys(val ui: Int, val extra: Int, val coef: Int)

data class GroupEntry(val path: Int, val key: Int)

object PEQSlots {
    const val COUNT = 4
    const val UI_BASE = 0xEF00
    const val EXTRA_BASE = 0xEF10
    const val COEF_BASE = 0xE42C
    const val GROUP_LIST = 0xE402

    /** Rate order Flycc uses for saved slots. */
    val rates: List<Double> = listOf(48000.0, 44100.0)

    /** Flycc's starting point for a custom EQ, also what "reset slot" writes: ten bands at 0 dB, Q 2. */
    val flatBands: List<PEQBand> =
        listOf(32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000).map { PEQBand(it.toDouble(), 0.0, 2.0) }

    /** Keys a group list may contain: the five factory presets, their path-1 variants and the custom slots. */
    internal val groupKeys: Set<Int> =
        ((0 until 5).map { 0xE410 + it } + listOf(0xE42A, 0xE42B) + (0 until COUNT).map { COEF_BASE + it }).toSet()

    fun keys(slot: Int): SlotKeys {
        require(slot in 0 until COUNT)
        return SlotKeys(UI_BASE + slot, EXTRA_BASE + slot, COEF_BASE + slot)
    }

    /** `0xEF00+n`: `01 00 00 00`, ten 18-byte records, one trailing `00`. Unused records: type `00 00 02`, rest 0. */
    fun uiData(bands: List<PEQBand>): ByteArray {
        var out = bytesOf(1, 0, 0, 0)
        for (i in 0 until AirohaPEQ.MAX_BANDS) {
            out += if (i < bands.size) {
                val b = bands[i]
                bytesOf(0, 1, 2) +
                    le32(roundHalfAway(b.frequency * 100).toLong()) +
                    le32(roundHalfAway(b.gain * 100).toLong()) +
                    le32((b.frequency / b.q * 100).toLong()) +
                    le16(roundHalfAway(b.q * 100).toInt()) +
                    bytesOf(0)
            } else {
                bytesOf(0, 0, 2) + ByteArray(15)
            }
        }
        return out + bytesOf(0)
    }

    /** Bands from `0xEF00+n`; null when the slot is empty or the layout is unknown. */
    fun decodeUI(d: ByteArray): List<PEQBand>? {
        if (d.size != 185 || !(d.u8(0) == 1 && d.u8(1) == 0 && d.u8(2) == 0 && d.u8(3) == 0)) return null
        val bands = mutableListOf<PEQBand>()
        for (i in 0 until AirohaPEQ.MAX_BANDS) {
            val r = 4 + 18 * i
            if (!(d.u8(r) == 0 && d.u8(r + 1) == 1 && d.u8(r + 2) == 2)) continue
            val hz = u32(d, r + 3).toDouble() / 100
            val gain = u32(d, r + 7).toInt().toDouble() / 100
            val q = d.u16(r + 15).toDouble() / 100
            bands += PEQBand(hz, gain, q)
        }
        return bands
    }

    /** `0xEF10+n`. */
    fun extraData(slot: Int, bandCount: Int): ByteArray =
        le32(0x65L + slot) + le32(6L + slot) + le32(44100) + le32(bandCount.toLong()) + bytesOf(0, 0)

    /**
     * `0xE42C+n`: the realtime payload without the leading 00, 48 kHz first. Flycc always stores master gain 0;
     * FlyEQ stores the level-matching gain it also sends live.
     */
    fun coefficientData(bands: List<PEQBand>, masterGain: Double = 0.0): ByteArray =
        AirohaPEQ.realtimePayload(bands, masterGain, rates).let { it.copyOfRange(1, it.size) }

    /** Group list: count u16, per group: entry count u16, per entry path u16 + key u16. Null when malformed. */
    fun parseGroupList(d: ByteArray): List<List<GroupEntry>>? {
        if (d.size < 2) return null
        var off = 2
        val groups = mutableListOf<List<GroupEntry>>()
        repeat(d.u16(0)) {
            if (off + 2 > d.size) return null
            val n = d.u16(off)
            off += 2
            if (off + 4 * n > d.size) return null
            groups += (0 until n).map { GroupEntry(d.u16(off + 4 * it), d.u16(off + 4 * it + 2)) }
            off += 4 * n
        }
        return if (off == d.size) groups else null
    }

    /** The group list with the slot's coefficient key appended (unchanged when it is already there). */
    fun groupList(current: ByteArray, addingSlot: Int): ByteArray? {
        val groups = parseGroupList(current)?.toMutableList() ?: return null
        val key = keys(addingSlot).coef
        if (groups.any { g -> g.any { it.key == key } }) return current
        groups += listOf(GroupEntry(0, key))
        var out = le16(groups.size)
        for (g in groups) {
            out += le16(g.size)
            for (e in g) out += le16(e.path) + le16(e.key)
        }
        return out
    }

    /** `0x0900` index (1-based) of the group holding the slot's coefficients, null when it is not in the list. */
    fun selectionIndex(groupList: ByteArray, slot: Int): Int? {
        val key = keys(slot).coef
        val i = parseGroupList(groupList)?.indexOfFirst { g -> g.any { it.key == key } } ?: return null
        return if (i < 0) null else i + 1
    }

    // ---- Outgoing guard

    /** Structure check for the slot frames, mirror of check_slot_frame() in tools/race_cli.py. Null = allowed. */
    internal fun check(id: Int, d: ByteArray, relayed: Boolean = false): String? {
        when (id) {
            RaceID.NVKEY_PREPARE ->
                return if (d.size == 2 && d.u16(0) in 1..1024) null else "invalid length"
            RaceID.EQ_CURRENT ->
                return if (d.size == 2 && d.u8(0) == 0 && d.u8(1) == 0) null else "invalid"
            RaceID.EQ_SELECT ->
                return if (!relayed && d.size == 3 && d.u8(0) == 0 && d.u8(1) == 0 && d.u8(2) in 1..9) null else "invalid"
            RaceID.PEQ_GROUP_APPLY ->
                return if (d.size == 3 && d.u8(0) == 0 &&
                    ((d.u16(1) - COEF_BASE) in 0 until COUNT || OldLayoutSlots.isCoefKey(d.u16(1)))) null else "invalid"
            RaceID.RELAY -> {
                if (relayed || d.size < 8) return "invalid relay"
                val innerBytes = d.copyOfRange(2, d.size)
                val inner = RaceFrame.decodeOrNull(innerBytes) ?: return "invalid relay"
                if (inner.type != RaceType.COMMAND || !inner.bytes.contentEquals(innerBytes)) return "invalid relay"
                if (inner.id == RaceID.NVKEY_READ && inner.payload.size == 4) return null
                if (inner.id !in setOf(RaceID.NVKEY_WRITE, RaceID.NVKEY_PREPARE, RaceID.PEQ_GROUP_APPLY)) {
                    return "relay: command not allowed"
                }
                return check(inner.id, inner.payload, relayed = true)
            }
            RaceID.NVKEY_WRITE -> {
                if (d.size < 3) return "too short"
                val key = d.u16(0)
                val data = d.copyOfRange(2, d.size)
                if (slotIndex(key, UI_BASE) != null) {
                    val bands = decodeUI(data)
                    val ok = bands != null && bands.isNotEmpty() && uiData(bands).contentEquals(data) &&
                        runCatching { AirohaPEQ.validate(bands) }.isSuccess
                    return if (ok) null else "invalid UI data"
                }
                slotIndex(key, EXTRA_BASE)?.let { slot ->
                    return if ((1..AirohaPEQ.MAX_BANDS).any { data.contentEquals(extraData(slot, it)) }) null
                    else "invalid extra data"
                }
                if (slotIndex(key, COEF_BASE) != null) {
                    return OutgoingGuard.checkRealtimePEQ(bytesOf(0) + data)?.let { "invalid coefficients: $it" }
                }
                if (key == GROUP_LIST) {
                    val groups = parseGroupList(data)
                    val ok = groups != null && groups.size in 5..9 && groups.all { g -> g.all { it.key in groupKeys } }
                    return if (ok) null else "invalid group list"
                }
                // Device name (Flycc rename): approved + verified with the CLI 2026-12-17 (docs/protocol.md).
                if (key in DeviceName.KEYS) return DeviceName.checkWrite(key, data)
                // Old layout (Max V3 TB): approved 2026-12-15 for the function test's save trial.
                val old = OldLayoutSlots.checkWrite(key, data)
                if (old is OldLayoutSlots.Verdict.Checked) return old.refusal
                // Max V3 TB bass fix: approved 2026-12-26, for Android 2026-12-29 (docs/protocol.md).
                if (key == MusicLimiter.NVKEY) return MusicLimiterFix.checkWrite(data)
                return "NVKEY 0x%04X not allowed".format(key)
            }
            else -> return "unknown"
        }
    }

    private fun slotIndex(key: Int, base: Int): Int? = if (key >= base && key - base < COUNT) key - base else null

    internal fun u32(d: ByteArray, i: Int): Long =
        (0 until 4).fold(0L) { acc, k -> acc or (d.u8(i + k).toLong() shl (8 * k)) }
}

/** What a custom slot on the buds holds. */
sealed class CustomSlotContent {
    /** Not in the group list: nothing was ever saved there. */
    object Empty : CustomSlotContent()

    /** Saved, all bands at 0 dB (also what "reset" writes): shown as free. */
    object Flat : CustomSlotContent()
    data class Bands(val bands: List<PEQBand>) : CustomSlotContent()

    /** Saved, but the UI data could not be read (another app's layout); still selectable. */
    object Unknown : CustomSlotContent()

    val isFree: Boolean get() = this == Empty || this == Flat
}

data class CustomSlot(
    /** 0…3 ("Customize 1–4"). */
    val index: Int,
    val content: CustomSlotContent,
    /** `0x0900` index, null when the slot is not in the group list. */
    val selection: Int?,
    /** Old layout only: the stored coefficients. The app recognises its own EQs by them. */
    val coef: ByteArray? = null,
) {
    override fun equals(other: Any?) = other is CustomSlot && index == other.index && content == other.content &&
        selection == other.selection && coef.contentEquals(other.coef)

    override fun hashCode() = (31 * index + (selection ?: 0)) * 31 + coef.contentHashCode()
}
