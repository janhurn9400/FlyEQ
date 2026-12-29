package io.github.janhurn9400.flyeq

import io.github.janhurn9400.flyeq.race.BudsError
import io.github.janhurn9400.flyeq.race.LogEntry
import io.github.janhurn9400.flyeq.race.MusicLimiterException
import io.github.janhurn9400.flyeq.race.MusicLimiterFix
import io.github.janhurn9400.flyeq.race.MusicLimiterReading
import io.github.janhurn9400.flyeq.race.MusicLimiterStep
import io.github.janhurn9400.flyeq.race.RaceFrame
import io.github.janhurn9400.flyeq.race.RaceID
import io.github.janhurn9400.flyeq.race.hexBytes
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import org.json.JSONObject

/**
 * The Max V3 TB bass fix from the app's side: what the headphones hold, the backup, and one write at a time
 * (`BudsSession.setMusicLimiter` does the writing, reads everything back and undoes a failure).
 * Mirror of FlyEQ/Sources/BassFix/BassFix.swift.
 */
class BassFix(private val model: AppModel, private val scope: CoroutineScope) {
    sealed interface Outcome {
        data class Done(val fixed: Boolean) : Outcome
        data class Failed(val why: String) : Outcome
    }

    data class State(
        /** Both cups as last read; null before the first read and after a disconnect. */
        val reading: MusicLimiterReading? = null,
        val isReading: Boolean = false,
        val readFailed: Boolean = false,
        /** An answer was missing and is asked for again. */
        val isRetrying: Boolean = false,
        /** A write runs: nothing else is sent meanwhile. */
        val isWriting: Boolean = false,
        val outcome: Outcome? = null,
        /** Written, but the headphones load the value only when they start. */
        val needsRestart: Boolean = false,
        /** The steps of this session's reads and writes, for the log. */
        val steps: List<LogEntry> = emptyList(),
    ) {
        val cups: MusicLimiterFix.State? = reading?.state

        /**
         * The headphones' own factory values. From the data itself: a cup with the fix is turned back by checksum, so
         * the fix can never end up in the backup.
         */
        val original: MusicLimiterReading? = reading?.let { r ->
            val a = MusicLimiterFix.versions(r.agent)
            val b = r.partner?.let(MusicLimiterFix::versions)
            if (a == null || b == null) null else MusicLimiterReading(a.original, b.original)
        }
    }

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state.asStateFlow()

    // ---- Backup

    private class Stored(
        val agent: ByteArray, val partner: ByteArray,
        /** Set while a write is on its way, so data torn by a broken connection can be replaced afterwards. */
        val writing: Boolean = false,
        /** The headphones that write went to ([AppModel.linkDeviceID], local only). */
        val device: String? = null,
    ) {
        fun with(writing: Boolean, device: String? = this.device) = Stored(agent, partner, writing, device)
    }

    private fun stored(store: CustomEQStore): Stored? = runCatching {
        val o = JSONObject(store.limiterBackup ?: return null)
        Stored(hexBytes(o.getString("agent"))!!, hexBytes(o.getString("partner"))!!, o.optBoolean("writing"),
            if (o.has("device")) o.getString("device") else null)
    }.getOrNull()

    /** False when it could not be stored for good. */
    private fun save(v: Stored, store: CustomEQStore): Boolean = store.saveLimiterBackup(JSONObject()
        .put("agent", plainHex(v.agent)).put("partner", plainHex(v.partner)).put("writing", v.writing)
        .apply { v.device?.let { put("device", it) } }.toString())

    /** The factory value to put back when a write of ours broke off and left unreadable data; else null. */
    private fun recovery(): ByteArray? {
        val reading = _state.value.reading ?: return null
        val s = stored(model.currentStore)?.takeIf { it.writing } ?: return null
        return MusicLimiterFix.recovery(MusicLimiterReading(s.agent, s.partner), s.device, reading, model.linkDeviceID())
    }

    /** Unknown data that came from a write of ours: going back is offered. */
    fun canRecover(): Boolean = _state.value.cups == MusicLimiterFix.State.UNKNOWN && recovery() != null

