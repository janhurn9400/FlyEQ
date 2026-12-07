package io.github.janhurn9400.flyeq.ui

import android.graphics.RuntimeShader
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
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

/**
 * Simple mode as one control, the same as on the iPhone: three rails (bass lower left, mids up, treble lower right)
 * with a dot per dB, and a clear glass drop that reaches out along each rail to its value. Dragging moves only the
 * rail you grabbed; the drop trails the finger on a loose spring. Double-tap resets.
 *
 * The drop is a lens: inside it the rails are magnified, and at its rim a shader bends them like thick glass. The
 * refraction follows Kyant's backdrop lens (github.com/Kyant0/AndroidLiquidGlass, Apache-2.0): a circular profile
 * over the distance to the edge decides how far each pixel is read from outwards, plus a little colour dispersion
 * and a rim light. Kyant's lens only knows rounded rectangles, so here the distance comes from the drop's own
 * metaball field. The shader needs Android 13; on Android 12 the drop keeps the magnification and a drawn rim.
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

    // The drop's reach per rail, in dB. It springs after the finger (loose while dragged, bouncy on release).
    val anim = remember { List(3) { Animatable(tone.getOrNull(it)?.toFloat() ?: 0f) } }
    var released by remember { mutableStateOf(false) }
    for (i in 0 until 3) {
        val dragging = drag?.first == i
        val target = (if (dragging) drag!!.second else tone.getOrNull(i) ?: 0.0).toFloat()
        LaunchedEffect(target, dragging) {
            val spec = when {
                dragging -> spring<Float>(dampingRatio = 0.38f, stiffness = 224f)
                released -> spring(dampingRatio = 0.4f, stiffness = 80f)
                else -> spring(dampingRatio = 0.65f, stiffness = 195f)
            }
            anim[i].animateTo(target, spec)
        }
    }

    val shader = remember { if (Build.VERSION.SDK_INT >= 33) LensShader() else null }
    val ink = if (dark) Color(0xFFEBEBF5) else Color(0xFF3C3C43)  // iOS secondary label, before its 60 % alpha
    val secondary = ink.copy(alpha = 0.6f)

    BoxWithConstraints(
        modifier
            .fillMaxWidth()
            .aspectRatio(1.25f)
            .semantics { contentDescription = names.indices.joinToString { "${names[it]} ${gain(it).toInt()} dB" } }
            .pointerInput(Unit) {
                detectTapGestures(onDoubleTap = {
                    onChange(listOf(0.0, 0.0, 0.0))
                    haptics.performHapticFeedback(HapticFeedbackType.Confirm)
                })
            }
            .pointerInput(Unit) {
                var index = 0
                fun end() { released = true; drag = null }
                detectDragGestures(
                    onDragStart = { p ->
                        val m = BlobMetrics(size.width.toFloat(), size.height.toFloat(), this)
                        val a = atan2(p.y - m.center.y, p.x - m.center.x).toDouble()
                        index = ANGLES.indices.minBy { i -> abs(wrap(a - ANGLES[i])) }
                        released = false
                        onFocus(index)
                        drag = index to gain(index)
                    },
                    onDragEnd = ::end,
                    onDragCancel = ::end,
                ) { change, _ ->
                    change.consume()
                    val m = BlobMetrics(size.width.toFloat(), size.height.toFloat(), this)
                    val along = (change.position.x - m.center.x) * cos(ANGLES[index]) + (change.position.y - m.center.y) * sin(ANGLES[index])
                    val g = m.gain(along.toFloat()).coerceIn(ToneEQ.MIN - 0.6, ToneEQ.MAX + 0.6)
                    drag = index to g
                    val stepped = g.roundToInt().toDouble().coerceIn(ToneEQ.MIN, ToneEQ.MAX)
                    if (stepped != gain(index)) {
                        onChange(List(3) { if (it == index) stepped else gain(it) })
                        haptics.performHapticFeedback(HapticFeedbackType.SegmentFrequentTick)
                    }
                }
            },
    ) {
        val w = constraints.maxWidth.toFloat()
        val h = w / 1.25f
        val m = remember(w, h, density) { BlobMetrics(w, h, density) }
        fun reach() = List(3) { m.reach(anim[it].value.toDouble()) }
        // Traced once per frame (the drop's reach changes), shared by the glow, the lens and the overlay.
        val blob by remember(m) { derivedStateOf { m.blobPath(reach()) } }

        // On a plain page clear glass has nothing to bend; a soft colour glow under the drop gives it light,
        // like the aura does. With the aura on, the aura is the light.
        if (look.aura == null) {
            Canvas(Modifier.fillMaxSize().graphicsLayer {
                renderEffect = BlurEffect(22.dp.toPx(), 22.dp.toPx(), TileMode.Decal)
                alpha = if (dark) 0.3f else 0.45f
            }) {
                val path = blob
                scale(1.08f, pivot = m.center) { drawPath(path, Brush.sweepGradient(GLOW, m.center)) }
            }
        }
        Box(
            Modifier.fillMaxSize().graphicsLayer {
                // The rim refraction bends the rails only: bending the glow would pull its pale outside in as a white band.
                if (shader != null) renderEffect = shader.effect(m, reach(), dark, this)
            },
        ) {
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
        with(d) {
            shader.setFloatUniform("refractionHeight", 18.dp.toPx())
            shader.setFloatUniform("refractionAmount", 16.dp.toPx())
            shader.setFloatUniform("rimWidth", 1.dp.toPx())
        }
        shader.setFloatUniform("dark", if (dark) 1f else 0f)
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
uniform float rimWidth;
uniform float dark;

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

half4 main(float2 coord) {
    float2 q = coord - center;
    float r = length(q);
    if (r < core * 0.7 || r > limit + 4.0) return content.eval(coord);
    float t = atan(q.y, q.x);
    float b = boundary(t);
    // Distance to the edge, positive inside (measured along the ray from the centre).
    float inside = b - r;
    if (inside <= -1.5 || inside >= refractionHeight) return content.eval(coord);

    // Outward normal: against the field's gradient (cheap, and its direction is right even where its size is not).
    float2 g = float2(field(q + float2(1.0, 0.0)) - field(q - float2(1.0, 0.0)),
                      field(q + float2(0.0, 1.0)) - field(q - float2(0.0, 1.0)));
    float2 normal = normalize(-g + q / r * 0.0001);
    float sd = clamp(inside, 0.0, refractionHeight);
    float d = circleMap(1.0 - sd / refractionHeight) * refractionAmount;
    float2 dir = normalize(normal + 0.3 * normalize(coord - center + float2(0.0001)));
    float2 refracted = coord + d * dir;
    float2 dispersed = d * dir * 0.12;

    half4 color = half4(0.0);
    half4 red = content.eval(refracted + dispersed);
    color.r += red.r / 3.5; color.a += red.a / 7.0;
    half4 orange = content.eval(refracted + dispersed * (2.0 / 3.0));
    color.r += orange.r / 3.5; color.g += orange.g / 7.0; color.a += orange.a / 7.0;
    half4 yellow = content.eval(refracted + dispersed * (1.0 / 3.0));
    color.r += yellow.r / 3.5; color.g += yellow.g / 3.5; color.a += yellow.a / 7.0;
    half4 green = content.eval(refracted);
    color.g += green.g / 3.5; color.a += green.a / 7.0;
    half4 cyan = content.eval(refracted - dispersed * (1.0 / 3.0));
    color.g += cyan.g / 3.5; color.b += cyan.b / 3.0; color.a += cyan.a / 7.0;
    half4 blue = content.eval(refracted - dispersed * (2.0 / 3.0));
    color.b += blue.b / 3.0; color.a += blue.a / 7.0;
    half4 purple = content.eval(refracted - dispersed);
    color.r += purple.r / 7.0; color.b += purple.b / 3.0; color.a += purple.a / 7.0;
    if (inside < 0.0) color = content.eval(coord);

    // Glass body: a touch of light inside, more towards the rim.
    float body = (1.0 - sd / refractionHeight);
    half lift = half((dark > 0.5 ? 0.06 : 0.12) * body * body * body);
    color = color * (1.0 - lift) + half4(lift);

    // Rim light: brightest where the edge faces the light (top left), a weaker one opposite, as in Kyant's highlight.
    float2 light = normalize(float2(-0.6, -0.8));
    float facing = dot(normal, light);
    float intensity = pow(abs(facing), 2.0) * (facing > 0.0 ? 1.0 : 0.55);
    float band = 1.0 - smoothstep(0.0, rimWidth * 1.2, abs(inside - rimWidth * 2.5));
    half rim = half(band * (0.1 + 0.9 * intensity) * (dark > 0.5 ? 0.45 : 0.7));
    color = color * (1.0 - rim) + half4(rim);
    // A faint outline on a light page, so the clear edge still reads.
    half line = half((1.0 - smoothstep(0.0, rimWidth, abs(inside))) * (dark > 0.5 ? 0.0 : 0.22));
    color = color * (1.0 - line) + half4(0.235, 0.235, 0.263, 1.0) * line;
    return color;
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
private val GLOW = listOf(Color(0.35f, 0.80f, 1.0f), Color(0.36f, 0.52f, 1.0f), Color(0.70f, 0.48f, 1.0f), Color(1.0f, 0.55f, 0.85f), Color(0.35f, 0.80f, 1.0f))

private fun wrap(a: Double): Double {
    var d = a % (2 * PI)
    if (d > PI) d -= 2 * PI else if (d < -PI) d += 2 * PI
    return d
}
