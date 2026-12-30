package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.EaseInOut
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearWavyProgressIndicator
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.HeadsetColor
import io.github.janhurn9400.flyeq.race.RestartGuide
import io.github.janhurn9400.flyeq.race.RestartGuide.Result
import io.github.janhurn9400.flyeq.race.RestartGuide.Step
import io.github.janhurn9400.flyeq.ui.model.CasePicture
import io.github.janhurn9400.flyeq.ui.model.CaseScene
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * After a write to the music limiter: shows how to put the headphones into their case, counts down, asks to take them out
 * and says whether the value is in use then ([RestartGuide]). Everything follows the connection.
 * Mirror of RestartGuideView.swift.
 */
@Composable
fun RestartGuideSheet(model: AppModel, fixed: Boolean, onDismiss: () -> Unit) {
    fun now() = android.os.SystemClock.elapsedRealtime()
    var guide by remember { mutableStateOf(RestartGuide(fixed, model.buds.value.isReady, now())) }
    val view = LocalView.current
    LaunchedEffect(Unit) {
        while (true) {
            val fix = model.bassFix.state.value
            var next = guide.update(model.buds.value.isReady, now())
            if (!fix.isReading) { if (fix.cups != null) next = next.read(fix.cups) else if (fix.readFailed) next = next.read(null) }
            guide = next
            delay(200)
        }
    }
    // The way through takes longer than the screen stays on.
    DisposableEffect(Unit) { view.keepScreenOn = true; onDispose { view.keepScreenOn = false } }
    TaskSheet(onDismiss) { _, close -> Guide(guide, rememberBudsColor(model) ?: HeadsetColor.SILVER, model.bassFix::read, close) }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun Guide(guide: RestartGuide, color: HeadsetColor, again: () -> Unit, close: () -> Unit) {
    val step = guide.step
    val haptics = LocalHapticFeedback.current
    // Asked to put them in for a while, and they are still connected.
    var lingers by remember { mutableStateOf(false) }
    LaunchedEffect(step) {
        lingers = false
        when (step) {
            is Step.Waiting -> haptics.performHapticFeedback(HapticFeedbackType.LongPress)
            Step.TakeOut -> haptics.performHapticFeedback(HapticFeedbackType.Confirm)
            is Step.Done -> haptics.performHapticFeedback(if (step.result == Result.ACTIVE) HapticFeedbackType.Confirm else HapticFeedbackType.Reject)
            Step.PutIn -> { delay(15_000); lingers = true }
            else -> {}
        }
    }
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).navigationBarsPadding().padding(horizontal = 24.dp).padding(bottom = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        CaseShow(step, color)
        val (title, text) = words(guide, lingers)
        Column(Modifier.fillMaxWidth().heightIn(min = 112.dp).semantics(mergeDescendants = true) {}, horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp)) {
            SwapText(stringResource(title), title, style = MaterialTheme.typography.headlineSmall.copy(fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center),
                color = MaterialTheme.colorScheme.onSurface)
            SwapText(stringResource(text), text, style = MaterialTheme.typography.bodyMedium.copy(textAlign = TextAlign.Center))
        }
        val motion = MaterialTheme.motionScheme
        AnimatedContent(step, Modifier.fillMaxWidth().height(88.dp), contentAlignment = Alignment.Center, label = "time", transitionSpec = { fadeThrough(motion) }) { s ->
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                when (s) {
                    is Step.Waiting -> Countdown(s.until)
                    Step.Checking -> LoadingIndicator(Modifier.size(56.dp))
                    is Step.Done -> Icon(if (s.result == Result.ACTIVE) Icons.Rounded.CheckCircle else Icons.Rounded.Warning, null, Modifier.size(56.dp),
                        tint = if (s.result == Result.ACTIVE) AppColor.good else AppColor.warn)
                    else -> {}
                }
            }
        }
        if (step is Step.Done) {
            if (step.result == Result.UNREAD) ActionGroup(
                { m -> FilledTonalButton(onClick = again, modifier = m) { ButtonLabel(stringResource(R.string.bf_try_again)) } },
                { m -> Button(onClick = close, modifier = m) { ButtonLabel(stringResource(R.string.done)) } })
            else ActionGroup({ m -> Button(onClick = close, modifier = m) { ButtonLabel(stringResource(R.string.done)) } })
        } else ActionGroup({ m -> FilledTonalButton(onClick = close, modifier = m) { ButtonLabel(stringResource(R.string.rg_later)) } })
    }
}

