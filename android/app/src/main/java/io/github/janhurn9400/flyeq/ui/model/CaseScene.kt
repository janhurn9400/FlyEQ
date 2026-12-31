package io.github.janhurn9400.flyeq.ui.model

import android.graphics.Bitmap
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import io.github.janhurn9400.flyeq.race.HeadsetColor
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.pow
import kotlinx.coroutines.flow.conflate

/**
 * One mesh, or a part of it, at its place in a drawing. A corner's place is `turn * (corner - middle)`; [turn] column by column.
 * [bend] folds the flap: angle at its base, its two folds, how far it curls all along. See `roll` in model.vert.
 * [wear]: the headphones on a head, see `wearing` there.
 */
internal class ModelPiece(val model: BudsModel, val mesh: String, val range: Range, val mirror: Float, val turn: FloatArray, val middle: FloatArray,
                          val bend: FloatArray = FloatArray(4), val wear: FloatArray = FloatArray(4)) {
    /** Of the headphones: the two ear cups come first in the mesh and can move on their own. */
    enum class Range { ALL, CUPS, FRAME }

    /** Turned by [own] and shifted by [place] on top of where it is, then seen from [view], which looks at [center]. */
    fun moved(view: FloatArray, own: FloatArray, place: FloatArray, center: FloatArray): ModelPiece {
        val all = times(own, turn)
        val back = apply(turnedOver(all), FloatArray(3) { center[it] - place[it] })
        return ModelPiece(model, mesh, range, mirror, times(view, all), FloatArray(3) { middle[it] + back[it] }, bend, wear)
    }
}

/**
 * What [ScenePicture] draws. [frame]: the square of it that is drawn, in the models' units. [light]: 0 drawn, 1 lit.
 * [closeness]: 1 / the distance of the eye, what is closer is larger; 0 from very far away.
 */
internal interface Scene {
    val frame: Float
    val light: Float get() = 1f
    val closeness: Float get() = 0f
    fun pieces(): List<ModelPiece>
}

/**
 * The headphones on their way into their soft case, all of it from one number: 0 both out of the picture, 1 in the closed case.
 * The two find each other: the headphones float in from above and the case from below, a little askew, and straighten up against each
 * other as they meet. The ear cups turn on their hinges on the way and lie flat just as they slide in; the flap rolls over as that runs out. It is one gesture: every part of it only ever goes one way, and the one clock is the
 * animation of [way] itself, which starts softly and runs out for long.
 * Nothing is scaled or hidden: the case is hollow and the ear cups fit into it. Mirror of CaseScene.swift.
 * [alone]: 1, the headphones do not come from above, they are in the middle of the picture on their own at the start of the way.
 * [light]: 0 drawn, 1 lit. [front]: 1, there they face the viewer instead of standing a little askew. [closer]: how much larger it starts; that is over halfway.
 */
internal data class CaseScene(val color: HeadsetColor, val way: Float, val alone: Float = 0f, override val light: Float = 1f, val front: Float = 0f, val closer: Float = 0f) : Scene {
    /** How near the two are, 0 to 1: it gathers pace and settles softly. */
    private val near get() = (way / 0.8f).coerceIn(0f, 1f).let { it * it * it * (10 - 15 * it + 6 * it * it) }
    /** How much of the picture fades out at its top and bottom edge: wide while something comes in there, hardly any in the end. */
    val fade get() = 0.08f + 0.3f * (1 - near) * (1 - alone)

    /** It comes a little closer to the viewer while it closes. */
    private val zoom get() = (1 + (GROWS - 1) * step(GROWS_FROM, 1f)) * (1 + closer * (1 - step(0f, 0.5f)))

    override val frame get() = FRAME / zoom

