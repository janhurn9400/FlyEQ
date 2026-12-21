package io.github.janhurn9400.flyeq.race

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Bluetrum custom-EQ math and the `EQ0#` online-EQ frame builder (BT892x/BT893x, e.g. Pro 3 SE). Mirror of RaceKit's
 * `Bluetrum` EQ extension and tools/bluetrum_peq.py. Ported from AirReps Studio (MIT): `src/lib/peq.ts` `designBiquad`
 * (RBJ Audio EQ Cookbook) and `src/lib/bluetrum.ts` `encodeBluetrumBiquad` / `buildBluetrumEqFrame`. Checked
 * byte-for-byte against shared/fixtures/bluetrum-eq-vectors.json (generated from Studio's own code).
 *
 * REFERENCE / UN-ARMED: this only builds frame bytes. It is on no allowlist (`Bluetrum.Guard`) and is never sent.
 * The `EQ0#` write needs user approval and a hardware test before it may be armed (CLAUDE.md hard rules). The FOT/OTA
 * magic is never sent.
 */
object BluetrumPeq {
    const val SAMPLE_RATE = 44100

    enum class BandType(val id: String) { PEAKING("peaking"), LOWSHELF("lowshelf"), HIGHSHELF("highshelf");
        companion object { fun from(s: String) = entries.first { it.id == s } }
    }

    data class EqBand(
        val freq: Double,
        val gain: Double,
        val q: Double,
        val type: BandType = BandType.PEAKING,
        val enabled: Boolean = true,
    )

    /** JavaScript `Math.round`: round half toward +infinity (`floor(x + 0.5)`), so the words match Studio bit-for-bit. */
    fun jsRound(x: Double): Long = floor(x + 0.5).toLong()

    /** RBJ cookbook biquad, normalised by a0. Returns doubleArrayOf(b0, b1, b2, a1, a2). */
    fun designBiquad(band: EqBand, sampleRate: Int = SAMPLE_RATE): DoubleArray {
        if (!band.enabled || kotlin.math.abs(band.gain) < 0.001) return doubleArrayOf(1.0, 0.0, 0.0, 0.0, 0.0)
        val sr = sampleRate.toDouble()
        val freq = maxOf(10.0, minOf(sr * 0.45, band.freq))
        val q = maxOf(0.1, minOf(20.0, band.q))
        val w0 = (2 * PI * freq) / sr
        val cosW0 = cos(w0)
        val sinW0 = sin(w0)
        val a = 10.0.pow(band.gain / 40)
        val alpha = sinW0 / (2 * q)
        val b0: Double; val b1: Double; val b2: Double; val a0: Double; val a1: Double; val a2: Double
        when (band.type) {
            BandType.LOWSHELF -> {
                val t = 2 * sqrt(a) * alpha
                b0 = a * (a + 1 - (a - 1) * cosW0 + t)
                b1 = 2 * a * (a - 1 - (a + 1) * cosW0)
                b2 = a * (a + 1 - (a - 1) * cosW0 - t)
                a0 = a + 1 + (a - 1) * cosW0 + t
                a1 = -2 * (a - 1 + (a + 1) * cosW0)
                a2 = a + 1 + (a - 1) * cosW0 - t
            }
            BandType.HIGHSHELF -> {
                val t = 2 * sqrt(a) * alpha
                b0 = a * (a + 1 + (a - 1) * cosW0 + t)
                b1 = -2 * a * (a - 1 + (a + 1) * cosW0)
                b2 = a * (a + 1 + (a - 1) * cosW0 - t)
                a0 = a + 1 - (a - 1) * cosW0 + t
                a1 = 2 * (a - 1 - (a + 1) * cosW0)
                a2 = a + 1 - (a - 1) * cosW0 - t
            }
            BandType.PEAKING -> {
                b0 = 1 + alpha * a
                b1 = -2 * cosW0
                b2 = 1 - alpha * a
                a0 = 1 + alpha / a
                a1 = -2 * cosW0
                a2 = 1 - alpha / a
            }
        }
        return doubleArrayOf(b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0)
    }

    private fun clamp32(v: Double): Int =
        maxOf(-0x7FFFFFFFL, minOf(0x7FFFFFFFL, jsRound(v))).toInt()

    /** One band as 5 int32 words [+b0, +b2, -a1, +b1, -a2]. Scale 2^27 (EQ1*, pv1) or 2^23 (EQ0*, pv0). */
    fun encodeBiquad(band: EqBand, sampleRate: Int = SAMPLE_RATE, protocolVersion: Int = 1): IntArray {
        val shift = if (protocolVersion == 1) 27 else 23
        val scale = (1 shl shift).toDouble()
        if (!band.enabled || kotlin.math.abs(band.gain) < 0.01) return intArrayOf(1 shl shift, 0, 0, 0, 0)
        val c = designBiquad(band, sampleRate)
        return intArrayOf(
            clamp32(c[0] * scale),  // b0
            clamp32(c[2] * scale),  // b2
            clamp32(-c[3] * scale), // -a1
            clamp32(c[1] * scale),  // b1
            clamp32(-c[4] * scale), // -a2
        )
    }

    /** Build the full `EQ0#` frame. REFERENCE ONLY — not sent, not allowlisted. */
    fun buildEqFrame(
        bands: List<EqBand>,
        protocolVersion: Int = 1,
        maxBands: Int = 12,
        preGainDb: Double? = null,
        sampleRate: Int = SAMPLE_RATE,
        bandNum: Int = 0,
    ): ByteArray {
        val cap = maxOf(1, minOf(12, maxBands))
        val used = bands.take(cap)
        require(used.isNotEmpty()) { "Bluetrum EQ requires at least 1 band." }
        val n = used.size

        var maxBoost = 0.0
        for (b in used) if (b.enabled && b.gain > maxBoost) maxBoost = b.gain
        val gainDb = preGainDb ?: if (maxBoost > 0) -minOf(12.0, maxBoost) else 0.0
        val totalGainQ23 =
            maxOf(1.0, minOf(0x07FFFFFF.toDouble(), floor(10.0.pow(gainDb / 20) * (1 shl 23).toDouble() + 0.5))).toInt()

        val size = 14 + n * 20
        val body = ByteArray(4 + size)
        body[0] = 0x45; body[1] = 0x51; body[2] = 0x30; body[3] = 0x23 // "EQ0#"
        body[4] = (size and 0xFF).toByte(); body[5] = ((size shr 8) and 0xFF).toByte()
        body[6] = (bandNum and 0xFF).toByte()
        body[7] = (n and 0xFF).toByte()
        body[14] = (totalGainQ23 and 0xFF).toByte()
        body[15] = ((totalGainQ23 shr 8) and 0xFF).toByte()
        body[16] = ((totalGainQ23 shr 16) and 0xFF).toByte()
        body[17] = ((totalGainQ23 shr 24) and 0xFF).toByte()

        var off = 18
        for (band in used) {
            for (word in encodeBiquad(band, sampleRate, protocolVersion)) {
                body[off] = (word and 0xFF).toByte()
                body[off + 1] = ((word shr 8) and 0xFF).toByte()
                body[off + 2] = ((word shr 16) and 0xFF).toByte()
                body[off + 3] = ((word shr 24) and 0xFF).toByte()
                off += 4
            }
        }
        val crc = Bluetrum.crc16(body)
        return body + byteArrayOf((crc and 0xFF).toByte(), ((crc shr 8) and 0xFF).toByte())
    }
}
