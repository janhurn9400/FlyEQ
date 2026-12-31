package io.github.janhurn9400.flyeq.ui

import io.github.janhurn9400.flyeq.popup.popupWidth
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Brush
import androidx.compose.foundation.layout.Row
import androidx.compose.animation.core.animateFloatAsState
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Layers
import androidx.compose.material.icons.rounded.Link
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearWavyProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.adaptive.ExperimentalMaterial3AdaptiveApi
import androidx.compose.material3.adaptive.currentWindowDpSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.BuildConfig
import io.github.janhurn9400.flyeq.DemoMode
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.popup.BatteryPopups
import io.github.janhurn9400.flyeq.popup.POPUP_FRAME
import io.github.janhurn9400.flyeq.popup.POPUP_ROW
import io.github.janhurn9400.flyeq.popup.PopupCard
import io.github.janhurn9400.flyeq.popup.PopupTheme
import io.github.janhurn9400.flyeq.popup.PopupWindow
import io.github.janhurn9400.flyeq.popup.SignalScan
import io.github.janhurn9400.flyeq.popup.popupScale
import io.github.janhurn9400.flyeq.race.BatteryPopup
import io.github.janhurn9400.flyeq.race.BudsState
import io.github.janhurn9400.flyeq.race.CloneModels
import io.github.janhurn9400.flyeq.race.EarbudShape
import io.github.janhurn9400.flyeq.race.HeadsetColor
import io.github.janhurn9400.flyeq.race.ProximitySignal
import io.github.janhurn9400.flyeq.race.SignalCheck
import io.github.janhurn9400.flyeq.race.SignalCheck.Finding
import io.github.janhurn9400.flyeq.race.SignalCheck.Result
import io.github.janhurn9400.flyeq.ui.model.BudsCaseScene
import io.github.janhurn9400.flyeq.ui.model.CaseScene
import io.github.janhurn9400.flyeq.ui.model.ScenePicture
import io.github.janhurn9400.flyeq.ui.model.fadesAtEdges
import io.github.janhurn9400.flyeq.ui.share.shareFile
import kotlinx.coroutines.delay

/** Offer the pop-up, ask for the window over other apps, then listen once: put them in, open the case, what came of it. */
private enum class PopupStep { OFFER, OVERLAY, PUT_IN, OPEN, DONE }

/** How long one opening of the case is listened to. */
private const val LISTEN_MS = 20_000L

/**
 * The battery pop-up, shown once after earbuds were added: "Use FlyEQ without opening it?". Turning it on asks Android for what it
 * needs and then learns, by listening only, what these earbuds' signals are good for ([SignalCheck]).
 * [onCustomize] leads to the card's editor.
 */
@Composable
fun PopupOffer(model: AppModel, onCustomize: () -> Unit, close: () -> Unit) = PopupSteps(model, PopupStep.OFFER, onCustomize, close)

/** Only the listening part, from the pop-up's settings. */
@Composable
fun PopupCheck(model: AppModel, close: () -> Unit) = PopupSteps(model, PopupStep.PUT_IN, {}, close)

