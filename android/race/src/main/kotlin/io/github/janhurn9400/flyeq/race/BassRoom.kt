package io.github.janhurn9400.flyeq.race

import kotlin.math.abs
import kotlin.math.ln
import kotlin.math.log10
import kotlin.math.pow

/**
 * "More bass" while Clean Bass is on. A lift right on the bass peak only makes Clean Bass turn everything down by the
 * same amount. So the wish first fills in next to the peak, where the curve is still lower, and raises the peak only
 * for what is left. The bass gets as much more energy against the rest as with the plain lift, only wider.
 * Mirror of RaceKit's BassRoom.swift.
 */
class BassRoom(base: StockCurve?, extra: List<PEQBand>, private val limitDB: Double) {
    /** What plays below the user's bands (factory tuning, Personal Tuning), in dB on [PEQFit.grid]. */
    private val below = PEQFit.targetDB(base, extra)

    /**
     * Bands that do the work of [lift] (a boost in the bass) on a curve that adds [user] dB; null when the plain lift
     * already is the best way. [bands]: the EQ's bands now. Where it has some next to the peak, those are moved instead
     * of adding new ones: a full EQ keeps its bands and does not have to be fitted again.
     */
    internal fun fill(lift: PEQBand, user: DoubleArray, bands: List<PEQBand> = emptyList()): List<PEQBand>? {
        if (lift.gain <= 0 || user.size != below.size) return null
        val places = PEQFit.grid.indices.filter { PEQFit.grid[it] in MusicHeadroom.bass }
        val freqs = DoubleArray(places.size) { PEQFit.grid[places[it]] }
        val now = DoubleArray(places.size) { below[places[it]] + user[places[it]] }
        fun response(band: PEQBand) = AirohaPEQ.responseDB(listOf(band), freqs)
        fun plus(a: DoubleArray, b: DoubleArray) = DoubleArray(a.size) { a[it] + b[it] }
        val heard = freqs.indices.filter { freqs[it] in HEARD }
        fun energy(db: DoubleArray) = 10 * log10(heard.sumOf { 10.0.pow(db[it] / 10) } / heard.size)

        val top = now.indices.maxBy { now[it] }
        val lifted = plus(now, response(lift))
        val free = maxOf(now[top], limitDB - MusicHeadroom.MARGIN)
        val liftedPeak = lifted.max()
        if (liftedPeak <= free + 0.3) return null // it fits as it is
        val wanted = energy(lifted) - 0.15

        // Left of the peak, on it (to balance what spills over from the sides), right of it.
        val peak = roundHalfAway(freqs[top].coerceIn(45.0, 90.0))
        fun place(wanted: Double, range: ClosedFloatingPointRange<Double>): PEQBand {
            val own = bands.filter { it.isPlainPeaking && it.frequency in range && it.q in 1.0..2.5 }
                .minByOrNull { abs(ln(it.frequency / wanted)) }
            return PEQBand(own?.frequency ?: roundHalfAway(wanted), 0.0, own?.q ?: WIDTH)
        }
        val left = place(peak / 1.5, maxOf(25.0, peak / 2.2)..(peak / 1.25))
        val middle = place(peak, (peak / 1.2)..(peak * 1.2))
        val right = place(peak * 1.5, (peak * 1.25)..(peak * 2.2))
        val steps = (0..(MAX_FILL * 2).toInt()).map { it * 0.5 }
        val leftDB = steps.map { response(left.copy(gain = it)) }
        val rightDB = steps.map { response(right.copy(gain = it)) }
        val cutDB = steps.map { response(middle.copy(gain = -it)) }

        var extra = 0.0
        while (extra < lift.gain) {
            val rest = lift.copy(gain = extra)
            val start = if (extra > 0) plus(now, response(rest)) else now
            val ceiling = maxOf(free, start.max()) + 0.05
            if (ceiling >= liftedPeak - 0.3) return null
            var cost = Double.MAX_VALUE
            var best: List<PEQBand>? = null
            for (l in steps.indices) for (r in steps.indices) for (c in steps.indices) {
                val now2 = steps[l] * steps[l] + steps[r] * steps[r] + steps[c] * steps[c]
                if (now2 >= cost) continue
                val sum = DoubleArray(freqs.size) { start[it] + leftDB[l][it] + rightDB[r][it] + cutDB[c][it] }
                if (sum.any { it > ceiling } || energy(sum) < wanted) continue
                cost = now2
                best = listOf(left.copy(gain = steps[l]), middle.copy(gain = -steps[c]), right.copy(gain = steps[r]), rest)
                    .filter { it.gain != 0.0 }
            }
            best?.let { return it }
            extra += 0.5
        }
        return null
    }

    private companion object {
        /** Where the energy of the wish is compared. */
        val HEARD = 30.0..125.0
        /** Most a gap next to the peak is filled, so the curve keeps its shape. */
        const val MAX_FILL = 5.0
        const val WIDTH = 1.4
    }
}
