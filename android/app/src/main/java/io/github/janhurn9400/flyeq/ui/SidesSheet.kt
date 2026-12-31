package io.github.janhurn9400.flyeq.ui

import android.content.Intent
import android.media.AudioManager
import android.provider.Settings
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.LoadingIndicator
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
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.BudsError
import io.github.janhurn9400.flyeq.race.HeadsetColor
import io.github.janhurn9400.flyeq.race.SideCheck
import io.github.janhurn9400.flyeq.race.SideCheck.Next
import io.github.janhurn9400.flyeq.race.SideCheck.Question
import io.github.janhurn9400.flyeq.race.SideCheck.Verdict
import io.github.janhurn9400.flyeq.race.SidesReport
import io.github.janhurn9400.flyeq.ui.HearingTestRunner.Ear
import io.github.janhurn9400.flyeq.ui.model.GuideScene
import io.github.janhurn9400.flyeq.ui.model.ScenePicture
import kotlin.math.sin
import kotlinx.coroutines.delay

/**
 * "Check left and right": test tones and one question after the other ([SideCheck]), while FlyEQ compares what both ear cups
 * have stored (read only). Runs only when it was opened; nothing on the headphones changes. Mirror of SidesView.swift.
 */
@Composable
internal fun SidesSheet(model: AppModel, color: HeadsetColor, onDismiss: () -> Unit) = TaskSheet(onDismiss) { _, close -> Sides(model, color, close) }