@Composable
private fun PopupSteps(model: AppModel, first: PopupStep, onCustomize: () -> Unit, close: () -> Unit) {
    val context = LocalContext.current
    val haptics = LocalHapticFeedback.current
    var step by rememberSaveable { mutableStateOf(first) }
    var refused by remember { mutableStateOf(false) }
    var overlay by remember { mutableStateOf(PopupWindow.allowed(context)) }
    val scan = remember { SignalScan(context.applicationContext as android.app.Application) }
    DisposableEffect(scan) { onDispose { scan.stop() } }
    val buds by model.connectedBuds.collectAsStateWithLifecycle()
    val profile = remember { model.currentProfile() }
    val headphones = remember { model.isHeadphones() }
    // As the earbuds said it themselves, before the case changes anything about it.
    val known = remember { mutableStateOf<ProximitySignal.Batteries?>(null) }
    var finding by remember { mutableStateOf<Finding?>(null) }

    // Simulated earbuds change nothing about the pop-up of the real ones.
    val demo = BuildConfig.DEBUG && DemoMode.enabled
    fun offered() { if (!demo) BatteryPopups.setOffered(context) }
    fun turnOn() {
        if (!demo) BatteryPopups.setEnabled(context, true)
        offered()
        haptics.performHapticFeedback(HapticFeedbackType.ToggleOn)
        step = if (overlay || !BatteryPopups.look(context).value.card) PopupStep.PUT_IN else PopupStep.OVERLAY
    }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        refused = !BatteryPopups.allowed(context)
        if (!refused) turnOn()
    }
    LifecycleResumeEffect(Unit) {
        overlay = PopupWindow.allowed(context)
        if (BatteryPopups.allowed(context)) refused = false
        if (overlay && step == PopupStep.OVERLAY) step = PopupStep.PUT_IN
        onPauseOrDispose {}
    }
    // Listens from "put them in" on, so the log shows that part as well; only what comes after "open" counts.
    LaunchedEffect(step) {
        when (step) {
            PopupStep.PUT_IN -> { finding = null; if (!scan.running) scan.start(); known.value = known.value ?: buds.known(headphones) }
            PopupStep.OPEN -> {
                // The process was started anew in between.
                if (!scan.running) scan.start()
                scan.mark(if (headphones) "Take them out" else "Open the lid")
                if (demo) scan.simulate(demoSignals(headphones))
                val own = if (demo) setOf(DEMO_ADDRESS) else BatteryPopup.addresses(listOfNotNull(profile))
                fun evaluate() = SignalCheck.evaluate(scan.sinceMark.toList(), own, headphones, known.value)
                val end = android.os.SystemClock.elapsedRealtime() + LISTEN_MS
                while (android.os.SystemClock.elapsedRealtime() < end && scan.running && evaluate().result != Result.OPENS) delay(200)
                delay(1_500) // a few more, to compare
                val found = evaluate()
                val failed = scan.error != null
                scan.stop()
                finding = found
                if (!failed && !demo) profile?.let { BatteryPopups.setChecked(context, it.id, found) }
                haptics.performHapticFeedback(if (found.result == Result.NOTHING) HapticFeedbackType.Reject else HapticFeedbackType.Confirm)
                step = PopupStep.DONE
            }
            else -> {}
        }
    }
    if (step == PopupStep.OPEN) {
        // Android pauses the search with the screen off.
        val view = LocalView.current
        DisposableEffect(view) { view.keepScreenOn = true; onDispose { view.keepScreenOn = false } }
    }

    val motion = MaterialTheme.motionScheme
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).navigationBarsPadding().padding(horizontal = 24.dp).padding(bottom = 16.dp),
        Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        // The two listening steps and the result share one picture, which goes on moving.
        AnimatedContent(step.takeIf { it <= PopupStep.OVERLAY }, Modifier.fillMaxWidth(), transitionSpec = { fadeThrough(motion) }, label = "picture", contentAlignment = Alignment.Center) { s ->
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                when (s) {
                    PopupStep.OFFER -> CardPreview(model, buds)
                    PopupStep.OVERLAY -> Icon(Icons.Rounded.Layers, null, Modifier.padding(vertical = 32.dp).size(72.dp), tint = MaterialTheme.colorScheme.primary)
                    else -> CasePicture(model, step == PopupStep.PUT_IN, headphones)
                }
            }
        }
        val failed = scan.error != null
        val (title, detail) = words(step, finding, headphones, failed)
        SwapText(stringResource(title), title, style = MaterialTheme.typography.headlineSmall.copy(fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center),
            color = MaterialTheme.colorScheme.onSurface)
        val battery = finding?.battery?.takeIf { step == PopupStep.DONE }?.let { batteryText(it) }
        val text = stringResource(if (refused) R.string.popup_refused else detail) + (battery?.let { "\n\n" + stringResource(R.string.pc_heard, it) } ?: "")
        SwapText(text, text, Modifier.widthIn(max = 520.dp), style = MaterialTheme.typography.bodyMedium.copy(textAlign = TextAlign.Center))
        AnimatedVisibility(step == PopupStep.OFFER && !refused) {
            Text(stringResource(R.string.po_small), Modifier.widthIn(max = 460.dp), style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
        }
        AnimatedContent(step, Modifier.fillMaxWidth(), transitionSpec = { fadeThrough(motion) }, label = "actions", contentAlignment = Alignment.Center) { s ->
            Column(Modifier.fillMaxWidth().padding(top = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                Actions(s, finding, failed, refused, onCustomize = { offered(); BatteryPopups.editFirst = true; onCustomize() },
                    onNo = { offered(); close() },
                    onYes = { if (BatteryPopups.allowed(context)) turnOn() else ask.launch(BatteryPopups.permissions) },
                    onStep = { step = it }, close)
            }
        }
        if (step >= PopupStep.PUT_IN) SignalLog(scan)
    }
}

