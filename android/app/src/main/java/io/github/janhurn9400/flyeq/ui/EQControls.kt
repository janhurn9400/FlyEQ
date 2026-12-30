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

/** A gain that reaches 0 dB or passes it. */
internal fun reachesZero(old: Double, new: Double) = old != 0.0 && (new == 0.0 || (old < 0) != (new < 0))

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

    val haptics = LocalHapticFeedback.current
    val gestures = if (!editable) Modifier else Modifier.pointerInput(Unit) {
        var dragging = -1
        detectDragGestures(
            onDragStart = { p ->
                val w = size.width.toFloat(); val h = size.height.toFloat()
                dragging = latestBands.indices.minByOrNull { i ->
                    val b = latestBands[i]
                    hypot(x(b.frequency, w) - p.x, y(b.gain, h) - p.y)
                } ?: -1
                if (dragging >= 0) {
                    onSelect(dragging); draggingPoint = true
                    haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
                }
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
            if (reachesZero(latestBands[i].gain, g)) haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
            onChange(i, latestBands[i].copy(frequency = snapped, gain = g).clamped)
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
                // A switched-off band stays where it is, faded: it adds nothing to the curve.
                val a = if (b.enabled) 1f else 0.45f
                drawCircle(if (sel) scheme.primary else scheme.surfaceContainerHighest, r, c, alpha = a)
                drawCircle(if (sel) scheme.onPrimary.copy(alpha = 0.3f) else scheme.outline, r, c, style = Stroke(1.dp.toPx()), alpha = a)
                val m = measurer.measure("${i + 1}", TextStyle(fontSize = 11.sp, fontWeight = FontWeight.Bold,
                    color = (if (sel) scheme.onPrimary else scheme.onSurface).copy(alpha = a)))
                drawText(m, topLeft = Offset(c.x - m.size.width / 2, c.y - m.size.height / 2))
            }
        }
    }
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
                        haptics.performHapticFeedback(if (v == 0.0) HapticFeedbackType.SegmentTick else HapticFeedbackType.SegmentFrequentTick)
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
