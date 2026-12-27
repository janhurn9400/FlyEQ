package io.github.janhurn9400.flyeq.race

import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

// Factory tuning and the fit on top of it. Mirror of RaceKit/StockTuning.swift.

/**
 * A preset's factory tuning as the buds store it (NVKEY `0xE410 + preset`, read with `0x0A00`): a cascade of
 * biquads per sample rate plus a master gain, in the same block format as `0x0E03`. See docs/protocol.md,
 * "Factory tuning".
 */
data class StockCurve(val stages: List<Stage>, val gain: Double, val sampleRate: Double) {
    data class Stage(val b0: Double, val b1: Double, val b2: Double, val a1: Double, val a2: Double)

    /**
     * The stages read back as peaking bands (frequency exact from the denominator; gain and Q are estimates).
     * A start for [PEQFit]. Stages that cannot be read as a peaking band are left out.
     */
    val peakingEstimate: List<PEQBand>
        get() = stages.mapNotNull { st ->
            if (abs(st.a1) <= 1e-9 || abs(1 + st.a2) <= 1e-9) return@mapNotNull null
            val m = st.b1 / st.a1
            val b0 = st.b0 * m
            val b2 = st.b2 * m
            val d = 2 / (1 + st.a2)
            val alphaOverA = d - 1
            val w0 = acos((-st.a1 * d / 2).coerceIn(-1.0, 1.0))
            val alphaTimesA = (b0 - b2) * d / 2
            if (alphaOverA <= 0 || alphaTimesA <= 0) return@mapNotNull null
            val a = sqrt(alphaTimesA / alphaOverA)
            val alpha = sqrt(alphaTimesA * alphaOverA)
            val band = PEQBand(w0 * sampleRate / (2 * Math.PI), 40 * log10(a), sin(w0) / (2 * alpha))
            if (!band.frequency.isFinite() || !band.gain.isFinite() || !band.q.isFinite()) null else band.clamped
        }

    /**
     * Identifies this tuning in shared presets ([SharedPreset.Origin]): FNV-1a 32 over the sample rate (u32 LE), the
     * stage count (u8), each stage's b0 b1 b2 a1 a2 as stored (i32 LE: b0, b2, a2 × 2³¹; b1, a1 × 2³⁰) and the master
     * gain (i32 LE, × 2²⁶). Mirror of RaceKit `StockCurve.fingerprint`.
     */
    val fingerprint: Long
        get() {
            var h = 0x811C9DC5L
            fun add(x: Int) { h = ((h xor (x.toLong() and 0xFF)) * 0x01000193L) and 0xFFFFFFFFL }
            fun i32(v: Double) { val x = Math.round(v).toInt(); for (k in 0 until 4) add(x shr (8 * k)) }
            val rate = Math.round(sampleRate).toInt()
            for (k in 0 until 4) add(rate shr (8 * k))
            add(stages.size)
            for (st in stages) {
                i32(st.b0 * 2147483648.0); i32(st.b1 * 1073741824.0); i32(st.b2 * 2147483648.0)
                i32(st.a1 * 1073741824.0); i32(st.a2 * 2147483648.0)
            }
            i32(gain * 67108864.0)
            return h
        }

    /** Magnitude response in dB (master gain included). */
    fun responseDB(frequencies: DoubleArray): DoubleArray = DoubleArray(frequencies.size) { i ->
        val w = 2 * Math.PI * frequencies[i] / sampleRate
        val c1 = cos(w); val s1 = sin(w); val c2 = cos(2 * w); val s2 = sin(2 * w)
        var db = 20 * log10(gain)
        for (st in stages) {
            val nr = st.b0 + st.b1 * c1 + st.b2 * c2
            val ni = -(st.b1 * s1 + st.b2 * s2)
            val dr = 1 + st.a1 * c1 + st.a2 * c2
            val di = -(st.a1 * s1 + st.a2 * s2)
            db += 10 * log10((nr * nr + ni * ni) / (dr * dr + di * di))
        }
        db
    }

