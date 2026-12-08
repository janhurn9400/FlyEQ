package io.github.janhurn9400.flyeq.race

import kotlin.math.roundToInt

// Two read-only queries from the Airoha SDK, verified on AB1571AM with the CLI on 2026-12-08 (docs/protocol.md,
// "Read-only SDK commands"). Mirror of RaceKit/AudioLink.swift; fixtures: shared/fixtures/sdk-queries.json.

/**
 * What the buds report about the Bluetooth audio stream (`0x0CCF` GET_A2DP_PARAMETER). Valid only while audio plays;
 * without a stream the status byte is 1 and the rest is left over from an earlier answer.
 */
data class AudioLink(
    /** 0 SBC, 2 AAC, anything else a vendor codec. */
    val codecId: Int,
    /** Bits per second. */
    val bitRate: Int,
    /** Microseconds. */
    val latency: Int,
) {
    val codecName: String
        get() = when (codecId) { 0 -> "SBC"; 2 -> "AAC"; else -> "Codec 0x%02X".format(codecId) }

    /** e.g. "AAC · 256 kbit/s · 140 ms" (bit rate left out when the buds report none). */
    val summary: String
        get() = buildList {
            add(codecName)
            if (bitRate > 0) add("${bitRate / 1000} kbit/s")
            add("${(latency / 1000.0).roundToInt()} ms")
        }.joinToString(" · ")

    companion object {
        /** From the answer payload: status, preferred rate, latency u32 LE (µs), codec, bitpool min/max, bit rate u32 LE. */
        fun parse(d: ByteArray): AudioLink? {
            if (d.size != 13 || d[0].toInt() != 0) return null
            fun u32(i: Int) = (d[i].toInt() and 0xFF) or ((d[i + 1].toInt() and 0xFF) shl 8) or
                ((d[i + 2].toInt() and 0xFF) shl 16) or ((d[i + 3].toInt() and 0xFF) shl 24)
            return AudioLink(codecId = d[6].toInt() and 0xFF, bitRate = u32(9), latency = u32(2))
        }
    }
}

/** The firmware build (`0x1E08` GET_BUILD_VERSION_INFO): three NUL-padded ASCII fields after a status byte. */
data class BuildInfo(val board: String, val sdk: String, val buildTime: String) {
    /** The SDK version alone, e.g. `3.10.0`. */
    val sdkVersion: String? get() = Regex("""V(\d+(\.\d+)*)""").find(sdk)?.groupValues?.get(1)

    /** The build date as `2026-06-15`. */
    val buildDate: String? get() = Regex("""^\d{4}/\d{2}/\d{2}""").find(buildTime)?.value?.replace('/', '-')

    /** e.g. "2026-06-15 · SDK 3.10.0". */
    val summary: String get() = listOfNotNull(buildDate, sdkVersion?.let { "SDK $it" }).joinToString(" · ")

    companion object {
        fun parse(d: ByteArray): BuildInfo? {
            if (d.size < 1 + 16 + 48 + 48 || d[0].toInt() != 0) return null
            fun text(from: Int, count: Int): String = d.copyOfRange(from, from + count)
                .takeWhile { it.toInt() != 0 }.filter { it in 32..126 }.map { it.toInt().toChar() }.joinToString("")
            val info = BuildInfo(text(1, 16), text(17, 48), text(65, 48))
            return if (info.sdk.isEmpty() && info.buildTime.isEmpty()) null else info
        }
    }
}
