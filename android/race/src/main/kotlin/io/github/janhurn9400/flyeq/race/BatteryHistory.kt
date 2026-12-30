package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.double
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/**
 * One reading of the battery status push, as the app stores it. Times are Unix seconds; the compact JSON keys match
 * RaceKit (`BatterySample`) and `shared/fixtures/battery-history.json`.
 */
data class BatterySample(
    val time: Double,
    /** 1..100; null when the bud was not reported (the push says 0 for a bud that is off or out of range). */
    val left: Int?,
    val right: Int?,
    val case: Int?,
    val leftCharging: Boolean = false,
    val rightCharging: Boolean = false,
    val caseCharging: Boolean = false,
    /** [NoiseControl] raw value while the sample was taken, null when unknown. */
    val noise: Int? = null,
) {
    fun level(side: BatteryHistory.Side): Int? = when (side) {
        BatteryHistory.Side.LEFT -> left
        BatteryHistory.Side.RIGHT -> right
        BatteryHistory.Side.CASE -> case
    }

    fun charging(side: BatteryHistory.Side): Boolean = when (side) {
        BatteryHistory.Side.LEFT -> leftCharging
        BatteryHistory.Side.RIGHT -> rightCharging
        BatteryHistory.Side.CASE -> caseCharging
    }

    /** Same levels, charging flags and noise mode: a repeated push that adds nothing. */
    fun sameReading(o: BatterySample) = copy(time = o.time) == o

    fun toJson(): JsonObject = buildJsonObject {
        put("t", time)
        left?.let { put("l", it) }
        right?.let { put("r", it) }
        case?.let { put("c", it) }
        if (leftCharging) put("lc", true)
        if (rightCharging) put("rc", true)
        if (caseCharging) put("cc", true)
        noise?.let { put("n", it) }
    }

    companion object {
        fun of(b: Battery, noise: NoiseControl?, timeMillis: Long): BatterySample {
            fun level(l: Level) = l.percent.takeIf { it in 1..100 }
            return BatterySample(
                timeMillis / 1000.0, level(b.left), level(b.right), level(b.case),
                b.left.charging, b.right.charging, b.case.charging, noise?.raw,
            )
        }

        fun fromJson(o: JsonObject): BatterySample {
            fun int(k: String) = (o[k] as? JsonPrimitive)?.intOrNull
            fun bool(k: String) = (o[k] as? JsonPrimitive)?.booleanOrNull ?: false
            return BatterySample(
                o["t"]!!.jsonPrimitive.double, int("l"), int("r"), int("c"), bool("lc"), bool("rc"), bool("cc"), int("n"),
            )
        }

        fun listFromJson(a: JsonArray): List<BatterySample> = a.map { fromJson(it.jsonObject) }
    }
}

/**
 * The battery log and what it tells about the buds: how long a charge lasts in each noise mode, how much is left,
 * whether the batteries hold less than they used to, and how many charge cycles they have done. Mirror of RaceKit's
 * `BatteryHistory`; see there for the reasoning (drain between new lows, from 95 % down, once the level has settled).
 */
class BatteryHistory(samples: List<BatterySample> = emptyList()) {
    enum class Side(val key: String) { LEFT("left"), RIGHT("right"), CASE("case") }

    /** A stretch of uninterrupted listening on one bud: no charging, no gap, one noise mode. */
    data class Drain(val start: Double, val end: Double, val percent: Int, val noise: Int?) {
        val minutes: Double get() = (end - start) / 60
    }

    data class Rate(val minutesPerPercent: Double, val modeSpecific: Boolean)
    data class Week(val time: Double, val hours: Double)

    private val list = samples.sortedBy { it.time }.toMutableList()
    val samples: List<BatterySample> get() = list

    /** Whether [record] would keep [s]: it has a level and does not repeat the last reading within [HEARTBEAT]. */
    fun accepts(s: BatterySample): Boolean {
        if (s.left == null && s.right == null && s.case == null) return false
        val last = list.lastOrNull() ?: return true
        return s.time >= last.time && !(s.sameReading(last) && s.time - last.time < HEARTBEAT)
    }

    /** Adds a reading unless it repeats the last one within [HEARTBEAT]. Drops readings older than [KEEP]. */
    fun record(s: BatterySample): Boolean {
        if (!accepts(s)) return false
        list.add(s)
        val cutoff = s.time - KEEP
        if (list.first().time < cutoff) list.removeAll { it.time < cutoff }
        return true
    }

    /** The listening stretches of one bud, oldest first. */
    fun drains(side: Side): List<Drain> {
        val result = mutableListOf<Drain>()
        var begin = 0.0
        var low: Int? = null
        var noise: Int? = null
        var first: Pair<Double, Int>? = null
        var last: Pair<Double, Int>? = null
        var previousTime: Double? = null

        fun close() {
            val f = first
            val l = last
            if (f != null && l != null && l.first - f.first >= MIN_STRETCH) {
                result.add(Drain(f.first, l.first, f.second - l.second, noise))
            }
            first = null
            last = null
            low = null
        }

        for (s in list) {
            val gap = previousTime?.let { s.time - it > MAX_GAP } ?: false
            previousTime = s.time
            val now = s.level(side)
            if (now == null || s.charging(side)) { close(); continue }
            val lowest = low
            if (lowest == null || gap || s.noise != noise || now > lowest + FLICKER) {
                close()
                begin = s.time
                low = now
                noise = s.noise
                continue
            }
            if (now >= lowest) continue
            low = now
            if (s.time - begin >= SETTLE && now <= SAG_LEVEL) {
                if (first == null) first = s.time to now else last = s.time to now
            }
        }
        close()
        return result
    }

