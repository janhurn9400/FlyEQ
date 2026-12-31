package io.github.janhurn9400.flyeq.ui.model

import android.graphics.Bitmap
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import io.github.janhurn9400.flyeq.race.EarbudShape
import io.github.janhurn9400.flyeq.race.HeadsetColor
import kotlin.math.roundToInt
import kotlinx.coroutines.flow.conflate

/**
 * FlyEQ's own drawn 3D models of the earbuds, their case and the headphones. The shaders lie in
 * `assets/models`, the meshes in `shared/assets/models`, see `docs/models.md`. Units: the pair is about 280 wide.
 * [lamp]: the case's status light, 0 off and grey as long as it is closed, 1 green once its lid is open.
 */
data class BudsModel(val shape: Shape, val buds: EarbudShape = EarbudShape.PRO_2, val color: HeadsetColor = HeadsetColor.SILVER, val lamp: Float = 0f) {
    enum class Shape { PAIR, LEFT, RIGHT, CASE, HEADPHONES, SMART_CASE }

    internal val mesh get() = when (shape) {
        Shape.CASE -> "case_$file"
        Shape.HEADPHONES -> "headphones"
        Shape.SMART_CASE -> "smart_case"
        else -> "earbud_$file"
    }
    /** How the files of these earbuds end. */
    internal val file get() = when (buds) { EarbudShape.PRO_2 -> "tips"; EarbudShape.PRO_3 -> "pro3"; EarbudShape.OPEN -> "open" }
    private val open get() = buds == EarbudShape.OPEN
    /** Earbuds with tips rest with their outer side to the viewer, the tips point to each other. */
    val rest get() = if (!open && shape in listOf(Shape.PAIR, Shape.LEFT, Shape.RIGHT)) 180f else 0f
    /** What only one of the two halves has: button, crown, port and slots of the headphones. */
    internal fun details(mirror: Float) = if (shape != Shape.HEADPHONES) null else if (mirror > 0) "headphones_left" else "headphones_right"

    /** The mesh is one half, which stands left before it is turned. */
    internal val mirrors get() = when (shape) {
        Shape.CASE, Shape.SMART_CASE -> listOf(1f)
        Shape.LEFT -> listOf(if (open) 1f else -1f)
        Shape.RIGHT -> listOf(if (open) -1f else 1f)
        else -> listOf(1f, -1f)
    }
    /** What fits into the height of the place it stands in. */
    val span get() = when (shape) { Shape.LEFT, Shape.RIGHT, Shape.PAIR -> 166f; Shape.CASE -> 202f; Shape.HEADPHONES, Shape.SMART_CASE -> 282f }
    /** The square that is drawn: room for the model in every position. */
    val frame get() = when (shape) { Shape.LEFT, Shape.RIGHT -> 202f; Shape.PAIR -> 292f; Shape.CASE -> 274f; Shape.HEADPHONES, Shape.SMART_CASE -> 304f }

    /** 1: matt material that scatters the light, 2: suede. The soft case outside and inside, and the headband's rubber. */
    internal val cloth get() = if (shape == Shape.SMART_CASE) ModelRenderer.CASE_CLOTH else ModelRenderer.CLOTH

    /** By part: body, silicone, sensors, metal, light, ear cup, cushion, headband, its net. */
    internal val colors get() = color.tones.let { t ->
        // The soft case: outside, seams, lines, lining. The suede inside is darker.
        if (shape == Shape.SMART_CASE) (rgb(t.band) + rgb(t.band).map { it * 0.84f } + rgb(t.opening) +
            List(6) { rgb(t.net).zip(listOf(0.87f, 0.85f, 0.83f)) { c, k -> c * k } }.flatten()).toFloatArray()
        else (listOf(WHITE, WHITE, 0x3C3C3F, 0xB3B4B8).flatMap(::rgb) + rgb(LAMP_OFF).zip(rgb(if (open) 0x6ED985 else 0x1FDB3B)) { off, on -> off + (on - off) * lamp } +
            listOf(t.cup, t.cushion, t.band, t.net).flatMap(::rgb)).toFloatArray()
    }
    internal val deep get() = rgb(color.tones.opening).toFloatArray()
}

private const val WHITE = 0xEEF0F5
private const val LAMP_OFF = 0xB9BBC1
private fun rgb(c: Int) = listOf(c shr 16 and 255, c shr 8 and 255, c and 255).map { it / 255f }

private class Tones(val cup: Int, val cushion: Int, val opening: Int, val band: Int, val net: Int)

/** The ear cups' colour, for swatches next to the model. */
internal val HeadsetColor.cup get() = androidx.compose.ui.graphics.Color(0xFF000000 or tones.cup.toLong())