@Composable
private fun ColumnScope.Actions(step: PopupStep, finding: Finding?, failed: Boolean, refused: Boolean, onCustomize: () -> Unit, onNo: () -> Unit, onYes: () -> Unit,
                                onStep: (PopupStep) -> Unit, close: () -> Unit) {
    val context = LocalContext.current
    when (step) {
        PopupStep.OFFER -> {
            Button(onClick = onYes, modifier = Modifier.fillMaxWidth()) { ButtonLabel(stringResource(R.string.po_on)) }
            ActionGroup({ m -> FilledTonalButton(onClick = onNo, modifier = m) { ButtonLabel(stringResource(R.string.not_now)) } },
                { m -> FilledTonalButton(onClick = onCustomize, modifier = m) { ButtonLabel(stringResource(R.string.po_customize)) } })
            AnimatedVisibility(refused) {
                TextButton(onClick = {
                    context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)))
                }) { ButtonLabel(stringResource(R.string.open_settings)) }
            }
        }
        PopupStep.OVERLAY -> ActionGroup(
            { m -> FilledTonalButton(onClick = { onStep(PopupStep.PUT_IN) }, modifier = m) { ButtonLabel(stringResource(R.string.not_now)) } },
            { m -> Button(onClick = {
                context.startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.fromParts("package", context.packageName, null)))
            }, modifier = m) { ButtonLabel(stringResource(R.string.allow)) } })
        PopupStep.PUT_IN -> ActionGroup(
            { m -> FilledTonalButton(onClick = close, modifier = m) { ButtonLabel(stringResource(R.string.pc_skip)) } },
            { m -> Button(onClick = { onStep(PopupStep.OPEN) }, modifier = m) { ButtonLabel(stringResource(R.string.pc_ready)) } })
        PopupStep.OPEN -> {
            TimeLeft()
            ActionGroup({ m -> FilledTonalButton(onClick = close, modifier = m) { ButtonLabel(stringResource(R.string.pc_skip)) } })
        }
        PopupStep.DONE -> {
            val good = !failed && finding?.result != Result.NOTHING
            Icon(if (!good) Icons.Rounded.Warning else if (finding?.result == Result.OPENS) Icons.Rounded.CheckCircle else Icons.Rounded.Link, null,
                Modifier.size(48.dp).padding(bottom = 4.dp), tint = if (good) AppColor.good else AppColor.warn)
            ActionGroup({ m -> FilledTonalButton(onClick = { onStep(PopupStep.PUT_IN) }, modifier = m) { ButtonLabel(stringResource(R.string.bf_try_again)) } },
                { m -> Button(onClick = close, modifier = m) { ButtonLabel(stringResource(R.string.done)) } })
        }
    }
}

private fun words(step: PopupStep, finding: Finding?, headphones: Boolean, failed: Boolean): Pair<Int, Int> = when (step) {
    PopupStep.OFFER -> R.string.po_title to if (headphones) R.string.po_detail_max else R.string.po_detail
    PopupStep.OVERLAY -> R.string.popup_overlay to R.string.po_overlay_detail
    PopupStep.PUT_IN -> R.string.pc_in to if (headphones) R.string.pc_in_detail_max else R.string.pc_in_detail
    PopupStep.OPEN -> if (headphones) R.string.pc_open_max to R.string.pc_open_detail_max else R.string.pc_open to R.string.pc_open_detail
    PopupStep.DONE -> when {
        failed -> R.string.pc_failed to R.string.pc_failed_detail
        finding?.result == Result.OPENS -> R.string.pc_opens to if (headphones) R.string.pc_opens_detail_max else R.string.pc_opens_detail
        finding?.result == Result.CONNECTS -> R.string.pc_connects to R.string.pc_connects_detail
        else -> R.string.pc_nothing to R.string.pc_nothing_detail
    }
}

@Composable
private fun batteryText(b: ProximitySignal.Batteries): String = listOfNotNull(
    b.headphones?.percent?.let { stringResource(R.string.popup_level, it) },
    b.left?.percent?.let { stringResource(R.string.pc_left, it) },
    b.right?.percent?.let { stringResource(R.string.pc_right, it) },
    b.case?.percent?.let { stringResource(R.string.pc_case, it) },
).joinToString(", ")

private fun BudsState.known(headphones: Boolean): ProximitySignal.Batteries? {
    val b = battery?.takeIf { isReady && batteryCurrent } ?: return null
    fun level(l: io.github.janhurn9400.flyeq.race.Level) = l.percent.takeIf { it in 1..100 }?.let { ProximitySignal.Level(it, l.charging) }
    return if (headphones) ProximitySignal.Batteries(headphones = level(b.right))
    else ProximitySignal.Batteries(left = level(b.left), right = level(b.right), case = level(b.case))
}