    companion object {
        const val NVKEY_BASE = 0xE410

        /** Old layout (AB155x/1562, Airoha SDK `PeqStageReadAudiPath`): audio path key pointing at the group list. */
        const val OLD_AUDIO_PATH_KEY = 0xF233

        /**
         * The group list key from `0xF233`: `count u16 | (type u16 | key u16)…`, the entry with type 0 (A2DP); the SDK
         * falls back to `0xF234` when there is none or the key is empty. Null when malformed. Mirror of RaceKit.
         */
        fun oldLayoutGroupList(d: ByteArray): Int? {
            if (d.isEmpty() || d.all { it.toInt() == 0 }) return 0xF234
            if (d.size < 2) return null
            val n = (d[0].toInt() and 0xFF) or ((d[1].toInt() and 0xFF) shl 8)
            if (d.size < 2 + 4 * n) return null
            for (i in 0 until n) {
                val o = 2 + 4 * i
                val type = (d[o].toInt() and 0xFF) or ((d[o + 1].toInt() and 0xFF) shl 8)
                if (type == 0) return (d[o + 2].toInt() and 0xFF) or ((d[o + 3].toInt() and 0xFF) shl 8)
            }
            return 0xF234
        }

        /** Parses an NVKEY value (without the 2 length bytes): `block count u16 | 00 00 | blocks`. 48 kHz block first. */
        fun parse(v: ByteArray): StockCurve? {
            fun u16(at: Int): Int? = if (at + 1 < v.size) v.u16(at) else null
            val count = u16(0) ?: return null
            if (count !in 1..8 || v.size < 4 || v.u8(2) != 0 || v.u8(3) != 0) return null
            var off = 4
            val blocks = mutableListOf<Pair<Int, ShortArray>>()
            repeat(count) {
                val rate = u16(off) ?: return null
                val n = u16(off + 2) ?: return null
                if (off + 4 + 2 * n > v.size) return null
                off += 4
                val o = off
                blocks += rate to ShortArray(n) { v.u16(o + 2 * it).toShort() }
                off += 2 * n
            }
            val block = blocks.firstOrNull { it.first == 2 } ?: blocks.first()
            val fs = AirohaPEQ.rateIDs.entries.firstOrNull { it.value == block.first }?.key ?: return null
            val s = block.second
            val n = s.firstOrNull()?.toInt() ?: return null
            if (n !in 1..20 || s.size != 3 + 10 * n) return null
            fun i32(at: Int): Double = (((s[at].toInt() and 0xFFFF) shl 16) or (s[at + 1].toInt() and 0xFFFF)).toDouble()
            val stages = (0 until n).map { i ->
                val b = 1 + 10 * i
                Stage(i32(b) / 2147483648.0, i32(b + 2) / 1073741824.0, i32(b + 4) / 2147483648.0,
                    i32(b + 6) / 1073741824.0, i32(b + 8) / 2147483648.0)
            }
            val gain = i32(1 + 10 * n) / 67108864.0
            if (gain <= 0) return null
            return StockCurve(stages, gain, fs)
        }
    }
}

/**
 * Fits a target magnitude curve with peaking bands inside the chip's limits (Levenberg–Marquardt on a log frequency
 * grid). Used to send "factory tuning + user curve" through `0x0E03`, which takes at most 10 bands.
 */
object PEQFit {
    /** 20 Hz … 20 kHz, log spaced. */
    val grid: DoubleArray = DoubleArray(96) { 20 * 1000.0.pow(it / 95.0) }

