package io.github.janhurn9400.flyeq.ui.model

import io.github.janhurn9400.flyeq.race.EarbudShape

/**
 * Earbuds coming out of their case, all of it from one number: 0 the closed case, 1 both on their own in the middle. The same
 * gesture as the headphones' in [CaseScene]: the lid swings open on its hinge, the case sinks out of the picture and the earbuds stay,
 * straight above their wells until they are clear; then they turn to the viewer and come a little closer. Seen from the front all
 * the way, every part only ever goes one way. Nothing is hidden: the case is hollow and the earbuds sit in it at their true size; that
 * nothing touches on the way was checked with the meshes. [light]: 0 drawn, 1 lit.
 */
internal data class BudsCaseScene(val buds: EarbudShape, val way: Float, override val light: Float = 1f) : Scene {
    override val frame get() = 336 - 36 * step(0.4f, 1f)

    override fun pieces(): List<ModelPiece> {
        val s = seat(buds)
        val case = BudsModel(BudsModel.Shape.CASE, buds)
        val view = turn(-14 * (1 - step(0.2f, 1f)), 1f, 0f, 0f)
        val center = floatArrayOf(0f, MIDDLE, 0f)
        val sinks = floatArrayOf(0f, 430 * step(0.2f, 1f), 0f)

        val lid = turn(112 * step(0f, 0.42f), 1f, 0f, 0f)
        val at = apply(lid, s.hinge)
        val parts = mutableListOf(piece(case, "case_${case.file}_base", ModelPiece.Range.ALL),
            piece(case, "case_${case.file}_lid", ModelPiece.Range.ALL, lid, FloatArray(3) { s.hinge[it] - at[it] }))
            .mapTo(mutableListOf()) { it.moved(view, SAME, sinks, center) }

        val turned = step(0.44f, 1f)
        val left = 1 - turned
        val size = s.size * (1 + 0.3f * turned)
        for (side in listOf(1f, -1f)) {
            val own = times(turn(s.pitch * left, 1f, 0f, 0f), times(turn(s.roll * side * left, 0f, 0f, 1f), turn((s.yaw * left - 14 * turned) * side, 0f, 1f, 0f)))
            val place = floatArrayOf((s.at[0] + (-70 - s.at[0]) * turned) * side, s.at[1] + (MIDDLE - s.at[1]) * step(0.2f, 1f), s.at[2] + (52 - s.at[2]) * turned)
            // Its own middle lies at `place`, seen from the center of the picture.
            val away = apply(turnedOver(own), FloatArray(3) { center[it] - place[it] })
            parts += ModelPiece(case, "earbud_${case.file}", ModelPiece.Range.ALL, side, times(view, own).map { it * size }.toFloatArray(),
                FloatArray(3) { s.middle[it] * (if (it == 0) side else 1f) + away[it] / size })
        }
        return parts
    }

    /** Starts and ends without a jerk. */
    private fun step(from: Float, to: Float): Float { val t = ((way - from) / (to - from)).coerceIn(0f, 1f); return t * t * t * (10 - 15 * t + 6 * t * t) }

    /**
     * How the left earbud sits in the closed case: degrees, its true size next to the case, its middle in its own mesh and in the
     * case, and the axis of the lid. The same numbers as in tools/buds-models/opencase.h, which cuts the wells after them (there without the 9 the Pro 3 mesh is moved out).
     */
    private class Seat(val yaw: Float, val pitch: Float, val roll: Float, val size: Float, val middle: FloatArray, val at: FloatArray, val hinge: FloatArray)

    private companion object {
        /** The height the picture looks at; the closed case stands a little below it, the earbuds end there. */
        const val MIDDLE = -34f
        val PRO_2 = Seat(41f, 29.1f, -3.7f, 0.8202f, floatArrayOf(-65.25f, -0.89f, 42.04f), floatArrayOf(-64.2f, -14.2f, 8.8f), floatArrayOf(0f, -44.3f, -43.61f))
        val PRO_3 = Seat(42f, 15.4f, -9.9f, 0.8207f, floatArrayOf(-61.39f, -1.06f, 47.17f), floatArrayOf(-56.7f, -18.9f, 5.1f), floatArrayOf(0f, -47.6f, -43.7f))
        val OPEN = Seat(59f, -1.1f, -10.3f, 0.8218f, floatArrayOf(-49.77f, 0.05f, 26.52f), floatArrayOf(-45.6f, -19.6f, -6.2f), floatArrayOf(0f, -46.1f, -42.14f))
        fun seat(b: EarbudShape) = when (b) { EarbudShape.PRO_2 -> PRO_2; EarbudShape.PRO_3 -> PRO_3; EarbudShape.OPEN -> OPEN }
    }
}
