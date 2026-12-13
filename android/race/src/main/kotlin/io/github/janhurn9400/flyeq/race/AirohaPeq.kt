package io.github.janhurn9400.flyeq.race

// Airoha PEQ coefficients (libnative-peq.so) and the DSP_REALTIME_PEQ (0x0E03) payload.
//
// Kotlin mirror of RaceKit/AirohaPEQ.swift, itself a port of PairFree's AirohaPeq.kt
// (https://github.com/Omega-Destroyer/PairFree, android/protocol/.../protocol/airoha/AirohaPeq.kt,
// commit abfea19cf699), Copyright (c) the PairFree authors, GPL-3.0. Checked bit for bit against the library's own
// output (shared/fixtures/airoha-peq-vectors.json). FlyEQ is GPL-3.0 (see LICENSE).
//
// StrictMath (fdlibm) everywhere, so the JVM tests and the phone compute the same bits.

import java.lang.StrictMath as M

/**
 * One band: frequency in Hz, gain in dB, Q, filter shape, on/off. The buds only ever get peaking bands that are
 * switched on: shelves and switched-off bands exist only in the user's curve, which [PEQFit] turns into peaking bands
 * before anything is sent.
 */
data class PEQBand(
    val frequency: Double,
    val gain: Double,
    val q: Double,
    val kind: Kind = Kind.PEAKING,
    val enabled: Boolean = true,
) {
    /** Names as RaceKit stores them ("peaking", "lowShelf", "highShelf"). */
    enum class Kind(val id: String) {
        PEAKING("peaking"), LOW_SHELF("lowShelf"), HIGH_SHELF("highShelf");
        companion object { fun of(id: String?): Kind? = entries.firstOrNull { it.id == id } }
    }

    /** A band the Airoha library can take as it is: peaking and switched on. */
    val isPlainPeaking: Boolean get() = kind == Kind.PEAKING && enabled

    /** Clamped into what the SDK's own screen allows. */
    val clamped: PEQBand
        get() = copy(
            frequency = frequency.coerceIn(AirohaPEQ.FREQUENCY_MIN, AirohaPEQ.FREQUENCY_MAX),
            gain = gain.coerceIn(AirohaPEQ.GAIN_MIN, AirohaPEQ.GAIN_MAX),
            q = q.coerceIn(AirohaPEQ.Q_MIN, AirohaPEQ.Q_MAX),
        )
}

sealed class PEQError(message: String) : Exception(message) {
    class Invalid(message: String) : PEQError(message)
    class LibraryRefused(val code: Int) : PEQError("PEQ-Bibliothek: Code $code")
}

class RealtimeBlock(val rateID: Int, val shorts: ShortArray)

object AirohaPEQ {
    // Limits from the SDK's PEQ screen (PeqFragment): up to 10 bands, gain -12 ... +12 dB.
    const val MAX_BANDS = 10
    const val GAIN_MIN = -12.0
    const val GAIN_MAX = 12.0
    const val FREQUENCY_MIN = 20.0
    const val FREQUENCY_MAX = 20000.0
    const val Q_MIN = 0.1
    const val Q_MAX = 10.0
    const val MASTER_MIN = -12.0
    const val MASTER_MAX = 0.0

    /** Airoha SDK rate ids (com.airoha.libpeq.constant.Rate). */
    val rateIDs: Map<Double, Int> =
        mapOf(32000.0 to 0, 44100.0 to 1, 48000.0 to 2, 16000.0 to 3, 8000.0 to 4, 88200.0 to 5, 96000.0 to 6)

    /** Rates sent in the realtime command (the SDK's default, verified on the buds). */
    val realtimeRates: List<Double> = listOf(44100.0, 48000.0)

    /** Rates the library has tables for. */
    private val libraryRates = setOf(32000.0, 44100.0, 48000.0, 88200.0, 96000.0)

    // ---- Payload

    fun validate(bands: List<PEQBand>, masterGain: Double = 0.0) {
        if (bands.size !in 1..MAX_BANDS) throw PEQError.Invalid("1 to $MAX_BANDS bands allowed, not ${bands.size}")
        for (b in bands) {
            if (!b.isPlainPeaking) throw PEQError.Invalid("only peaking bands that are switched on can be sent")
            if (b.frequency !in FREQUENCY_MIN..FREQUENCY_MAX) throw PEQError.Invalid("frequency ${b.frequency} Hz out of range")
            if (b.gain !in GAIN_MIN..GAIN_MAX) throw PEQError.Invalid("gain ${b.gain} dB out of range")
            if (b.q !in Q_MIN..Q_MAX) throw PEQError.Invalid("Q ${b.q} out of range")
        }
        if (masterGain !in MASTER_MIN..MASTER_MAX) throw PEQError.Invalid("master gain $masterGain dB out of range")
    }

