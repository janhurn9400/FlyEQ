package io.github.janhurn9400.flyeq.race

import java.util.UUID
import kotlin.math.abs
import kotlin.math.roundToLong

/** Whole-number rounding like Swift's `rounded()` (half away from zero). */
internal fun Double.whole(): Double = if (this >= 0) (this + 0.5).let { kotlin.math.floor(it) } else -kotlin.math.floor(-this + 0.5)

/** How a custom EQ is edited: three tone controls, ten fixed bands, or free parametric bands. */
enum class EQMode(val raw: Int) {
    BASIC(0), GRAPHIC(1), PARAMETRIC(2);

    companion object {
        fun of(raw: Int): EQMode? = entries.firstOrNull { it.raw == raw }
    }
}

/**
 * A user-defined EQ curve. Only parameters, never raw RACE bytes (CLAUDE.md, Phase 5): the app always builds the
 * command itself via [FlyccCommand.realtimePEQ], which validates every value. Mirror of FlyEQ/Sources/CustomEQ.swift.
 */
/** The result of "Find my sound" an EQ was made from: bass, mids and treble in dB, its factory tuning, when. */
/**
 * The result of "Find my sound". [tuning]: the Personal Tuning that played on top during the search (empty: off; null:
 * found before this was recorded); a changed tuning adds to the found EQ or leaves a gap ([AppModel.tuningChanged]).
 */
data class FoundSound(
    /** The three controls in dB: bass, vocals, treble ([SoundAxes]), or bass, mids, treble ([ToneEQ]) when [axes] is 1. */
    val tone: List<Double>,
    val base: EQPreset,
    val date: Long,
    val tuning: List<PEQBand>? = null,
    /** Which controls [tone] holds: 1 [ToneEQ] (basic-mode EQ, found before 2026-12-08), 2 [SoundAxes] (graphic EQ). */
    val axes: Int = 2,
    /** What the blind comparisons chose per control, before any dragging on the result (null: found before this was
     *  recorded, 2026-12-16). Same axes as [tone]. */
    val chosen: List<Double>? = null,
) {
    /** The EQ the test made from [tone]. */
    val mode: EQMode get() = if (axes == 1) EQMode.BASIC else EQMode.GRAPHIC
    val bands: List<PEQBand> get() = if (axes == 1) ToneEQ.bands(tone) else SoundAxes.bands(tone)
}

