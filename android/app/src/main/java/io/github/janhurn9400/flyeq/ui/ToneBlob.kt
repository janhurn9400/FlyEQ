package io.github.janhurn9400.flyeq.ui

import android.graphics.RuntimeShader
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.drag as followPointer
import androidx.compose.foundation.gestures.awaitTouchSlopOrCancellation
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import kotlinx.coroutines.flow.first
import androidx.compose.runtime.withFrameNanos
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathOperation
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.rotateRad
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.janhurn9400.flyeq.race.ToneEQ
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Simple mode as one control, the same as on the iPhone: three rails (bass lower left, mids up, treble lower right)
 * with a dot per dB, and a clear glass drop that reaches out along each rail to its value. Dragging moves only the
 * rail you grabbed; the drop trails the finger on a loose spring. Double-tap resets.
 *
 * The drop is a lens: inside it the rails are magnified, and at its rim a shader bends them like thick glass. The
 * shader is Kyant's backdrop lens and highlight (github.com/Kyant0/AndroidLiquidGlass, Apache-2.0, Copyright
 * Kyant): a circular profile over the edge zone reads each pixel from further in, with his depth effect, and a thin
 * rim lit by its angle to the light. Kyant's lens only knows rounded rectangles, so here the signed distance and
 * the normal come from the drop's own metaball outline. Needs Android 13; Android 12 gets the magnification and a
 * drawn rim.
 * Colours are FlyEQ's own on both platforms (the glow and the accent), not the wallpaper's.
 */
