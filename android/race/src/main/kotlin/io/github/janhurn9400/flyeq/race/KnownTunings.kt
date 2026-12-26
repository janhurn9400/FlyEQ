package io.github.janhurn9400.flyeq.race

import kotlin.math.abs
import kotlin.math.ln
import kotlin.math.log2

/**
 * Factory tunings FlyEQ knows without the earbuds at hand, from read-only dumps of real ones: they tell what an EQ made
 * on that model changes against its normal sound. Mirror of RaceKit `KnownTunings.swift`.
 */
object KnownTunings {
    private val curves: Map<String, Map<EQPreset, StockCurve>> by lazy {
        knownTuningPayloads.mapValues { (_, rows) ->
            rows.mapIndexedNotNull { i, hex ->
                val bytes = ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
                EQPreset.of(i)?.let { p -> StockCurve.parse(bytes)?.let { p to it } }
            }.toMap()
        }
    }

    /** The factory curves of a model ([CloneModels] id); empty when FlyEQ has none. */
    fun stock(model: String?): Map<EQPreset, StockCurve> = model?.let { curves[it] }.orEmpty()
}

/** The standard factory preset, the sound the earbuds have out of the box (SL EQ, Z EQ …). */
val STANDARD_PRESET = EQPreset.SL_EQ

private val octaves = doubleArrayOf(32.0, 64.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0)

/**
 * The same EQ carried over to other earbuds: what it changes against the standard factory tuning of the earbuds it was
 * made on, put on top of the user's own standard tuning. A factory tuning mostly evens out the hardware, so the
 * difference to it is the part that can travel. An estimate, see the Swift version.
 *
 * Null when there is nothing to do (made on earbuds like the user's, or built on the standard preset, which every pair
 * brings itself) or when it cannot be done (either tuning unknown, or too far off for the ten bands).
 */
fun SharedPreset.adaptedTo(model: String?, stock: Map<EQPreset, StockCurve>): SharedPreset? {
    val theirModel = origin?.model
    if (isMadeFor(model, stock) || theirModel == null || base == STANDARD_PRESET.raw || stock[STANDARD_PRESET] == null) return null
    val theirs = KnownTunings.stock(theirModel)
    val standard = theirs[STANDARD_PRESET] ?: return null
    // One model can ship with different tunings: only the one the EQ was really made on counts.
    val start = base?.let { b -> EQPreset.of(b)?.let { theirs[it] }?.takeIf { it.fingerprint == origin?.tuning } ?: return null }
    val grid = PEQFit.grid
    val from = PEQFit.targetDB(start, emptyList())
    val std = standard.responseDB(grid)
    // Narrow dips and peaks of a factory tuning tame resonances of that hardware; only its broad shape travels.
    val tuning = smoothed(DoubleArray(grid.size) { from[it] - std[it] })
    val own = AirohaPEQ.responseDB(displayBands, grid)
    val change = DoubleArray(grid.size) { own[it] + tuning[it] }
    val gains = octaveGains(change)
    // Judged where it is audible, with the gallery's measure for "sounds alike".
    val audible = grid.indices.filter { grid[it] in 30.0..16000.0 }
    val got = AirohaPEQ.responseDB(octaveBands(gains.map { it.toDouble() }), DoubleArray(audible.size) { grid[audible[it]] })
    if (SoundMatch.distance(got, DoubleArray(audible.size) { change[audible[it]] }) > SoundMatch.CLOSE) return null
    return runCatching {
        copy(base = STANDARD_PRESET.raw, curve = SharedPreset.Curve.Graphic(gains), origin = null).validated()
    }.getOrNull()
}

private fun octaveBands(gains: List<Double>) = octaves.mapIndexed { i, f -> PEQBand(f, gains[i], 1.4) }

/** Octave gains (whole dB) whose summed response follows [db] on [PEQFit.grid], its average level left out. */
private fun octaveGains(db: DoubleArray): List<Int> {
    val near = octaves.map { f -> PEQFit.grid.indices.minBy { abs(ln(PEQFit.grid[it] / f)) } }
    val level = near.sumOf { db[it] } / near.size
    val target = near.map { db[it] - level }
    var gains = target
    repeat(12) {
        val now = AirohaPEQ.responseDB(octaveBands(gains), octaves)
        gains = gains.mapIndexed { i, g -> (g + 0.7 * (target[i] - now[i])).coerceIn(-12.0, 12.0) }
    }
    return gains.map { Math.round(it).toInt() }
}

/** Moving average one octave wide over [PEQFit.grid]. */
private fun smoothed(db: DoubleArray): DoubleArray = DoubleArray(db.size) { i ->
    db.indices.filter { abs(log2(PEQFit.grid[it] / PEQFit.grid[i])) <= 0.5 }.map { db[it] }.average()
}
