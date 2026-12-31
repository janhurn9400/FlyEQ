package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Laptop
import androidx.compose.material.icons.rounded.Pending
import androidx.compose.material.icons.rounded.PowerSettingsNew
import androidx.compose.material.icons.rounded.RemoveCircle
import androidx.compose.material.icons.rounded.Smartphone
import androidx.compose.material.icons.rounded.Timer
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.HeadsetColor
import io.github.janhurn9400.flyeq.ui.HelpGuide.Device
import io.github.janhurn9400.flyeq.ui.model.CaseScene
import io.github.janhurn9400.flyeq.ui.model.GuideScene
import io.github.janhurn9400.flyeq.ui.model.ScenePicture
import io.github.janhurn9400.flyeq.ui.model.fadesAtEdges
import kotlin.math.max
import kotlin.math.min

/**
 * One guide, step by step, with the headphones in 3D. FlyEQ counts along where something has to be held or left alone; it
 * sends nothing to the headphones. Mirror of HelpGuideView.swift.
 */
@Composable
internal fun HelpGuideSheet(guide: HelpGuide, color: HeadsetColor, onDismiss: () -> Unit) {
    val view = LocalView.current
    DisposableEffect(Unit) { view.keepScreenOn = true; onDispose { view.keepScreenOn = false } }
    TaskSheet(onDismiss) { _, close -> Steps(guide, color, close) }
}

@Composable
private fun Steps(guide: HelpGuide, color: HeadsetColor, close: () -> Unit) {
    var step by rememberSaveable { mutableIntStateOf(0) }
    val now = guide.steps[step]
    // `part` of the time is over; `counted` once all of it is.
    var counting by remember(step) { mutableStateOf(false) }
    var counted by remember(step) { mutableStateOf(false) }
    var part by remember(step) { mutableFloatStateOf(0f) }
    val haptics = LocalHapticFeedback.current
    LaunchedEffect(step, counting) {
        val seconds = now.seconds ?: return@LaunchedEffect
        if (!counting) return@LaunchedEffect
        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
        val start = withFrameNanos { it }
        while (part < 1f) part = min(1f, (withFrameNanos { it } - start) / 1e9f / seconds)
        haptics.performHapticFeedback(HapticFeedbackType.Confirm)
        counted = true
        counting = false
    }
    val counts = guide.steps.any { it.seconds != null }
    // Smaller on a low screen, so that the buttons stay in sight.
    val room = with(LocalDensity.current) { LocalWindowInfo.current.containerSize.height.toDp() } - if (counts) 480.dp else 408.dp
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).navigationBarsPadding().padding(horizontal = 24.dp).padding(bottom = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        GuidePicture(now.picture, color, Modifier.size(room.coerceIn(170.dp, 330.dp)), if (counting) ({ part }) else null)
        Column(Modifier.fillMaxWidth().heightIn(min = 148.dp).semantics(mergeDescendants = true) {}, horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp)) {
            val centered = MaterialTheme.typography
            if (guide.steps.size > 1) SwapText(stringResource(R.string.hp_step, step + 1, guide.steps.size), step, style = centered.labelLarge)
            SwapText(stringResource(now.title), now.title, style = centered.headlineSmall.copy(fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center),
                color = MaterialTheme.colorScheme.onSurface)
            SwapText(stringResource(now.text), now.text, style = centered.bodyMedium.copy(textAlign = TextAlign.Center))
        }
        val motion = MaterialTheme.motionScheme
        if (counts) Box(Modifier.fillMaxWidth().height(64.dp), contentAlignment = Alignment.Center) {
            val seconds = now.seconds
            // 0 nothing to count, 1 counting, 2 let go, 3 not yet, 4 time is up: all of it in here, the old one still shows while it fades.
            val holds = now.picture is HelpGuide.Picture.Hold
            AnimatedContent(if (seconds == null) 0 else if (counting) 1 else if (counted) (if (holds) 2 else 4) else 3, label = "counter", contentAlignment = Alignment.Center,
                transitionSpec = { fadeThrough(motion) }) { state ->
                when (state) {
                    1 -> {
                        val left = max(1, kotlin.math.ceil((seconds ?: 0) * (1 - part)).toInt())
                        val spoken = stringResource(R.string.hp_left, left)
                        RollingText("$left", left.toDouble(), Modifier.clearAndSetSemantics { contentDescription = spoken },
                            style = MaterialTheme.typography.displaySmall.copy(fontWeight = FontWeight.SemiBold))
                    }
                    2, 4 -> Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Icon(Icons.Rounded.CheckCircle, null, tint = AppColor.good)
                        Text(stringResource(if (state == 2) R.string.hp_let_go else R.string.hp_time_up),
                            style = MaterialTheme.typography.titleMedium, color = AppColor.good)
                    }
                    3 -> FilledTonalButton(onClick = { part = 0f; counting = true }) {
                        Icon(Icons.Rounded.Timer, null, Modifier.size(20.dp))
                        ButtonLabel(stringResource(R.string.hp_count, seconds ?: 0), Modifier.padding(start = 8.dp))
                    }
                    else -> Spacer(Modifier.size(1.dp))
                }
            }
        }
        HelpOriginLabel(guide.origin, Modifier.padding(bottom = 6.dp))
        val last = step == guide.steps.lastIndex
        val next: @Composable (Modifier) -> Unit = { m ->
            Button(onClick = { if (last) close() else step++ }, modifier = m) { ButtonLabel(stringResource(if (last) R.string.done else R.string.hp_next)) }
        }
        AnimatedContent(step > 0, label = "buttons", transitionSpec = { fadeThrough(motion) }) { back ->
            if (back) ActionGroup({ m -> FilledTonalButton(onClick = { step = max(0, step - 1) }, modifier = m) { ButtonLabel(stringResource(R.string.back)) } }, next)
            else ActionGroup(next)
        }
    }
}