    /**
     * Payload of `0x0E03` as PeqStageRealTimeUpdate builds it:
     * `00 | block count u16 LE | 00 00 | blocks`, block = `rate id u16 | short count u16 | shorts` (all LE).
     * [rates]: block order; Flycc's saved slots use 48 kHz first ([PEQSlots.rates]).
     */
    fun realtimePayload(bands: List<PEQBand>, masterGain: Double = 0.0, rates: List<Double> = realtimeRates): ByteArray {
        validate(bands, masterGain)
        val raw = bands.map { Triple(it.frequency, it.gain, it.frequency / it.q) }
        var out = bytesOf(0) + le16(rates.size) + bytesOf(0, 0)
        for (fs in rates) {
            val (code, shorts) = coefficients(fs, raw, masterGain)
            if (code != 0 || shorts == null) throw PEQError.LibraryRefused(code)
            out += le16(rateIDs.getValue(fs)) + le16(shorts.size)
            val b = ByteArray(2 * shorts.size)
            shorts.forEachIndexed { i, s ->
                b[2 * i] = (s.toInt() and 0xFF).toByte()
                b[2 * i + 1] = ((s.toInt() shr 8) and 0xFF).toByte()
            }
            out += b
        }
        return out
    }

    /** Inverse of [realtimePayload] (outgoing guard, tests). Null when malformed. */
    fun parseRealtimePayload(p: ByteArray): List<RealtimeBlock>? {
        if (p.size < 5 || p.u8(0) != 0 || p.u8(3) != 0 || p.u8(4) != 0) return null
        val count = p.u16(1)
        var off = 5
        val blocks = mutableListOf<RealtimeBlock>()
        repeat(count) {
            if (off + 4 > p.size) return null
            val rate = p.u16(off)
            val n = p.u16(off + 2)
            off += 4
            if (off + 2 * n > p.size) return null
            blocks += RealtimeBlock(rate, ShortArray(n) { p.u16(off + 2 * it).toShort() })
            off += 2 * n
        }
        return if (off == p.size) blocks else null
    }

    // ---- Display

    /** Ideal response in dB of the bands at the given frequencies (for drawing; the buds get the quantized version). */
    fun responseDB(bands: List<PEQBand>, at: DoubleArray, sampleRate: Double = 48000.0): DoubleArray {
        val active = bands.filter { it.enabled }.map { biquad(it, sampleRate) }
        return DoubleArray(at.size) { i ->
            val w = 2 * Math.PI * at[i] / sampleRate
            val cw = Math.cos(w); val sw = Math.sin(w); val c2w = Math.cos(2 * w); val s2w = Math.sin(2 * w)
            var sum = 0.0
            for (k in active) {
                val nr = k[0] + k[1] * cw + k[2] * c2w; val ni = -(k[1] * sw + k[2] * s2w)
                val dr = k[3] + k[4] * cw + k[5] * c2w; val di = -(k[4] * sw + k[5] * s2w)
                sum += 10 * Math.log10((nr * nr + ni * ni) / (dr * dr + di * di))
            }
            sum
        }
    }

    /**
     * RBJ Audio EQ Cookbook biquad (b0, b1, b2, a0, a1, a2), unnormalised. Shelves use Q like Equalizer APO's
     * `LSC`/`HSC` filters (AutoEQ's shelves), with the same alpha = sin(w0) / (2Q).
     */
    internal fun biquad(b: PEQBand, fs: Double): DoubleArray {
        val a = Math.pow(10.0, b.gain / 40)
        val w0 = 2 * Math.PI * b.frequency / fs
        val alpha = Math.sin(w0) / (2 * b.q)
        val c = Math.cos(w0)
        val s = 2 * Math.sqrt(a) * alpha
        return when (b.kind) {
            PEQBand.Kind.PEAKING -> doubleArrayOf(1 + alpha * a, -2 * c, 1 - alpha * a, 1 + alpha / a, -2 * c, 1 - alpha / a)
            PEQBand.Kind.LOW_SHELF -> doubleArrayOf(
                a * ((a + 1) - (a - 1) * c + s), 2 * a * ((a - 1) - (a + 1) * c), a * ((a + 1) - (a - 1) * c - s),
                (a + 1) + (a - 1) * c + s, -2 * ((a - 1) + (a + 1) * c), (a + 1) + (a - 1) * c - s)
            PEQBand.Kind.HIGH_SHELF -> doubleArrayOf(
                a * ((a + 1) + (a - 1) * c + s), -2 * a * ((a - 1) + (a + 1) * c), a * ((a + 1) + (a - 1) * c - s),
                (a + 1) - (a - 1) * c + s, 2 * ((a - 1) - (a + 1) * c), (a + 1) - (a - 1) * c - s)
        }
    }

