package io.github.janhurn9400.flyeq.race

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlin.coroutines.CoroutineContext

/**
 * One open connection to BES2600 earbuds as [BudsSession] uses it: battery, switches and the EQ. Mirror of RaceKit's
 * `BESControl`. Knows nothing of Bluetooth, so the tests and the demo run it against simulated earbuds. Every frame
 * passes [Bes.Guard] first. Runs on one thread.
 */
class BesControl(
    writable: Set<Bes.Setting> = emptySet(),
    /** The backup of the earbuds' own EQ, kept by the app per pair. */
    stored: BesEQ.Backup?,
    store: (BesEQ.Backup) -> Boolean,
    compute: CoroutineContext = Dispatchers.Default,
    private val send: suspend (ByteArray) -> BesEQ.Reply,
) {
    /** Switches this build may change; the rest is only shown. */
    val writable: Set<Bes.Setting> = writable.filter { it.isApproved }.toSet()
    val eq = BesEQ(stored, store, compute) { exchange(it) }
    var state: Bes.State? = null
        private set
    internal var opened = BesEQ.Opened.UNREADABLE
        private set

    /** The earbuds reported something changed (a press on the earbuds, a new battery level). */
    internal var onChange: (() -> Unit)? = null
    internal var onLog: ((LogEntry.Direction, String, ByteArray) -> Unit)? = null
    private var lastState: ByteArray? = null

    /** One command after the other: the replies carry no number. */
    private val lock = Mutex()

    /** Battery and switches, with the one getter that reports them all. */
    internal suspend fun readState(): Bes.State? {
        val reply = exchange(Bes.Read.SupportedFunctions.frame).bytes ?: return null
        val new = Bes.State.parse(reply) ?: return null
        // Asked every few seconds: only changes go into the log.
        if (lastState?.contentEquals(reply) != true) onLog?.invoke(LogEntry.Direction.RX, "BES state", reply)
        lastState = reply
        state = new
        return new
    }

    /** One getter for the diagnostics report. */
    internal suspend fun read(read: Bes.Read): ByteArray? = exchange(read.frame).bytes

    /** Reads and backs up the EQ on the first call, later looks whether somebody else changed it. */
    internal suspend fun readEQ() {
        if (eq.current == null) opened = eq.open() else eq.recheck()
    }

    /** An EQ that is backed up and that FlyEQ can build on. */
    internal val hasEQ: Boolean get() = eq.backup != null && eq.current != null

    /** Changes one switch and reads it back. The value before is known ([state]), so it can always be set again. */
    internal suspend fun set(setting: Bes.Setting, value: Int, check: (Bes.State) -> Boolean) {
        val frame = setting.frame(value)
        if (setting !in writable || !Bes.Guard.checkSetting(frame)) throw BudsError.Blocked("not tested on BES2600 yet")
        if (state == null) throw BudsError.Timeout
        val reply = exchange(frame).bytes
        onLog?.invoke(LogEntry.Direction.TX, "BES $setting → $value", frame)
        onLog?.invoke(LogEntry.Direction.RX, if (reply == null) "BES no answer" else "BES answer", reply ?: ByteArray(0))
        for (attempt in 0 until 4) {
            if (attempt > 0) delay(250)
            if (readState()?.let(check) == true) return
        }
        throw if (reply == null) BudsError.Timeout else BudsError.VerificationFailed("Setting not applied")
    }

    /** Something came in unasked. `22`–`25`: a switch changed (Phoenix app); `21`: battery. */
    fun received(frame: ByteArray) {
        if (frame.size > 3 && frame[3].toInt() in 0x21..0x25) onChange?.invoke()
    }

    private suspend fun exchange(frame: ByteArray): BesEQ.Reply {
        if (!Bes.Guard.allows(frame, eq.backup?.originalBytes)) {
            onLog?.invoke(LogEntry.Direction.INFO, "BES frame blocked", frame)
            return BesEQ.Reply(null, null)
        }
        return lock.withLock { send(frame) }
    }

    companion object { const val CHIP_NAME = "BES2600" }
}