@Composable
private fun Sides(model: AppModel, color: HeadsetColor, close: () -> Unit) {
    val context = LocalContext.current
    val haptics = LocalHapticFeedback.current
    val motion = MaterialTheme.motionScheme
    val audio = remember { context.getSystemService(AudioManager::class.java) }
    val carrier = remember { SilentCarrier() }
    val buds by model.buds.collectAsStateWithLifecycle()
    var started by remember { mutableStateOf(false) }
    var check by remember { mutableStateOf(SideCheck()) }
    // The answers before each question, for "Back".
    var before by remember { mutableStateOf(emptyList<SideCheck>()) }
    var report by remember { mutableStateOf(SidesReport()) }
    var comparing by remember { mutableStateOf(false) }
    var plays by remember { mutableStateOf<Ear?>(null) }
    // How often this question's tones were asked for again.
    var again by remember { mutableIntStateOf(0) }
    var heard by remember { mutableStateOf(false) }
    var output by remember { mutableStateOf(true) }
    val asked = if (started) (check.next as? Next.Ask)?.question else null

    LaunchedEffect(started) {
        while (!started) { output = model.isDemo || playsToBluetooth(audio); delay(500) }
        if (!model.buds.value.isReady || !model.hasBassLimiter()) return@LaunchedEffect
        comparing = true
        try { model.compareSides { report = it } } catch (_: BudsError) {} finally { comparing = false }
    }
    LaunchedEffect(asked, again) {
        val tones = asked?.tones ?: return@LaunchedEffect
        heard = false
        plays = null
        // Turning them around takes a moment: there only the button plays.
        if (asked == Question.TURNED && again == 0) return@LaunchedEffect
        try {
            carrier.start()
            delay(900)
            for (ear in tones) {
                plays = ear
                // Quiet enough next to music, and well within what every ear hears.
                playEarTone(audio, 1000.0, if (model.isDemo) null else -24.0, ear)
                plays = null
                delay(250)
            }
        } finally { plays = null }
        heard = true
    }
    DisposableEffect(Unit) { onDispose { carrier.stop() } }

    fun answer(next: SideCheck) {
        haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
        before = before + check
        heard = false; again = 0; check = next
    }

    val room = with(LocalDensity.current) { LocalWindowInfo.current.containerSize.height.toDp() } - 540.dp
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).navigationBarsPadding().padding(horizontal = 24.dp).padding(bottom = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Picture(color, turned = asked == Question.TURNED, room.coerceIn(130.dp, 250.dp)) {
            // While it is asked where the tone is, the picture must not give it away. Turned around, the left ear cup is on the right.
            val hides = asked == Question.HEAR_LEFT || asked == Question.HEAR_RIGHT
            plays?.let { p -> if (hides) Ear.entries.toSet() else setOf(if (asked == Question.TURNED) Ear.entries.first { it != p } else p) } ?: emptySet()
        }
        val page: Any = if (!started) Unit else check.next
        AnimatedContent(page, Modifier.fillMaxWidth().heightIn(min = 300.dp), contentAlignment = Alignment.TopCenter, label = "question", transitionSpec = { fadeThrough(motion) }) { p ->
            Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                when (p) {
                    is Next.Ask -> {
                        val q = p.question
                        val (title, text) = words(q, check)
                        Words(title, text)
                        if (q.tones != null) FilledTonalButton(onClick = { again++ }, enabled = plays == null) {
                            Icon(Icons.Rounded.PlayArrow, null, Modifier.size(20.dp))
                            ButtonLabel(stringResource(if (q == Question.TURNED && again == 0) R.string.hs_play else R.string.hs_again), Modifier.padding(start = 8.dp))
                        }
                        if (q == Question.BALANCE) FilledTonalButton(onClick = { runCatching { context.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)) } }) {
                            ButtonLabel(stringResource(R.string.hs_open_audio))
                        }
                        // Nobody can say yet while the tones play.
                        val ready = q.tones == null || heard
                        // Left on the left, right on the right; everything else below.
                        val (sides, others) = answers(q).partition { it.first == R.string.battery_left || it.first == R.string.battery_right }
                        if (sides.isNotEmpty()) ActionGroup(*sides.map<_, @Composable (Modifier) -> Unit> { (label, set) ->
                            { m -> FilledTonalButton(onClick = { answer(set(check)) }, modifier = m.heightIn(min = 56.dp), enabled = ready) { ButtonLabel(stringResource(label)) } }
                        }.toTypedArray(), modifier = Modifier.padding(top = 4.dp))
                        Section(null) { others.forEach { (label, set) -> Answer(label, ready) { answer(set(check)) } } }
                    }
                    is Next.Done -> {
                        val (title, text) = words(p.verdict, report)
                        Words(title, text)
                        Stored(report, comparing, offline = !buds.isReady && report == SidesReport())
                    }
                    else -> {
                        Words(R.string.hs_title, R.string.hs_intro)
                        AnimatedVisibility(!output, enter = expandIn(), exit = collapseOut()) {
                            Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                                Icon(Icons.Rounded.Warning, null, Modifier.size(20.dp), tint = AppColor.warn)
                                Text(stringResource(R.string.hs_no_output), style = MaterialTheme.typography.bodySmall)
                            }
                        }
                    }
                }
            }
        }
        val back: (@Composable (Modifier) -> Unit)? = if (before.isEmpty()) null else { m ->
            FilledTonalButton(onClick = { again = 0; heard = false; check = before.last(); before = before.dropLast(1) }, modifier = m) { ButtonLabel(stringResource(R.string.back)) }
        }
        val main: (@Composable (Modifier) -> Unit)? = when {
            !started -> { m -> Button(onClick = { started = true }, modifier = m, enabled = output) { ButtonLabel(stringResource(R.string.hearing_start)) } }
            asked == null -> { m -> Button(onClick = close, modifier = m) { ButtonLabel(stringResource(R.string.done)) } }
            else -> null
        }
        listOfNotNull(back, main).takeIf { it.isNotEmpty() }?.let { ActionGroup(*it.toTypedArray()) }
    }
}