@Composable
fun ToneBlob(tone: List<Double>, names: List<String>, onChange: (List<Double>) -> Unit, onFocus: (Int) -> Unit, modifier: Modifier = Modifier) {
    val look = LocalAppLook.current
    val dark = look.dark
    val haptics = LocalHapticFeedback.current
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    var drag by remember { mutableStateOf<Pair<Int, Double>?>(null) }
    val latestTone by rememberUpdatedState(tone)
    fun gain(i: Int) = (latestTone.getOrNull(i) ?: 0.0).roundToInt().toDouble()

    // The drop's reach per rail, in dB, on a spring that trails the finger (loose while dragged, bouncy on
    // release). One loop steps all three springs every frame towards the current target and is never restarted:
    // restarting an animation on each finger move froze the drop until the finger stopped, as it never got
    // past its first frame.
    val reachDB = remember { List(3) { mutableFloatStateOf(tone.getOrNull(it)?.toFloat() ?: 0f) } }
    var released by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        val velocity = FloatArray(3)
        fun target(i: Int): Float {
            val d = drag
            return (if (d?.first == i) d.second else latestTone.getOrNull(i) ?: 0.0).toFloat()
        }
        while (true) {
            // Rest until a rail is off its target, then step the springs frame by frame until all settle.
            snapshotFlow { (0 until 3).any { abs(reachDB[it].floatValue - target(it)) > 1e-3f } }.first { it }
            var last = withFrameNanos { it }
            do {
                val now = withFrameNanos { it }
                val dt = ((now - last) / 1e9f).coerceIn(0f, 1f / 30)
                last = now
                var moving = false
                for (i in 0 until 3) {
                    // The iPhone's springs: interactiveSpring(response 0.42, damping 0.38) while dragged,
                    // spring(duration 0.7, bounce 0.6) on release, a calmer one otherwise.
                    val (k, z) = when {
                        drag?.first == i -> 224f to 0.38f
                        released -> 80f to 0.4f
                        else -> 195f to 0.65f
                    }
                    val t = target(i)
                    var x = reachDB[i].floatValue
                    var v = velocity[i]
                    val h = dt / 4
                    repeat(4) {
                        v += (-k * (x - t) - 2 * z * sqrt(k) * v) * h
                        x += v * h
                    }
                    if (abs(x - t) < 1e-3f && abs(v) < 1e-2f) { x = t; v = 0f } else moving = true
                    reachDB[i].floatValue = x
                    velocity[i] = v
                }
            } while (moving)
        }
    }

    val shader = remember { if (Build.VERSION.SDK_INT >= 33) LensShader() else null }
    val ink = if (dark) Color(0xFFEBEBF5) else Color(0xFF3C3C43)  // iOS secondary label, before its 60 % alpha
    val secondary = ink.copy(alpha = 0.6f)

    BoxWithConstraints(
        modifier
            .fillMaxWidth()
            .aspectRatio(1.25f)
            // On the aura the drop sits on a plain light or dark pane, so its glow looks the same as without.
            .then(if (look.aura != null) Modifier
                .background(io.github.janhurn9400.flyeq.ui.share.baseColor(dark).copy(alpha = if (dark) 0.85f else 0.9f),
                    androidx.compose.foundation.shape.RoundedCornerShape(28.dp))
                .padding(horizontal = 18.dp, vertical = 14.dp) else Modifier)
            .semantics { contentDescription = names.indices.joinToString { "${names[it]} ${gain(it).toInt()} dB" } }
            .pointerInput(Unit) {
                detectTapGestures(onDoubleTap = {
                    onChange(listOf(0.0, 0.0, 0.0))
                    haptics.performHapticFeedback(HapticFeedbackType.Confirm)
                })
            }
            .pointerInput(Unit) {
                // Only a band around the rails takes a drag, so a swipe beside the blob (back, closing a
                // sheet) stays with the system and the sheet instead of moving the nearest rail.
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    val m = BlobMetrics(size.width.toFloat(), size.height.toFloat(), this)
                    val index = m.railAt(down.position) ?: return@awaitEachGesture
                    val start = awaitTouchSlopOrCancellation(down.id) { change, _ -> change.consume() } ?: return@awaitEachGesture
                    released = false
                    onFocus(index)
                    drag = index to gain(index)
                    fun follow(change: androidx.compose.ui.input.pointer.PointerInputChange) {
                        change.consume()
                        val along = (change.position.x - m.center.x) * cos(ANGLES[index]) + (change.position.y - m.center.y) * sin(ANGLES[index])
                        val g = m.gain(along.toFloat()).coerceIn(ToneEQ.MIN - 0.6, ToneEQ.MAX + 0.6)
                        drag = index to g
                        val stepped = g.roundToInt().toDouble().coerceIn(ToneEQ.MIN, ToneEQ.MAX)
                        if (stepped != gain(index)) {
                            onChange(List(3) { if (it == index) stepped else gain(it) })
                            haptics.performHapticFeedback(HapticFeedbackType.SegmentFrequentTick)
                        }
                    }
                    follow(start)
                    followPointer(start.id, ::follow)
                    released = true
                    drag = null
                }
            },
    ) {
        val w = constraints.maxWidth.toFloat()
        val h = w / 1.25f
        val m = remember(w, h, density) { BlobMetrics(w, h, density) }
        fun reach() = List(3) { m.reach(reachDB[it].floatValue.toDouble()) }
        // Traced once per frame (the drop's reach changes), shared by the glow, the lens and the overlay.
        val blob by remember(m) { derivedStateOf { m.blobPath(reach()) } }

        Box(
            Modifier.fillMaxSize().graphicsLayer {
                // The lens bends everything under the drop, the glow included, as Kyant's backdrop does.
                if (shader != null) renderEffect = shader.effect(m, reach(), dark, this)
            },
        ) {
            // Kyant's drop shadow: the outline blurred and moved down, only outside the glass.
            if (shader != null && Glass.shadowAlpha.value > 0f) {
                Box(Modifier.fillMaxSize().drawWithContent { clipPath(blob, ClipOp.Difference) { this@drawWithContent.drawContent() } }) {
                    Canvas(Modifier.fillMaxSize().graphicsLayer {
                        val r = Glass.shadowRadius.value.dp.toPx()
                        if (r > 0f) renderEffect = BlurEffect(r, r, TileMode.Decal)
                    }) {
                        translate(top = Glass.shadowOffset.value.dp.toPx()) {
                            drawPath(blob, Color.Black.copy(alpha = Glass.shadowAlpha.value))
                        }
                    }
                }
            }
            // Clear glass needs light to bend: a soft colour glow under the drop, with or without the aura.
            Canvas(Modifier.fillMaxSize().graphicsLayer {
                renderEffect = BlurEffect(22.dp.toPx(), 22.dp.toPx(), TileMode.Decal)
                alpha = if (dark) 0.3f else 0.38f
            }) {
                val path = blob
                scale(1.08f, pivot = m.center) { drawPath(path, Brush.sweepGradient(GLOW, m.center)) }
            }
            Canvas(Modifier.fillMaxSize()) {
                val path = blob
                val active = drag?.first
                // Outside the drop the rails as they are, inside magnified around the centre.
                clipPath(path, ClipOp.Difference) { drawPad(m, active, secondary) }
                clipPath(path) { scale(MAGNIFICATION, pivot = m.center) { drawPad(m, active, secondary) } }
                if (shader == null) drawRim(path, dark)
            }
        }

        // Blue light from the grabbed rail's value, only inside the glass, and the labels past the rail ends.
        Canvas(Modifier.fillMaxSize()) {
            val path = blob
            drag?.let { (i, g) ->
                val p = m.center + m.dir(i) * m.position(g)
                clipPath(path) {
                    drawRect(Brush.radialGradient(listOf(ACCENT.copy(alpha = if (dark) 0.5f else 0.4f), ACCENT.copy(alpha = 0f)), p, m.railEnd * 0.8f),
                        blendMode = if (dark) BlendMode.Plus else BlendMode.SrcOver)
                }
            }
            for (i in 0 until 3) {
                val g = gain(i).toInt()
                val name = measurer.measure(names[i].uppercase(), TextStyle(fontSize = 11.sp, fontWeight = FontWeight.SemiBold,
                    letterSpacing = 1.2.sp, color = if (drag?.first == i) ACCENT else secondary))
                val value = measurer.measure(if (g == 0) "0 dB" else "${if (g > 0) "+" else "−"}${abs(g)} dB",
                    TextStyle(fontSize = 11.sp, color = if (g == 0) ink.copy(alpha = 0.3f) else ink.copy(alpha = 0.95f)))
                val c = m.center + m.dir(i) * (m.railEnd + (if (i == 1) 26 else 44).dp.toPx())
                val total = name.size.height + value.size.height
                drawText(name, topLeft = Offset(c.x - name.size.width / 2f, c.y - total / 2f))
                drawText(value, topLeft = Offset(c.x - value.size.width / 2f, c.y - total / 2f + name.size.height))
            }
        }
    }
}