    override fun pieces(): List<ModelPiece> {
        val near = near
        // The ear cups turn all the way down, from when they appear, and lie flat when they slide in.
        val turned = step(0.12f, 0.6f)
        val lean = 1 - step(0.42f, 0.883f, near)
        val cover = BudsModel(BudsModel.Shape.SMART_CASE, color = color)
        // One slow swing until it faces the viewer, a little from above.
        val rest = (1 - way).coerceAtLeast(0f).pow(1.6f)
        val view = times(turn(ABOVE * step(0f, 1f), 1f, 0f, 0f), turn(26 * (1 - front) + (SIDE - 26 * (1 - front)) * (1 - rest), 0f, 1f, 0f))

        val all = headphones(color, turned)
        // The two have 650 to go between them; what the headphones do not go when they are alone, the case does.
        val high = (14 * alone - 320 * (1 - alone)) * (1 - near)
        val askew = 9 * (1 - step(0f, 0.55f, near))
        val tilt = turn(-askew * (1 - alone), 0f, 0f, 1f)
        val phonesNow = all.map { it.moved(view, tilt, floatArrayOf(0f, high, 0f), CENTER) }
        if (way <= 0f) return phonesNow
        // The case leans back at first, so that the ear cups slide in past its flap, and straightens up as it rises.
        val own = times(turn(askew, 0f, 0f, 1f), turn(14 * lean, 1f, 0f, 0f))
        val at = apply(own, PIVOT)
        val place = floatArrayOf(PIVOT[0] - at[0], PIVOT[1] - at[1] + 7 + high + 650 * (1 - near), PIVOT[2] - at[2] - 8 * lean)
        return phonesNow + listOf(piece(cover, cover.mesh, ModelPiece.Range.ALL), piece(cover, "smart_case_flap", ModelPiece.Range.ALL, place = BASE, bend = flap()))
            .map { it.moved(view, own, place, CENTER) }
    }

    /**
     * The flap is stiff leather that wants to be round: it stands there bent forward a little and goes on bending in one sweep, over
     * the ear cups and shut, without ever leaning back. A smooth curve through four poses (as [ModelPiece.bend]), found and checked by
     * tools/buds-models/flap.py: nothing touches.
     */
    private fun flap(): FloatArray {
        val s = step(0.55f, 1f)
        val u = 1 - s
        return FloatArray(4) { POSES[0][it] * u * u * u + POSES[1][it] * 3 * u * u * s + POSES[2][it] * 3 * u * s * s + POSES[3][it] * s * s * s }
    }

    private fun step(from: Float, to: Float, at: Float = way): Float { val t = ((at - from) / (to - from)).coerceIn(0f, 1f); return t * t * (3 - 2 * t) }

    companion object {
        /** The square that is drawn, in the models' units. */
        const val FRAME = 396f
        /**
         * Where the left metal rod ends inside its ear cup. The cup turns there, around its own length, which leans inwards by
         * [LEAN] all the time: measured in the model, and how the real ones lie flat.
         */
        internal val HINGE = floatArrayOf(-113f, 17f, 0f)
        internal const val LEAN = 0.4962f
        /** How the closed case is seen: degrees from the side and from above, how much larger it has become, and from where on the way it grows. */
        private const val SIDE = 0f
        private const val ABOVE = -9f
        private const val GROWS = 1.2f
        private const val GROWS_FROM = 0.4f
        /** The base of the flap on the back of the case. */
        private val BASE = floatArrayOf(0f, 21f, -56.2f)
        private val POSES = listOf(floatArrayOf(-0.26f, 0f, 0.2f, 0.42f), floatArrayOf(-0.01f, 0.14f, 1.14f, 1.45f), floatArrayOf(-0.01f, 1.06f, 1.03f, 0.16f), floatArrayOf(0f, 1.309f, 1.309f, 0f))
        private val PIVOT = floatArrayOf(0f, 70f, -20f)
        private val CENTER = floatArrayOf(0f, 8f, -14f)
    }
}

internal val SAME = floatArrayOf(1f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 1f)

/** A corner goes to `own * corner + place`, then [ModelPiece.moved] places the whole thing. */
internal fun piece(model: BudsModel, mesh: String, range: ModelPiece.Range, own: FloatArray = SAME, place: FloatArray = FloatArray(3),
                  mirror: Float = 1f, bend: FloatArray = FloatArray(4)) =
    ModelPiece(model, mesh, range, mirror, own, apply(turnedOver(own), FloatArray(3) { -place[it] }), bend)