    // ---- Library port

    private const val TWO_PI = 6.283185307179586
    private const val Q23 = 8388608.0
    private const val Q22 = 4194304.0
    private const val CLAMP_LOW = -8388608.0
    private const val CLAMP_HIGH = 8388607.0
    private const val HEADROOM = 1.19
    private const val ROOM_DB = 18.0618

    /**
     * NativePeq.setParam, setPeqPoint per band, generateCofe, changeRescaleCofe(master), getCofeParam at [fs].
     * Bands as (Hz, dB, bandwidth in Hz). Returns the library's code (0, -1 for an unknown rate / no bands,
     * -10 - i for an unstable band i) and the shorts: band count, per stage b0 b1 b2 a1 a2 as int32 high short
     * first, then the master gain (Q26) the same way.
     */
    fun coefficients(fs: Double, bands: List<Triple<Double, Double, Double>>, masterGain: Double): Pair<Int, ShortArray?> {
        if (fs !in libraryRates || bands.isEmpty()) return -1 to null
        val n = bands.size
        val tables = Tables(fs)
        val coef = mutableListOf<DoubleArray>()
        val resp = mutableListOf<Response>()
        val recs = mutableListOf<Pair<Int, Double>>()
        for ((i, band) in bands.withIndex()) {
            val (hz, gainDB, width) = band
            val q = hz / width
            val w0 = hz * TWO_PI / fs
            val a = M.sqrt(M.pow(10.0, gainDB / 20.0))
            val s = M.sin(w0)
            val c = M.cos(w0)
            val alpha = s / (q + q)
            val d1 = alpha / a
            val den = d1 + 1.0
            val b0 = (alpha * a + 1.0) / den
            val b2 = (1.0 - alpha * a) / den
            val a1 = c * -2.0 / den
            val a2 = (1.0 - d1) / den
            if (largestPole(a1, a2) > 1.0) return (-10 - i) to null
            coef += doubleArrayOf(b0, a1, b2, a1, a2)
            recs += i to gainDB
            resp += response(coef.last(), tables)
        }
        var prod = resp[0]
        for (k in 1 until n) prod = multiply(prod, resp[k])
        val pk = peak(prod, fs)
        val peakDB = M.log10(pk) * 20.0
        val scale = if (pk < 4.0) 1.0 else pk * 0.25
        val order = sortedOrder(recs)
        val sresp = order.map { resp[it] }
        val scoef = order.map { coef[it] }

        val out = mutableListOf<DoubleArray>()
        var m = numeratorMax(scoef[0])
        var d = scale * m * HEADROOM
        var inv = 1.0 / d
        if (inv * peak(sresp[0], fs) > 4.0) {
            m = if (m < 1.0) 1.0 else m
            d = m * scale * HEADROOM
            inv = 1.0 / d
        }
        out += quantize(scoef[0], d)
        var cum = 1.0 * m
        prod = sresp[0]
        for (k in 1 until n) {
            m = numeratorMax(scoef[k])
            prod = multiply(prod, sresp[k])
            val prev = inv
            inv = prev * (1.0 / m)
            if (inv * peak(prod, fs) > 4.0) {
                m = if (m < 1.0) 1.0 else m
                inv = prev * (1.0 / m)
            }
            out += quantize(scoef[k], m)
            cum *= m
        }

        // change_rescale_cofe, mode 1.
        var lin = M.pow(10.0, masterGain / 20.0)
        val top: Double
        if (pk <= 8.0) {
            val room = ROOM_DB - peakDB
            if (room < masterGain) lin = M.pow(10.0, room / 20.0)
            top = pk
        } else {
            if (masterGain > 0) lin = 1.0
            top = 8.0
        }
        val gain = M.floor(clamp(lin * (cum * scale / pk * top * HEADROOM) * 262144.0 + 0.5)) * M.pow(2.0, -18.0)

        val shorts = ShortArray(3 + 10 * n)
        shorts[0] = n.toShort()
        val scales = doubleArrayOf(2147483648.0, 1073741824.0, 2147483648.0, 1073741824.0, 2147483648.0)
        for ((i, st) in out.withIndex()) {
            for (k in 0 until 5) put(shorts, 1 + 10 * i + 2 * k, (st[k] * scales[k]).toLong().toInt())
        }
        put(shorts, 1 + 10 * n, (gain * 67108864.0).toLong().toInt())
        return 0 to shorts
    }