/**
 * The glass's knobs: Kyant's parameters for the lens, vibrancy, inner shadow, highlight and drop shadow. Debug
 * builds can turn them live (GlassTuningPanel); release builds use the defaults.
 */
object Glass {
    class Knob(val name: String, val default: Float, val range: ClosedFloatingPointRange<Float>, val unit: String) {
        var value by mutableFloatStateOf(default)
    }
    val zone = Knob("Lens zone", 28f, 4f..60f, "dp")
    val amount = Knob("Lens amount", 1.2f, 0f..2f, "× zone")
    val depth = Knob("Depth effect", 1f, 0f..3f, "")
    val vibrancy = Knob("Vibrancy", 1.5f, 1f..2.5f, "×")
    val innerRadius = Knob("Inner shadow radius", 32f, 0f..80f, "dp")
    val innerAlpha = Knob("Inner shadow", 0f, 0f..0.6f, "")
    // Measured on the iPhone: just inside the edge the glass is as bright as the page, fading inwards over ~15–30 pt.
    val glowRadius = Knob("Inner glow radius", 30f, 0f..60f, "dp")
    val glowAlpha = Knob("Inner glow", 0.6f, 0f..1f, "")
    val glowAlphaDark = Knob("Inner glow (dark)", 0.11f, 0f..1f, "")
    val highlightWidth = Knob("Highlight width", 0.25f, 0f..4f, "dp")
    val highlightAlpha = Knob("Highlight", 0.35f, 0f..1f, "")
    // Measured on the iPhone: the edge itself is a hairline about 0.6 pt wide that is darker, not lighter.
    val edgeWidth = Knob("Edge line width", 0.6f, 0f..3f, "dp")
    val edgeAlpha = Knob("Edge line", 0.35f, 0f..0.8f, "")
    val lightAngle = Knob("Light angle", 90f, 0f..180f, "°")
    val shadowRadius = Knob("Drop shadow radius", 24f, 0f..60f, "dp")
    val shadowOffset = Knob("Drop shadow offset", 6f, 0f..24f, "dp")
    val shadowAlpha = Knob("Drop shadow", 0f, 0f..0.4f, "")
    val all = listOf(zone, amount, depth, vibrancy, glowRadius, glowAlpha, glowAlphaDark, innerRadius, innerAlpha, highlightWidth, highlightAlpha, edgeWidth, edgeAlpha, lightAngle,
        shadowRadius, shadowOffset, shadowAlpha)
}