/** The headphones where the mesh has them, the ear cups [folded] on their hinges: 0 as they are worn, 1 flat, as they lie in the case. */
internal fun headphones(color: HeadsetColor, folded: Float): List<ModelPiece> {
    val phones = BudsModel(BudsModel.Shape.HEADPHONES, color = color)
    val quarter = turn(90 * folded, sin(CaseScene.LEAN), cos(CaseScene.LEAN), 0f)
    val moved = apply(quarter, CaseScene.HINGE)
    return listOf(1f, -1f).flatMap { mirror ->
        val flip = floatArrayOf(mirror, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 1f)
        listOf(piece(phones, phones.mesh, ModelPiece.Range.FRAME, mirror = mirror)) +
            listOf(phones.mesh to ModelPiece.Range.CUPS, phones.details(mirror) to ModelPiece.Range.ALL).mapNotNull { (mesh, range) ->
                mesh?.let { piece(phones, it, range, times(times(flip, quarter), flip),
                    FloatArray(3) { i -> (CaseScene.HINGE[i] - moved[i]) * if (i == 0) mirror else 1f }, mirror) }
            }
    }
}

internal fun times(a: FloatArray, b: FloatArray) = FloatArray(9) { i -> a[i % 3] * b[i / 3 * 3] + a[3 + i % 3] * b[i / 3 * 3 + 1] + a[6 + i % 3] * b[i / 3 * 3 + 2] }
internal fun apply(a: FloatArray, v: FloatArray) = FloatArray(3) { i -> a[i] * v[0] + a[3 + i] * v[1] + a[6 + i] * v[2] }
internal fun turnedOver(a: FloatArray) = FloatArray(9) { a[it % 3 * 3 + it / 3] }

/** Around an axis of length 1. */
internal fun turn(degrees: Float, u: Float, v: Float, w: Float): FloatArray {
    val a = degrees * PI.toFloat() / 180
    val c = cos(a); val s = sin(a); val k = 1 - c
    return floatArrayOf(c + u * u * k, v * u * k + w * s, w * u * k - v * s, u * v * k - w * s, c + v * v * k, w * v * k + u * s,
        u * w * k + v * s, v * w * k - u * s, c + w * w * k)
}

private val SOFT = List(7) { val t = it / 6f; t to Color.Black.copy(alpha = t * t * (3 - 2 * t)) }

/**
 * What comes in at an edge appears out of nothing instead of being cut off there. [part]: so much of the height at the top and
 * bottom, see [CaseScene.fade]; [sides]: so much of the width at the sides.
 */
fun Modifier.fadesAtEdges(sides: () -> Float = { 0f }, part: () -> Float): Modifier = graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent {
    drawContent()
    fun stops(wide: Float) = (SOFT.map { (t, c) -> t * wide to c } + SOFT.reversed().map { (t, c) -> 1 - t * wide to c }).toTypedArray()
    val high = part()
    val wide = sides()
    if (high > 0) drawRect(Brush.verticalGradient(*stops(high)), blendMode = BlendMode.DstIn)
    if (wide > 0) drawRect(Brush.horizontalGradient(*stops(wide)), blendMode = BlendMode.DstIn)
}

/** [scene] is read outside composition, so it may be animated. */
@Composable
internal fun ScenePicture(modifier: Modifier = Modifier, scene: () -> Scene) {
    val context = LocalContext.current
    val shows by rememberUpdatedState(scene)
    val density = LocalDensity.current.density
    var side by remember { mutableIntStateOf(0) }
    var shown by remember { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(side) {
        if (side < 16) return@LaunchedEffect
        val line = (0.5f * density * CaseScene.FRAME / side).coerceIn(0.7f, 2.4f)
        // Three in turn: one on screen, one on its way there, one being drawn.
        val turns = arrayOfNulls<Bitmap>(3)
        var i = 0
        snapshotFlow { shows() }.conflate().collect { now ->
            ModelRenderer.draw(context, now, side, line, turns[i])?.let { turns[i] = it; i = (i + 1) % 3; shown = it }
        }
    }
    Box(modifier.onSizeChanged { side = minOf(it.width, it.height) }.drawBehind {
        shown?.let { drawImage(it.asImageBitmap(), topLeft = androidx.compose.ui.geometry.Offset((size.width - it.width) / 2, (size.height - it.height) / 2)) }
    })
}