    private class Response(val re: DoubleArray, val im: DoubleArray)

    /** calc_z: z^-1 and z^-2 at each whole hertz below fs/2, as libc++'s exp(k log z). */
    private class Tables(fs: Double) {
        val n = fs.toInt() / 2
        val r1 = DoubleArray(n)
        val i1 = DoubleArray(n)
        val r2 = DoubleArray(n)
        val i2 = DoubleArray(n)

        init {
            for (f in 0 until n) {
                val w = f.toDouble() * TWO_PI / fs
                val zr = if (w == 0.0) 1.0 else M.cos(w)
                val zi = if (w == 0.0) 0.0 else M.sin(w)
                val lg = M.log(M.hypot(zr, zi))
                val th = M.atan2(zi, zr)
                for (k in doubleArrayOf(-1.0, -2.0)) {
                    val re = k * lg - 0.0 * th
                    val im = 0.0 * lg + k * th
                    val e = M.exp(re)
                    val tr = if (im == 0.0) e else e * M.cos(im)
                    val ti = if (im == 0.0) im else e * M.sin(im)
                    if (k == -1.0) { r1[f] = tr; i1[f] = ti } else { r2[f] = tr; i2[f] = ti }
                }
            }
        }
    }

    private fun response(c: DoubleArray, t: Tables): Response {
        val b0 = c[0]; val b1 = c[1]; val b2 = c[2]; val a1 = c[3]; val a2 = c[4]
        val re = DoubleArray(t.n)
        val im = DoubleArray(t.n)
        for (f in 0 until t.n) {
            val r1 = t.r1[f]; val i1 = t.i1[f]; val r2 = t.r2[f]; val i2 = t.i2[f]
            val nr = b2 * r2 + (b1 * r1 + b0)
            val ni = b1 * i1 + b2 * i2
            val dr = a2 * r2 + (a1 * r1 + 1.0)
            val di = a1 * i1 + a2 * i2
            val den = dr * dr + di * di
            re[f] = (nr * dr + ni * di) / den
            im[f] = (dr * ni - nr * di) / den
        }
        return Response(re, im)
    }

    private fun multiply(p: Response, b: Response): Response {
        val n = p.re.size
        val re = DoubleArray(n)
        val im = DoubleArray(n)
        for (f in 0 until n) {
            re[f] = b.re[f] * p.re[f] + -(b.im[f] * p.im[f])
            im[f] = b.im[f] * p.re[f] + b.re[f] * p.im[f]
        }
        return Response(re, im)
    }

    private fun peak(r: Response, fs: Double): Double {
        var best = 0.0
        val half = fs * 0.5
        var f = 0
        while (half > f.toDouble()) {
            val m = M.abs(M.sqrt(r.re[f] * r.re[f] + r.im[f] * r.im[f]))
            if (m > best) best = m
            f++
        }
        return best
    }

    private fun largestPole(a1: Double, a2: Double): Double {
        val disc = a1 * a1 + a2 * -4.0
        if (disc < 0) {
            val im = M.sqrt(-disc)
            val re = a1 * -0.5
            return maxOf(
                M.abs(M.sqrt(re * re + im * -0.5 * (im * -0.5))),
                M.abs(M.sqrt(re * re + im * 0.5 * (im * 0.5))),
            )
        }
        val sd = M.abs(M.sqrt(disc))
        val r1 = (-1.0 * a1 + -sd) * 0.5
        val r2 = (-1.0 * a1 + sd) * 0.5
        return maxOf(M.abs(M.sqrt(r1 * r1 + 0.0)), M.abs(M.sqrt(r2 * r2 + 0.0)))
    }

    private fun numeratorMax(c: DoubleArray): Double {
        val m = if (M.abs(c[0]) > M.abs(c[1] * 0.5)) M.abs(c[0]) else M.abs(c[1] * 0.5)
        return if (m > M.abs(c[2])) m else M.abs(c[2])
    }

    private fun quantize(c: DoubleArray, d: Double) = doubleArrayOf(
        M.floor(clamp(c[0] / d * Q23 + 0.5)) / Q23,
        M.floor(clamp(c[1] / d * Q22 + 0.5)) / Q22,
        M.floor(clamp(c[2] / d * Q23 + 0.5)) / Q23,
        M.floor(clamp(c[3] * Q22 + 0.5)) / Q22,
        M.floor(clamp(c[4] * Q23 + 0.5)) / Q23,
    )