/** Debug builds: sliders for every glass knob, live on the blob above. */
@Composable
fun GlassTuningPanel(modifier: Modifier = Modifier) {
    var open by remember { mutableStateOf(false) }
    Column(modifier) {
        Row {
            TextButton(onClick = { open = !open }) { Text(if (open) "Hide glass tuning" else "Glass tuning") }
            if (open) TextButton(onClick = { Glass.all.forEach { it.value = it.default } }) { Text("Reset") }
        }
        if (open) for (k in Glass.all) {
            Text("${k.name}: ${"%.2f".format(k.value)} ${k.unit}", style = MaterialTheme.typography.labelMedium)
            Slider(value = k.value, onValueChange = { k.value = it }, valueRange = k.range)
        }
    }
}

/** Three rails meeting in the centre as one outlined channel, a dot per dB; the ±6 dB ends in the accent, so the
 *  glass has colour to bend. The grabbed rail lights up. */
private fun DrawScope.drawPad(m: BlobMetrics, active: Int?, secondary: Color) {
    fun rail(i: Int) = m.rails[i]
    val channel = m.channel
    drawPath(channel, secondary.copy(alpha = secondary.alpha * 0.05f))
    drawPath(channel, secondary.copy(alpha = secondary.alpha * 0.35f), style = Stroke(1.dp.toPx()))
    for (i in 0 until 3) {
        val lit = i == active
        if (lit) {
            drawPath(rail(i), ACCENT.copy(alpha = 0.22f))
            drawPath(rail(i), ACCENT.copy(alpha = 0.8f), style = Stroke(1.dp.toPx()))
        }
        for (db in -6..6) {
            val p = m.center + m.dir(i) * m.position(db.toDouble())
            val end = abs(db) == 6
            val d = (if (end) 6f else if (db == 0) 4.5f else 2.5f).dp.toPx()
            val color = if (end || lit) ACCENT.copy(alpha = if (end) 1f else 0.8f)
                else secondary.copy(alpha = secondary.alpha * if (db == 0) 0.9f else 0.5f)
            drawCircle(color, d / 2, p)
        }
    }
}

/** Android 12: no shader, so the rim is drawn: a light edge, brightest towards the top left, and a faint outline. */
private fun DrawScope.drawRim(path: Path, dark: Boolean) {
    drawPath(path, Color.White.copy(alpha = if (dark) 0.08f else 0.25f))
    drawPath(path, Brush.linearGradient(listOf(Color.White.copy(alpha = if (dark) 0.55f else 0.9f), Color.White.copy(alpha = 0.1f),
        Color.White.copy(alpha = if (dark) 0.35f else 0.6f))), style = Stroke(2.dp.toPx()))
    drawPath(path, Color(0xFF3C3C43).copy(alpha = if (dark) 0f else 0.12f), style = Stroke(0.75.dp.toPx()))
}

