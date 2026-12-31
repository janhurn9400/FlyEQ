package io.github.janhurn9400.flyeq.race

/**
 * How the picture on the battery pop-up comes in. The values say where it starts; it always ends at rest.
 * [turn]: degrees around the upright axis, [tilt] towards the viewer, [folded]: headphones start with flat ear cups,
 * [size] at the start and [swing] (how far it overshoots) in percent, [tenths] of a second for all of it.
 */
data class PopupEntrance(
    val turn: Int = 0, val tilt: Int = 0, val folded: Boolean = false, val from: From = From.MIDDLE,
    val size: Int = 100, val swing: Int = 0, val tenths: Int = 30,
) {
    /** Where it comes from; two earbuds come from both sides. */
    enum class From { TOP, BOTTOM, SIDE, MIDDLE }

    /** The ready-made ones, in the order they are offered. */
    val preset: Preset? get() = Preset.entries.firstOrNull { it.entrance == this }

    enum class Preset(val entrance: PopupEntrance) {
        UNFOLD(PopupEntrance(turn = 75, tilt = -28, folded = true, tenths = 36)),
        TURN(PopupEntrance(turn = 360, tenths = 65)),
        LAND(PopupEntrance(turn = 25, tilt = 30, from = From.TOP, swing = 60, tenths = 28)),
        RISE(PopupEntrance(turn = 50, tilt = -40, from = From.BOTTOM, size = 60, tenths = 32)),
        SWING(PopupEntrance(turn = 200, from = From.SIDE, swing = 45, tenths = 34)),
        CALM(PopupEntrance(turn = 35, tilt = -8, tenths = 30)),
        NONE(PopupEntrance()),
    }

    /** Within what the editor offers. */
    val checked get() = copy(turn = turn.coerceIn(TURNS), tilt = tilt.coerceIn(TILTS), size = size.coerceIn(SIZES), swing = swing.coerceIn(SWINGS), tenths = tenths.coerceIn(TENTHS))

    internal fun encode() = listOf(KEY, turn, tilt, if (folded) 1 else 0, from.ordinal, size, swing, tenths).joinToString(",")

    companion object {
        val TURNS = -360..360
        val TILTS = -60..60
        val SIZES = 30..150
        val SWINGS = 0..100
        val TENTHS = 10..70
        val STANDARD = Preset.UNFOLD.entrance
        private const val KEY = "in"

        /** Null for any other part of a layout, and for a broken one. */
        internal fun decode(part: String): PopupEntrance? {
            val f = part.split(',')
            val n = f.drop(1).mapNotNull(String::toIntOrNull)
            if (f[0] != KEY || n.size != 7 || f.size != 8) return null
            return PopupEntrance(n[0], n[1], n[2] == 1, From.entries.getOrNull(n[3]) ?: return null, n[4], n[5], n[6]).checked
        }
    }
}
