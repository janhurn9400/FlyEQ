package io.github.janhurn9400.flyeq.race

// RACE framing: | 0x05 | type | length u16 LE | id u16 LE | payload |
// length = 2 + payload size. Mirror of RaceKit/Frame.swift, see docs/protocol.md.

/** Unsigned value of byte [i]. */
fun ByteArray.u8(i: Int): Int = this[i].toInt() and 0xFF

/** u16 little endian at [i]. */
fun ByteArray.u16(i: Int): Int = u8(i) or (u8(i + 1) shl 8)

fun bytesOf(vararg v: Int): ByteArray = ByteArray(v.size) { v[it].toByte() }

fun le16(v: Int): ByteArray = bytesOf(v and 0xFF, (v shr 8) and 0xFF)

fun le32(v: Long): ByteArray = ByteArray(4) { ((v shr (8 * it)) and 0xFF).toByte() }

fun ByteArray.hex(): String = joinToString(" ") { "%02X".format(it.toInt() and 0xFF) }

fun hexBytes(s: String): ByteArray? {
    val clean = s.filter { it.isDigit() || it.lowercaseChar() in 'a'..'f' }
    if (clean.length % 2 != 0) return null
    return ByteArray(clean.length / 2) { clean.substring(2 * it, 2 * it + 2).toInt(16).toByte() }
}

enum class RaceType(val raw: Int, val shortName: String) {
    COMMAND(0x5A, "CMD"),
    RESPONSE(0x5B, "RSP"),
    COMMAND_NO_RESPONSE(0x5C, "CMD_NR"),
    INDICATION(0x5D, "IND");

    companion object {
        fun of(raw: Int): RaceType? = entries.firstOrNull { it.raw == raw }
    }
}

class RacePacket(val type: RaceType, val id: Int, val payload: ByteArray = ByteArray(0)) {
    /** Full frame bytes. */
    val bytes: ByteArray get() = RaceFrame.encode(type, id, payload)

    override fun equals(other: Any?): Boolean =
        other is RacePacket && other.type == type && other.id == id && other.payload.contentEquals(payload)

    override fun hashCode(): Int = (type.hashCode() * 31 + id) * 31 + payload.contentHashCode()
    override fun toString(): String = "RacePacket(${type.shortName} 0x%04X ${payload.hex()})".format(id)
}

sealed class RaceFrameError(message: String) : Exception(message) {
    object NotRace : RaceFrameError("not a RACE frame")
    data class LengthMismatch(val header: Int, val actual: Int) : RaceFrameError("length $header ≠ $actual")
}

object RaceFrame {
    const val START = 0x05
    const val HEADER_SIZE = 6

    fun encode(type: RaceType, id: Int, payload: ByteArray = ByteArray(0)): ByteArray {
        val len = 2 + payload.size
        require(len <= 0xFFFF) { "payload too long" }
        return bytesOf(START, type.raw, len and 0xFF, len shr 8, id and 0xFF, (id shr 8) and 0xFF) + payload
    }

    /** True if [b] starts with a plausible RACE header. */
    fun looksLikeRace(b: ByteArray): Boolean =
        b.size >= HEADER_SIZE && b.u8(0) == START && RaceType.of(b.u8(1)) != null && length(b) >= 2

    /** Decodes exactly one complete frame. */
    fun decode(b: ByteArray): RacePacket {
        if (!looksLikeRace(b)) throw RaceFrameError.NotRace
        val type = RaceType.of(b.u8(1))!!
        val len = length(b)
        if (b.size != 4 + len) throw RaceFrameError.LengthMismatch(len, b.size - 4)
        return RacePacket(type, b.u16(4), b.copyOfRange(6, b.size))
    }

    fun decodeOrNull(b: ByteArray): RacePacket? = try { decode(b) } catch (_: RaceFrameError) { null }

    internal fun length(b: ByteArray): Int = b.u16(2)
}

sealed class StreamItem {
    data class Packet(val packet: RacePacket) : StreamItem()
    class Junk(val bytes: ByteArray) : StreamItem()
    class Incomplete(val bytes: ByteArray) : StreamItem()
}

/**
 * Reassembles RACE frames from a byte stream (RFCOMM reads or notification values): one chunk may hold several
 * frames, one frame may span several chunks.
 */
class RaceStream {
    private var buffer = ByteArray(0)

    fun reset() {
        buffer = ByteArray(0)
    }

    fun feed(chunk: ByteArray): List<StreamItem> {
        val out = mutableListOf<StreamItem>()
        // A fresh header while a frame is incomplete: the old one is lost.
        if (buffer.isNotEmpty() && RaceFrame.looksLikeRace(chunk)) {
            out += StreamItem.Incomplete(buffer)
            buffer = ByteArray(0)
        }
        buffer += chunk
        while (buffer.isNotEmpty()) {
            if (buffer.u8(0) != RaceFrame.START) {
                var next = 1
                while (next < buffer.size && buffer.u8(next) != RaceFrame.START) next++
                out += StreamItem.Junk(buffer.copyOfRange(0, next))
                buffer = buffer.copyOfRange(next, buffer.size)
                continue
            }
            if (buffer.size < RaceFrame.HEADER_SIZE) break
            val len = RaceFrame.length(buffer)
            if (RaceType.of(buffer.u8(1)) == null || len < 2) {
                out += StreamItem.Junk(buffer.copyOfRange(0, 1))
                buffer = buffer.copyOfRange(1, buffer.size)
                continue
            }
            if (buffer.size < 4 + len) break
            val frame = buffer.copyOfRange(0, 4 + len)
            buffer = buffer.copyOfRange(4 + len, buffer.size)
            RaceFrame.decodeOrNull(frame)?.let { out += StreamItem.Packet(it) }
        }
        return out
    }
}