/** Radii on the pad, as on the iPhone: the rails form a Y (full length up, half down), room left for the labels. */
private class BlobMetrics(w: Float, h: Float, d: Density) {
    val railEnd = min((w - with(d) { 90.dp.toPx() }) / (2 * cos(PI / 6).toFloat()), (h - with(d) { 70.dp.toPx() }) / 1.6f)
    val center = Offset(w / 2, (h - 1.6f * railEnd) / 2 + railEnd + with(d) { 4.dp.toPx() })
    val minus = railEnd * 0.16f
    val zero = railEnd * 0.52f
    val plus = railEnd - with(d) { 9.dp.toPx() }
    val core = railEnd * 0.3f
    val lobe = railEnd * 0.3f
    private val past = with(d) { 14.dp.toPx() }
    private val step = with(d) { 6.dp.toPx() }
    private val half = with(d) { 8.dp.toPx() }

    /** Each rail as a capsule from the centre to its end, and all three as one channel (built once). */
    val rails = List(3) { i ->
        Path().apply {
            addRoundRect(androidx.compose.ui.geometry.RoundRect(-half, -half, railEnd + half, half, CornerRadius(half)))
            transform(androidx.compose.ui.graphics.Matrix().apply { translate(center.x, center.y); rotateZ((ANGLES[i] * 180 / PI).toFloat()) })
        }
    }
    val channel = (1 until 3).fold(rails[0]) { acc, i -> Path.combine(PathOperation.Union, acc, rails[i]) }

    fun dir(i: Int) = Offset(cos(ANGLES[i]).toFloat(), sin(ANGLES[i]).toFloat())

    private val hitHalf = with(d) { 32.dp.toPx() }
    private val hitPast = with(d) { 24.dp.toPx() }

    /** The rail a touch at [p] grabs: within a band around it (or on the centre), else none. */
    fun railAt(p: Offset): Int? {
        val v = p - center
        if (v.getDistance() <= hitHalf * 2) return ANGLES.indices.minBy { abs(wrap(atan2(v.y, v.x).toDouble() - ANGLES[it])) }
        return ANGLES.indices.map { i ->
            val along = v.x * cos(ANGLES[i]).toFloat() + v.y * sin(ANGLES[i]).toFloat()
            val across = abs(-v.x * sin(ANGLES[i]).toFloat() + v.y * cos(ANGLES[i]).toFloat())
            Triple(i, along, across)
        }.filter { (_, along, across) -> along in 0f..(railEnd + hitPast) && across <= hitHalf }.minByOrNull { it.third }?.first
    }

    fun position(gain: Double): Float =
        if (gain >= 0) zero + (gain / ToneEQ.MAX).toFloat() * (plus - zero) else zero + (gain / ToneEQ.MAX).toFloat() * (zero - minus)

    fun gain(along: Float): Double =
        (if (along >= zero) (along - zero) / (plus - zero) else (along - zero) / (zero - minus)).toDouble() * ToneEQ.MAX

    /** How far the drop reaches along a rail: just past the value's position, so the dot stays visible. */
    fun reach(gain: Double) = position(gain) + past

    /** Ball centres (relative to the centre) and radii: one in the centre, one per rail. */
    fun balls(reach: List<Float>): List<Triple<Float, Float, Float>> =
        listOf(Triple(0f, 0f, core)) + (0 until 3).map { i ->
            val d = max(0f, reach[i] - lobe * 1.18f)
            Triple(cos(ANGLES[i]).toFloat() * d, sin(ANGLES[i]).toFloat() * d, lobe)
        }

