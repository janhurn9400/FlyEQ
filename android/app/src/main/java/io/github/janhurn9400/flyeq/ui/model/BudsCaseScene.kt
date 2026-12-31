package io.github.janhurn9400.flyeq.ui.model

import io.github.janhurn9400.flyeq.race.EarbudShape
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp

/**
 * Earbuds coming out of their case, all of it from one number: 0 nothing yet, 1 both on their own in the middle. [way] runs evenly,
 * the softness is in here: every part is a spring of its own ([soft]) and starts while the one before it still runs out, so nothing
 * ever stands still and waits. The case comes up from below, upright, and turns its front to the viewer on the way; the lid swings
 * open as that runs out, the case leans towards the viewer, who looks into its wells, and sinks out of the
 * picture; the earbuds slide out along their leaning wells and, once clear, each turn around
 * their own axis past their inner side until the outer one faces the viewer, stems inside, and move together.
 * Nothing is hidden: the case is hollow and the earbuds sit in it at their true size; that nothing touches on the way was checked
 * with the meshes. [light]: 0 drawn, 1 lit. [stays]: only the lid moves, the earbuds stay in the case ([LID_OPEN] is as far as that goes).
 * [arrived]: the case stands in its place from the start, for playing it backwards.
 */
internal data class BudsCaseScene(val buds: EarbudShape, val way: Float, override val light: Float = 1f, val stays: Boolean = false, val arrived: Boolean = false) : Scene {
    override val frame get() = if (stays) 350f else 350 - 25 * soft(way * SECONDS - OPENS - FREE, 2f)
    override val closeness get() = 1 / 700f

    override fun pieces(): List<ModelPiece> {
        val s = seat(buds)
        val now = way * SECONDS - OPENS
        // Its light comes on as the lid lifts and stays on.
        val case = BudsModel(BudsModel.Shape.CASE, buds, lamp = soft(now - 0.15f, 9f))
        // Upright until it has turned; only then it leans, so that one looks into the wells.
        val nod = -26 * soft(now - 0.35f, 1.7f)
        val sunk = if (stays) 0f else 440 * soft(now - 0.75f, 1.55f)
        val away = if (arrived) 0f else 1 - soft(way * SECONDS, 2.4f)
        val round = if (arrived) 0f else 180 * (1 - soft(way * SECONDS, 2.8f))
        val fall = floatArrayOf(0f, sunk + 330 * away, -0.12f * sunk)
        val own = times(turn(nod, 1f, 0f, 0f), turn(round, 0f, 1f, 0f))
        val lid = turn(118 * soft(now, 2.7f), 1f, 0f, 0f)
        val at = apply(lid, s.hinge)
        val hung = apply(own, FloatArray(3) { s.hinge[it] - at[it] })
        val parts = mutableListOf(placed(case, "case_${case.file}_base", own, fall),
            placed(case, "case_${case.file}_lid", times(own, lid), FloatArray(3) { hung[it] + fall[it] }))

        // As far along the well as the case sinks: the earbuds keep their height.
        val up = sunk / cos(nod * PI.toFloat() / 180)
        val free = if (stays) 0f else soft(now - FREE, 2f)
        val held = 1 - free
        val spun = if (stays) 0f else soft(now - FREE - 0.1f, 1.75f)
        val yaw = s.yaw + (s.last - s.yaw) * spun
        // They make room for each other while they turn and move together at the end.
        val apart = s.apart + s.room * spun * (1 - spun)
        val size = s.size * (1 + 0.3f * free)
        for (side in listOf(1f, -1f)) {
            val turned = listOf(turn(nod * held, 1f, 0f, 0f), turn(round * held, 0f, 1f, 0f), turn(s.pitch * held, 1f, 0f, 0f), turn(s.roll * side * held, 0f, 0f, 1f), turn(yaw * side, 0f, 1f, 0f))
                .reduce(::times)
            val seat = apply(own, floatArrayOf(s.at[0] * side, s.at[1] - up, s.at[2]))
            val goal = floatArrayOf(-apart * side, MIDDLE, 25 * held)
            val place = FloatArray(3) { i -> (seat[i] + fall[i]).let { it + (goal[i] - it) * free } }
            parts += placed(case, "earbud_${case.file}", turned, place, FloatArray(3) { s.middle[it] * (if (it == 0) side else 1f) }, size, side)
        }
        return parts
    }

    /** The mesh with its point [middle] at [place], turned by [own]. */
    private fun placed(model: BudsModel, mesh: String, own: FloatArray, place: FloatArray, middle: FloatArray = FloatArray(3), size: Float = 1f, mirror: Float = 1f): ModelPiece {
        val away = apply(turnedOver(own), floatArrayOf(-place[0], MIDDLE - place[1], -place[2]))
        return ModelPiece(model, mesh, ModelPiece.Range.ALL, mirror, own.map { it * size }.toFloatArray(), FloatArray(3) { middle[it] + away[it] / size })
    }

    /** A spring that never goes past its goal: starts from rest without a jerk and runs out for long. [after]: seconds since it began. */
    private fun soft(after: Float, brisk: Float): Float { val x = (after * brisk).coerceAtLeast(0f); return 1 - (1 + x + x * x / 2) * exp(-x) }

    /**
     * How the left earbud sits in the closed case: degrees, its true size next to the case, its middle in its own mesh and in the
     * case, and the axis of the lid. The same numbers as in tools/buds-models/opencase.h, which cuts the wells after them (there without the 9 the Pro 3 mesh is moved out).
     */
    private class Seat(val yaw: Float, val pitch: Float, val roll: Float, val size: Float, val middle: FloatArray, val at: FloatArray, val hinge: FloatArray,
        /** Where they end: turned this far, this far from the middle; and the room they make while they turn. */
        val last: Float, val apart: Float, val room: Float)

    companion object {
        /** How long the whole of it takes. */
        const val SECONDS = 7.6f
        /** [way] where the case stands closed and upright, and where its lid has come to rest. */
        const val CLOSED = 0.255f
        const val LID_OPEN = 0.72f
        /** When the lid begins to open, in seconds. */
        private const val OPENS = 1.95f
        /** When the earbuds are clear of the case and move on their own, in seconds after that. */
        private const val FREE = 1.35f
        /** The height the picture looks at; the closed case stands a little below it, the earbuds end there. */
        private const val MIDDLE = -34f
        private val PRO_2 = Seat(41f, 29.1f, -3.7f, 0.8202f, floatArrayOf(-65.25f, -0.89f, 42.04f), floatArrayOf(-64.2f, -14.2f, 8.8f), floatArrayOf(0f, -42.28f, -40.81f), -177f, 64f, 80f)
        private val PRO_3 = Seat(42f, 15.4f, -9.9f, 0.8207f, floatArrayOf(-61.39f, -1.06f, 47.17f), floatArrayOf(-56.7f, -18.9f, 5.1f), floatArrayOf(0f, -44.77f, -41.1f), -187f, 64f, 110f)
        private val OPEN = Seat(59f, -1.1f, -10.3f, 0.8218f, floatArrayOf(-49.77f, 0.05f, 26.52f), floatArrayOf(-45.6f, -19.6f, -6.2f), floatArrayOf(0f, -43.27f, -39.54f), -181f, 53f, 80f)
        private fun seat(b: EarbudShape) = when (b) { EarbudShape.PRO_2 -> PRO_2; EarbudShape.PRO_3 -> PRO_3; EarbudShape.OPEN -> OPEN }
    }
}