    /** Factory tuning plus the user's bands, as at most [maxBands] peaking bands. Two starts, the best fit wins,
     * unless the master gain cannot reach its level ([levelMiss]) and the other one is nearly as close. Depends on
     * nothing but [base] and [user]: the same EQ always plays the same, live and from a slot. */
    fun tuned(base: StockCurve, user: List<PEQBand>, maxBands: Int = AirohaPEQ.MAX_BANDS): List<PEQBand> {
        val target = targetDB(base, user)
        val starts = mutableListOf<List<PEQBand>?>(null)
        val stock = base.peakingEstimate.take(maxBands).toMutableList()
        if (stock.isNotEmpty()) {
            // Free bands start flat, spread over the octaves the stock stages leave out.
            var k = 0
            while (stock.size < maxBands) {
                stock += PEQBand(30 * 600.0.pow((k % maxBands).toDouble() / (maxBands - 1)), 0.0, 1.0)
                k++
            }
            starts += stock
        }
        val fits = starts.map { start ->
            val bands = fit(target, maxBands, start, if (start == null) 60 else 120)
            bands to rmsError(bands, target)
        }
        val best = fits.minBy { it.second }
        if (levelMiss(best.first, target) <= 0.5) return best.first
        return (fits.firstOrNull { it.second < best.second + 0.4 && levelMiss(it.first, target) <= 0.5 } ?: best).first
    }

    /** How far (dB) [bands] stay from the level of [targetDB] with the best master gain the library allows. */
    internal fun levelMiss(bands: List<PEQBand>, targetDB: DoubleArray): Double =
        kotlin.math.abs(levelExcess(bands, targetDB) + levelMatchedMaster(bands, targetDB))

    /**
     * The user's [bands] with [added] ones on top, as at most [maxBands] bands: what "Describe a change" stores. While
     * there is room the new bands are simply appended. In a full EQ, a new band at a place that already has one with
     * the same width adds to it, bands that do nothing make room, and otherwise the summed curve is fitted again.
     */
    fun adding(added: List<PEQBand>, bands: List<PEQBand>, maxBands: Int = AirohaPEQ.MAX_BANDS): List<PEQBand> {
        if (bands.size + added.size <= maxBands) return bands + added
        val all = bands.toMutableList()
        for (b in added) {
            val i = all.indexOfFirst { it.isPlainPeaking && it.frequency == b.frequency && it.q == b.q && it.gain + b.gain in -12.0..12.0 }
            if (i >= 0) all[i] = all[i].copy(gain = all[i].gain + b.gain) else all += b
        }
        if (all.size > maxBands) all.removeAll { !it.enabled || it.gain == 0.0 }
        if (all.size <= maxBands) return all
        val target = targetDB(null, all)
        // Start from the user's own bands, so the result stays close to what they know: each start leaves out one of
        // the weakest bands.
        val weakest = all.indices.sortedBy { kotlin.math.abs(all[it].gain) }
        val extra = all.size - maxBands
        return (0 until minOf(4, all.size - extra + 1)).map { shift ->
            val out = weakest.subList(shift, shift + extra).toSet()
            fit(target, maxBands, all.filterIndexed { i, _ -> i !in out }, 60)
        }.minBy { rmsError(it, target) }
    }

    /** Absolute target level in dB on [grid]: factory tuning (incl. master gain) plus the user's bands. */
    fun targetDB(base: StockCurve?, user: List<PEQBand>): DoubleArray {
        val userDB = AirohaPEQ.responseDB(user, grid)
        base ?: return userDB
        val b = base.responseDB(grid)
        return DoubleArray(grid.size) { b[it] + userDB[it] }
    }

    /**
     * Master gain (dB, within the master range) that makes [bands] play at the level of [targetDB]: without it a
     * custom EQ sounds louder than its base (the library picks about +2 dB, the presets sit at −4…0 dB).
     */
    fun levelMatchedMaster(bands: List<PEQBand>, targetDB: DoubleArray): Double {
        val master = roundHalfAway(-levelExcess(bands, targetDB) * 100) / 100
        return master.coerceIn(AirohaPEQ.MASTER_MIN, AirohaPEQ.MASTER_MAX)
    }