@Composable
internal fun HelpOriginLabel(origin: HelpOrigin, modifier: Modifier = Modifier) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Icon(origin.icon, null, Modifier.size(16.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(stringResource(origin.title), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/**
 * The picture above a step. One pair of headphones for the whole guide: from step to step it moves on from wherever it is.
 * [counting]: how much of the time to hold is over, while FlyEQ counts.
 */
@Composable
internal fun GuidePicture(picture: HelpGuide.Picture, color: HeadsetColor, modifier: Modifier, counting: (() -> Float)?) {
    val still = reduceMotion()
    var pose by remember { mutableStateOf(GuidePose()) }
    // Seconds since the last step began; runs on while the waves around a held button do.
    var clock by remember { mutableFloatStateOf(0f) }
    // What was lit and shown last, while it fades away.
    var held by remember { mutableStateOf(emptyList<GuideScene.Control>()) }
    var devices by remember { mutableStateOf(HelpGuide.Picture.Devices(Device.OFF, Device.WAITING)) }
    LaunchedEffect(picture, still) {
        val path = GuidePath(pose, picture)
        if (picture is HelpGuide.Picture.Hold) held = picture.controls
        if (picture is HelpGuide.Picture.Devices) devices = picture
        if (still) { pose = path.end; return@LaunchedEffect }
        val start = withFrameNanos { it }
        do {
            clock = (withFrameNanos { it } - start) / 1e9f
            pose = path.at(clock)
        } while (clock < path.seconds || path.end.glow > 0)
    }
    fun guide() = pose.run { GuideScene(color, near, slid, worn, pressed) }
    fun cased() = CaseScene(color, pose.way, alone = 1f, closer = CaseScene.FRAME / GuideScene.WHOLE_FRAME - 1)
    val accent = MaterialTheme.colorScheme.primary
    val light = lightColor()
    val dark = isAppDark()
    Box(modifier.clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
        Box(Modifier.fillMaxSize().graphicsLayer { scaleX = 1 - 0.56f * pose.devices; scaleY = scaleX }
            .fadesAtEdges({ min(0.14f, 1.2f * pose.near * (1 - pose.near)) }) { maxOf(0.12f * pose.near, 0.16f * pose.worn, cased().fade * min(1f, pose.way * 5)) }) {
            Canvas(Modifier.fillMaxSize()) { if (pose.worn > 0.5f) head(guide(), accent, dark, 2 * pose.worn - 1) }
            ScenePicture(Modifier.fillMaxSize()) { if (pose.way > 0) cased() else guide() }
            Canvas(Modifier.fillMaxSize()) {
                val shown = ((pose.glow - 0.6f) / 0.4f).coerceIn(0f, 1f)
                if (shown > 0) for (control in held) {
                    val at = guide().spot(control).let { Offset(it.x * size.width, it.y * size.height) }
                    glow(control, at, light, shown)
                    if (counting != null) ring(at, counting(), light, shown) else if (!still) wave(at, clock, light, shown)
                }
            }
        }
        Devices(devices, Modifier.requiredWidth(320.dp).graphicsLayer { alpha = (3 * pose.devices - 2).coerceIn(0f, 1f) })
    }
}

/** The accent colour as light: Material's own is so dark in light mode that it looks like a stain on the metal. */
@Composable
internal fun lightColor(): Color {
    val accent = MaterialTheme.colorScheme.primary
    return remember(accent) {
        val hsv = FloatArray(3).also { android.graphics.Color.colorToHSV(accent.toArgb(), it) }
        Color.hsv(hsv[0], max(hsv[1], 0.75f), 1f)
    }
}

/** A control lit from inside. */
internal fun DrawScope.glow(control: GuideScene.Control, at: Offset, color: Color, alpha: Float = 1f) {
    val button = control == GuideScene.Control.BUTTON
    val wide = size.width * (if (button) 0.1f else 0.072f)
    val high = size.width * (if (button) 0.036f else 0.066f)
    drawCircle(Brush.radialGradient(0f to color.copy(alpha = 0.55f * alpha), 1f to Color.Transparent, center = at, radius = size.width * 0.095f), size.width * 0.095f, at)
    withTransform({
        rotate(if (button) 13f else 0f, at)
        scale(1f, high / wide, at)
    }) { drawCircle(Brush.radialGradient(0f to color.copy(alpha = 0.85f * alpha), 0.7f to color.copy(alpha = 0.75f * alpha), 1f to Color.Transparent, center = at, radius = wide * 0.58f), wide * 0.58f, at) }
}

/** Closes around the control while FlyEQ counts. */
private fun DrawScope.ring(at: Offset, part: Float, color: Color, alpha: Float) {
    val r = size.width * 0.085f
    val stroke = Stroke(size.width * 0.014f, cap = StrokeCap.Round)
    drawCircle(color.copy(alpha = 0.2f * alpha), r, at, style = stroke)
    drawArc(color.copy(alpha = alpha), -90f, 360 * part, false, at - Offset(r, r), Size(2 * r, 2 * r), style = stroke)
}

/** Runs out from the control; the waves of all of them run by one clock. */
private fun DrawScope.wave(at: Offset, clock: Float, color: Color, alpha: Float) {
    val part = clock / 1.6f % 1f
    val out = 1 - (1 - part) * (1 - part)
    drawCircle(color.copy(alpha = 0.8f * (1 - out) * alpha), size.width * 0.085f * (0.5f + 0.65f * out), at, style = Stroke(size.width * 0.008f))
}

/** Whoever wears the headphones: a plain figure like in a symbol, and two arrows where the ear cups are pressed. */
private fun DrawScope.head(scene: GuideScene, accent: Color, dark: Boolean, alpha: Float) {
    fun at(x: Float, y: Float) = scene.place(x, y).let { Offset(it.x * size.width, it.y * size.height) }
    fun Path.curve(a: Offset, b: Offset, to: Offset) = cubicTo(a.x, a.y, b.x, b.y, to.x, to.y)
    // Solid, so that the neck does not show through the chin.
    fun skin(depth: Float) = (if (dark) 0.2f + 0.5f * depth else 1 - 0.5f * depth).let { Color(it, min(1f, it + 0.005f), min(1f, it + 0.018f)) }
    val w = GuideScene.HEAD
    val body = Path().apply {
        at(-54f, 110f).let { moveTo(it.x, it.y) }
        curve(at(-54f, 166f), at(-58f, 184f), at(-92f, 196f))
        curve(at(-150f, 214f), at(-196f, 222f), at(-200f, 280f))
        at(200f, 280f).let { lineTo(it.x, it.y) }
        curve(at(196f, 222f), at(150f, 214f), at(92f, 196f))
        curve(at(58f, 184f), at(54f, 166f), at(54f, 110f))
        close()
    }
    // A little wider than between the cushions, which lie in front of its edge: no gap, however flat they are.
    val head = Path().apply {
        at(0f, -114f).let { moveTo(it.x, it.y) }
        curve(at(72f, -114f), at(w + 7, -62f), at(w + 7, 14f))
        curve(at(w + 7, 52f), at(w + 1, 86f), at(w - 7, 110f))
        curve(at(w - 22, 154f), at(42f, 180f), at(0f, 180f))
        curve(at(-42f, 180f), at(22 - w, 154f), at(7 - w, 110f))
        curve(at(-w - 1, 86f), at(-w - 7, 52f), at(-w - 7, 14f))
        curve(at(-w - 7, -62f), at(-72f, -114f), at(0f, -114f))
        close()
    }
    drawContext.canvas.saveLayer(androidx.compose.ui.geometry.Rect(Offset.Zero, size), androidx.compose.ui.graphics.Paint().apply { this.alpha = alpha.coerceIn(0f, 1f) })
    drawPath(body, Brush.verticalGradient(listOf(skin(0.42f), skin(0.2f)), at(0f, 140f).y, at(0f, 260f).y))
    drawPath(head, Brush.verticalGradient(listOf(skin(0.14f), skin(0.30f)), at(0f, -114f).y, at(0f, 180f).y))
    drawContext.canvas.restore()
    val long = size.width * 0.022f
    for (way in listOf(-1f, 1f)) {
        val p = at(way * (188 - 12 * scene.pressed), 71f)
        // Towards the head.
        val tip = Offset(p.x - way * long, p.y)
        val arrow = Path().apply {
            moveTo(p.x + way * long, p.y); lineTo(tip.x, tip.y)
            moveTo(tip.x + way * long, tip.y - long); lineTo(tip.x, tip.y); lineTo(tip.x + way * long, tip.y + long)
        }
        drawPath(arrow, accent.copy(alpha = (0.35f + 0.65f * scene.pressed) * alpha.coerceIn(0f, 1f)),
            style = Stroke(size.width * 0.012f, cap = StrokeCap.Round, join = StrokeJoin.Round))
    }
}

/** Computer and phone beside the headphones: what is on, what is connected. */
@Composable
private fun Devices(state: HelpGuide.Picture.Devices, modifier: Modifier) {
    Row(modifier, Arrangement.SpaceBetween, Alignment.CenterVertically) {
        DeviceMark(Icons.Rounded.Laptop, state.computer)
        Wire(state.computer)
        Spacer(Modifier.weight(1f))
        Wire(state.phone)
        DeviceMark(Icons.Rounded.Smartphone, state.phone)
    }
}

@Composable
private fun DeviceMark(icon: ImageVector, state: Device) {
    val scheme = MaterialTheme.colorScheme
    val motion = MaterialTheme.motionScheme
    val tint by animateColorAsState(if (state == Device.OFF) scheme.outlineVariant else scheme.onSurface, motion.defaultEffectsSpec(), label = "device")
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(icon, null, Modifier.size(52.dp), tint = tint)
        AnimatedContent(state, label = "mark", transitionSpec = { popThrough(motion) }) {
            Icon(when (it) {
                Device.OFF -> Icons.Rounded.PowerSettingsNew
                Device.REMOVED -> Icons.Rounded.RemoveCircle
                Device.WAITING -> Icons.Rounded.Pending
                Device.CONNECTED -> Icons.Rounded.CheckCircle
            }, null, Modifier.size(24.dp), tint = if (it == Device.CONNECTED) AppColor.good else scheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun Wire(state: Device) {
    val motion = MaterialTheme.motionScheme
    val on = state == Device.CONNECTED
    val wide by animateDpAsState(if (on) 26.dp else 10.dp, motion.defaultSpatialSpec(), label = "wire")
    val color by animateColorAsState(if (on) AppColor.good else MaterialTheme.colorScheme.outlineVariant, motion.defaultEffectsSpec(), label = "wire")
    Box(Modifier.width(32.dp).padding(bottom = 32.dp), contentAlignment = Alignment.Center) { Box(Modifier.size(wide, 3.dp).background(color, CircleShape)) }
}
