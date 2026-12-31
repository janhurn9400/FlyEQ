package io.github.janhurn9400.flyeq.ui.model

import androidx.compose.ui.geometry.Offset
import io.github.janhurn9400.flyeq.race.HeadsetColor
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/**
 * The headphones as the guides on the help page show them: whole, or turned so that the button and the crown face the viewer,
 * with the camera close to them. Every number in between is a picture too, so one animation leads from one to the other.
 * [near] 0: the whole headphones from the front, 1: close to the button and the crown. [slid]: the arms, -1 a little out, 0 as
 * they rest, 1 slid in. [worn] on a head, 0 to 1: seen straight from the front, the ear cups upright beside it. [pressed]: the
 * ear cups are pressed on, 0 to 1, the cushions get flat and the headband bends along. [swing]: turned from the front, in
 * degrees. Mirror of GuideScene.swift.
 */
internal data class GuideScene(val color: HeadsetColor, val near: Float = 0f, val slid: Float = 0f, val worn: Float = 0f,
                      val pressed: Float = 0f, val swing: Float = 0f) : Scene {
    enum class Control { BUTTON, CROWN }

    private val at get() = near.coerceIn(0f, 1f).let { it * it * (3 - 2 * it) }
    override val frame get() = WHOLE_FRAME + (176 - WHOLE_FRAME) * at + (404 - WHOLE_FRAME) * worn
    private val center get() = FloatArray(3) { WHOLE[it] + (CLOSE[it] - WHOLE[it]) * at + if (it == 1) 42 * worn else 0f }

    /**
     * As the shader wants it. An ear cup is 48.6 from its hinge to the face of its cushion, which is 30 thick and sinks in by up
     * to 9; the hinges are 113 from the middle. However flat the cushions are, their faces stay on the head; the ear cups lean in
     * a little at the bottom, as a head does.
     */
    private fun wear(cup: Boolean): FloatArray {
        val flat = 0.08f + 0.36f * pressed
        return floatArrayOf((HEAD + 48.6f - 39 * flat - 113) * worn, 0.4f * worn, flat * worn, if (cup) 1f else 0f)
    }

    private val turn: FloatArray get() {
        val yaw = (swing + (-90 - swing) * at + 26 * (1 - at) * (1 - worn)) * PI.toFloat() / 180
        val pitch = -15 * at * PI.toFloat() / 180
        val cy = cos(yaw); val sy = sin(yaw); val cp = cos(pitch); val sp = sin(pitch)
        return floatArrayOf(cy, sp * sy, -cp * sy, 0f, cp, sp, sy, -sp * cy, cp * cy)
    }

    override fun pieces(): List<ModelPiece> {
        val model = BudsModel(BudsModel.Shape.HEADPHONES, color = color)
        val turn = turn
        val center = center
        val moved = center.copyOf().also { it[1] += SLIDE * slid }
        return listOf(1f, -1f).flatMap { mirror ->
            // The left half is the mesh, at negative x; its mirror the right one.
            listOfNotNull(ModelPiece(model, model.mesh, ModelPiece.Range.FRAME, mirror, turn, center, wear = wear(false)),
                ModelPiece(model, model.mesh, ModelPiece.Range.CUPS, mirror, turn, moved, wear = wear(true)),
                model.details(mirror)?.let { ModelPiece(model, it, ModelPiece.Range.ALL, mirror, turn, moved, wear = wear(true)) })
        }
    }

    /** Where a place in the model's units is in the square drawing while they are worn, 0 to 1. */
    fun place(x: Float, y: Float) = Offset(0.5f + (x - center[0]) / frame, 0.5f + (y - center[1]) / frame)

    /** Where a control is in the square drawing, 0 to 1 from the top left. */
    fun spot(control: Control): Offset {
        val c = center
        val p = apply(turn, FloatArray(3) { PLACES.getValue(control)[it] - (if (it == 1) SLIDE * slid else 0f) - c[it] })
        return Offset(0.5f + p[0] / frame, 0.5f + p[1] / frame)
    }

    companion object {
        /** Seen whole they stand just like at the start of [CaseScene]: one goes over into the other without a jump. */
        private val WHOLE = floatArrayOf(0f, -6f, -14f)
        private val CLOSE = floatArrayOf(104f, 51f, 0f)
        const val WHOLE_FRAME = 316f
        private const val SLIDE = 7.5f
        /** Half of the head's width between the ear cups, in the model's units. */
        const val HEAD = 100f
        /** x to the right, y down, z to the viewer (measured in headphones_right.mesh). */
        private val PLACES = mapOf(Control.BUTTON to floatArrayOf(108f, 8f, -25.6f), Control.CROWN to floatArrayOf(109f, 8.4f, 25.8f))
    }
}