    /** Minutes one percent lasts; null without at least [MIN_PERCENT] of drain. */
    fun minutesPerPercent(
        side: Side, noise: Int? = null, since: Double = Double.NEGATIVE_INFINITY, until: Double = Double.POSITIVE_INFINITY,
    ): Double? {
        val ds = drains(side).filter { it.end > since && it.end <= until && (noise == null || it.noise == noise) }
        val percent = ds.sumOf { it.percent }
        if (percent < MIN_PERCENT) return null
        return ds.sumOf { it.minutes } / percent
    }

    /** The rate for [noise] if there is enough data in that mode, otherwise across all modes. */
    fun rate(side: Side, noise: Int?): Rate? {
        if (noise != null) minutesPerPercent(side, noise)?.let { return Rate(it, true) }
        return minutesPerPercent(side)?.let { Rate(it, false) }
    }

    fun remaining(side: Side, level: Int, noise: Int?): Double? = rate(side, noise)?.let { level * it.minutesPerPercent * 60 }

    /** Seconds of listening left until the first bud runs out. */
    fun remaining(left: Int?, right: Int?, noise: Int?): Double? = listOfNotNull(
        left?.let { remaining(Side.LEFT, it, noise) },
        right?.let { remaining(Side.RIGHT, it, noise) },
    ).minOrNull()

    /** The noise mode with the most measured drain (ties: the lower raw value). */
    fun mainNoise(side: Side): Int? {
        val percent = mutableMapOf<Int, Int>()
        for (d in drains(side)) d.noise?.let { percent[it] = (percent[it] ?: 0) + d.percent }
        return percent.entries.maxWithOrNull(compareBy<Map.Entry<Int, Int>> { it.value }.thenByDescending { it.key })?.key
    }

    /** A full charge in hours per week (7-day bins from the first sample), in the main noise mode. */
    fun weeklyFullCharge(side: Side): List<Week> {
        val start = list.firstOrNull()?.time ?: return emptyList()
        val end = list.last().time
        val week = 7 * 24 * 3600.0
        val noise = mainNoise(side)
        val out = mutableListOf<Week>()
        var t = start
        while (t <= end) {
            minutesPerPercent(side, noise, t, t + week)?.let { out.add(Week(t, it * 100 / 60)) }
            t += week
        }
        return out
    }

    /** -0.12 = a full charge lasts 12 % less than in the first measured week; needs two weeks between them. */
    fun healthChange(side: Side): Double? {
        val weeks = weeklyFullCharge(side)
        val first = weeks.firstOrNull() ?: return null
        val last = weeks.last()
        if (last.time - first.time < 14 * 24 * 3600) return null
        return last.hours / first.hours - 1
    }

    /** All charged percent added up, divided by 100. */
    fun chargeCycles(side: Side): Double {
        var charged = 0
        var previous: Int? = null
        var previousTime: Double? = null
        for (s in list) {
            val level = s.level(side)
            val p = previous
            val pt = previousTime
            if (level != null && p != null && level > p && s.charging(side) && pt != null && s.time - pt <= MAX_GAP) {
                charged += level - p
            }
            previous = level
            previousTime = s.time
        }
        return charged / 100.0
    }

    fun fullCharge(side: Side): Double? =
        (minutesPerPercent(side, mainNoise(side)) ?: minutesPerPercent(side))?.let { it * 100 / 60 }

    /** Samples from [since] on, thinned to about [maxPoints] (keeping the first and last). */
    fun chartSamples(since: Double, maxPoints: Int = 400): List<BatterySample> {
        val window = list.filter { it.time >= since }
        if (window.size <= maxPoints || maxPoints <= 1) return window
        val step = (window.size - 1).toDouble() / (maxPoints - 1)
        return (0 until maxPoints).map { window[Math.round(it * step).toInt()] }
    }

    /** The log as stored on the device: a compact JSON array of samples (same keys as on iOS and the Mac). */
    fun encode(): String = JsonArray(list.map { it.toJson() }).toString()

    companion object {
        /** Reads [encode]'s output; null for anything else. */
        fun decode(text: String): BatteryHistory? = runCatching {
            BatteryHistory(BatterySample.listFromJson(Json.parseToJsonElement(text).jsonArray))
        }.getOrNull()

        const val MAX_GAP = 15 * 60.0
        const val SAG_LEVEL = 95
        /** A rise up to this many percent is flicker; more begins a new stretch. */
        const val FLICKER = 3
        /** The level settles this long after the case, a gap or a change of the noise mode. */
        const val SETTLE = 5 * 60.0
        const val MIN_STRETCH = 15 * 60.0
        const val MIN_PERCENT = 20
        const val HEARTBEAT = 10 * 60.0
        const val KEEP = 180 * 24 * 3600.0
    }
}
