package io.github.janhurn9400.flyeq.race

/**
 * Custom EQ slots on the old PEQ layout (AB1562 / AB155x, e.g. the Max V3 TB), as the Airoha SDK saves them
 * (AirReps156X libpeq: MgrPeqData, PeqStageSaveCoef, PeqStageUpdatePeqSubset; docs/protocol.md → Max V3 TB).
 * Mirror of RaceKit's OldLayoutSlots.swift.
 *
 * Slot i (0…3): coefficients 0xF27C + i (the 0x0E03 payload without its leading 00, same block layout as the factory
 * keys 0xF260 + n). The slot is appended to the group list 0xF234 (the A2DP subset 0xF233 points to), then
 * 0x09FD 00 <key> and 0x0900 00 00 <index>. Approved by the maintainer 2026-12-15 for the function test's save trial
 * on the Max V3 TB, 2026-12-26 for "Save to earbuds" (both cups, verified on the headphones with the Mac) and 2026-12-29
 * for Android in the same scope.
 */
object OldLayoutSlots {
    const val COUNT = 4
    const val COEF_BASE = 0xF27C
    const val GROUP_LIST = 0xF234

    /** What an unused slot reads as on the Max V3 TB (one zero byte); the trial writes it back when it undoes itself. */
    val EMPTY: ByteArray = bytesOf(0)

    /** Keys a group list may contain: the factory curves 0xF260…0xF265 and the custom slots. */
    private val groupKeys: Set<Int> = (0 until 6).map { 0xF260 + it }.toSet() + (0 until COUNT).map { COEF_BASE + it }

    fun coefKey(slot: Int): Int {
        require(slot in 0 until COUNT)
        return COEF_BASE + slot
    }

    /** 1-based `0x0900` index of the group holding this slot's coefficients, null when it is not in the list. */
    fun selectionIndex(groupList: ByteArray, slot: Int): Int? {
        val key = coefKey(slot)
        return PEQSlots.parseGroupList(groupList)?.indexOfFirst { g -> g.any { it.key == key } }?.takeIf { it >= 0 }?.plus(1)
    }

    internal fun isCoefKey(key: Int): Boolean = key - COEF_BASE in 0 until COUNT

    /**
     * Partner (second cup) address in a `0x0D00` answer. The Max's answer is a list of 2-byte link addresses led by a
     * `00 00` header, e.g. `00 00 [..] 05 07 03 05`; the relay destination is the second-to-last pair, not the first
     * (which is the header). Null when the answer names only one cup.
     */
    fun partner(targets: ByteArray): ByteArray? {
        if (targets.size < 4) return null
        return targets.copyOfRange(targets.size - 4, targets.size - 2).takeUnless { it.contentEquals(bytesOf(0, 0)) }
    }

    /** The slot's coefficients: the live `0x0E03` payload without its leading 00, in the rate order the Max accepts. */
    fun coefficientData(bands: List<PEQBand>, masterGain: Double = 0.0): ByteArray =
        AirohaPEQ.realtimePayload(bands, masterGain).let { it.copyOfRange(1, it.size) }

    /**
     * The group list with the slot appended as a group of its own (path 0), and the slot's 1-based `0x0900` index.
     * Null when the list is malformed or already holds the slot.
     */
    fun groupList(current: ByteArray, addingSlot: Int): Pair<ByteArray, Int>? {
        val groups = PEQSlots.parseGroupList(current)?.toMutableList() ?: return null
        val key = coefKey(addingSlot)
        if (groups.any { g -> g.any { it.key == key } }) return null
        groups += listOf(GroupEntry(0, key))
        return encode(groups) to groups.size
    }

    /** The group list with the slot's group removed (freeing it), null when it is malformed or that would empty it. */
    fun groupListRemoving(current: ByteArray, slot: Int): ByteArray? {
        val key = coefKey(slot)
        val groups = PEQSlots.parseGroupList(current)?.filterNot { g -> g.any { it.key == key } } ?: return null
        return if (groups.isEmpty()) null else encode(groups)
    }

    private fun encode(groups: List<List<GroupEntry>>): ByteArray {
        var out = le16(groups.size)
        for (g in groups) {
            out += le16(g.size)
            for (e in g) out += le16(e.path) + le16(e.key)
        }
        return out
    }

    /** Result of checking a `0x0A01` write to an old-layout key. */
    internal sealed interface Verdict {
        data object NotOldLayout : Verdict
        data class Checked(val refusal: String?) : Verdict
    }

    internal fun checkWrite(key: Int, data: ByteArray): Verdict {
        if (isCoefKey(key)) {
            if (data.contentEquals(EMPTY)) return Verdict.Checked(null)
            return Verdict.Checked(OutgoingGuard.checkRealtimePEQ(bytesOf(0) + data)?.let { "invalid coefficients: $it" })
        }
        if (key == GROUP_LIST) {
            val groups = PEQSlots.parseGroupList(data)
            val ok = groups != null && groups.size in 1..8 &&
                groups.all { it.size == 1 && it[0].path == 0 && it[0].key in groupKeys }
            return Verdict.Checked(if (ok) null else "invalid group list")
        }
        return Verdict.NotOldLayout
    }
}
