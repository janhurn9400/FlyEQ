package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.janhurn9400.flyeq.race.AirohaPEQ
import io.github.janhurn9400.flyeq.race.GraphicEQ
import io.github.janhurn9400.flyeq.race.PEQBand
import io.github.janhurn9400.flyeq.race.ToneEQ
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin

private const val F_MIN = AirohaPEQ.FREQUENCY_MIN
private const val F_MAX = AirohaPEQ.FREQUENCY_MAX
private const val G_MAX = AirohaPEQ.GAIN_MAX
private val gridFreqs = listOf(50.0, 100.0, 200.0, 500.0, 1000.0, 2000.0, 5000.0, 10000.0)
private val samples = DoubleArray(161) { F_MIN * (F_MAX / F_MIN).pow(it / 160.0) }

/**
 * Response curve (x: log frequency, y: gain). With [editable] the bands are numbered points that can be dragged;
 * a touch picks the nearest point.
 */
@Composable
fun EQGraph(
    bands: List<PEQBand>,
    modifier: Modifier = Modifier,
    editable: Boolean = false,
    selected: Int = -1,
    onSelect: (Int) -> Unit = {},
    onChange: (Int, PEQBand) -> Unit = { _, _ -> },
) {
    val scheme = MaterialTheme.colorScheme
    val measurer = rememberTextMeasurer()
    val target = remember(bands) { AirohaPEQ.responseDB(bands, samples).map { it.coerceIn(-G_MAX * 1.4, G_MAX * 1.4) } }
    // The curve follows a change with the theme's spring (a preset, a slider, reset); under the finger it tracks
    // directly. A change while it still moves starts from where it is.
    var draggingPoint by remember { mutableStateOf(false) }
    val still = animationsOff()
    val spring = MaterialTheme.motionScheme.fastSpatialSpec<Float>()
    val morph = remember { Animatable(1f) }
    var from by remember { mutableStateOf(target) }
    var to by remember { mutableStateOf(target) }
    LaunchedEffect(target) {
        val p = morph.value.toDouble()
        from = from.zip(to) { a, b -> a + (b - a) * p }
        to = target
        if (draggingPoint || still || from.size != to.size) { from = target; morph.snapTo(1f) }
        else { morph.snapTo(0f); morph.animateTo(1f, spring) }
    }
    val latestBands by rememberUpdatedState(bands)
    val latestSelected by rememberUpdatedState(selected)
    val pad = 12f

    fun x(f: Double, w: Float) = (log10(f / F_MIN) / log10(F_MAX / F_MIN)).toFloat() * w
    fun y(g: Double, h: Float) = h / 2 - (g / G_MAX).toFloat() * (h / 2 - pad)
    fun freq(px: Float, w: Float) = F_MIN * (F_MAX / F_MIN).pow((px / w).coerceIn(0f, 1f).toDouble())
    fun gain(py: Float, h: Float) = ((h / 2 - py) / (h / 2 - pad)).toDouble() * G_MAX

    val gestures = if (!editable) Modifier else Modifier.pointerInput(Unit) {
        var dragging = -1
        detectDragGestures(
            onDragStart = { p ->
                val w = size.width.toFloat(); val h = size.height.toFloat()
                dragging = latestBands.indices.minByOrNull { i ->
                    val b = latestBands[i]
                    hypot(x(b.frequency, w) - p.x, y(b.gain, h) - p.y)
                } ?: -1
                if (dragging >= 0) { onSelect(dragging); draggingPoint = true }
            },
            onDragEnd = { dragging = -1; draggingPoint = false },
            onDragCancel = { dragging = -1; draggingPoint = false },
        ) { change, _ ->
            val i = dragging.takeIf { it in latestBands.indices } ?: return@detectDragGestures
            change.consume()
            val w = size.width.toFloat(); val h = size.height.toFloat()
            val f = freq(change.position.x, w)
            val snapped = if (f >= 1000) (f / 10).roundToInt() * 10.0 else f.roundToInt().toDouble()
            val g = (gain(change.position.y, h) * 10).roundToInt() / 10.0
            onChange(i, PEQBand(snapped, g, latestBands[i].q).clamped)
        }
    }.pointerInput(Unit) {
        detectTapGestures { p ->
            val w = size.width.toFloat(); val h = size.height.toFloat()
            latestBands.indices.minByOrNull { i ->
                val b = latestBands[i]; hypot(x(b.frequency, w) - p.x, y(b.gain, h) - p.y)
            }?.let { if (it != latestSelected) onSelect(it) }
        }
    }

    Canvas(modifier.then(gestures).semantics { contentDescription = "EQ" }) {
        val w = size.width; val h = size.height
        val p = morph.value.toDouble()
        val response = if (p >= 1.0) to else List(to.size) { i -> from[i] + (to[i] - from[i]) * p }
        val grid = scheme.outlineVariant.copy(alpha = 0.6f)
        val labelStyle = TextStyle(fontSize = 9.sp, color = scheme.onSurfaceVariant)
        for (f in gridFreqs) {
            drawLine(grid, Offset(x(f, w), 0f), Offset(x(f, w), h), 1f)
            val label = if (f >= 1000) "${(f / 1000).toInt()}k" else "${f.toInt()}"
            val m = measurer.measure(label, labelStyle)
            drawText(m, topLeft = Offset(x(f, w) + 3f, h - m.size.height - 1f))
        }
        for (g in listOf(-12.0, -6.0, 0.0, 6.0, 12.0)) {
            drawLine(if (g == 0.0) scheme.outline else grid, Offset(0f, y(g, h)), Offset(w, y(g, h)), if (g == 0.0) 1.5f else 1f)
            if (g != 0.0 && h > 100.dp.toPx() && abs(g) != 6.0 || g != 0.0 && h > 160.dp.toPx()) {
                val m = measurer.measure("${if (g > 0) "+" else ""}${g.toInt()}", labelStyle)
                drawText(m, topLeft = Offset(3f, y(g, h) - m.size.height))
            }
        }
        val curve = Path()
        samples.forEachIndexed { i, f ->
            val p = Offset(x(f, w), y(response[i], h))
            if (i == 0) curve.moveTo(p.x, p.y) else curve.lineTo(p.x, p.y)
        }
        val fill = Path().apply {
            addPath(curve)
            lineTo(w, y(0.0, h)); lineTo(0f, y(0.0, h)); close()
        }
        drawPath(fill, scheme.primary.copy(alpha = 0.14f))
        drawPath(curve, scheme.primary, style = Stroke(2.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))

        if (editable) {
            val r = 13.dp.toPx()
            bands.forEachIndexed { i, b ->
                val c = Offset(x(b.frequency, w), y(b.gain, h))
                val sel = i == selected
                drawCircle(if (sel) scheme.primary else scheme.surfaceContainerHighest, r, c)
                drawCircle(if (sel) scheme.onPrimary.copy(alpha = 0.3f) else scheme.outline, r, c, style = Stroke(1.dp.toPx()))
                val m = measurer.measure("${i + 1}", TextStyle(fontSize = 11.sp, fontWeight = FontWeight.Bold,
                    color = if (sel) scheme.onPrimary else scheme.onSurface))
                drawText(m, topLeft = Offset(c.x - m.size.width / 2, c.y - m.size.height / 2))
            }
        }
    }
}

