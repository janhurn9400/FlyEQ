package io.github.janhurn9400.flyeq.race

/**
 * The earbuds' own name, as Flycc changes it: plain UTF-8 in NVKEY `0xF203`, with copies in `0xF202` and
 * `0x3901` (docs/protocol.md, "Rename the earbuds": approved 2026-12-17 and verified with the CLI the same
 * day on both buds, every copy backed up and read back; the CLI is `race_cli.py rename`).
 *
 * A name is at most 30 bytes (`0x3901`: 33), no NUL, no control characters, no surrounding spaces. The
 * session writes a key only where a bud already holds a name in it.
 */
object DeviceName {
    const val MAIN_KEY = 0xF203
    const val COPY_KEY = 0xF202
    const val EXTRA_KEY = 0x3901

    /** Every key that can hold the name, in the order the CLI wrote them. */
    val KEYS = listOf(MAIN_KEY, COPY_KEY, EXTRA_KEY)

    fun limit(key: Int): Int = if (key == EXTRA_KEY) 33 else 30

    /** The name's bytes, or null when [name] breaks the rules above. */
    fun encode(name: String): ByteArray? {
        if (name.isEmpty() || name != name.trim()) return null
        if (name.any { it.code < 0x20 || it.code == 0x7F }) return null
        val bytes = name.toByteArray(Charsets.UTF_8)
        return if (bytes.size <= limit(MAIN_KEY)) bytes else null
    }

    /** What a stored value reads as, or null when it holds no name (empty, a lone 00, other data). */
    fun decode(value: ByteArray, maxBytes: Int = limit(EXTRA_KEY)): String? {
        if (value.isEmpty() || value.size > maxBytes) return null
        val name = runCatching { String(value, Charsets.UTF_8) }.getOrNull() ?: return null
        if (name.isEmpty() || name != name.trim()) return null
        if (name.any { it.code < 0x20 || it.code == 0x7F }) return null
        // Re-encoding must give the stored bytes back (this also rejects invalid UTF-8).
        return if (name.toByteArray(Charsets.UTF_8).contentEquals(value)) name else null
    }

    /** Outgoing guard for one name write: the value must be a name the key may hold. Null = allowed. */
    internal fun checkWrite(key: Int, data: ByteArray): String? {
        if (key !in KEYS) return "not a name key"
        if (data.size > limit(key)) return "name too long"
        return if (decode(data, limit(key)) != null) null else "not a valid name"
    }
}
