package io.github.janhurn9400.flyeq.ui

import android.view.HapticFeedbackConstants
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowForward
import androidx.compose.material.icons.rounded.ArrowDownward
import androidx.compose.material.icons.rounded.ArrowUpward
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material.icons.rounded.DragHandle
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.Language
import androidx.compose.material.icons.rounded.QuestionMark
import androidx.compose.material.icons.rounded.RecordVoiceOver
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.race.CustomEQ
import io.github.janhurn9400.flyeq.race.EQMode
import io.github.janhurn9400.flyeq.race.EQPreset
import io.github.janhurn9400.flyeq.race.EQTuner
import io.github.janhurn9400.flyeq.race.suggestedBands
import io.github.janhurn9400.flyeq.ui.share.PresetTheme
import io.github.janhurn9400.flyeq.ui.share.baseColor
import io.github.janhurn9400.flyeq.ui.share.drawBlobs
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * FlyEQ's signature feature on Android: shape an EQ in plain language ("Describe your sound" for a flat EQ,
 * "Describe a change" otherwise). Mirror of the iOS `DescribeEQView` in spirit — an aura that blooms in, the wish
 * read back word by word like lyrics, and the recognised changes cascading in. Recognition is lexicon-only here
 * (`EQTuner.parse`); applying reuses the normal custom-EQ path (`AppModel.updateCustom`), so no new RACE command.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun DescribeScreen(model: AppModel, id: String, onBack: () -> Unit, onCreated: (String) -> Unit = {}) {
    val list by model.customEQs.collectAsStateWithLifecycle()
    val buds by model.buds.collectAsStateWithLifecycle()
    val eq = list.firstOrNull { it.id == id }
    val context = LocalContext.current
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    val dark = androidx.compose.foundation.isSystemInDarkTheme()
    val theme = remember(eq?.theme) { PresetTheme.at(eq?.theme ?: 0) }

    val startedFlat = remember(eq) { eq?.bands?.all { it.gain == 0.0 } ?: true }

    var text by remember { mutableStateOf("") }
    var interpreted by remember { mutableStateOf("") }
    var intent by remember { mutableStateOf<EQTuner.Intent?>(null) }
    var running by remember { mutableStateOf(false) }
    var resultShown by remember { mutableStateOf(false) }
    var wishDE by remember { mutableStateOf(false) }
    var showIntro by remember { mutableStateOf(false) }
    var previewing by remember { mutableStateOf(false) }   // suggested curve playing live on the buds (RAM)
    var strength by remember { mutableStateOf(1.0) }       // 1.0 = suggestion as-is; lower gentler, higher stronger

    val aura = remember { Animatable(1f) }
    val sweep = remember { Animatable(0f) }
    val introShown = remember { Animatable(0f) }

    val showingResult = intent?.let { it.edits.isNotEmpty() || it.holds.isNotEmpty() } == true

    fun haptic(c: Int) = view.performHapticFeedback(c)

    // First run shows the lyric-style introduction; a settings toggle lets fans replay it every time.
    LaunchedEffect(Unit) {
        val prefs = context.getSharedPreferences("describe", 0)
        val always = prefs.getBoolean(DescribeHistory.KEY_ALWAYS_INTRO, false)
        if (!always && prefs.getBoolean(DescribeHistory.KEY_INTRO_SEEN, false)) {
            showIntro = false
        } else {
            showIntro = true
            aura.snapTo(0f)
            launch { aura.animateTo(1.25f, tween(1400)) }
            launch { introShown.animateTo(1f, tween(900)) }
        }
    }

    /** [assuming]: the answer to "more or less?". */
    fun run(assuming: EQTuner.Direction? = null) {
        val input = text.trim()
        if (input.isEmpty() || running) return
        haptic(HapticFeedbackConstants.CONFIRM)
        scope.launch {
            running = true
            intent = null; resultShown = false; sweep.snapTo(0f); strength = 1.0
            interpreted = input
            wishDE = isGermanWish(input)
            launch { aura.animateTo(1.8f, tween(500)) }
            val parsed = withContext(Dispatchers.Default) { EQTuner.parse(input, model.tunerPresetNames(buds), assuming) }
            intent = parsed
            DescribeHistory.record(context, input, parsed)
            running = false
            if (parsed.edits.isEmpty() && parsed.holds.isEmpty()) {
                resultShown = true
                aura.animateTo(1f, tween(700))
                return@launch
            }
            val words = input.split(Regex("\\s+")).size.coerceAtLeast(1)
            val dur = (130 * words).coerceIn(700, 2200)
            launch { sweep.animateTo(1f, tween(dur, easing = LinearEasing)) }
            delay((dur * 0.55).toLong())
            resultShown = true
            haptic(HapticFeedbackConstants.LONG_PRESS)
            aura.animateTo(1.2f, tween(900))
        }
    }

    // The base named in the wish. On another base than the open EQ's it is a new sound, so it becomes an EQ of its own
    // instead of replacing the curve the user made.
    val named = intent?.let { model.namedBase(it, buds) }
    val usedBase = when (named) {
        is AppModel.NamedBase.Preset -> named.preset
        AppModel.NamedBase.Flat -> null
        else -> eq?.base
    }
    val makesNew = !startedFlat && usedBase != eq?.base

    // The suggested bands scaled by the strength dial (only the suggestion is scaled, never the existing curve).
    fun scaledAdd(): List<io.github.janhurn9400.flyeq.race.PEQBand>? {
        val raw = intent?.suggestedBands() ?: return null
        if (raw.isEmpty()) return null
        return raw.map { it.copy(gain = (it.gain * strength).coerceIn(-12.0, 12.0)) }
    }
    // The suggested curve, without storing it — for the live preview and the apply step.
    fun previewEq(): CustomEQ? {
        val current = eq ?: return null
        val add = scaledAdd() ?: return null
        val bands = if (startedFlat || makesNew) add else io.github.janhurn9400.flyeq.race.PEQFit.adding(add, current.bands)
        return current.copy(bands = bands, mode = EQMode.PARAMETRIC, base = usedBase)
    }
    fun stopPreview() {
        if (!previewing) return
        model.stopPreview(); previewing = false
    }
    fun togglePreview() {
        if (previewing) stopPreview()
        else previewEq()?.let { if (!model.isBusyWithEarbuds()) previewing = model.previewTunerLive(it) }   // approved 0x0E03 live path
    }
    // Dials the whole suggestion gentler (× 0.8) or stronger (× 1.25); re-sends the live preview if one is running.
    fun nudge(factor: Double) {
        strength = (strength * factor).coerceIn(0.4, 1.7)
        if (previewing) previewEq()?.let { model.previewTunerLive(it) }
    }

    // Leaving without applying puts the previous sound back.
    val previewingNow = rememberUpdatedState(previewing)
    DisposableEffect(Unit) {
        onDispose { if (previewingNow.value) model.stopPreview() }
    }

    fun startOver() {
        stopPreview()   // editing the wish: drop the old suggestion's preview
        strength = 1.0
        scope.launch {
            intent = null; resultShown = false; sweep.snapTo(0f); aura.animateTo(1f, tween(400))
        }
    }

    fun describeName(): String {
        val taken = list.filter { startedFlat.not() || it.id != id }.map { it.name }.toSet()
        if ("Describe your sound" !in taken) return "Describe your sound"
        var n = 2
        while ("Describe your sound $n" in taken) n++
        return "Describe your sound $n"
    }

    fun apply() {
        val current = eq ?: return
        val add = scaledAdd() ?: return   // honours the strength dial
        val bands = if (startedFlat || makesNew) add else io.github.janhurn9400.flyeq.race.PEQFit.adding(add, current.bands)
        val before = model.endPreview(); previewing = false   // the preview curve is what we're committing; updateCustom owns the send
        haptic(HapticFeedbackConstants.CONFIRM)
        if (makesNew) {
            val new = CustomEQ(name = describeName(), bands = bands, mode = EQMode.PARAMETRIC, base = usedBase).copy(described = true)
            model.addDescribed(new)?.let(onCreated)
            return
        }
        // A fresh EQ spoken into being carries the feature's name, so it stands out from a generic "My EQ N".
        var updated = current.copy(bands = bands, mode = EQMode.PARAMETRIC, base = usedBase)
        if (startedFlat) {
            val name = describeName()
            updated = updated.copy(name = name, described = true)
        }
        model.updateCustom(updated)
        // It played from its slot, which the preview covered: the changed EQ plays live now.
        if (before == AppModel.Choice.Custom(current.id)) model.applyCustom(current.id)
        onBack()
    }

    Box(Modifier.fillMaxSize()) {
        DescribeAura(theme, aura.value, dark, Modifier.fillMaxSize())

        Column(Modifier.fillMaxSize().systemBarsPadding().imePadding()) {
            // Header / close
            Row(Modifier.fillMaxWidth().padding(20.dp, 14.dp, 16.dp, 6.dp), verticalAlignment = Alignment.Top) {
                if (!showIntro) {
                    Icon(Icons.Rounded.AutoAwesome, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(26.dp).padding(top = 2.dp))
                    Column(Modifier.weight(1f).padding(start = 12.dp)) {
                        Text(title(startedFlat, false), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
                        Text(subtitle(startedFlat, false), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                } else {
                    Spacer(Modifier.weight(1f))
                }
                TextButton(onClick = onBack) { Text(doneLabel(false)) }
            }

            Box(Modifier.weight(1f)) {
                if (showIntro) {
                    IntroView(startedFlat, introShown.value, onBegin = {
                        context.getSharedPreferences("describe", 0).edit().putBoolean(DescribeHistory.KEY_INTRO_SEEN, true).apply()
                        haptic(HapticFeedbackConstants.CONFIRM)
                        scope.launch { showIntro = false; aura.animateTo(1f, tween(600)) }
                    })
                } else {
                    Column(
                        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp),
                        verticalArrangement = Arrangement.Center,
                    ) {
                        if (showingResult && intent != null) {
                            ResultCard(interpreted, intent!!, wishDE, sweep.value, resultShown,
                                startedFlat = startedFlat || makesNew,
                                base = named?.let {
                                    baseCopy(it, wishDE, { p -> model.presetName(p, buds) },
                                        eq?.base?.let { p -> model.presetName(p, buds) } ?: "Flat", eq?.name?.takeIf { makesNew })
                                }, onEdit = { startOver() }, onApply = { apply() },
                                previewing = previewing, canPreview = AppModel.canWrite(buds), onPreview = { togglePreview() },
                                strength = strength, onNudge = { nudge(it) })
                        } else {
                            ComposeArea(text, { text = it }, running, startedFlat, intent, wishDE, onRun = { run(it) })
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Aura

/** The AuraBlobs background (shared with the share card), blooming with [intensity] (0 = nothing, 1.x = full glow). */
@Composable
private fun DescribeAura(theme: PresetTheme, intensity: Float, dark: Boolean, modifier: Modifier = Modifier) {
    val t by rememberInfiniteTransition(label = "aura").animateFloat(
        0f, (2 * Math.PI).toFloat(),
        infiniteRepeatable(tween(26000, easing = LinearEasing), RepeatMode.Restart), label = "t",
    )
    Box(modifier.background(baseColor(dark))) {
        Canvas(Modifier.fillMaxSize().alpha(intensity.coerceIn(0f, 1f))) {
            drawBlobs(theme, t.toDouble(), dark, base = false)
        }
    }
}

// MARK: - Intro

@Composable
private fun IntroView(startedFlat: Boolean, shown: Float, onBegin: () -> Unit) {
    Column(Modifier.fillMaxSize().padding(horizontal = 28.dp), verticalArrangement = Arrangement.Center) {
        LyricBlock(0, shown) {
            Icon(Icons.Rounded.AutoAwesome, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(42.dp))
        }
        Spacer(Modifier.size(22.dp))
        LyricBlock(1, shown) {
            Text(if (startedFlat) "Describe your sound." else "Describe a change.",
                style = MaterialTheme.typography.displaySmall, fontWeight = FontWeight.Bold)
        }
        Spacer(Modifier.size(24.dp))
        IntroBullet(Icons.Rounded.RecordVoiceOver, introB1(), 2, shown)
        Spacer(Modifier.size(16.dp))
        IntroBullet(Icons.Rounded.GraphicEq, introB2(), 3, shown)
        Spacer(Modifier.size(16.dp))
        IntroBullet(Icons.Rounded.Language, introB3(), 4, shown)
        Spacer(Modifier.size(36.dp))
        LyricBlock(5, shown) {
            Button(onClick = onBegin, modifier = Modifier.fillMaxWidth()) {
                Icon(Icons.AutoMirrored.Rounded.ArrowForward, null, Modifier.size(20.dp))
                Text(if (startedFlat) "Describe your sound" else "Describe a change", Modifier.padding(start = 8.dp))
            }
        }
    }
}

@Composable
private fun IntroBullet(icon: androidx.compose.ui.graphics.vector.ImageVector, copy: String, index: Int, shown: Float) {
    LyricBlock(index, shown) {
        Row(verticalAlignment = Alignment.Top) {
            Icon(icon, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(24.dp))
            Text(copy, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(start = 14.dp))
        }
    }
}

/** A staged fade+rise reveal (per index), like the iOS LyricLine, driven by a 0→1 [shown] value. */
@Composable
private fun LyricBlock(index: Int, shown: Float, content: @Composable () -> Unit) {
    val r = ((shown - index * 0.14f) / 0.5f).coerceIn(0f, 1f)
    Box(Modifier.graphicsLayer {
        alpha = r
        translationY = (1f - r) * 18f
        val s = 0.94f + 0.06f * r
        scaleX = s; scaleY = s
    }) { content() }
}

// MARK: - Compose area

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ComposeArea(
    text: String, onText: (String) -> Unit, running: Boolean, startedFlat: Boolean,
    intent: EQTuner.Intent?, wishDE: Boolean, onRun: (EQTuner.Direction?) -> Unit,
) {
    val hasWish = text.isNotBlank()
    Column(verticalArrangement = Arrangement.spacedBy(28.dp)) {
        BasicTextField(
            value = text,
            onValueChange = onText,
            textStyle = MaterialTheme.typography.displaySmall.copy(
                color = MaterialTheme.colorScheme.onSurface, fontWeight = FontWeight.Bold, lineHeight = 44.sp,
            ),
            cursorBrush = androidx.compose.ui.graphics.SolidColor(MaterialTheme.colorScheme.primary),
            keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(imeAction = ImeAction.Default),
            modifier = Modifier.fillMaxWidth(),
            decorationBox = { inner ->
                if (text.isEmpty()) {
                    Text("Just start typing…", style = MaterialTheme.typography.displaySmall.copy(fontWeight = FontWeight.Bold),
                        color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.5f))
                }
                inner()
            },
        )
        AnimatedVisibility(hasWish, enter = fadeIn(), exit = fadeOut()) {
            Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Button(onClick = { onRun(null) }, enabled = hasWish && !running, modifier = Modifier.fillMaxWidth()) {
                    if (running) {
                        CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = MaterialTheme.colorScheme.onPrimary)
                        Text(buttonTitle(startedFlat, true, false), Modifier.padding(start = 10.dp))
                    } else {
                        Icon(Icons.Rounded.AutoAwesome, null, Modifier.size(20.dp))
                        Text(buttonTitle(startedFlat, false, false), Modifier.padding(start = 8.dp))
                    }
                }
                intent?.limitation?.let { LimitationLine(it, wishDE) }
                if (intent != null && intent.edits.isEmpty() && intent.holds.isEmpty() && intent.limitation == null) {
                    val asks = intent.asksDirection
                    if (asks != null) DirectionQuestion(targetLabel(asks, wishDE), wishDE, onRun) else LimitationLine(null, wishDE)
                }
            }
        }
    }
}

// MARK: - Result

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ResultCard(
    interpreted: String, intent: EQTuner.Intent, wishDE: Boolean, sweep: Float, resultShown: Boolean,
    startedFlat: Boolean, onEdit: () -> Unit, onApply: () -> Unit,
    previewing: Boolean = false, canPreview: Boolean = false, onPreview: () -> Unit = {},
    strength: Double = 1.0, onNudge: (Double) -> Unit = {}, base: BaseCopy? = null,
) {
    // `surface` is transparent in the Aura look, so stand the glass card on the opaque page colour instead.
    val glass = LocalPageColor.current.let { if (it == Color.Unspecified) MaterialTheme.colorScheme.surfaceContainerHigh else it }
    Surface(
        color = glass.copy(alpha = 0.72f),
        shape = androidx.compose.foundation.shape.RoundedCornerShape(26.dp),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(Modifier.padding(22.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
            LyricWish(interpreted, intent, sweep)
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                base?.let { BaseRow(it, resultShown) }
                intent.edits.forEachIndexed { i, edit -> EditRow(edit, wishDE, i, resultShown) }
                intent.holds.forEachIndexed { i, hold -> HoldRow(hold, wishDE, intent.edits.size + i, resultShown) }
            }
            // Iteratively dial the whole suggestion gentler or stronger, instead of re-describing from scratch.
            if (intent.suggestedBands().isNotEmpty()) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(if (wishDE) "Stärke" else "Strength",
                        style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    IconButton(onClick = { onNudge(0.8) }, enabled = strength > 0.41) {
                        Icon(Icons.Rounded.Remove, null)
                    }
                    Text("${(strength * 100).roundToInt()} %",
                        style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
                    IconButton(onClick = { onNudge(1.25) }, enabled = strength < 1.69) {
                        Icon(Icons.Rounded.Add, null)
                    }
                }
            }
            // Hear it on the buds before committing: toggles the suggested curve against the current sound (RAM only).
            if (canPreview) {
                OutlinedButton(onClick = onPreview, modifier = Modifier.fillMaxWidth()) {
                    Icon(if (previewing) Icons.Rounded.Stop else Icons.Rounded.PlayArrow, null, Modifier.size(18.dp))
                    Text(
                        if (previewing) (if (wishDE) "Vorschau stoppen" else "Stop preview")
                        else (if (wishDE) "Anhören" else "Preview on earbuds"),
                        Modifier.padding(start = 6.dp), maxLines = 1,
                    )
                }
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedButton(onClick = onEdit, modifier = Modifier.weight(1f)) {
                    Icon(Icons.Rounded.Edit, null, Modifier.size(18.dp))
                    Text(if (wishDE) "Wunsch ändern" else "Edit wish", Modifier.padding(start = 6.dp))
                }
                Button(onClick = onApply, modifier = Modifier.weight(1f)) {
                    Icon(Icons.Rounded.Check, null, Modifier.size(18.dp))
                    Text(
                        if (startedFlat) (if (wishDE) "EQ erstellen" else "Create EQ")
                        else (if (wishDE) "Anwenden" else "Apply"),
                        Modifier.padding(start = 6.dp), maxLines = 1,
                    )
                }
            }
        }
    }
}

/** The wish read back word by word, each word coloured by what it triggered (boost = primary, reduce = warm, hold = muted). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun LyricWish(interpreted: String, intent: EQTuner.Intent, sweep: Float) {
    val accent = MaterialTheme.colorScheme.primary
    val warm = AppColor.warn
    val muted = MaterialTheme.colorScheme.onSurfaceVariant
    val tokens = remember(interpreted, intent, accent, warm, muted) { tokenize(interpreted, intent, accent, warm, muted) }
    val n = tokens.size.coerceAtLeast(1)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        tokens.forEachIndexed { i, tok ->
            val r = ((sweep * (n + 1.5f) - i) / 1.2f).coerceIn(0f, 1f)
            Text(
                tok.text,
                style = MaterialTheme.typography.headlineMedium,
                fontWeight = FontWeight.Bold,
                color = tok.color ?: MaterialTheme.colorScheme.onSurface,
                modifier = Modifier.graphicsLayer {
                    alpha = 0.2f + 0.8f * r
                    translationY = (1f - r) * 8f
                },
            )
        }
    }
}

/** The base named in the wish, in words. */
private class BaseCopy(val title: String, val detail: String?, val missing: Boolean)

private fun baseCopy(named: AppModel.NamedBase, de: Boolean, name: (EQPreset) -> String, current: String, kept: String?): BaseCopy {
    val title = when (named) {
        is AppModel.NamedBase.Preset -> if (de) "Basis: ${name(named.preset)}" else "Based on ${name(named.preset)}"
        AppModel.NamedBase.Flat -> if (de) "Basis: Flat" else "Based on Flat"
        is AppModel.NamedBase.Unavailable -> if (de) "„${named.name}“ gibt es auf deinen Earbuds nicht" else "Your earbuds don't have “${named.name}”"
    }
    val missing = named is AppModel.NamedBase.Unavailable
    val detail = when {
        missing -> if (de) "Basis bleibt $current" else "The base stays $current"
        kept != null -> if (de) "Wird ein neuer EQ, „$kept“ bleibt unverändert" else "Becomes a new EQ, “$kept” stays as it is"
        else -> null
    }
    return BaseCopy(title, detail, missing)
}

@Composable
private fun BaseRow(base: BaseCopy, shown: Boolean) {
    RevealRow(0, shown) {
        Icon(if (base.missing) Icons.Rounded.Info else Icons.Rounded.GraphicEq, null,
            tint = if (base.missing) AppColor.warn else MaterialTheme.colorScheme.primary, modifier = Modifier.size(22.dp).padding(top = 2.dp))
        Column(Modifier.padding(start = 12.dp)) {
            Text(base.title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            base.detail?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
        }
    }
}

@Composable
private fun EditRow(edit: EQTuner.Edit, wishDE: Boolean, index: Int, shown: Boolean) {
    val reduce = edit.direction == EQTuner.Direction.REDUCE
    RevealRow(index, shown) {
        Icon(if (reduce) Icons.Rounded.ArrowDownward else Icons.Rounded.ArrowUpward, null,
            tint = if (reduce) AppColor.warn else MaterialTheme.colorScheme.primary, modifier = Modifier.size(22.dp).padding(top = 2.dp))
        Column(Modifier.padding(start = 12.dp)) {
            Text("${amountLabel(edit.intensity, reduce, wishDE)} ${targetLabel(edit.target, wishDE)}",
                style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text("${if (edit.gentle) (if (wishDE) "sanft · " else "gentle · ") else ""}${if (wishDE) "um" else "around"} ${freqLabel(edit.target.centerHz)}",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun HoldRow(hold: EQTuner.Hold, wishDE: Boolean, index: Int, shown: Boolean) {
    val name = targetLabel(hold.target, wishDE).replaceFirstChar { it.uppercase() }
    RevealRow(index, shown) {
        Icon(Icons.Rounded.DragHandle, null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(22.dp).padding(top = 2.dp))
        Column(Modifier.padding(start = 12.dp)) {
            Text(if (wishDE) "$name bleibt" else "$name stays",
                style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(if (wishDE) "bleibt wie es ist" else "kept as it is",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun RevealRow(index: Int, shown: Boolean, content: @Composable () -> Unit) {
    val target = if (shown) 1f else 0f
    val anim by androidx.compose.animation.core.animateFloatAsState(
        target, tween(550, delayMillis = index * 90), label = "row",
    )
    Row(Modifier.fillMaxWidth().graphicsLayer {
        alpha = anim; translationY = (1f - anim) * 8f
    }, verticalAlignment = Alignment.Top) { content() }
}

@Composable
private fun LimitationLine(limitation: EQTuner.Limitation?, wishDE: Boolean) {
    val (copy, question) = limitationCopy(limitation, wishDE)
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        Icon(if (question) Icons.Rounded.QuestionMark else Icons.Rounded.Info, null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(18.dp).padding(top = 2.dp))
        Text(copy, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(start = 10.dp))
    }
}

/** The wish names what should change, not which way: one tap answers it. */
@Composable
private fun DirectionQuestion(target: String, wishDE: Boolean, onRun: (EQTuner.Direction?) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(if (wishDE) "$target: mehr oder weniger?" else "${target.replaceFirstChar { it.uppercase() }}: more or less?",
            style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            FilledTonalButton(onClick = { onRun(EQTuner.Direction.BOOST) }) { Text(if (wishDE) "Mehr" else "More") }
            FilledTonalButton(onClick = { onRun(EQTuner.Direction.REDUCE) }) { Text(if (wishDE) "Weniger" else "Less") }
        }
    }
}

// MARK: - Tokens & copy

private data class Token(val text: String, val color: Color?)

private class ColorSpan(val start: Int, val end: Int, val color: Color)

/** Split the wish into words, colouring each by the edit/hold span it overlaps (boost/reduce/hold). Not composable. */
private fun tokenize(text: String, intent: EQTuner.Intent, accent: Color, warm: Color, muted: Color): List<Token> {
    val spans = buildList {
        intent.edits.forEach { e -> (e.cues + listOfNotNull(e.span)).forEach { add(ColorSpan(it.start, it.start + it.length, if (e.direction == EQTuner.Direction.REDUCE) warm else accent)) } }
        intent.holds.forEach { h -> h.span?.let { add(ColorSpan(it.start, it.start + it.length, muted)) } }
    }
    return Regex("\\S+").findAll(text).map { m ->
        val s = m.range.first; val e = m.range.last + 1
        Token(m.value, spans.firstOrNull { it.start < e && it.end > s }?.color)
    }.toList()
}

private fun freqLabel(hz: Double): String = if (hz >= 1000) "%.1f kHz".format(hz / 1000) else "${hz.roundToInt()} Hz"

private fun amountLabel(i: EQTuner.Intensity, reduce: Boolean, de: Boolean): String {
    val way = if (de) (if (reduce) "weniger" else "mehr") else (if (reduce) "less" else "more")
    return when (i) {
        EQTuner.Intensity.TINY -> if (de) "Einen Hauch $way" else "A touch $way"
        EQTuner.Intensity.SUBTLE -> if (de) "Etwas $way" else "A bit $way"
        EQTuner.Intensity.MODERATE -> way.replaceFirstChar { it.uppercase() }
        EQTuner.Intensity.STRONG -> if (de) "Viel $way" else "Much $way"
    }
}

private fun targetLabel(t: EQTuner.Target, de: Boolean): String {
    if (!de) return t.label
    return when (t) {
        EQTuner.Target.SIBILANCE -> "Zischlaute (S)"
        EQTuner.Target.PRESENCE -> "Stimmen / Präsenz"
        EQTuner.Target.HARSH -> "Schärfe"
        EQTuner.Target.NASAL -> "Näseln"
        EQTuner.Target.BOXY -> "Topfigkeit"
        EQTuner.Target.MUD -> "Matsch"
        EQTuner.Target.BOOM -> "Dröhnen"
        EQTuner.Target.BASS -> "Bass"
        EQTuner.Target.AIR -> "Höhen / Luft"
        EQTuner.Target.WARMTH -> "Wärme"
    }
}

private fun limitationCopy(l: EQTuner.Limitation?, de: Boolean): Pair<String, Boolean> = when (l) {
    EQTuner.Limitation.SPATIAL -> (if (de) "Bühne / Räumlichkeit ist keine EQ-Sache — das ist Stereobreite und Hardware. Für Trennung versuch „matschig“ oder „nicht getrennt“."
        else "Soundstage / spaciousness isn't an EQ thing — that's stereo width and the hardware. For separation, try “muddy” or “not separated”.") to false
    EQTuner.Limitation.VOLUME -> (if (de) "Das ist die Gesamtlautstärke, keine Klangfarbe — das ändert ein EQ nicht."
        else "That's overall loudness, not tone — EQ won't change it.") to false
    EQTuner.Limitation.AMBIGUOUS -> (if (de) "Das Wort ist zweideutig — meinst du mehr Körper/Wärme, oder die harten Mitten zähmen? Sag, was."
        else "That word is ambiguous — do you mean more body/warmth, or tame the hard mids? Say which.") to false
    EQTuner.Limitation.DISTORTION -> (if (de) "Verzerrung/Übersteuern ist die Aufnahme oder die Lautstärke — das kann ein EQ nicht sauber beheben. Dreh ggf. leiser."
        else "Distortion/clipping is the source or the volume — EQ can't clean that up. Try turning it down.") to false
    null -> (if (de) "Zu unklar, um es sicher zuzuordnen — versuch's kürzer und genauer."
        else "Too unclear to map confidently — try shorter and more precise.") to true
}

// Chrome strings — inlined (English-first); the German localization follows in a later pass if needed.
private fun title(startedFlat: Boolean, de: Boolean) = if (startedFlat) "Describe your sound" else "Describe a change"
private fun subtitle(startedFlat: Boolean, de: Boolean) = if (startedFlat) "Say what you want — we'll tune it." else "Say what to change — in plain words."
private fun buttonTitle(startedFlat: Boolean, running: Boolean, de: Boolean) =
    if (running) "Listening…" else if (startedFlat) "Create it" else "Tune it"
private fun doneLabel(de: Boolean) = "Done"
private fun introB1() = "Say it in your own words — no sliders, no numbers."
private fun introB2() = "FlyEQ turns it into a precise EQ, live on your earbuds."
private fun introB3() = "English or German — however it comes to mind."

/** Umlauts/\u00df or a common German word settle the wish's language cheaply (mirror of the iOS heuristic). */
private fun isGermanWish(s: String): Boolean {
    val lower = s.lowercase()
    if (lower.any { it in "äöüß" }) return true
    val padded = " $lower "
    val de = listOf(" der ", " die ", " das ", " den ", " und ", " mehr ", " weniger ", " bitte ", " soll ",
        " sollen ", " nicht ", " wie ", " mir ", " ich ", " etwas ", " bisschen ", " zu ", " mit ", " aber ",
        " bleiben ", " lass ", "höhen", "stimmen", "bässe", "wärme", "dünn", "dumpf", "matsch", "dröhn", "nervt", "näsel")
    return de.any { padded.contains(it) }
}