data class CustomEQ(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val bands: List<PEQBand>,
    val mode: EQMode = EQMode.GRAPHIC,
    /** Bass, mid and treble in dB ([ToneEQ]); only meaningful in [EQMode.BASIC], where it defines [bands]. */
    val tone: List<Double> = listOf(0.0, 0.0, 0.0),
    /** The factory tuning the bands are added to (null = flat). `0x0E03` replaces the preset curve. */
    val base: EQPreset? = EQPreset.SL_EQ,
    /** Colour theme of the share card; null = derived from the id. */
    val theme: Int? = null,
    /** The curve last saved to a slot on the buds (as the buds store it), used to recognise that slot. */
    val slotBands: List<PEQBand>? = null,
    /** The bands and base the slot was written from: when they differ now, the copy on the buds is outdated. */
    val slotSource: List<PEQBand>? = null,
    val slotBase: EQPreset? = null,
    /** The hearing compensation baked into the slot when it was written (null = none). */
    val slotHearing: List<PEQBand>? = null,
    /** The music limiter the slot's level was made for (Clean Bass), null = none. */
    val slotLimit: Double? = null,
    /** Old layout (Max V3 TB): the coefficients written, as hex. It stores no bands, so the slot is recognised by them. */
    val slotCoef: String? = null,
    /** Set when "Find my sound" made this EQ: its original result. Stays when the EQ is adjusted later. */
    val found: FoundSound? = null,
    /** Set when "Describe your sound" built this EQ from a description (marks the row with a ✨). */
    val described: Boolean = false,
    /** What "Describe a change" did to this EQ, change by change; null when nothing was described. */
    val changes: EQChangeLog? = null,
    /** The mode to go back to when every described change is off again. */
    val modeBeforeChanges: EQMode? = null,
) {
    /** Edits the described changes and rebuilds the curve with them ([EQChangeLog.update]). */
    fun withChanges(room: BassRoom? = null, change: (List<EQChange>) -> List<EQChange>): CustomEQ {
        val log = (changes ?: EQChangeLog(bands)).update(bands, room, change)
        val before = if (changes == null) mode else modeBeforeChanges
        val untouched = !log.hasActive && log.result == log.origin
        return copy(
            bands = log.result,
            mode = if (untouched) before ?: EQMode.PARAMETRIC else EQMode.PARAMETRIC,
            changes = log.takeIf { it.changes.isNotEmpty() },
            modeBeforeChanges = before.takeIf { log.changes.isNotEmpty() },
        )
    }

    /** Still exactly what "Find my sound" found (not adjusted since). */
    val isUnchangedFind: Boolean
        get() = found != null && base == found.base && bands == found.bands

    /** Values clamped and band count limited, so a stored or edited curve is always sendable, and the mode consistent. */
    val sanitized: CustomEQ
        get() {
            var b = bands.take(AirohaPEQ.MAX_BANDS).map { it.clamped }
            if (b.isEmpty()) b = GraphicEQ.bands(emptyList())
            val t = (0 until 3).map { i -> tone.getOrNull(i)?.whole()?.coerceIn(ToneEQ.MIN, ToneEQ.MAX) ?: 0.0 }
            var m = mode
            if (m != EQMode.PARAMETRIC && !GraphicEQ.matches(b)) m = EQMode.PARAMETRIC
            if (m == EQMode.BASIC && b != ToneEQ.bands(t)) m = EQMode.GRAPHIC
            return copy(bands = b, tone = t, mode = m)
        }

    /** Whether switching to [target] keeps the curve exactly (otherwise the app asks first). */
    fun switchIsLossless(target: EQMode): Boolean = when (target) {
        EQMode.PARAMETRIC -> true
        EQMode.GRAPHIC -> mode != EQMode.PARAMETRIC || GraphicEQ.matches(bands)
        EQMode.BASIC -> mode == EQMode.BASIC || bands == ToneEQ.bands(tone) || ToneEQ.represents(bands)
    }

    /** Switches the editing mode. Going to a simpler mode approximates the curve. */
    fun withMode(target: EQMode): CustomEQ = when (target) {
        EQMode.PARAMETRIC -> copy(mode = target)
        EQMode.GRAPHIC -> copy(mode = target, bands = if (GraphicEQ.matches(bands)) bands else GraphicEQ.approximating(bands))
        EQMode.BASIC -> {
            // Unchanged since basic mode: keep the stored tone values (rounding makes the fit ambiguous).
            val t = if (bands != ToneEQ.bands(tone)) {
                ToneEQ.fit(if (GraphicEQ.matches(bands)) bands else GraphicEQ.approximating(bands))
            } else tone
            copy(mode = target, tone = t, bands = ToneEQ.bands(t))
        }
    }

    /** Basic mode: sets one tone control and rebuilds the bands from it. */
    fun withTone(index: Int, gain: Double): CustomEQ {
        val t = tone.toMutableList().also { it[index] = gain.whole().coerceIn(ToneEQ.MIN, ToneEQ.MAX) }
        return copy(tone = t, bands = ToneEQ.bands(t))
    }

    /** Back to 0 dB. The user's own parametric bands stay (frequency, Q, type, on/off), only their gain goes. */
    fun reset(): CustomEQ = copy(
        tone = listOf(0.0, 0.0, 0.0),
        bands = when (mode) {
            EQMode.BASIC -> ToneEQ.bands(listOf(0.0, 0.0, 0.0))
            EQMode.GRAPHIC -> GraphicEQ.bands(emptyList())
            EQMode.PARAMETRIC -> bands.map { it.copy(gain = 0.0) }
        },
    )

    companion object {
        /** A flat new curve on top of [base] (the preset that is playing, so the sound does not change when applied). */
        fun new(name: String, base: EQPreset? = EQPreset.SL_EQ) =
            CustomEQ(name = name, bands = ToneEQ.bands(listOf(0.0, 0.0, 0.0)), mode = EQMode.BASIC, base = base)

        /** A new band in the widest gap between the existing ones (log scale). */
        fun nextBand(after: List<PEQBand>): PEQBand {
            val lo = kotlin.math.log10(AirohaPEQ.FREQUENCY_MIN)
            val hi = kotlin.math.log10(AirohaPEQ.FREQUENCY_MAX)
            val points = listOf(lo) + after.map { kotlin.math.log10(it.frequency) }.sorted() + listOf(hi)
            var gap = 0.0
            var mid = (lo + hi) / 2
            for ((a, b) in points.zipWithNext()) if (b - a > gap) { gap = b - a; mid = (a + b) / 2 }
            return PEQBand(Math.pow(10.0, mid).roundToLong().toDouble(), 0.0, 1.0)
        }
    }
}

/** Basic mode: three tone controls spread over the ten graphic bands with soft overlaps. */
/**
 * The three controls "Find my sound" compares (bass, vocals, treble). Not [ToneEQ]: its mids are so broad that after
 * level matching "more mids" sounds like less bass and treble. Vocals is a narrower presence bump around 2 kHz
 * (1–4 kHz). The result is a graphic EQ, so the test plays exactly what is saved. Mirror of `SoundAxes` (Swift).
 */
