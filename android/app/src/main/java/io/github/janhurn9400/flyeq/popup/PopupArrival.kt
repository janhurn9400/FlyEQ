package io.github.janhurn9400.flyeq.popup

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import io.github.janhurn9400.flyeq.race.PopupEntrance
import io.github.janhurn9400.flyeq.race.PopupEntrance.From
import io.github.janhurn9400.flyeq.ui.animationsOff
import io.github.janhurn9400.flyeq.ui.model.BudsModel
import io.github.janhurn9400.flyeq.ui.model.ModelPose
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.sin
import kotlinx.coroutines.delay

internal val LocalEntrance = compositionLocalOf { PopupEntrance.STANDARD }

/** The first part starts a little later than the card, the others follow. */
private fun wait(shape: BudsModel.Shape) = when (shape) { BudsModel.Shape.RIGHT -> 260L; BudsModel.Shape.CASE -> 340L; else -> 180L }

/** How long the pictures are on their way once the card comes up. */
internal val PopupEntrance.millis get() = if (this == PopupEntrance.Preset.NONE.entrance) 0L else tenths * 100 + wait(BudsModel.Shape.CASE)

/** A picture on its way: give all three to the [io.github.janhurn9400.flyeq.ui.model.ModelPicture]. */
internal class Arrival(val pose: () -> ModelPose?, val scale: () -> Float, val modifier: Modifier)

/** The way in as the card arrives: lit like the real thing while it moves, a drawing again once it stands. */
@Composable
internal fun rememberArrival(rest: Float, shape: BudsModel.Shape = BudsModel.Shape.HEADPHONES): Arrival {
    val arrived = LocalFilled.current
    val still = animationsOff()
    val e by rememberUpdatedState(LocalEntrance.current)
    val way = remember { Animatable(if (arrived) 1f else 0f) }
    LaunchedEffect(arrived) {
        if (!arrived) way.snapTo(0f)
        else if (still || e.millis == 0L) way.snapTo(1f)
        else {
            delay(wait(shape))
            way.animateTo(1f, tween(e.tenths * 100, easing = CubicBezierEasing(0.35f, 0.4f, 0.6f, 1f)))
        }
    }
    return remember(rest, shape) {
        fun soft(from: Float, to: Float): Float { val t = ((way.value - from) / (to - from)).coerceIn(0f, 1f); return t * t * (3 - 2 * t) }
        // Left and right earbud mirror each other; the case only leans.
        val side = when (shape) { BudsModel.Shape.RIGHT -> 1f; BudsModel.Shape.CASE -> -0.4f; else -> -1f }
        /** What is left of the path: it is done before the turn is, over the mark and back with [PopupEntrance.swing]. */
        fun path(): Float { val u = way.value / 0.55f; return if (way.value == 1f) 0f else exp(-5 * u) * cos(0.08f * e.swing * u) }
        // Turned and tilted it reaches further than at rest: a little smaller, so the tile's edge does not cut it.
        fun room() = if (e.millis == 0L) 1f else 1 - 0.1f * (1 - soft(0.45f, 1f)) * minOf(1f, abs(e.tilt) / 20f + if (e.folded) 0.5f else 0f)
        fun scale() = (1 - (1 - e.size / 100f) * path()) * room()
        Arrival({
            val left = 1 - way.value
            if (left == 0f) null else ModelPose(rest + side * (e.turn * left + 0.14f * e.swing * left * sin(4 * PI.toFloat() * way.value)), e.tilt * left,
                1 - soft(0.72f, 1f), if (e.folded && shape == BudsModel.Shape.HEADPHONES) 1 - soft(0.15f, 0.92f) else 0f)
        }, ::scale, Modifier.graphicsLayer {
            val far = path()
            if (e.from == From.SIDE && shape != BudsModel.Shape.CASE) translationX = side * far * size.width
            translationY = (when (e.from) { From.TOP -> -0.9f; From.BOTTOM -> 0.8f; else -> 0f }) * far * size.height
            scaleX = scale(); scaleY = scale()
            alpha = if (e.from == From.MIDDLE && e.size == 100) 1f else soft(0f, 0.12f)
        })
    }
}