    /** The metaball outline (Σ r²/d² = 1), traced in polar form; the edges between rails bend in by [SAG]. */
    fun blobPath(reach: List<Float>): Path {
        val balls = balls(reach)
        fun field(x: Float, y: Float) = balls.sumOf { (bx, by, r) ->
            val dx = x - bx; val dy = y - by
            (r * r / max(dx * dx + dy * dy, 0.01f)).toDouble()
        }
        val limit = railEnd * 1.4f
        val path = Path()
        val steps = 160
        for (s in 0 until steps) {
            val t = s.toDouble() / steps * 2 * PI
            val dx = cos(t).toFloat(); val dy = sin(t).toFloat()
            var outer = limit; var inner = limit
            while (inner > 1 && field(dx * inner, dy * inner) < 1) { outer = inner; inner -= step }
            repeat(12) {
                val mid = (inner + outer) / 2
                if (field(dx * mid, dy * mid) >= 1) inner = mid else outer = mid
            }
            val between = ANGLES.minOf { abs(wrap(t - it)) }
            val r = (inner + outer) / 2 * (1 - SAG * sin(between * 1.5).pow(2).toFloat())
            val x = center.x + dx * r; val y = center.y + dy * r
            if (s == 0) path.moveTo(x, y) else path.lineTo(x, y)
        }
        path.close()
        return path
    }
}

/** The rim of the drop as an AGSL shader over the layer beneath it (Android 13+). */
@RequiresApi(33)
private class LensShader {
    private val shader = RuntimeShader(SOURCE)

    fun effect(m: BlobMetrics, reach: List<Float>, dark: Boolean, d: Density): androidx.compose.ui.graphics.RenderEffect {
        val balls = m.balls(reach)
        shader.setFloatUniform("center", m.center.x, m.center.y)
        shader.setFloatUniform("ballsX", balls[0].first, balls[1].first, balls[2].first, balls[3].first)
        shader.setFloatUniform("ballsY", balls[0].second, balls[1].second, balls[2].second, balls[3].second)
        shader.setFloatUniform("radii", balls[0].third, balls[1].third, balls[2].third, balls[3].third)
        shader.setFloatUniform("angles", ANGLES[0].toFloat(), ANGLES[1].toFloat(), ANGLES[2].toFloat())
        shader.setFloatUniform("sag", SAG)
        shader.setFloatUniform("limit", m.railEnd * 1.4f)
        shader.setFloatUniform("core", m.core)
        // Kyant's glass with the knobs in Glass: lens (zone, amount × the zone, read inwards, depth effect),
        // vibrancy, inner shadow and highlight (blurred by 0.25 dp, light angle, falloff 1).
        with(d) {
            val zone = Glass.zone.value.dp.toPx()
            shader.setFloatUniform("refractionHeight", zone)
            shader.setFloatUniform("refractionAmount", -zone * Glass.amount.value)
            shader.setFloatUniform("highlightWidth", Glass.highlightWidth.value.dp.toPx())
            shader.setFloatUniform("highlightBlur", 0.25.dp.toPx())
            // Compose turns a blur radius into a Gaussian sigma of radius / sqrt(3) + 0.5 (Skia's convention).
            val sigma = Glass.innerRadius.value.dp.toPx() * 0.57735f + 0.5f
            shader.setFloatUniform("shadowSigma", sigma)
            val glowSigma = Glass.glowRadius.value.dp.toPx() * 0.57735f + 0.5f
            shader.setFloatUniform("glowSigma", glowSigma)
            shader.setFloatUniform("reach", maxOf(zone, sigma * 3f, glowSigma * 3f))
        }
        shader.setFloatUniform("shadowAlpha", Glass.innerAlpha.value)
        shader.setFloatUniform("glowAlpha", (if (dark) Glass.glowAlphaDark else Glass.glowAlpha).value)
        shader.setFloatUniform("highlightAlpha", Glass.highlightAlpha.value)
        shader.setFloatUniform("edgeAlpha", Glass.edgeAlpha.value)
        shader.setFloatUniform("dark", if (dark) 1f else 0f)
        with(d) { shader.setFloatUniform("edgeWidth", Glass.edgeWidth.value.dp.toPx()) }
        shader.setFloatUniform("saturation", Glass.vibrancy.value)
        shader.setFloatUniform("depthEffect", Glass.depth.value)
        shader.setFloatUniform("lightAngle", Glass.lightAngle.value * (PI / 180).toFloat())
        shader.setFloatUniform("lightFalloff", 1f)
        return android.graphics.RenderEffect.createRuntimeShaderEffect(shader, "content").asComposeRenderEffect()
    }