    private fun clamp(v: Double): Double {
        if (!(v > CLAMP_LOW)) return CLAMP_LOW
        if (!(v < CLAMP_HIGH)) return CLAMP_HIGH
        return v
    }

    private fun put(out: ShortArray, at: Int, v: Int) {
        out[at] = (v ushr 16).toShort()
        out[at + 1] = v.toShort()
    }

    /**
     * The band order: by gain, highest first, as Android's qsort leaves them with the library's (non-strict)
     * comparator; equal gains by index.
     */
    private fun sortedOrder(recs: List<Pair<Int, Double>>): List<Int> {
        val a = recs.toMutableList()
        BionicSort.sort(a) { x, y -> (y.second - x.second).toInt() }
        val n = a.size
        val groups = IntArray(16)
        var g = 0
        for (j in 0 until n) {
            groups[g] += 1
            if (j + 1 >= n || a[j].second != a[j + 1].second) g += 1
            if (g >= groups.size) break
        }
        var pos = 0
        for (c in groups) {
            if (c >= 2) {
                val part = a.subList(pos, pos + c).toMutableList()
                BionicSort.sort(part) { x, y -> x.first - y.first }
                for (k in 0 until c) a[pos + k] = part[k]
                pos += c
            } else if (c == 1) {
                pos += 1
            }
        }
        return a.map { it.first }
    }
}

/** Android's qsort for short arrays (bionic). The order matters because the library's comparator is not strict. */
internal object BionicSort {
    fun <T> sort(a: MutableList<T>, cmp: (T, T) -> Int) {
        val n = a.size
        if (n < 2) return
        require(n < 64) { "only short arrays" }
        val depth = 2 * (31 - Integer.numberOfLeadingZeros(n or 1))
        quicksort(a, 0, n, null, false, depth, cmp)
    }

    private fun <T> MutableList<T>.swap(i: Int, j: Int) {
        val t = this[i]; this[i] = this[j]; this[j] = t
    }

    private fun <T> quicksort(
        a: MutableList<T>, start: Int, length: Int, firstAncestor: T?, hasFirstAncestor: Boolean, depth: Int,
        cmp: (T, T) -> Int,
    ) {
        var lo = start
        var n = length
        var ancestor = firstAncestor
        var hasAncestor = hasFirstAncestor
        var limit = depth
        while (n > 1) {
            if (limit == 0) {
                heapsort(a, lo, n, cmp)
                return
            }
            val piv: Int = if (n < 8) {
                0
            } else {
                val e = n / 8
                val x = cmp(a[lo], a[lo + 4 * e]) < 0
                val y = cmp(a[lo], a[lo + 7 * e]) < 0
                if (x != y) 0 else if ((cmp(a[lo + 4 * e], a[lo + 7 * e]) < 0) != x) 7 * e else 4 * e
            }
            limit -= 1
            @Suppress("UNCHECKED_CAST")
            if (hasAncestor && cmp(ancestor as T, a[lo + piv]) >= 0) {
                a.swap(lo, lo + piv)
                var count = 0
                for (j in 1 until n) {
                    val le = cmp(a[lo], a[lo + j]) >= 0
                    a.swap(lo + 1 + count, lo + j)
                    if (le) count += 1
                }
                a.swap(lo, lo + count)
                lo += count + 1
                n -= count + 1
                ancestor = null
                hasAncestor = false
                continue
            }
            a.swap(lo, lo + piv)
            var count = 0
            for (j in 1 until n) {
                val lt = cmp(a[lo + j], a[lo]) < 0
                a.swap(lo + 1 + count, lo + j)
                if (lt) count += 1
            }
            a.swap(lo, lo + count)
            if (n == 2) return
            quicksort(a, lo, count, ancestor, hasAncestor, limit, cmp)
            ancestor = a[lo + count]
            hasAncestor = true
            lo += count + 1
            n -= count + 1
        }
    }

    private fun <T> heapsort(a: MutableList<T>, lo: Int, length: Int, cmp: (T, T) -> Int) {
        var n = length
        var node = n / 2
        while (true) {
            if (node > 0) {
                node -= 1
            } else {
                n -= 1
                a.swap(lo, lo + n)
            }
            var cur = node
            while (true) {
                var child = 2 * cur + 1
                if (child >= n) break
                if (child + 1 < n && cmp(a[lo + child], a[lo + child + 1]) < 0) child += 1
                if (cmp(a[lo + cur], a[lo + child]) >= 0) break
                a.swap(lo + cur, lo + child)
                cur = child
            }
            if (n <= 1) return
        }
    }
}
