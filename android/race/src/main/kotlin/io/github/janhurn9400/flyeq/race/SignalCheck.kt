package io.github.janhurn9400.flyeq.race

import kotlin.math.abs

/**
 * What the pop-up can do with the signals of one pair, found out by listening while its case is opened once. The clones
 * imitate the same signal but do not all fill it in the same way (docs/protocol.md → "Pop-up signal"). Listens only.
 */
object SignalCheck {
    enum class Result {
        /** The signal names the pair itself and a battery was there: the pop-up comes when the case opens. */
        OPENS,
        /** A battery, but nothing says whose: the pop-up has to wait until the pair connects to the phone. */
        CONNECTS,
        /** Nothing the pop-up could use. */
        NOTHING,
    }

    /** Which of the two battery fields holds the truth. */
    enum class Field { FINE, COARSE }

    /** [field] null: both or neither fit, so the usual rules stay. */
    data class Finding(val result: Result, val battery: ProximitySignal.Batteries? = null, val field: Field? = null)

    /** 1 % steps, but the battery may have moved on a little since it was read. */
    private const val FINE_TOLERANCE = 5
    /** 10 % steps, rounded either way. */
    private const val COARSE_TOLERANCE = 10

    /**
     * From the signals [heard] since the case was opened. [own]: the pair's address. [known]: its battery as the pair
     * itself reported it over the control connection, null if it was not connected.
     */
    fun evaluate(heard: List<BatteryPopup.Heard>, own: Set<String>, headphones: Boolean?, known: ProximitySignal.Batteries?): Finding {
        val mine = heard.filter { it.signal.address?.lowercase() in own }
        val field = if (headphones == true || known == null) null else field(heard, headphones, known)
        val battery = mine.asReversed().firstNotNullOfOrNull { BatteryPopup.batteries(it.signal) } ?: BatteryPopup.reading(heard, headphones, field)
        return when {
            battery == null -> Finding(Result.NOTHING)
            mine.isNotEmpty() -> Finding(Result.OPENS, battery, field)
            else -> Finding(Result.CONNECTS, battery, field)
        }
    }

    /** Only when one sender was near and exactly one of the fields agrees with the [known] battery. */
    private fun field(heard: List<BatteryPopup.Heard>, headphones: Boolean?, known: ProximitySignal.Batteries): Field? {
        val near = heard.filter { it.signal.form == ProximitySignal.Form.STATUS && it.rssi >= BatteryPopup.MIN_RSSI && (headphones == null || it.signal.isHeadphones == headphones) }
        if (near.map { it.sender }.distinct().size != 1) return null
        val s = near.last().signal
        val fine = s.open?.let { agrees(it, known, FINE_TOLERANCE) } ?: return null
        val coarse = s.standard?.let { agrees(it, known, COARSE_TOLERANCE) } ?: return null
        return if (fine == coarse) null else if (fine) Field.FINE else Field.COARSE
    }

    /** Null when there is nothing to compare. The case is left out: earbuds often only guess it. */
    private fun agrees(a: ProximitySignal.Batteries, b: ProximitySignal.Batteries, tolerance: Int): Boolean? {
        val pairs = listOf(a.left to b.left, a.right to b.right).mapNotNull { (x, y) -> x?.percent?.let { p -> y?.percent?.let { p to it } } }
        return if (pairs.isEmpty()) null else pairs.all { (x, y) -> abs(x - y) <= tolerance }
    }
}
