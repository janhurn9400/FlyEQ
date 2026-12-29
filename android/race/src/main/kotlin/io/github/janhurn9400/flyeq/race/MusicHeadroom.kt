package io.github.janhurn9400.flyeq.race

import kotlin.math.log10

/**
 * The hard limit in the earbuds' music compressor (NVKEY `0xE106` on the old layout; [MusicLimiterFix] can raise it). Music that
 * the EQ pushes above it is turned down for a moment, the whole mix with it: loud 808s sound blurred ("ducking").
 * Found on the Max V3 TB (docs/max-v3-bass.md). Mirror of RaceKit's MusicHeadroom.swift.
 *
 * [limitDB]: highest level that passes untouched, in dB below full scale (0 at most: above that the signal clips).
 */
data class MusicLimiter(val limitDB: Double) {
    companion object {
        const val NVKEY = 0xE106
        const val LENGTH = 960

        /** Null unless the value has the layout we know: 960 bytes, switched on, plausible levels. */
        fun parse(v: ByteArray): MusicLimiter? {
            if (v.size != LENGTH || v[0].toInt() != 1) return null
            val threshold = level(v, 0x44)?.takeIf { it in -12.0..12.0 } ?: return null
            val output = level(v, 0x50)?.takeIf { it in -12.0..12.0 } ?: return null
            return MusicLimiter(minOf(0.0, roundHalfAway(minOf(threshold, output) * 10) / 10))
        }

        /** A level of the compressor in dB: u32 LE, 2^27 = full scale. Null for silence. */
        internal fun level(v: ByteArray, offset: Int): Double? {
            val raw = (0 until 4).fold(0L) { acc, i -> acc or ((v[offset + i].toLong() and 0xFF) shl (8 * i)) }
            return if (raw == 0L) null else 20 * log10(raw / 134_217_728.0)
        }

        /** The only model whose limiter we know ([CloneModels] id). */
        const val MODEL = "tb-max-v3"

        /** Picked or recognised as that model, unless the headphones say they are another one. */
        fun isOffered(model: String?, detected: String?): Boolean = model == MODEL && (detected == null || detected == MODEL)
    }
}

/** How much quieter an EQ has to play so its loudest place stays below the music limiter ("Clean Bass"). */
object MusicHeadroom {
    /** Where the energy of loud music sits (808s, kick): only here the limiter's own level counts. */
    val bass = 25.0..160.0
    /** Distance kept to the limit in the bass. */
    const val MARGIN = 0.5

    /** Level change in dB (≤ 0) for a response in dB on [PEQFit.grid]: bass [MARGIN] below the limit, nothing above full scale. */
    fun trim(responseDB: DoubleArray, limitDB: Double): Double {
        if (responseDB.size != PEQFit.grid.size) return 0.0
        val bassPeak = responseDB.indices.filter { PEQFit.grid[it] in bass }.maxOf { responseDB[it] }
        val need = minOf(0.0, limitDB - MARGIN - bassPeak, -responseDB.max())
        // Below what anyone hears, and within the error of the fit: leave the level alone.
        return if (need > -0.2) 0.0 else roundHalfAway(need * 100) / 100
    }

    /** The same for bands as they are sent with [masterGain]. */
    fun trim(bands: List<PEQBand>, masterGain: Double, limitDB: Double): Double {
        val payload = runCatching { AirohaPEQ.realtimePayload(bands, 0.0) }.getOrNull() ?: return 0.0
        val sent = StockCurve.parse(payload.copyOfRange(1, payload.size)) ?: return 0.0
        val db = sent.responseDB(PEQFit.grid)
        return trim(DoubleArray(db.size) { db[it] + masterGain }, limitDB)
    }
}