/**
 * Simple mode as one control: three rails (bass lower left, mids up, treble lower right) with dots for −6, 0 and
 * +6 dB, and a soft shape that reaches out along each rail to its value and springs into place. Dragging moves
 * only the rail you grabbed. Double-tap resets.
 */
@Composable
fun ToneShape(tone: List<Double>, names: List<String>, onChange: (List<Double>) -> Unit, onFocus: (Int) -> Unit, modifier: Modifier = Modifier) {
    val scheme = MaterialTheme.colorScheme
    val haptics = LocalHapticFeedback.current
    val measurer = rememberTextMeasurer()
    val angles = remember { listOf(150.0, 270.0, 30.0).map { it * PI / 180 } }
    var drag by remember { mutableStateOf<Pair<Int, Double>?>(null) }
    val latestTone by rememberUpdatedState(tone)
    fun gain(i: Int) = latestTone.getOrNull(i) ?: 0.0

    // Each rail's shown value springs to its target (the live finger position while dragging).
    val anim = remember { List(3) { Animatable(tone.getOrNull(it)?.toFloat() ?: 0f) } }
    val spec = spring<Float>(dampingRatio = 0.55f, stiffness = Spring.StiffnessMediumLow)
    for (i in 0 until 3) {
        val target = (drag?.takeIf { it.first == i }?.second ?: tone.getOrNull(i) ?: 0.0).toFloat()
        LaunchedEffect(target) { if (drag?.first == i) anim[i].snapTo(target) else anim[i].animateTo(target, spec) }
    }

    Canvas(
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
                detectDragGestures(
                    onDragStart = { p ->
                        val m = metrics(size.width.toFloat(), size.height.toFloat())
                        val a = atan2(p.y - m.center.y, p.x - m.center.x).toDouble()
                        index = angles.indices.minBy { i ->
                            var d = (a - angles[i]) % (2 * PI)
                            if (d > PI) d -= 2 * PI else if (d < -PI) d += 2 * PI
                            abs(d)
                        }
                        onFocus(index)
                        drag = index to gain(index)
                    },
                    onDragEnd = { drag = null },
                    onDragCancel = { drag = null },
                ) { change, _ ->
                    change.consume()
                    val m = metrics(size.width.toFloat(), size.height.toFloat())
                    val along = (change.position.x - m.center.x) * cos(angles[index]) + (change.position.y - m.center.y) * sin(angles[index])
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
        val m = metrics(size.width, size.height)
        val active = drag?.first
        val dirs = angles.map { Offset(cos(it).toFloat(), sin(it).toFloat()) }

        // Rails with their dots.
        dirs.forEachIndexed { i, u ->
            val lit = active == i
            drawLine(if (lit) scheme.primary.copy(alpha = 0.5f) else scheme.outlineVariant,
                m.center + u * m.minus, m.center + u * m.plus, 10.dp.toPx(), StrokeCap.Round)
            for (g in -6..6) {
                val p = m.center + u * m.position(g.toDouble())
                val big = g == -6 || g == 0 || g == 6
                drawCircle(if (big) scheme.onSurfaceVariant else scheme.outline.copy(alpha = 0.5f),
                    if (big) 3.dp.toPx() else 1.5.dp.toPx(), p)
            }
        }

        // The shape: radius per direction = core plus a soft lobe towards each rail's value.
        val reach = (0 until 3).map { m.position(anim[it].value.toDouble()) + 14.dp.toPx() }
        val path = Path()
        val steps = 180
        for (s in 0..steps) {
            val t = 2 * PI * s / steps
            var r = m.core
            for (i in 0 until 3) {
                var d = (t - angles[i]) % (2 * PI)
                if (d > PI) d -= 2 * PI else if (d < -PI) d += 2 * PI
                val w = max(0.0, cos(d)).pow(5).toFloat()
                r += (reach[i] - m.core) * w
            }
            r = max(r, m.core * 0.55f)
            val p = m.center + Offset(cos(t).toFloat(), sin(t).toFloat()) * r
            if (s == 0) path.moveTo(p.x, p.y) else path.lineTo(p.x, p.y)
        }
        path.close()
        drawPath(path, scheme.primaryContainer.copy(alpha = 0.7f))
        drawPath(path, scheme.primary, style = Stroke(2.dp.toPx(), join = StrokeJoin.Round))

        // Value dots at each rail's position, labels past the rail ends.
        dirs.forEachIndexed { i, u ->
            val p = m.center + u * m.position(anim[i].value.toDouble())
            drawCircle(scheme.primary, (if (active == i) 9 else 6).dp.toPx(), p)
            drawCircle(scheme.onPrimary, 2.5.dp.toPx(), p)
            val g = gain(i).toInt()
            val text = "${names[i]}  ${if (g > 0) "+" else if (g < 0) "−" else ""}${abs(g)} dB"
            val lm = measurer.measure(text, TextStyle(fontSize = 13.sp, fontWeight = if (active == i) FontWeight.Bold else FontWeight.Medium,
                color = if (active == i) scheme.primary else scheme.onSurface))
            val end = m.center + u * (m.railEnd + 16.dp.toPx())
            val tl = Offset(
                (end.x - lm.size.width / 2f + u.x * lm.size.width / 2f).coerceIn(0f, size.width - lm.size.width),
                (end.y - lm.size.height / 2f + u.y * lm.size.height / 2f).coerceIn(0f, size.height - lm.size.height),
            )
            drawText(lm, topLeft = tl)
        }
    }
}

private class ShapeMetrics(val center: Offset, val railEnd: Float) {
    val minus = railEnd * 0.16f
    val zero = railEnd * 0.52f
    val plus = railEnd - 9f
    val core = railEnd * 0.3f

    fun position(gain: Double): Float =
        if (gain >= 0) zero + (gain / ToneEQ.MAX).toFloat() * (plus - zero) else zero + (gain / ToneEQ.MAX).toFloat() * (zero - minus)

    fun gain(along: Float): Double =
        (if (along >= zero) (along - zero) / (plus - zero) else (along - zero) / (zero - minus)).toDouble() * ToneEQ.MAX
}

/** The rails form a Y: full length up, half the length down. Fit that, leaving room for the labels. */
private fun DrawScope.metrics(w: Float, h: Float) = metricsOf(w, h, density)
private fun androidx.compose.ui.input.pointer.PointerInputScope.metrics(w: Float, h: Float) = metricsOf(w, h, density)
private fun metricsOf(w: Float, h: Float, density: Float): ShapeMetrics {
    val railEnd = minOf((w - 120 * density) / (2 * cos(PI / 6).toFloat()), (h - 56 * density) / 1.5f)
    val center = Offset(w / 2, (h - 1.5f * railEnd) / 2 + railEnd)
    return ShapeMetrics(center, railEnd)
}

/** Ten upright sliders like a classic graphic EQ: fill from 0 dB, whole-dB steps with a haptic tick. */
@Composable
fun GraphicSliders(gains: List<Double>, onChange: (Int, Double) -> Unit, onFocus: (Int) -> Unit) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
        GraphicEQ.labels.forEachIndexed { i, label ->
            GainBar(gains.getOrNull(i) ?: 0.0, label, { onChange(i, it) }, { onFocus(i) }, Modifier.weight(1f))
        }
    }
}