    companion object {
        const val SOURCE = """
uniform shader content;
uniform float2 center;
uniform float4 ballsX;
uniform float4 ballsY;
uniform float4 radii;
uniform float3 angles;
uniform float sag;
uniform float limit;
uniform float core;
uniform float refractionHeight;
uniform float refractionAmount;
uniform float highlightWidth;
uniform float highlightBlur;
uniform float shadowSigma;
uniform float shadowAlpha;
uniform float reach;
uniform float highlightAlpha;
uniform float saturation;
uniform float edgeWidth;
uniform float edgeAlpha;
uniform float dark;
uniform float glowSigma;
uniform float glowAlpha;
uniform float depthEffect;
uniform float lightAngle;
uniform float lightFalloff;

float ball(float2 q, float x, float y, float r) {
    float2 d = q - float2(x, y);
    return r * r / max(dot(d, d), 0.01);
}

float wrapAbs(float a) {
    return abs(mod(a + 3.14159265, 6.28318531) - 3.14159265);
}

// The metaball sum (Σ r²/d²) at a point relative to the centre; the outline is where it is 1.
float field(float2 q) {
    return ball(q, ballsX.x, ballsY.x, radii.x) + ball(q, ballsX.y, ballsY.y, radii.y)
         + ball(q, ballsX.z, ballsY.z, radii.z) + ball(q, ballsX.w, ballsY.w, radii.w);
}

// Radius of the outline in direction t, found as on the CPU: walk in from outside to the first point inside,
// bisect, then let the edges between rails sag in.
float boundary(float t) {
    float2 dir = float2(cos(t), sin(t));
    float outer = limit;
    float inner = limit;
    for (int i = 0; i < 16; i++) {
        if (field(dir * inner) >= 1.0) break;
        outer = inner;
        inner -= limit / 16.0;
    }
    for (int i = 0; i < 6; i++) {
        float mid = (inner + outer) * 0.5;
        if (field(dir * mid) >= 1.0) inner = mid; else outer = mid;
    }
    float between = min(min(wrapAbs(t - angles.x), wrapAbs(t - angles.y)), wrapAbs(t - angles.z));
    float s = sin(between * 1.5);
    return (inner + outer) * 0.5 * (1.0 - sag * s * s);
}

float circleMap(float x) {
    return 1.0 - sqrt(1.0 - x * x);
}

// Kyant's vibrancy: saturation 1.5 around the luminance (0.213, 0.715, 0.072). The layer is premultiplied, so the
// colour is taken apart from its alpha first.
half4 vibrancy(half4 c) {
    half3 rgb = c.rgb / max(c.a, 0.001);
    half lum = dot(rgb, half3(0.213, 0.715, 0.072));
    return half4(clamp(mix(half3(lum), rgb, half(saturation)), half3(0.0), half3(1.0)) * c.a, c.a);
}

// White light laid over a premultiplied pixel (source-over), so it shows even where the layer is see-through.
half4 light(half4 c, half k) { return half4(c.rgb * (1.0 - k) + half3(k), c.a * (1.0 - k) + k); }

// The hairline at the edge, centred on the outline: on the iPhone it darkens in light mode and lightens in dark mode.
half4 edgeLine(half4 c, float sd) {
    half k = half((1.0 - smoothstep(edgeWidth * 0.5, edgeWidth * 0.5 + 1.0, abs(sd))) * edgeAlpha);
    if (dark > 0.5) return light(c, k * 0.6);
    return half4(c.rgb * (1.0 - k), c.a);
}

// Kyant's highlight intensity: |cos| of the angle between the normal and the light, to the power of the falloff.
half highlightStrength(float2 normal) {
    return half(pow(abs(dot(normal, float2(cos(lightAngle), sin(lightAngle)))), lightFalloff));
}

half4 main(float2 coord) {
    float2 q = coord - center;
    float r = length(q);
    if (r > limit + 4.0) return content.eval(coord);
    if (r < core * 0.7) return vibrancy(content.eval(coord));
    float t = atan(q.y, q.x);
    // Signed distance to the outline, negative inside (Kyant's convention), along the ray from the centre.
    float sd = r - boundary(t);
    if (sd >= edgeWidth * 0.5 + 1.5) return content.eval(coord);
    if (-sd >= reach) return vibrancy(content.eval(coord));

    // The outline's outward normal, from the field's gradient (smooth, like Kyant's rounder gradient shape).
    float2 g = float2(field(q + float2(1.0, 0.0)) - field(q - float2(1.0, 0.0)),
                      field(q + float2(0.0, 1.0)) - field(q - float2(0.0, 1.0)));
    float2 normal = normalize(-g + q * 0.000001);
    half4 color = content.eval(coord);
    if (sd >= 0.0) {
        // Outside: only the antialiased half of the highlight stroke.
        // Outside: only the outer half of the edge hairline.
        return edgeLine(color, sd);
    }

    // 1. Kyant's lens: a circular profile over the edge zone, read inwards (negative amount), the depth effect
    //    tilting the normal towards the centre's direction.
    if (-sd < refractionHeight) {
        float d = circleMap(1.0 - -sd / refractionHeight) * refractionAmount;
        float2 grad = normalize(normal + depthEffect * normalize(q));
        color = content.eval(coord + d * grad);
    }
    // 2. Kyant's vibrancy over the whole glass.
    color = vibrancy(color);
    // 3. Kyant's inner shadow: black at 15 %, blurred by 24 dp, no offset. A blurred edge falls off as erfc.
    float z = -sd / (shadowSigma * 1.4142);
    float u = 2.0 * (1.1284 * z + 0.1009 * z * z * z);
    float erf = 1.0 - 2.0 / (exp(min(u, 40.0)) + 1.0);  // tanh, which AGSL lacks
    half shadow = half(0.5 * (1.0 - erf) * shadowAlpha);
    color.rgb *= 1.0 - shadow;
    // 3b. The inner glow seen on the iPhone: white light coming in from the edge, full at the edge and fading
    //     inwards like a blurred edge (erfc), which makes the drop read as thick, curved glass.
    float zg = -sd / (glowSigma * 1.4142);
    float ug = 2.0 * (1.1284 * zg + 0.1009 * zg * zg * zg);
    half glow = half((2.0 / (exp(min(ug, 40.0)) + 1.0)) * glowAlpha);
    color = light(color, glow);
    // 4. Kyant's default highlight: a 0.5 dp stroke inside the edge, white at 50 %, added (Plus), its strength
    //    |cos| of the angle between the normal and the light at 45°.
    half h = half((1.0 - smoothstep(highlightWidth, highlightWidth + highlightBlur + 0.5, -sd))
        * highlightStrength(normal) * highlightAlpha);
    color = light(color, h);
    return edgeLine(color, sd);
}
"""
    }
}

/** Rail directions (screen angles): bass lower left, mids top, treble lower right. */
private val ANGLES = listOf(150.0, 270.0, 30.0).map { it * PI / 180 }
private const val MAGNIFICATION = 1.22f
private const val SAG = 0.28f
/** FlyEQ's accent and the drop's glow colours, as on the iPhone. */
private val ACCENT = Color(0.20f, 0.45f, 0.95f)
/** The default aura's colours: the glow under the drop and behind the gallery tiles. */
internal val GLOW = listOf(Color(0.35f, 0.80f, 1.0f), Color(0.36f, 0.52f, 1.0f), Color(0.70f, 0.48f, 1.0f), Color(1.0f, 0.55f, 0.85f), Color(0.35f, 0.80f, 1.0f))

private fun wrap(a: Double): Double {
    var d = a % (2 * PI)
    if (d > PI) d -= 2 * PI else if (d < -PI) d += 2 * PI
    return d
}