private val HeadsetColor.tones get() = when (this) {
    HeadsetColor.SPACE_GRAY -> Tones(0x666467, 0x2F3031, 0x0E0E0E, 0x484846, 0x3E3F3C)
    HeadsetColor.SILVER -> Tones(0xDDDEE1, 0xD2D3D3, 0x7C7F7E, 0xEEEDEB, 0xDEDDDB)
    HeadsetColor.GREEN -> Tones(0xBFD0BB, 0x8A9080, 0x1F261B, 0xE3E9DF, 0xD9DFD3)
    HeadsetColor.SKY_BLUE -> Tones(0xB0C1D3, 0x6A7A8E, 0x12263A, 0x30506B, 0x36536C)
    HeadsetColor.PINK -> Tones(0xE6C3BC, 0xCC736B, 0x6A2520, 0xDA4E45, 0xAD443F)
    HeadsetColor.MIDNIGHT -> Tones(0x4C5258, 0x393B41, 0x14161B, 0x37393D, 0x4F5053)
    HeadsetColor.STARLIGHT -> Tones(0xDCD3C9, 0xD8CCBF, 0x766C64, 0xEFE8E0, 0xDED5CB)
    HeadsetColor.BLUE -> Tones(0xB0C4CA, 0x5F757F, 0x172129, 0x6E7E8A, 0x616D76)
    HeadsetColor.ORANGE -> Tones(0xE0B198, 0xF2B298, 0x8D3B17, 0xFBC1A5, 0xE2AA91)
    HeadsetColor.PURPLE -> Tones(0xCDC6D4, 0xB2ABC5, 0x39354C, 0xDDD9E1, 0xD8D1DA)
}

/** The part of the drawing that lies in the model's place; it stands out over it on all sides, as turning needs more room. */
private fun DrawScope.model(picture: Bitmap, model: BudsModel) {
    val side = size.height / model.span * model.frame
    drawImage(picture.asImageBitmap(), dstOffset = IntOffset(((size.width - side) / 2).roundToInt(), ((size.height - side) / 2).roundToInt()),
        dstSize = IntSize(side.roundToInt(), side.roundToInt()), filterQuality = FilterQuality.High)
}

/**
 * Pixels of the drawing and width of its outline for a place [height] pixels high that is shown [scale] times as large. The width
 * goes in fine steps nobody sees, so that a model on its way is drawn anew only a few times.
 */
private fun BudsModel.measure(height: Float, density: Float, scale: Float): Pair<Int, Float> {
    val unit = height / span
    return (frame * unit).roundToInt().coerceIn(16, 1600) to
        (0.5f * density / (unit * scale.coerceAtLeast(0.01f))).coerceIn(0.7f, 2.4f).times(10).roundToInt() / 10f
}

/**
 * [model] standing still, or turned by [pose] while that is not null (read outside composition, so it may be animated).
 * The place gives the height, see [BudsModel.span]; [scale] is how much larger a layer shows it at the moment, so that the
 * outline stays as wide on the screen. [drawn] is called once there is a picture, or none can be made. [instead] shows where the device cannot draw it.
 */
@Composable
fun ModelPicture(model: BudsModel, modifier: Modifier = Modifier, pose: (() -> ModelPose?)? = null, scale: () -> Float = { 1f },
                 drawn: () -> Unit = {},
                 instead: @Composable () -> Unit = {}) {
    val context = LocalContext.current
    val density = LocalDensity.current.density
    var height by remember { mutableStateOf(0) }
    var turned by remember(model) { mutableStateOf<Bitmap?>(null) }
    var failed by remember { mutableStateOf(false) }
    val first = remember(model) { Snapshot.withoutReadObservation { scale() } }
    val measured = if (height > 0) model.measure(height.toFloat(), density, first) else null
    var still by remember(model) { mutableStateOf<Bitmap?>(null) }
    if (measured != null && still?.width != measured.first) ModelRenderer.still(model, measured.first, measured.second)?.let { still = it }
    val seen = turned != null || still != null || failed
    LaunchedEffect(model, seen) { if (seen) drawn() }
    LaunchedEffect(model, measured) {
        val (px, start) = measured ?: return@LaunchedEffect
        ModelRenderer.drawStill(context, model, px, start).let { if (it != null) still = it else failed = true }
        if (pose == null || failed) return@LaunchedEffect
        // Three in turn: one on screen, one on its way there, one being drawn.
        val turns = arrayOfNulls<Bitmap>(3)
        var i = 0
        snapshotFlow { pose() to model.measure(height.toFloat(), density, scale()).second }.conflate().collect { (p, line) ->
            if (p == null) turned = null
            else ModelRenderer.draw(context, model, p, px, line, turns[i])?.let { turns[i] = it; i = (i + 1) % 3; turned = it }
        }
    }
    Box(modifier.onSizeChanged { height = it.height }.drawBehind { (turned ?: still)?.let { model(it, model) } }, contentAlignment = Alignment.Center) {
        if (failed) instead()
    }
}

/** Degrees: [yaw] to the right around the upright axis ([BudsModel.rest] is the front), [pitch] tips the lower side forward.
 *  [light]: 0 drawn, as it rests on the page, 1 lit like the real thing. [folded]: the headphones' ear cups, 1 lying flat. */
data class ModelPose(val yaw: Float, val pitch: Float = 0f, val light: Float = 0f, val folded: Float = 0f)