@Composable
private fun GainBar(gain: Double, label: String, onChange: (Double) -> Unit, onFocus: () -> Unit, modifier: Modifier) {
    val scheme = MaterialTheme.colorScheme
    val haptics = LocalHapticFeedback.current
    val latest by rememberUpdatedState(gain)
    var active by remember { mutableStateOf(false) }
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        val g = gain.roundToInt()
        Text(if (g == 0) "0" else "${if (g > 0) "+" else "−"}${abs(g)}", style = MaterialTheme.typography.labelMedium,
            color = if (g == 0) scheme.onSurfaceVariant else scheme.onSurface)
        Canvas(
            Modifier.width(36.dp).height(200.dp).semantics { contentDescription = "$label Hz" }.pointerInput(Unit) {
                fun set(y: Float) {
                    val v = ((0.5f - y / size.height) * 2 * GraphicEQ.MAX).roundToInt().toDouble().coerceIn(GraphicEQ.MIN, GraphicEQ.MAX)
                    if (v != latest) {
                        onChange(v)
                        haptics.performHapticFeedback(HapticFeedbackType.SegmentFrequentTick)
                    }
                }
                detectDragGestures(
                    onDragStart = { active = true; onFocus(); set(it.y) },
                    onDragEnd = { active = false },
                    onDragCancel = { active = false },
                ) { change, _ -> change.consume(); set(change.position.y) }
            }.pointerInput(Unit) {
                detectTapGestures { onFocus() }
            },
        ) {
            val trackW = 14.dp.toPx()
            val left = (size.width - trackW) / 2
            drawRoundRect(scheme.surfaceContainerHighest, Offset(left, 0f), Size(trackW, size.height), CornerRadius(trackW / 2))
            val zero = size.height / 2
            val y = zero - (gain / GraphicEQ.MAX).toFloat() * (size.height / 2)
            val top = minOf(zero, y); val bottom = max(zero, y)
            drawRoundRect(scheme.primary, Offset(left, top - trackW / 2), Size(trackW, bottom - top + trackW), CornerRadius(trackW / 2))
            drawLine(scheme.outline, Offset(left - 4.dp.toPx(), zero), Offset(left + trackW + 4.dp.toPx(), zero), 1.dp.toPx())
            // Handle: a wide pill that grows while dragged (Expressive slider handle).
            val hw = (if (active) 30 else 26).dp.toPx(); val hh = (if (active) 8 else 6).dp.toPx()
            drawRoundRect(scheme.primary, Offset(size.width / 2 - hw / 2, y - hh / 2), Size(hw, hh), CornerRadius(hh / 2))
        }
        Text(label, style = MaterialTheme.typography.labelSmall, color = scheme.onSurfaceVariant, maxLines = 1)
    }
}