    /** Unknown data and a write that broke off, but these do not look like the headphones it broke off on. */
    fun brokeOffElsewhere(): Boolean = _state.value.cups == MusicLimiterFix.State.UNKNOWN &&
        stored(model.currentStore)?.writing == true && recovery() == null

    // ---- Warning

    /** The warning was read and its sentence typed for these earbuds (`BassFixWarning`). */
    var isUnlocked: Boolean
        get() = model.currentStore.bassFixUnlocked
        private set(v) { model.currentStore.bassFixUnlocked = v }

    fun unlock() { isUnlocked = true }

    // ---- Reading

    /** The earbuds are gone. Coming back may be the restart; what counts is read again. */
    fun disconnected() = _state.update {
        it.copy(reading = null, readFailed = false, needsRestart = it.needsRestart && it.isWriting,
            // "Done" asked for this restart.
            outcome = it.outcome.takeIf { o -> o !is Outcome.Done })
    }

    private var readJob: Job? = null

    /** Asked for while a read was running, e.g. connected again before the old one gave up. */
    private var readAgain = false

    fun read() {
        val s = _state.value
        if (s.isWriting || !model.buds.value.isReady) return
        if (s.isReading) { readAgain = true; return }
        _state.update { it.copy(isReading = true) }
        readJob = scope.launch {
            try {
                do {
                    readAgain = false
                    note("Reading 0xE106 from both cups")
                    try {
                        took(readData())
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        if (!readAgain) failedToRead()
                        note("Not read: $e")
                    }
                } while (readAgain && _state.value.reading == null && model.buds.value.isReady)
            } finally {
                _state.update { it.copy(isReading = false, isRetrying = false) }
            }
        }
    }

    private suspend fun readData(): MusicLimiterReading = try {
        model.readLimiterData { e ->
            _state.update { it.copy(isRetrying = true) }
            note("Reading again: ${e ?: "answer cut short"}")
        }
    } finally {
        _state.update { it.copy(isRetrying = false) }
    }

    private fun failedToRead() = _state.update { it.copy(reading = null, readFailed = model.buds.value.isReady) }

    /**
     * New data from the headphones. Two cups with known data are whole, whatever happened before: only then is a
     * broken-off write over. Kept any longer, the mark would offer to "repair" what another tool writes later.
     */
    private fun took(value: MusicLimiterReading) {
        _state.update { it.copy(reading = value, readFailed = false) }
        note("Read: ${value.agent.size} + ${value.partner?.size ?: 0} bytes, ${value.state}")
        val store = model.currentStore
        if (_state.value.original == null) return
        stored(store)?.takeIf { it.writing }?.let { save(it.with(writing = false), store) }
    }

    // ---- Writing

    /** The page opens: an old result is no news any more. */
    fun clearOutcome() = _state.update { if (it.isWriting) it else it.copy(outcome = null) }

    /** Runs on the app's scope, not the screen's: leaving the page does not cut a write off. */
    fun write(fixed: Boolean) {
        val s = _state.value
        if (s.isWriting || s.isReading || !model.hasBassLimiter() || !model.buds.value.isReady || !isUnlocked) return
        _state.update { it.copy(isWriting = true, outcome = null) }
        scope.launch {
            // From here nothing new is sent; what is already on its way (a slot, a live curve) has to be through first.
            model.session.setExclusive(true)
            try {
                for (i in 0 until 100) { if (model.isSendingCommands()) delay(100) else break }
                if (model.isSendingCommands() || !model.buds.value.isReady) {
                    _state.update { it.copy(outcome = Outcome.Failed(model.text(R.string.bf_busy))) }
                    return@launch
                }
                performWrite(fixed)
            } finally {
                model.session.setExclusive(false)
                _state.update { it.copy(isWriting = false) }
            }
            // Also after a failure: a curve that was held back meanwhile goes out now.
            model.limiterWritten((_state.value.outcome as? Outcome.Done)?.fixed)
        }
    }