@Composable
private fun Words(title: Int, text: Int) {
    Text(stringResource(title), style = MaterialTheme.typography.headlineSmall.copy(fontWeight = FontWeight.SemiBold), textAlign = TextAlign.Center)
    Text(stringResource(text), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun Answer(label: Int, enabled: Boolean, onClick: () -> Unit) =
    ListItem(onClick = onClick, enabled = enabled, colors = transparentItem()) { Text(stringResource(label), Modifier.fillMaxWidth(), textAlign = TextAlign.Center) }

/** Seen from behind, so the left ear cup is on the left. [sounding]: where a tone plays now. */
@Composable
private fun Picture(color: HeadsetColor, turned: Boolean, side: androidx.compose.ui.unit.Dp, sounding: () -> Set<Ear>) {
    val swing = remember { Animatable(-26f) }
    val still = reduceMotion()
    LaunchedEffect(turned) { (if (turned) 154f else -26f).let { if (still) swing.snapTo(it) else swing.animateTo(it, tween(1600, easing = FastOutSlowInEasing)) } }
    val ears = sounding()
    val left by animateFloatAsState(if (Ear.LEFT in ears) 1f else 0f, MaterialTheme.motionScheme.defaultEffectsSpec(), label = "left")
    val right by animateFloatAsState(if (Ear.RIGHT in ears) 1f else 0f, MaterialTheme.motionScheme.defaultEffectsSpec(), label = "right")
    var clock by remember { mutableFloatStateOf(0f) }
    LaunchedEffect(ears.isNotEmpty()) {
        if (ears.isEmpty()) return@LaunchedEffect
        val start = withFrameNanos { it }
        while (true) clock = (withFrameNanos { it } - start) / 1e9f
    }
    val accent = MaterialTheme.colorScheme.primary
    Box(Modifier.fillMaxWidth().clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
        ScenePicture(Modifier.size(side)) { GuideScene(color, swing = swing.value) }
        Canvas(Modifier.size(side)) {
            // Three arcs beside each ear cup, one after the other.
            for ((way, shown) in listOf(-1f to left, 1f to right)) if (shown > 0) for (i in 0..2) {
                val r = size.width * (0.05f + 0.045f * i)
                val at = Offset(size.width * (0.5f + way * 0.5f), size.height * 0.68f)
                val on = if (still) 1f else 0.6f + 0.4f * sin(clock * 9 - i * 1.4f)
                drawArc(accent.copy(alpha = shown * on), if (way > 0) -42f else 138f, 84f, false, at - Offset(r, r), Size(2 * r, 2 * r),
                    style = Stroke(size.width * 0.014f, cap = StrokeCap.Round))
            }
        }
    }
}

/** What both ear cups have stored, part by part as it is read. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun Stored(report: SidesReport, comparing: Boolean, offline: Boolean) {
    val motion = MaterialTheme.motionScheme
    Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (offline) Footer(stringResource(R.string.hs_offline))
        else {
            Section(stringResource(R.string.hs_stored)) {
                for ((name, part) in listOf(R.string.hs_eqs to SidesReport.Part.EQUALIZERS, R.string.bf_title to SidesReport.Part.BASS_FIX, R.string.info_firmware to SidesReport.Part.FIRMWARE)) {
                    ListItem(trailingContent = {
                        AnimatedContent(report[part] to comparing, label = "found", transitionSpec = { fadeThrough(motion) }) { (finding, reads) ->
                            when {
                                finding == null && reads -> LoadingIndicator(Modifier.size(28.dp))
                                finding == SidesReport.Finding.SAME -> Mark(R.string.hs_same, true)
                                finding == SidesReport.Finding.DIFFERENT -> Mark(R.string.hs_different, false)
                                else -> Text(stringResource(R.string.hs_unknown), style = MaterialTheme.typography.bodyMedium)
                            }
                        }
                    }, colors = transparentItem()) { Text(stringResource(name)) }
                }
            }
            Footer(stringResource(R.string.hs_cannot))
        }
    }
}

@Composable
private fun Mark(text: Int, good: Boolean) = Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
    val tint = if (good) AppColor.good else AppColor.warn
    Icon(if (good) Icons.Rounded.CheckCircle else Icons.Rounded.Warning, null, Modifier.size(18.dp), tint = tint)
    Text(stringResource(text), style = MaterialTheme.typography.bodyMedium, color = tint)
}

// MARK: - Words

private val Question.tones: List<Ear>? get() = when (this) {
    Question.HEAR_LEFT -> listOf(Ear.LEFT)
    Question.HEAR_RIGHT -> listOf(Ear.RIGHT)
    Question.LOUDER, Question.TURNED -> listOf(Ear.LEFT, Ear.RIGHT, Ear.LEFT, Ear.RIGHT)
    Question.BALANCE, Question.ELSEWHERE -> null
}

private fun words(q: Question, check: SideCheck): Pair<Int, Int> = when (q) {
    Question.HEAR_LEFT -> R.string.hs_q_left to R.string.hs_q_left_d
    Question.HEAR_RIGHT -> R.string.hs_q_right to R.string.hs_q_right_d
    Question.LOUDER -> R.string.hs_q_louder to R.string.hs_q_louder_d
    Question.BALANCE -> R.string.hs_q_balance to R.string.hs_q_balance_d
    Question.ELSEWHERE -> R.string.hs_q_elsewhere to R.string.hs_q_elsewhere_d
    Question.TURNED -> R.string.hs_q_turned to if (check.louder == SideCheck.Louder.LEFT) R.string.hs_q_turned_right else R.string.hs_q_turned_left
}

private fun answers(q: Question): List<Pair<Int, (SideCheck) -> SideCheck>> = when (q) {
    Question.HEAR_LEFT, Question.HEAR_RIGHT -> listOf(R.string.battery_left to SideCheck.Heard.LEFT, R.string.battery_right to SideCheck.Heard.RIGHT,
        R.string.hs_a_both to SideCheck.Heard.BOTH, R.string.hs_a_nowhere to SideCheck.Heard.NOWHERE, R.string.hs_a_unsure to SideCheck.Heard.UNSURE)
        .map { (label, h) -> label to { c -> if (q == Question.HEAR_LEFT) c.copy(left = h) else c.copy(right = h) } }
    Question.LOUDER -> listOf(R.string.battery_left to SideCheck.Louder.LEFT, R.string.battery_right to SideCheck.Louder.RIGHT,
        R.string.hs_a_same to SideCheck.Louder.SAME, R.string.hs_a_unsure to SideCheck.Louder.UNSURE).map { (label, a) -> label to { c -> c.copy(louder = a) } }
    Question.BALANCE -> listOf(R.string.hs_a_middle to SideCheck.Balance.MIDDLE, R.string.hs_a_moved to SideCheck.Balance.MOVED,
        R.string.hs_a_unsure to SideCheck.Balance.UNSURE).map { (label, a) -> label to { c -> c.copy(balance = a) } }
    Question.ELSEWHERE -> listOf(R.string.hs_a_there to SideCheck.Elsewhere.ALSO_THERE, R.string.hs_a_here to SideCheck.Elsewhere.ONLY_HERE,
        R.string.hs_a_cannot to SideCheck.Elsewhere.UNSURE).map { (label, a) -> label to { c -> c.copy(elsewhere = a) } }
    Question.TURNED -> listOf(R.string.hs_a_other_ear to SideCheck.Turned.OTHER_EAR, R.string.hs_a_same_ear to SideCheck.Turned.SAME_EAR,
        R.string.hs_a_unsure to SideCheck.Turned.UNSURE).map { (label, a) -> label to { c -> c.copy(turned = a) } }
}

private fun words(verdict: Verdict, report: SidesReport): Pair<Int, Int> {
    // Something stored went apart: that is a reason that can be put right.
    if (verdict != Verdict.Balance && verdict != Verdict.Fine) {
        if (report[SidesReport.Part.EQUALIZERS] == SidesReport.Finding.DIFFERENT) return R.string.hs_v_eqs to R.string.hs_v_eqs_d
        if (report[SidesReport.Part.BASS_FIX] == SidesReport.Finding.DIFFERENT) return R.string.hs_v_fix to R.string.hs_v_fix_d
    }
    return when (verdict) {
        Verdict.Fine -> R.string.hs_v_fine to R.string.hs_v_fine_d
        Verdict.Mono -> R.string.hs_v_mono to R.string.hs_v_mono_d
        Verdict.Swapped -> R.string.hs_v_swapped to R.string.hs_v_swapped_d
        Verdict.Balance -> R.string.hs_v_balance to R.string.hs_v_balance_d
        Verdict.Device -> R.string.hs_v_device to R.string.hs_v_device_d
        Verdict.Ear -> R.string.hs_v_ear to R.string.hs_v_ear_d
        is Verdict.QuietCup -> (if (verdict.side == SideCheck.Side.LEFT) R.string.hs_v_quiet_left else R.string.hs_v_quiet_right) to R.string.hs_v_quiet_d
        is Verdict.SilentCup -> (if (verdict.side == SideCheck.Side.LEFT) R.string.hs_v_silent_left else R.string.hs_v_silent_right) to R.string.hs_v_silent_d
        Verdict.Silent -> R.string.hs_v_silent to R.string.hs_v_nothing_d
        Verdict.Unclear -> R.string.hs_v_unclear to R.string.hs_v_unclear_d
    }
}