    /** How much louder (dB) than [targetDB] the bands play at a master gain of 0 dB. */
    private fun levelExcess(bands: List<PEQBand>, targetDB: DoubleArray): Double {
        if (targetDB.size != grid.size) return 0.0
        val payload = runCatching { AirohaPEQ.realtimePayload(bands, 0.0) }.getOrNull() ?: return 0.0
        val sent = StockCurve.parse(payload.copyOfRange(1, payload.size)) ?: return 0.0
        val sentDB = sent.responseDB(grid)
        // Compare where the ear is most sensitive to level: 100 Hz … 10 kHz.
        val diffs = grid.indices.filter { grid[it] in 100.0..10000.0 }.map { sentDB[it] - targetDB[it] }
        return diffs.sum() / maxOf(diffs.size, 1)
    }

    /** Best fit of [target] (dB on [grid], any constant offset ignored) with [n] peaking filters. */
    fun fit(target: DoubleArray, n: Int, start: List<PEQBand>? = null, iterations: Int = 60): List<PEQBand> {
        require(target.size == grid.size)
        val weights = DoubleArray(grid.size) { if (grid[it] > 16000) 0.3 else 1.0 }
        var p = DoubleArray(3 * n + 1)
        if (start != null && start.size == n) {
            start.forEachIndexed { i, b -> p[3 * i] = log10(b.frequency); p[3 * i + 1] = b.gain; p[3 * i + 2] = log10(b.q) }
        } else {
            for (k in 0 until n) p[3 * k] = log10(30 * 600.0.pow(k.toDouble() / maxOf(n - 1, 1)))
        }
        p[3 * n] = target.average()
        p = clamp(p)

        val k = grid.size
        val m = p.size
        var perBand = Array(n) { bandDB(p, it) }
        fun residualOf(bands: Array<DoubleArray>, offset: Double) = DoubleArray(k) { f ->
            var s = offset
            for (b in bands) s += b[f]
            (s - target[f]) * weights[f]
        }
        var r = residualOf(perBand, p[m - 1])
        var err = r.sumOf { it * it }
        var lambda = 1e-2
        repeat(iterations) {
            // Jacobian: a band parameter only changes that band's curve; the offset shifts everything.
            val jac = Array(m) { DoubleArray(k) }
            for (j in 0 until m - 1) {
                val q = p.copyOf()
                q[j] += 1e-4
                val band = j / 3
                val changed = bandDB(q, band)
                for (f in 0 until k) jac[j][f] = (changed[f] - perBand[band][f]) / 1e-4 * weights[f]
            }
            jac[m - 1] = weights.copyOf()
            val jtj = Array(m) { DoubleArray(m) }
            val jtr = DoubleArray(m)
            for (a in 0 until m) {
                for (b in a until m) {
                    var s = 0.0
                    for (f in 0 until k) s += jac[a][f] * jac[b][f]
                    jtj[a][b] = s
                    jtj[b][a] = s
                }
                var s = 0.0
                for (f in 0 until k) s += jac[a][f] * r[f]
                jtr[a] = s
            }
            var improved = false
            while (lambda < 1e8) {
                val a = Array(m) { jtj[it].copyOf() }
                for (i in 0 until m) a[i][i] *= 1 + lambda
                val step = solve(a, DoubleArray(m) { -jtr[it] })
                val q = clamp(DoubleArray(m) { p[it] + step[it] })
                val qBands = Array(n) { bandDB(q, it) }
                val rq = residualOf(qBands, q[m - 1])
                val eq = rq.sumOf { it * it }
                if (eq < err) {
                    val gain = (err - eq) / maxOf(err, 1e-12)
                    p = q; perBand = qBands; r = rq; err = eq; lambda /= 3
                    improved = gain > 1e-5
                    break
                }
                lambda *= 4
            }
            if (!improved || err < 1e-6) return finish(p, n)
        }
        return finish(p, n)
    }

