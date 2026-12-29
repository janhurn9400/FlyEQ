package io.github.janhurn9400.flyeq.race

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.withTimeoutOrNull

/**
 * The frames on an open BES2600 connection, without Bluetooth, so the tests can run it against simulated earbuds. Mirror
 * of RaceKit's `BESChannel`, without its masked sending (approved for test builds on iPhone only).
 *
 * Once HBluetooth has opened the earbuds, every byte in both directions is XORed with one key byte (docs/protocol.md →
 * "Masked connection"). Every frame starts with `A5`, so any frame the earbuds send gives the key away, and its checksum
 * proves it. Incoming frames are always unmasked; commands always go out plain. Runs on one thread.
 */
class BesChannel(private val replyMillis: Long = Bes.TIMEOUT_MS, private val transmit: (ByteArray) -> Unit) {
    /** The key the earbuds used last (0 = unmasked). */
    var key = 0
        private set
    /** A frame nobody asked for (battery, or a mode changed on the earbuds), unmasked. */
    var onPush: ((ByteArray) -> Unit)? = null

    private var answered = false // a getter was answered on this connection
    private var closed = false
    private var buffer = ByteArray(0)
    private var command: ByteArray? = null
    private var reply: CompletableDeferred<ByteArray?>? = null

    /** Sends a command and returns the reply to it (null = none). Anything but a getter only after one was answered. */
    suspend fun exchange(frame: ByteArray): ByteArray? {
        val getter = Bes.Guard.check(frame)
        if (closed || (!getter && !answered)) return null
        val waiter = CompletableDeferred<ByteArray?>()
        buffer = ByteArray(0)
        command = frame
        reply = waiter
        try {
            transmit(frame)
            val answer = withTimeoutOrNull(replyMillis) { waiter.await() }
            if (getter && answer != null) answered = true
            return answer
        } finally {
            command = null
            reply = null
        }
    }

    /** Bytes from the earbuds, in the pieces Bluetooth delivers. */
    fun receive(chunk: ByteArray) {
        buffer += chunk
        while (buffer.size >= 3) {
            val k = (buffer[0].toInt() xor 0xA5) and 0xFF
            if ((buffer[1].toInt() and 0xFF) != k) { buffer = ByteArray(0); return }
            val length = 3 + ((buffer[2].toInt() xor k) and 0xFF)
            if (buffer.size < length) return
            val frame = Bes.masked(buffer.copyOf(length), k)
            if (length <= 4 || !Bes.replyCrcValid(frame)) { buffer = ByteArray(0); return }
            buffer = buffer.copyOfRange(length, buffer.size)
            key = k
            val asked = command
            val waiter = reply
            if (asked != null && waiter?.isCompleted == false && Bes.isReply(frame, asked)) waiter.complete(frame)
            else onPush?.invoke(frame)
        }
    }

    /** The connection is gone: nothing more to wait for. */
    fun close() {
        closed = true
        reply?.complete(null)
    }
}
