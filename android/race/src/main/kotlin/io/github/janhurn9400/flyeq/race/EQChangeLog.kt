package io.github.janhurn9400.flyeq.race

import java.util.UUID

/** One wish applied to an EQ with "Describe a change". */
data class EQChange(
    val id: String = UUID.randomUUID().toString(),
    val date: Long = System.currentTimeMillis(),
    /** What the user wrote. */
    val text: String,
    /** The wish was German: its summary is shown in the same language. */
    val german: Boolean = false,
    val edits: List<EQTuner.Edit>,
    /** 1 = as suggested, lower gentler, higher stronger. */
    val strength: Double = 1.0,
    val isOn: Boolean = true,
    /** Bands that give "more bass" next to the bass peak instead of on it ([BassRoom]); null: the plain lift. Set by [EQChangeLog]. */
    val fill: List<PEQBand>? = null,
) {
    /** What it adds to the curve now (nothing while it is off). */
    internal val bands: List<PEQBand>
        get() = if (!isOn) emptyList() else edits.flatMap { e -> if (e.isMoreBass) fill ?: listOf(plain(e)) else listOf(plain(e)) }

    /** The plain "more bass" lift, if the change has one. */
    internal val bassLift: PEQBand? get() = edits.firstOrNull { it.isMoreBass }?.let(::plain)

    private fun plain(e: EQTuner.Edit) =
        PEQBand(e.target.centerHz, (e.gainDB * strength).coerceIn(-12.0, 12.0), e.qValue).clamped

    companion object {
        const val STRENGTH_MIN = 0.4
        const val STRENGTH_MAX = 1.7
    }
}

private val EQTuner.Edit.isMoreBass: Boolean get() = target == EQTuner.Target.BASS && direction == EQTuner.Direction.BOOST

/**
 * The described changes of one EQ, oldest first. Each can be turned off, made gentler or stronger, reworded or removed
 * later, on its own. While the curve is only made of them it is built again from the curve before the first one, so
 * turning everything off gives that back exactly. Once the user changed the curve by hand, only the difference a
 * change makes is taken out or put in, and the user's own work stays.
 *
 * Immutable (the EQs live in a StateFlow); mirror of RaceKit's EQChangeLog.swift.
 *
 * [origin]: the curve before the first change. [result]: the curve the changes gave last. [editedByHand]: the curve
 * was changed by hand since.
 */
data class EQChangeLog(
    val origin: List<PEQBand>,
    val changes: List<EQChange> = emptyList(),
    val result: List<PEQBand> = origin,
    val editedByHand: Boolean = false,
) {
    val hasActive: Boolean get() = changes.any { it.isOn }
    fun isEditedByHand(bands: List<PEQBand>): Boolean = editedByHand || bands != result

    /**
     * Changes the list and returns the new log and the curve that goes with it ([result]); [bands] is the curve now.
     * [room] (Clean Bass is on): new or changed "more bass" fills in next to the bass peak first. Changes nobody
     * touched stay as they are.
     */
    fun update(bands: List<PEQBand>, room: BassRoom? = null, change: (List<EQChange>) -> List<EQChange>): EQChangeLog {
        val before = changes.flatMap { it.bands }
        val next = change(changes).toMutableList()
        for (i in next.indices) {
            val new = next[i]
            val same = changes.firstOrNull { it.id == new.id }
            if (same != null && same.edits == new.edits && same.strength == new.strength) continue
            next[i] = new.copy(fill = null)
            val lift = if (room != null && new.isOn) new.bassLift else null
            if (room == null || lift == null) continue
            val others = next.filterIndexed { j, _ -> j != i }.flatMap { it.bands }
            val now = PEQFit.targetDB(null, bands)
            val gone = PEQFit.targetDB(null, before)
            val rest = PEQFit.targetDB(null, others)
            next[i] = next[i].copy(fill = room.fill(lift, DoubleArray(now.size) { now[it] - gone[it] + rest[it] }, bands))
        }
        var start = origin
        while (next.size > MAX_CHANGES) start = applying(next.removeAt(0).bands, start)
        val byHand = isEditedByHand(bands)
        val curve = if (byHand) shifting(bands, before, next.flatMap { it.bands })
        else next.fold(start) { b, c -> applying(c.bands, b) }
        return EQChangeLog(start, next.toList(), curve, byHand)
    }

    companion object {
        const val MAX_CHANGES = 20

        private fun applying(added: List<PEQBand>, bands: List<PEQBand>): List<PEQBand> = if (added.isEmpty()) bands
            else PEQFit.adding(added, if (bands.all { it.gain == 0.0 }) emptyList() else bands).map { it.clamped }

        private fun shifting(bands: List<PEQBand>, old: List<PEQBand>, new: List<PEQBand>): List<PEQBand> {
            val gone = old.toMutableList()
            val come = new.filterNot { gone.remove(it) }
            val out = bands.toMutableList()
            val add = mutableListOf<PEQBand>()
            // A band that is still there is taken out; one the user moved is balanced by its opposite.
            for (b in gone) if (!out.remove(b)) add += b.opposite
            for (b in come) if (!out.remove(b.opposite)) add += b
            return if (add.isEmpty()) out else PEQFit.adding(add, out).map { it.clamped }
        }
    }
}

/** Takes away what the band gives: peaking bands with the same gain up and down cancel out. */
private val PEQBand.opposite: PEQBand get() = copy(gain = -gain)