    private fun finish(p: DoubleArray, n: Int) = (0 until n).map { i ->
        PEQBand(
            roundHalfAway(10.0.pow(p[3 * i]) * 10) / 10,
            roundHalfAway(p[3 * i + 1] * 100) / 100,
            roundHalfAway(10.0.pow(p[3 * i + 2]) * 1000) / 1000,
        ).clamped
    }

    /** Root-mean-square deviation in dB between a fit and its target (constant offset removed). */
    fun rmsError(bands: List<PEQBand>, target: DoubleArray): Double {
        val model = AirohaPEQ.responseDB(bands, grid)
        val diff = DoubleArray(model.size) { model[it] - target[it] }
        val mean = diff.average()
        return sqrt(diff.sumOf { (it - mean) * (it - mean) } / diff.size)
    }

    private fun clamp(p: DoubleArray): DoubleArray {
        val out = p.copyOf()
        val n = (p.size - 1) / 3
        val fLo = log10(AirohaPEQ.FREQUENCY_MIN); val fHi = log10(AirohaPEQ.FREQUENCY_MAX)
        val qLo = log10(AirohaPEQ.Q_MIN); val qHi = log10(AirohaPEQ.Q_MAX)
        for (i in 0 until n) {
            out[3 * i] = out[3 * i].coerceIn(fLo, fHi)
            out[3 * i + 1] = out[3 * i + 1].coerceIn(AirohaPEQ.GAIN_MIN, AirohaPEQ.GAIN_MAX)
            out[3 * i + 2] = out[3 * i + 2].coerceIn(qLo, qHi)
        }
        return out
    }

    private val trig: Array<DoubleArray> = Array(grid.size) {
        val w = 2 * Math.PI * grid[it] / 48000
        doubleArrayOf(cos(w), sin(w), cos(2 * w), sin(2 * w))
    }

    /** dB response on [grid] of band [i] in parameter vector [p] (RBJ peaking, 48 kHz). */
    private fun bandDB(p: DoubleArray, i: Int): DoubleArray {
        val f0 = 10.0.pow(p[3 * i]); val g = p[3 * i + 1]; val q = 10.0.pow(p[3 * i + 2])
        val a = 10.0.pow(g / 40)
        val w0 = 2 * Math.PI * f0 / 48000
        val alpha = sin(w0) / (2 * q)
        val c = cos(w0)
        val b0 = 1 + alpha * a; val b2 = 1 - alpha * a; val a0 = 1 + alpha / a; val a2 = 1 - alpha / a
        return DoubleArray(trig.size) { j ->
            val t = trig[j]
            val nr = b0 - 2 * c * t[0] + b2 * t[2]; val ni = 2 * c * t[1] - b2 * t[3]
            val dr = a0 - 2 * c * t[0] + a2 * t[2]; val di = 2 * c * t[1] - a2 * t[3]
            10 * log10((nr * nr + ni * ni) / (dr * dr + di * di))
        }
    }

    /** Gaussian elimination with partial pivoting. */
    private fun solve(a: Array<DoubleArray>, b: DoubleArray): DoubleArray {
        val n = b.size
        val m = Array(n) { a[it].copyOf() }
        val v = b.copyOf()
        for (c in 0 until n) {
            val piv = (c until n).maxBy { abs(m[it][c]) }
            m[c] = m[piv].also { m[piv] = m[c] }
            v[c] = v[piv].also { v[piv] = v[c] }
            if (abs(m[c][c]) <= 1e-12) continue
            for (r in c + 1 until n) {
                if (m[r][c] == 0.0) continue
                val f = m[r][c] / m[c][c]
                for (kk in c until n) m[r][kk] -= f * m[c][kk]
                v[r] -= f * v[c]
            }
        }
        val x = DoubleArray(n)
        for (i in n - 1 downTo 0) {
            if (abs(m[i][i]) <= 1e-12) continue
            var s = v[i]
            for (kk in i + 1 until n) s -= m[i][kk] * x[kk]
            x[i] = s / m[i][i]
        }
        return x
    }
}

