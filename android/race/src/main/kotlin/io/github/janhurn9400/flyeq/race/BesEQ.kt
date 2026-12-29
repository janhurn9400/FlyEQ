package io.github.janhurn9400.flyeq.race

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.coroutines.CoroutineContext

/**
 * A freely adjustable EQ on BES2600 earbuds. Mirror of RaceKit's `BESEQ`. The custom EQ is read and backed up, every
 * change is built on that backup, passes [Bes.Guard.checkEQ], and is read back and compared. Values the earbuds take
 * differently are undone at once. Knows nothing of Bluetooth, so the tests can run it against simulated earbuds.
 */
class BesEQ internal constructor(
    stored: Backup?,
    /** Keeps the backup on the device; false when that failed (then nothing is written). */
    private val store: (Backup) -> Boolean,
    private val compute: CoroutineContext = Dispatchers.Default,
    private val send: suspend (ByteArray) -> Reply,
) {
    /** [accepted]: the Bluetooth acknowledgement (null = no word). */
    class Reply(val bytes: ByteArray?, val accepted: Boolean?)

    /** Kept on the device, frames as hex. */
    data class Backup(
        val original: String,
        /**
         * What the earbuds may hold because of us: the EQ before the last write, the one written, and any odd value they
         * reported after it. Anything else came from somewhere else and is not overwritten unasked.
         */
        val ours: List<String> = emptyList(),
        /** EQs from somewhere else that the user replaced, newest last. Only kept so nothing is lost. */
        val replaced: List<String> = emptyList(),
    ) {
        internal fun knows(eq: ByteArray) = eq.key().let { it == original || it in ours }
        internal fun replacing(eq: String) = replaced.filter { it != eq }.plus(eq).takeLast(5)
        val originalBytes: ByteArray get() = original.unhex()
    }

    /** ORIGINAL: the backed up EQ; CHANGED: one of ours; OTHER_EQ: neither, nothing was written. */
    enum class Opened { ORIGINAL, CHANGED, OTHER_EQ, UNREADABLE, UNSUPPORTED, NOT_SAVED }

    sealed interface Applied {
        /** Taken over exactly. [share] below 1: the change was scaled down to stay as loud as before. */
        data class Done(val share: Double) : Applied
        /** The earbuds kept the EQ they had. */
        data object NotTaken : Applied
        /** They reported other values; the original was written back. */
        data class Differs(val restored: Boolean) : Applied
        /** No answer after the write. */
        data object Lost : Applied
        /** Not possible within the limits, nothing was written. */
        data object Refused : Applied
    }

    enum class Restored { RESTORED, OTHER_EQ, UNREADABLE, FAILED }

    /** One write for the report. */
    class Step(val sent: ByteArray, val answer: ByteArray?, val readBack: ByteArray?)

    var backup: Backup? = stored
        private set
    /** The EQ the earbuds reported last. */
    var current: ByteArray? = null
        private set
    val steps = ArrayDeque<Step>()
    private var writing = false

    /** Reads the EQ twice and saves it, or picks up the backup of an earlier connection. */
    suspend fun open(): Opened {
        val now = readEQ() ?: return Opened.UNREADABLE
        if (readEQ()?.contentEquals(now) != true) return Opened.UNREADABLE
        current = now
        if (backup != null) return holds
        if (Bes.tunable(now) == null) return Opened.UNSUPPORTED
        return if (save(Backup(now.key()))) Opened.ORIGINAL else Opened.NOT_SAVED
    }

    /** What the earbuds hold, as last read. */
    val holds: Opened
        get() {
            val backup = backup ?: return Opened.UNREADABLE
            val now = current ?: return Opened.UNREADABLE
            return if (now.key() == backup.original) Opened.ORIGINAL else if (backup.knows(now)) Opened.CHANGED else Opened.OTHER_EQ
        }

    /** Reads the EQ again (another device or app may have changed it). */
    suspend fun recheck() {
        if (writing) return
        val now = readEQ() ?: return
        if (!writing) current = now
    }

    /** The EQ the earbuds hold becomes the one FlyEQ builds on and goes back to (the user's choice). */
    fun adoptCurrent(): Boolean {
        val old = backup ?: return false
        val now = current?.takeIf { Bes.tunable(it) != null } ?: return false
        return save(Backup(now.key(), replaced = old.replacing(old.original)))
    }

    /** Sends the original EQ with [changes] on top. An EQ from somewhere else stays, unless [force] (the user's choice). */
    suspend fun apply(changes: List<PEQBand>, force: Boolean = false): Applied {
        val saved = backup ?: return Applied.Refused
        val before = current ?: return Applied.Refused
        val original = saved.originalBytes
        val known = saved.knows(before)
        if (!known && !force) return Applied.Refused
        val tuned = withContext(compute) { Bes.tuned(original, changes) } ?: return Applied.Refused
        if (tuned.reply.contentEquals(before)) return Applied.Done(tuned.share)
        val frame = Bes.setFrame(tuned.reply) ?: return Applied.Refused
        val allowed = if (tuned.reply.contentEquals(original)) Bes.Guard.checkWriteBack(frame, original) else Bes.Guard.checkEQ(frame, original)
        val next = Backup(saved.original, listOf(before.key(), tuned.reply.key()).filter { it != saved.original },
            if (known) saved.replaced else saved.replacing(before.key()))
        if (!allowed || !save(next)) return Applied.Refused
        repeat(2) {
            val now = write(frame) ?: return Applied.Lost
            if (now.contentEquals(tuned.reply)) return Applied.Done(tuned.share)
            if (!now.contentEquals(before)) {
                // Remembered even when it cannot be stored: the original has to come back now.
                backup = next.copy(ours = next.ours + now.key()).also { store(it) }
                return Applied.Differs(restore() == Restored.RESTORED)
            }
        }
        return Applied.NotTaken
    }

    /** Writes the original back. An EQ from somewhere else stays, unless [force] (the user's choice). */
    suspend fun restore(force: Boolean = false): Restored {
        val saved = backup ?: return Restored.FAILED
        val original = saved.originalBytes
        val frame = Bes.setFrame(original)?.takeIf { Bes.Guard.checkWriteBack(it, original) } ?: return Restored.FAILED
        var now = readEQ() ?: return Restored.UNREADABLE
        current = now
        if (!saved.knows(now)) {
            if (!force) return Restored.OTHER_EQ
            if (!save(saved.copy(replaced = saved.replacing(now.key())))) return Restored.FAILED
        }
        repeat(2) { if (!now.contentEquals(original)) now = write(frame) ?: return Restored.FAILED }
        if (!now.contentEquals(original)) return Restored.FAILED
        save(Backup(saved.original, replaced = backup!!.replaced))
        return Restored.RESTORED
    }

    private fun save(new: Backup): Boolean {
        if (!store(new)) return false
        backup = new
        return true
    }

    private suspend fun write(frame: ByteArray): ByteArray? {
        writing = true
        try {
            val answer = send(frame).bytes
            val now = readEQ()
            if (now != null) current = now
            if (steps.size >= 20) steps.removeFirst()
            steps.addLast(Step(frame, answer, now))
            return now
        } finally {
            writing = false
        }
    }

    /** The EQ reply, asked for a second time when the first answer is no valid EQ. */
    private suspend fun readEQ(): ByteArray? {
        repeat(2) {
            val bytes = send(Bes.Read.CustomEq.frame).bytes
            if (bytes != null && Bes.parseEq(bytes) != null && bytes[3].toInt() == 0x32) return bytes
        }
        return null
    }
}

/** A frame as the backup stores it. */
internal fun ByteArray.key() = joinToString("") { "%02X".format(it) }
internal fun String.unhex() = ByteArray(length / 2) { substring(it * 2, it * 2 + 2).toInt(16).toByte() }
