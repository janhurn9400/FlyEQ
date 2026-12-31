package io.github.janhurn9400.flyeq.ui.model

import io.github.janhurn9400.flyeq.race.EarbudShape
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp

/**
 * Earbuds coming out of their case, all of it from one number: 0 the closed case far away, 1 both on their own in the middle. [way] runs evenly,
 * the softness is in here: every part is a spring of its own ([soft]) and starts while the one before it still runs out, so nothing
 * ever stands still and waits. The case flies in from the back of the room, its back to the viewer, and turns around; the lid swings
 * open while it still turns, the case leans towards the viewer, who looks into its wells, and sinks out of the
 * picture; the earbuds slide out along their leaning wells and, once clear, find their own way to the middle, one a touch after the other.
 * Nothing is hidden: the case is hollow and the earbuds sit in it at their true size; that nothing touches on the way was checked
 * with the meshes. [light]: 0 drawn, 1 lit.
 */
internal data class BudsCaseScene(val buds: EarbudShape, val way: Float, override val light: Float = 1f) : Scene {
    /** How far the case has flown in and turned around. */
    private val come get() = soft(way * SECONDS, 1.7f)
    override val frame get() = 350 * (1 + 0.6f * (1 - come))
    /** It appears out of nothing. */
    val shown get() = soft(way * SECONDS, 7f)
    override val closeness get() = 1 / 700f

    override fun pieces(): List<ModelPiece> {
        val s = seat(buds)
        val case = BudsModel(BudsModel.Shape.CASE, buds)
        val now = way * SECONDS - OPENS
        val round = 180 * (1 - come)
        val view = turn(-10 * (1 - soft(now - 0.5f, 1.5f)), 1f, 0f, 0f)

        val nod = -26 * soft(now - 0.25f, 1.6f)
        val tip = -9 * soft(now - 1.5f, 1.7f) + 12 * (1 - come)
        val sunk = 440 * soft(now - 0.75f, 1.55f)
        val fall = floatArrayOf(0f, sunk, -0.12f * sunk)
        val own = times(times(turn(tip, 0f, 0f, 1f), turn(nod, 1f, 0f, 0f)), turn(round, 0f, 1f, 0f))
        val lid = turn(118 * soft(now, 2.7f), 1f, 0f, 0f)
        val at = apply(lid, s.hinge)
        val hung = apply(own, FloatArray(3) { s.hinge[it] - at[it] })
        val parts = mutableListOf(placed(case, "case_${case.file}_base", view, own, fall),
            placed(case, "case_${case.file}_lid", view, times(own, lid), FloatArray(3) { hung[it] + fall[it] }))

        // As far along the well as the case sinks: the earbuds keep their height.
        val up = sunk / cos(nod * PI.toFloat() / 180)
        for (side in listOf(1f, -1f)) {
            val late = if (side < 0) 0.09f else 0f
            val free = soft(now - 1.35f - late, 2f)
            val held = 1 - free
            val yaw = s.yaw - (s.yaw + 12) * soft(now - 1.55f - late, 1.75f)
            val turned = listOf(turn(tip * held, 0f, 0f, 1f), turn(nod * held, 1f, 0f, 0f), turn(round * held, 0f, 1f, 0f),
                turn(s.pitch * held, 1f, 0f, 0f), turn(s.roll * side * held, 0f, 0f, 1f), turn(yaw * side, 0f, 1f, 0f))
                .reduce(::times)
            val size = s.size * (1 + 0.3f * free)
            val seat = apply(own, floatArrayOf(s.at[0] * side, s.at[1] - up, s.at[2]))
            val goal = floatArrayOf(-70f * side, MIDDLE, 40f)
            val place = FloatArray(3) { i -> (seat[i] + fall[i]).let { it + (goal[i] - it) * free } }
            parts += placed(case, "earbud_${case.file}", view, turned, place, FloatArray(3) { s.middle[it] * (if (it == 0) side else 1f) }, size, side)
        }
        return parts
    }

    /** The mesh with its point [middle] at [place], turned by [own], seen from [view]. */
    private fun placed(model: BudsModel, mesh: String, view: FloatArray, own: FloatArray, place: FloatArray, middle: FloatArray = FloatArray(3), size: Float = 1f, mirror: Float = 1f): ModelPiece {
        val away = apply(turnedOver(own), floatArrayOf(-place[0], MIDDLE - place[1], -place[2]))
        return ModelPiece(model, mesh, ModelPiece.Range.ALL, mirror, times(view, own).map { it * size }.toFloatArray(), FloatArray(3) { middle[it] + away[it] / size })
    }

    /** A spring that never goes past its goal: starts from rest without a jerk and runs out for long. [after]: seconds since it began. */
    private fun soft(after: Float, brisk: Float): Float { val x = (after * brisk).coerceAtLeast(0f); return 1 - (1 + x + x * x / 2) * exp(-x) }

    /**
     * How the left earbud sits in the closed case: degrees, its true size next to the case, its middle in its own mesh and in the
     * case, and the axis of the lid. The same numbers as in tools/buds-models/opencase.h, which cuts the wells after them (there without the 9 the Pro 3 mesh is moved out).
     */
    private class Seat(val yaw: Float, val pitch: Float, val roll: Float, val size: Float, val middle: FloatArray, val at: FloatArray, val hinge: FloatArray)

    companion object {
        /** How long the whole of it takes. */
        const val SECONDS = 7.4f
        /** When the lid begins to open, in seconds. */
        private const val OPENS = 1.6f
        /** The height the picture looks at; the closed case stands a little below it, the earbuds end there. */
        private const val MIDDLE = -34f
        private val PRO_2 = Seat(41f, 29.1f, -3.7f, 0.8202f, floatArrayOf(-65.25f, -0.89f, 42.04f), floatArrayOf(-64.2f, -14.2f, 8.8f), floatArrayOf(0f, -44.3f, -43.61f))
        private val PRO_3 = Seat(42f, 15.4f, -9.9f, 0.8207f, floatArrayOf(-61.39f, -1.06f, 47.17f), floatArrayOf(-56.7f, -18.9f, 5.1f), floatArrayOf(0f, -47.6f, -43.7f))
        private val OPEN = Seat(59f, -1.1f, -10.3f, 0.8218f, floatArrayOf(-49.77f, 0.05f, 26.52f), floatArrayOf(-45.6f, -19.6f, -6.2f), floatArrayOf(0f, -46.1f, -42.14f))
        private fun seat(b: EarbudShape) = when (b) { EarbudShape.PRO_2 -> PRO_2; EarbudShape.PRO_3 -> PRO_3; EarbudShape.OPEN -> OPEN }
    }
}
