package io.github.janhurn9400.flyeq.race

import java.security.MessageDigest

/**
 * The Max V3 TB bass fix, as pure data: what is in NVKEY `0xE106` and what it becomes. [BudsSession.setMusicLimiter]
 * writes it (approved by the maintainer 2026-12-26 for iPhone and Mac, 2026-12-29 for Android: this key, this change
 * and the way back, nothing else); [OutgoingGuard] lets only the two values through that [cup] recognises.
 * Mirror of RaceKit's MusicLimiterFix.swift.
 *
 * The fix raises the limit of the music compressor's stage 0 to full scale: the four levels at `0x44…0x53`, 16 of
 * 960 bytes. Everything else stays the earbuds' own data. Because the originals are known by checksum, a fixed value
 * can be turned back exactly, even without the backup.
 */
object MusicLimiterFix {
    internal val range = 0x44 until 0x54

    /** Four times 0 dB (2^27, u32 LE). */
    private val raised = ByteArray(16) { if (it % 4 == 3) 8 else 0 }

    /** A factory value we have seen and tested, known by its checksum and the 16 bytes the fix replaces. */
    internal class Original(val sha256: String, val limits: ByteArray)

    /** Max V3 TB, both cups (H25, read 2026-12-25). */
    internal val known = listOf(
        Original("0ee120c8ca2bf5b90e4e56f3f28c2f54ee1c049cd4fcbfd10aee6250aec8ec13", hexBytes("cfac7f04e98fa40048885100cfac7f04")!!),
    )

    /** Only the module's own tests put made-up data here; nothing in the app can change it. */
    @Volatile internal var originals = known

    /** What one cup holds. */
    enum class Cup {
        ORIGINAL, FIXED,
        /** Another firmware, another tool's file, or a damaged read: only looked at, never changed. */
        UNKNOWN
    }

    /** Both cups together. */
    enum class State {
        /** Factory values on both: can be backed up, then fixed. */
        ORIGINAL,
        /** The fix on both: only going back is offered, and what is there is never taken as a backup. */
        FIXED,
        /** One cup each way, after an interrupted write: finish it or go back. */
        MIXED,
        UNKNOWN,
        /** The second cup did not answer. */
        ONE_CUP_MISSING
    }

    /** Both versions of a known value. */
    class Versions(val original: ByteArray, val fixed: ByteArray)

    fun cup(value: ByteArray): Cup = when {
        value.size != MusicLimiter.LENGTH -> Cup.UNKNOWN
        originals.any { it.sha256 == checksum(value) } -> Cup.ORIGINAL
        restored(value) != null -> Cup.FIXED
        else -> Cup.UNKNOWN
    }

    internal fun state(agent: Cup, partner: Cup?): State = when {
        partner == null -> State.ONE_CUP_MISSING
        agent == Cup.UNKNOWN || partner == Cup.UNKNOWN -> State.UNKNOWN
        agent != partner -> State.MIXED
        else -> if (agent == Cup.ORIGINAL) State.ORIGINAL else State.FIXED
    }

    /** The cup's own value with the fix in it; null unless it is a known original. */
    fun applied(value: ByteArray): ByteArray? {
        if (cup(value) != Cup.ORIGINAL) return null
        return value.copyOf().also { raised.copyInto(it, range.first) }
    }

    /** The factory value a fixed one was made from, checked against its checksum; null for anything else. */
    fun restored(value: ByteArray): ByteArray? {
        if (value.size != MusicLimiter.LENGTH || !value.copyOfRange(range.first, range.last + 1).contentEquals(raised)) return null
        return originals.firstNotNullOfOrNull { o ->
            value.copyOf().also { o.limits.copyInto(it, range.first) }.takeIf { checksum(it) == o.sha256 }
        }
    }

    enum class Role {
        /** From this input level on the stage works. */
        THRESHOLD,
        /** What it lets out for a full-scale input. */
        OUTPUT,
        /** Another level of the same stage; its exact role is not decoded. */
        UNDECODED
    }