/** A small phone on its home screen, and the real card as it is set now coming up on it: this happens outside the app. */
@OptIn(ExperimentalMaterial3AdaptiveApi::class)
@Composable
private fun CardPreview(model: AppModel, buds: BudsState) {
    val context = LocalContext.current
    val look by BatteryPopups.look(context).collectAsStateWithLifecycle()
    val current by model.currentProfileID.collectAsStateWithLifecycle()
    val sample = sampleContent(model)
    val real = buds.known(sample.headphones)?.takeIf { it.headphones != null || it.left != null || it.right != null }
    // What is not known yet stays as an example, and the line below says so.
    val content = if (real == null) sample else sample.copy(battery = real)
    val layout = remember(current) { BatteryPopups.usable(context, current, BatteryPopups.layout(context, current)) }
    var shown by remember { mutableStateOf(false) }
    // The home screen is seen first.
    LaunchedEffect(Unit) { delay(900); shown = true }
    // The question and its answers stay in sight below it.
    val tallest = (currentWindowDpSize().height - 560.dp).coerceIn(124.dp, 340.dp)
    val scrim by animateFloatAsState(if (shown) 0.32f else 0f, MaterialTheme.motionScheme.slowEffectsSpec(), label = "scrim")
    Column(Modifier.widthIn(max = 460.dp), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
        BoxWithConstraints(Modifier.fillMaxWidth().clip(RoundedCornerShape(36.dp)).background(MaterialTheme.colorScheme.primaryContainer).padding(bottom = 14.dp),
            contentAlignment = Alignment.BottomCenter) {
            val fits = minOf(0.8f, popupScale(layout, maxWidth - 56.dp, tallest))
            val density = LocalDensity.current
            val card = popupWidth(layout) * fits
            // Its upper end is cut off by the picture.
            Box(Modifier.width(minOf(card + 20.dp, maxWidth - 32.dp)).height((POPUP_FRAME + POPUP_ROW * layout.rows) * fits + 44.dp)
                .background(Color(0xFF17171B), RoundedCornerShape(bottomStart = 30.dp, bottomEnd = 30.dp)).padding(start = 5.dp, end = 5.dp, bottom = 5.dp)
                .clip(RoundedCornerShape(bottomStart = 25.dp, bottomEnd = 25.dp))
                .background(Brush.linearGradient(listOf(MaterialTheme.colorScheme.tertiaryContainer, MaterialTheme.colorScheme.primary))),
                contentAlignment = Alignment.BottomCenter) {
                HomeIcons(Modifier.align(Alignment.TopCenter))
                Box(Modifier.matchParentSize().graphicsLayer { alpha = scrim }.background(Color.Black))
                PopupTheme(look) {
                    CompositionLocalProvider(LocalDensity provides Density(density.density * fits, density.fontScale)) {
                        PopupCard(content, layout, shown, onClose = {}, Modifier.padding(12.dp), pulls = false)
                    }
                }
            }
        }
        if (real == null) Text(stringResource(R.string.po_example), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** Apps on the small phone: plain shapes, nobody's icons. */
@Composable
private fun HomeIcons(modifier: Modifier) {
    val c = MaterialTheme.colorScheme
    val colors = listOf(c.surface, c.primaryContainer, c.secondaryContainer, c.tertiary)
    Column(modifier.fillMaxWidth().padding(top = 16.dp), Arrangement.spacedBy(14.dp)) {
        repeat(6) { row ->
            Row(Modifier.fillMaxWidth(), Arrangement.SpaceEvenly) {
                repeat(4) { Box(Modifier.size(28.dp).background(colors[(it + row * 3) % 4].copy(alpha = 0.85f), RoundedCornerShape(9.dp))) }
            }
        }
    }
}

/** Earbuds go into the case, then only its lid opens; headphones come out of theirs. The same models as at the first connection. */
@OptIn(ExperimentalMaterial3AdaptiveApi::class)
@Composable
private fun CasePicture(model: AppModel, putIn: Boolean, headphones: Boolean) {
    val color = rememberBudsColor(model) ?: HeadsetColor.SILVER
    val shape = remember { EarbudShape.of(CloneModels.model(model.myModel())) }
    // 1 out of the case.
    val inside = if (headphones) 0f else BudsCaseScene.CLOSED
    val way = remember { Animatable(1f) }
    // Opened once, they are in the case: checking again only closes the lid.
    var stays by remember { mutableStateOf(!putIn) }
    val still = reduceMotion()
    LaunchedEffect(putIn, still) {
        if (!putIn && !headphones && !stays) { way.snapTo(inside); stays = true }
        val to = if (putIn) inside else if (headphones) 1f else BudsCaseScene.LID_OPEN
        if (still) way.snapTo(to)
        else { if (putIn) delay(300); way.animateTo(to, tween(if (stays) 3200 else 5000, easing = if (stays) LinearEasing else CubicBezierEasing(0.3f, 0.25f, 0.65f, 1f))) }
    }
    val room = (currentWindowDpSize().height - 440.dp).coerceIn(160.dp, 280.dp)
    if (headphones) {
        fun scene() = CaseScene(color, 1 - way.value, 1f, 1f, 1f, 0.2f)
        ScenePicture(Modifier.size(room).fadesAtEdges { scene().fade }) { scene() }
    } else {
        fun scene() = BudsCaseScene(shape, way.value, stays = stays, arrived = true)
        ScenePicture(Modifier.size(room).fadesAtEdges { 0.12f }) { scene() }
    }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun TimeLeft() {
    var left by remember { mutableFloatStateOf(1f) }
    LaunchedEffect(Unit) {
        val start = android.os.SystemClock.elapsedRealtime()
        while (left > 0) { delay(100); left = (1 - (android.os.SystemClock.elapsedRealtime() - start) / LISTEN_MS.toFloat()).coerceAtLeast(0f) }
    }
    LinearWavyProgressIndicator(progress = { left }, modifier = Modifier.width(220.dp).padding(vertical = 12.dp))
}

/** For people who want to see what arrives: closed until asked for. Only these signals, addresses masked. */
@Composable
private fun SignalLog(scan: SignalScan) {
    val context = LocalContext.current
    val motion = MaterialTheme.motionScheme
    var open by rememberSaveable { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
        TextButton(onClick = { open = !open }) {
            AnimatedContent(open, label = "log") { ButtonLabel(stringResource(if (it) R.string.pc_log_hide else R.string.pc_log)) }
        }
        AnimatedVisibility(open, enter = expandVertically(motion.defaultSpatialSpec()) + fadeIn(motion.defaultEffectsSpec()),
            exit = shrinkVertically(motion.defaultSpatialSpec()) + fadeOut(motion.fastEffectsSpec())) {
            Column(Modifier.fillMaxWidth().clip(cardShape).background(MaterialTheme.colorScheme.surfaceContainerHighest).padding(16.dp), Arrangement.spacedBy(8.dp)) {
                Text(stringResource(R.string.pc_log_detail), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Column(Modifier.fillMaxWidth().heightIn(min = 96.dp, max = 240.dp).verticalScroll(rememberScrollState()).semantics {}, Arrangement.spacedBy(6.dp)) {
                    val mono = MaterialTheme.typography.bodySmall.copy(fontFamily = FontFamily.Monospace)
                    // Newest first, so nothing has to be scrolled while it comes in.
                    for (e in scan.entries.asReversed()) {
                        val s = e.signal
                        if (s == null) Text("${SignalScan.clock(e.first)}  ${e.mark}", style = mono, color = MaterialTheme.colorScheme.primary)
                        else Text("${SignalScan.clock(e.first)}  ${e.count}x  ${e.strongest} dBm\n${SignalScan.describe(e).joinToString("\n")}\n${s.maskedHex()}", style = mono,
                            color = MaterialTheme.colorScheme.onSurface)
                    }
                }
                TextButton(onClick = { shareFile(context, scan.report().toByteArray(), "FlyEQ-Signals.txt", "text/plain") }, modifier = Modifier.align(Alignment.End)) {
                    ButtonLabel(stringResource(R.string.share))
                }
            }
        }
    }
}

// Debug builds without Bluetooth (`DemoMode.signals`).
private const val DEMO_ADDRESS = "02:00:00:00:00:01"

private fun demoSignals(headphones: Boolean): List<ByteArray> {
    fun bytes(hex: String) = ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
    val short = bytes(if (headphones) "070F000A2002000000000102171764050F" else "070F001420020000000001353535643900")
    val status = bytes(if (headphones) "0719011F2002098081134002171700E90000000000000047C78707" else "071901142075AAB7310004005F643E000000000000000000000000")
    return when (DemoMode.signals) { "connects" -> listOf(status); "nothing" -> emptyList(); else -> listOf(short, status) }
}
