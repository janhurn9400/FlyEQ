package io.github.janhurn9400.flyeq.race

import kotlin.math.pow
import kotlin.math.sqrt

/**
 * How close an EQ sounds to the user's own sound (the "Find My Sound" result), for "Best match" in the gallery.
 * Compares what is heard: the factory tuning plus the EQ's bands, as a shape only (level does not count).
 * Mirror of RaceKit `SoundMatch.swift`; fixtures: `shared/fixtures/sound-match.json`.
 */
object SoundMatch {
    /** 40 points from 30 Hz to 16 kHz, evenly spaced on a log scale. */
    val frequencies: DoubleArray = DoubleArray(40) { 30.0 * (16000.0 / 30.0).pow(it / 39.0) }
    /** Up to this distance (dB) two curves count as a match. */
    const val CLOSE = 1.5

    /** Root mean square of the difference after removing each curve's mean, in dB. 0 = the same shape. */
    fun distance(a: DoubleArray, b: DoubleArray): Double {
        require(a.size == b.size && a.isNotEmpty())
        val ma = a.average(); val mb = b.average()
        var sum = 0.0
        for (i in a.indices) { val d = (a[i] - ma) - (b[i] - mb); sum += d * d }
        return sqrt(sum / a.size)
    }

    /** An EQ as heard: its bands on top of its factory tuning (null base = the bands alone). */
    data class Sound(val bands: List<PEQBand>, val base: EQPreset?)

    /** Distance between two EQs as heard; without the factory tunings only the same base compares, else null. */
    fun distance(a: Sound, b: Sound, stock: Map<EQPreset, StockCurve>): Double? {
        fun heard(s: Sound): DoubleArray? {
            val own = AirohaPEQ.responseDB(s.bands, frequencies)
            val base = s.base ?: return own
            val curve = stock[base]?.responseDB(frequencies) ?: return null
            return DoubleArray(own.size) { own[it] + curve[it] }
        }
        val ha = heard(a); val hb = heard(b)
        if (ha != null && hb != null) return distance(ha, hb)
        if (a.base != b.base) return null
        return distance(AirohaPEQ.responseDB(a.bands, frequencies), AirohaPEQ.responseDB(b.bands, frequencies))
    }
}

/** Entries by distance (closest first); entries without one follow, newest first. Ties keep the gallery's order. */
fun PresetGallery.ranked(distances: Map<String, Double>): List<PresetGallery.Entry> =
    entries.withIndex().sortedWith(compareBy<IndexedValue<PresetGallery.Entry>>(
        { distances[it.value.id] == null }, { distances[it.value.id] ?: 0.0 }, { it.index })).map { it.value }