/** Shows what to do, over and over, until it is done. */
@Composable
private fun CaseShow(step: Step, color: HeadsetColor) {
    val way = remember { Animatable(0f) }
    // See CaseScene.alone.
    val alone = remember { Animatable(0f) }
    // While they wait in the case the picture sways from side to side.
    val sway = remember { Animatable(0f) }
    val still = reduceMotion()
    LaunchedEffect(step, still) {
        // One clock for all of it: a soft start and a long run-out.
        suspend fun move(to: Float, millis: Int, goal: Float = 0f) = coroutineScope {
            launch { if (still) alone.snapTo(goal) else alone.animateTo(goal, tween(millis, easing = Swing)) }
            if (still) way.snapTo(to) else way.animateTo(to, tween(millis, easing = Swing))
        }
        suspend fun loop(from: Float, to: Float) {
            if (still) return move(to, 0, 1 - to)
            while (true) { move(to, 4500); delay(1000); move(from, 4500); delay(500) }
        }
        if (sway.value != 0f) launch { if (still) sway.snapTo(0f) else sway.animateTo(0f, tween(800)) }
        when (step) {
            Step.PutIn -> loop(0f, 1f)
            is Step.Waiting -> {
                move(1f, 4000)
                if (!still) sway.animateTo(36f, infiniteRepeatable(tween(3000, easing = EaseInOut), RepeatMode.Reverse))
            }
            Step.TakeOut -> loop(1f, 0f)
            else -> move(0f, 4000, 1f)
        }
    }
    // What comes from above and below appears out of nothing instead of being cut off at the edge.
    fun scene() = CaseScene(color, way.value, sway.value, alone.value)
    val soft = List(7) { val t = it / 6f; t to Color.Black.copy(alpha = t * t * (3 - 2 * t)) }
    // Smaller on a low screen, so that the button below stays in sight.
    val room = with(LocalDensity.current) { LocalWindowInfo.current.containerSize.height.toDp() } - 470.dp
    CasePicture(Modifier.size(room.coerceIn(180.dp, 300.dp)).graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent {
        drawContent()
        val height = scene().fade
        val stops = soft.map { (t, c) -> t * height to c } + soft.reversed().map { (t, c) -> 1 - t * height to c }
        drawRect(Brush.verticalGradient(*stops.toTypedArray()), blendMode = BlendMode.DstIn)
    }) { scene() }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun Countdown(until: Long) {
    var left by remember(until) { mutableLongStateOf(until - android.os.SystemClock.elapsedRealtime()) }
    LaunchedEffect(until) { while (left > 0) { delay(100); left = (until - android.os.SystemClock.elapsedRealtime()).coerceAtLeast(0) } }
    val seconds = (left + 999) / 1000
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SwapText("$seconds", seconds, style = MaterialTheme.typography.displaySmall.copy(fontWeight = FontWeight.SemiBold), color = MaterialTheme.colorScheme.onSurface)
        LinearWavyProgressIndicator(progress = { left.toFloat() / RestartGuide.WAIT }, modifier = Modifier.width(220.dp))
    }
}

private fun words(guide: RestartGuide, lingers: Boolean): Pair<Int, Int> = when (val s = guide.step) {
    Step.PutIn -> R.string.rg_in to (if (guide.tooEarly) R.string.rg_early else if (lingers) R.string.rg_lingers else R.string.rg_in_d)
    is Step.Waiting -> R.string.rg_wait to R.string.rg_wait_d
    Step.TakeOut -> R.string.rg_out to R.string.rg_out_d
    Step.Checking -> R.string.rg_check to R.string.rg_check_d
    is Step.Done -> when (s.result) {
        Result.ACTIVE -> if (guide.fixed) R.string.rg_active to R.string.rg_active_d else R.string.rg_factory to R.string.rg_factory_d
        Result.MISSING -> R.string.rg_missing to R.string.rg_missing_d
        Result.ONE_CUP -> R.string.rg_one to R.string.rg_one_d
        Result.UNREAD -> R.string.bf_st_failed to R.string.bf_st_failed_d
    }
}

private val Swing = CubicBezierEasing(0.35f, 0f, 0.6f, 1f)