object SoundAxes {
    val weights: List<DoubleArray> = listOf(
        doubleArrayOf(0.85, 0.85, 0.65, 0.25, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0),
        doubleArrayOf(0.0, 0.0, 0.0, 0.0, 0.0, 0.25, 0.8, 0.4, 0.0, 0.0),
        doubleArrayOf(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.2, 0.85, 0.85),
    )

    fun gains(tone: List<Double>): List<Double> = GraphicEQ.frequencies.indices.map { i ->
        (0 until 3).fold(0.0) { acc, k -> acc + weights[k][i] * (tone.getOrNull(k) ?: 0.0) }.whole()
    }

    fun bands(tone: List<Double>): List<PEQBand> = GraphicEQ.bands(gains(tone))
}

object ToneEQ {
    const val MIN = -6.0
    const val MAX = 6.0

    /** Share of each tone control per graphic band (32 Hz … 16 kHz). */
    val weights: List<DoubleArray> = listOf(
        doubleArrayOf(0.85, 0.85, 0.65, 0.25, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0),
        doubleArrayOf(0.0, 0.0, 0.1, 0.45, 0.8, 0.8, 0.55, 0.15, 0.0, 0.0),
        doubleArrayOf(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.15, 0.55, 0.85, 0.85),
    )

    fun gains(tone: List<Double>): List<Double> = GraphicEQ.frequencies.indices.map { i ->
        (0 until 3).fold(0.0) { acc, k -> acc + weights[k][i] * (tone.getOrNull(k) ?: 0.0) }.whole()
    }

    fun bands(tone: List<Double>): List<PEQBand> = GraphicEQ.bands(gains(tone))

    /** Tone values that come closest to the given graphic bands (least squares, then rounded and clamped). */
    fun fit(bands: List<PEQBand>): List<Double> {
        val g = bands.map { it.gain }
        val a = Array(3) { r -> DoubleArray(3) { c -> weights[r].indices.sumOf { weights[r][it] * weights[c][it] } } }
        val b = DoubleArray(3) { r -> weights[r].indices.sumOf { weights[r][it] * (g.getOrNull(it) ?: 0.0) } }
        fun det(m: Array<DoubleArray>) =
            m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1]) - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0]) +
                m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0])
        val d = det(a)
        return (0 until 3).map { k ->
            val m = Array(3) { r -> a[r].copyOf().also { it[k] = b[r] } }
            (det(m) / d).whole().coerceIn(MIN, MAX)
        }
    }

    /** True when the bands are exactly what some tone setting produces. */
    fun represents(bands: List<PEQBand>): Boolean = GraphicEQ.matches(bands) && bands(fit(bands)) == bands
}

/** Ten octave bands at fixed frequencies, gain in whole dB. */
object GraphicEQ {
    val frequencies = doubleArrayOf(32.0, 64.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0)
    val labels = listOf("32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k")

    /** One octave wide (Q ≈ 1.41), so neighbouring bands blend into a smooth curve. */
    const val Q = 1.4
    const val MIN = -12.0
    const val MAX = 12.0

    /** Ten bands from the given gains (missing ones are 0 dB). */
    fun bands(gains: List<Double>): List<PEQBand> =
        frequencies.mapIndexed { i, f -> PEQBand(f, (gains.getOrNull(i) ?: 0.0).coerceIn(MIN, MAX), Q) }

    fun matches(bands: List<PEQBand>): Boolean =
        bands.size == frequencies.size && bands.zip(frequencies.toList()).all { (b, f) ->
            b.isPlainPeaking && b.frequency == f && b.q == Q && b.gain in MIN..MAX && b.gain == b.gain.whole()
        }

    /**
     * The nearest simple curve for any set of bands. Neighbouring octave bands overlap, so the gains are solved so
     * that the summed response at the ten frequencies matches, instead of copying the response values.
     */
    fun approximating(bands: List<PEQBand>): List<PEQBand> {
        val target = AirohaPEQ.responseDB(bands, frequencies)
        var gains = target.toList()
        repeat(12) {
            val now = AirohaPEQ.responseDB(bands(gains), frequencies)
            gains = gains.indices.map { i -> (gains[i] + 0.7 * (target[i] - now[i])).coerceIn(MIN, MAX) }
        }
        return bands(gains.map { it.whole() })
    }
}

/** Display helpers shared by the editor. */
object BandText {
    fun frequency(f: Double): String =
        if (f >= 1000) "${"%.1f".format(java.util.Locale.getDefault(), f / 1000).removeSuffix(".0").removeSuffix(",0")} kHz" else "${f.roundToLong()} Hz"

    fun gain(g: Double): String = "${if (g >= 0) "+" else "−"}${"%.1f".format(java.util.Locale.getDefault(), abs(g))} dB"
}