    private suspend fun performWrite(fixed: Boolean) {
        val store = model.currentStore
        val device = model.linkDeviceID()
        note(if (fixed) "Bass fix: writing to both ear cups" else "Bass fix: going back to the factory value")
        try {
            val now = model.session.setMusicLimiter(fixed, recovery(), backup = { keepBackup(it, store, device) }) { note(it.logText()) }
            took(now)
            _state.update { it.copy(needsRestart = true, outcome = Outcome.Done(fixed)) }
        } catch (e: Exception) {
            note("Failed: $e")
            _state.update { it.copy(outcome = Outcome.Failed(message(e))) }
            try { took(readData()) } catch (_: Exception) { failedToRead() }
        }
    }

    /**
     * Runs before the first write; if it throws, nothing is written. A kept backup is never replaced by anything but
     * another complete factory value.
     */
    private fun keepBackup(before: MusicLimiterReading, store: CustomEQStore, device: String?) {
        val a = MusicLimiterFix.versions(before.agent)
        val b = before.partner?.let(MusicLimiterFix::versions)
        val value = if (a != null && b != null) Stored(a.original, b.original, writing = true, device = device)
            else stored(store)?.with(writing = true, device = device) ?: return
        if (!save(value, store)) throw BudsError.VerificationFailed("backup not stored")
    }

    private fun note(text: String) =
        _state.update { it.copy(steps = it.steps + LogEntry(System.currentTimeMillis(), LogEntry.Direction.INFO, text, ByteArray(0))) }

    private fun message(e: Exception): String = when ((e as? MusicLimiterException)?.reason) {
        MusicLimiterException.Reason.UNKNOWN_DATA -> model.text(R.string.bf_err_unknown)
        MusicLimiterException.Reason.CUP_MISSING -> model.text(R.string.bf_err_cup)
        MusicLimiterException.Reason.UNDONE -> model.text(R.string.bf_err_undone)
        MusicLimiterException.Reason.UNFINISHED -> model.text(R.string.bf_err_unfinished)
        null -> model.message(e)
    }

    companion object {
        private val limiterIDs = setOf(RaceID.NVKEY_READ, RaceID.NVKEY_WRITE, RaceID.NVKEY_PREPARE, RaceID.RELAY, RaceID.TARGETS)

        fun plainHex(v: ByteArray) = v.joinToString("") { "%02X".format(it.toInt() and 0xFF) }

        /**
         * Everything about the limiter since the page was first opened: the steps, and the frames that read or write the
         * headphones' memory. [everything]: the whole session log with the steps in between.
         */
        fun log(steps: List<LogEntry>, session: List<LogEntry>, everything: Boolean): List<LogEntry> {
            if (everything) return (steps + session).sortedBy { it.time }
            val start = steps.firstOrNull()?.time ?: return emptyList()
            return (steps + session.filter { e -> e.time >= start && RaceFrame.decodeOrNull(e.bytes)?.id in limiterIDs }).sortedBy { it.time }
        }

        /** The factory values as a text file: no names, no addresses. [known] false: whatever these headphones hold. */
        fun backupText(value: MusicLimiterReading, known: Boolean): String = """
            FlyEQ ${if (known) "backup" else "report"}: music limiter, NVKEY 0xE106, Max V3 TB
            ${if (known) "Factory values" else "Unknown values as read"}, ${value.agent.size} bytes per ear cup, saved ${java.time.LocalDate.now()}

            Connected cup
            ${plainHex(value.agent)}

            Other cup
            ${plainHex(value.partner ?: ByteArray(0))}

        """.trimIndent()

        /** English like the rest of the log: it ends up in reports. */
        private fun MusicLimiterStep.logText(): String {
            val cup = if (connected == true) "connected cup" else "other cup"
            return when (kind) {
                MusicLimiterStep.Kind.READING -> "Reading 0xE106 from both cups"
                MusicLimiterStep.Kind.BACKED_UP -> "Backup kept"
                MusicLimiterStep.Kind.ALREADY_THERE -> "Already there: $cup"
                MusicLimiterStep.Kind.WRITING -> "Writing 960 bytes: $cup"
                MusicLimiterStep.Kind.READ_BACK -> "Read back, identical: $cup"
                MusicLimiterStep.Kind.UNDOING -> "Something failed, putting the previous values back"
                MusicLimiterStep.Kind.UNDONE -> "Both cups hold their previous values"
                MusicLimiterStep.Kind.FINISHED -> "Both cups checked, done"
            }
        }
    }
}