    /** One level the fix changes (u32 LE), for showing it in the raw data. */
    data class Field(val offset: Int, val role: Role) {
        fun levelDB(value: ByteArray): Double? = MusicLimiter.level(value, offset)
    }

    val fields = listOf(Field(0x44, Role.THRESHOLD), Field(0x48, Role.UNDECODED), Field(0x4C, Role.UNDECODED), Field(0x50, Role.OUTPUT))

    /** Both versions of a known value, whichever of the two it is; null for unknown data. */
    fun versions(value: ByteArray): Versions? = when (cup(value)) {
        Cup.ORIGINAL -> applied(value)?.let { Versions(value, it) }
        Cup.FIXED -> restored(value)?.let { Versions(it, value) }
        Cup.UNKNOWN -> null
    }

    /**
     * Checked again before every write, whatever the app shows: a chip the Max V3 TB is built with, and headphones that
     * do not say they are another model. The checksum does not tell the models apart: the Max V3P holds the same bytes.
     */
    internal fun fits(chipName: String?, firmware: String?, info: ByteArray?): Boolean =
        CloneModels.candidates(chipName).any { it.id == MusicLimiter.MODEL } &&
            MusicLimiter.isOffered(MusicLimiter.MODEL, CloneModels.detect(chipName, firmware, info)?.id)

    /**
     * The factory value that may replace unreadable data after a write of ours broke off, else null. Only on the
     * headphones it broke off on: the same link id, or (paired again) one cup that still holds known data. Only one cup
     * is written at a time, so the other one is whole.
     */
    fun recovery(backup: MusicLimiterReading, brokeOffOn: String?, now: MusicLimiterReading, device: String?): ByteArray? {
        if (backup.partner == null || !backup.agent.contentEquals(backup.partner) || cup(backup.agent) != Cup.ORIGINAL) return null
        val partner = now.partner ?: return null
        val sameLink = brokeOffOn != null && brokeOffOn == device
        if (!sameLink && cup(now.agent) == Cup.UNKNOWN && cup(partner) == Cup.UNKNOWN) return null
        return backup.agent
    }

    /** For [OutgoingGuard]: null when `0xE106` may be written with this value. */
    internal fun checkWrite(data: ByteArray): String? =
        if (cup(data) == Cup.UNKNOWN) "music limiter: neither the known factory value nor the bass fix" else null

    internal fun checksum(value: ByteArray): String = MessageDigest.getInstance("SHA-256").digest(value).joinToString("") { "%02x".format(it.toInt() and 0xFF) }
}

/** `0xE106` of both cups as read, for the backup file. [partner] is null when only one cup answers. */
class MusicLimiterReading(val agent: ByteArray, val partner: ByteArray?) {
    val state: MusicLimiterFix.State
        get() = MusicLimiterFix.state(MusicLimiterFix.cup(agent), partner?.let(MusicLimiterFix::cup))

    override fun equals(other: Any?) = other is MusicLimiterReading && agent.contentEquals(other.agent) &&
        (partner?.contentEquals(other.partner) ?: (other.partner == null))

    override fun hashCode() = 31 * agent.contentHashCode() + partner.contentHashCode()
}

/** Why the bass fix was not (fully) written. */
class MusicLimiterException(val reason: Reason) : Exception("music limiter: $reason") {
    enum class Reason {
        /** Not the known factory value and not the fix: nothing was written. */
        UNKNOWN_DATA,
        /** The second cup did not answer: nothing was written. */
        CUP_MISSING,
        /** Something failed; both cups hold what they held before. */
        UNDONE,
        /** Something failed and the cups could not be put back; read again and repair. */
        UNFINISHED
    }
}

/** What is happening, for the live log. [connected]: the cup the phone is connected to (null: both). */
data class MusicLimiterStep(val kind: Kind, val connected: Boolean? = null) {
    enum class Kind { READING, BACKED_UP, ALREADY_THERE, WRITING, READ_BACK, UNDOING, UNDONE, FINISHED }
}
