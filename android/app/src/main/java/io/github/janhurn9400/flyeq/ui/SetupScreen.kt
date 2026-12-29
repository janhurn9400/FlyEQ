package io.github.janhurn9400.flyeq.ui

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.compose.animation.AnimatedContent
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.toMutableStateList
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.Hearing
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.OpenInNew
import androidx.compose.material.icons.rounded.Bluetooth
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.MenuBook
import androidx.compose.material.icons.rounded.Science
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material.icons.rounded.Translate
import androidx.compose.material.icons.rounded.Verified
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.VolunteerActivism
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.MaterialShapes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.toShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.core.graphics.drawable.toBitmap
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.Connection
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.BudsState
import io.github.janhurn9400.flyeq.race.BesControl
import io.github.janhurn9400.flyeq.race.ChipInfo
import io.github.janhurn9400.flyeq.race.WriteAccess
import io.github.janhurn9400.flyeq.ui.share.PresetTheme

/** First launch, as on iOS (SetupView): welcome, look (Standard or Aura), then connect the earbuds and show what works. */
object Setup {
    private const val KEY = "setup.done"
    fun isDone(context: Context) = context.getSharedPreferences("ui", 0).getBoolean(KEY, false)
    fun finish(context: Context) = context.getSharedPreferences("ui", 0).edit().putBoolean(KEY, true).apply()
}

private enum class Step { WELCOME, LOOK, EARBUDS, PERSONALIZE }

private const val ISSUE_URL = "$REPO_URL/issues/new"
private const val GUIDE_URL = "$REPO_URL/blob/main/CONTRIBUTING.md"

/**
 * [onDone] finishes the setup; with "describe", "sound" or "hearing" that page opens right after
 * (chosen on the optional last step).
 */
@Composable
fun SetupScreen(model: AppModel, onRequestPermission: () -> Unit, onDone: (task: String?) -> Unit) {
    // The steps walked so far, as a back stack: back (button or gesture) returns to the previous one.
    val stack = rememberSaveable(saver = androidx.compose.runtime.saveable.listSaver<MutableList<Step>, Step>(
        { it.toList() }, { it.toMutableStateList() })) { mutableStateListOf(Step.WELCOME) }
    val step = stack.last()
    val scheme = MaterialTheme.motionScheme
    val distance = sharedAxisDistance()
    val look = LocalAppLook.current
    val connection by model.connection.collectAsStateWithLifecycle()
    val buds by model.buds.collectAsStateWithLifecycle()
    val connected by model.connectedBuds.collectAsStateWithLifecycle()

    // The optional last step (describe a sound, Find my sound, hearing test): only with connected earbuds that can use them.
    val personalize = connection is Connection.Ready && model.canUseHearing(buds)
    val steps = Step.entries.filter { it != Step.PERSONALIZE || personalize || step == Step.PERSONALIZE }

    // Ask for Bluetooth only once the earbuds step explains why.
    LaunchedEffect(step) {
        if (step == Step.EARBUDS && connection == Connection.NoPermission) onRequestPermission()
    }

    // The wave intro plays first (unless animations are off); the setup rises in with its water.
    val intro = rememberWaveIntro()
    val introPlayed = remember { intro.active }
    val view = androidx.compose.ui.platform.LocalView.current
    val haptic: (Int) -> Unit = { view.performHapticFeedback(it) }

    Box(Modifier.fillMaxSize().waveIntroGesture(intro, haptic)) {
    WaveIntroLayers(intro, dark = look.dark, onHaptic = haptic) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.padding(horizontal = 24.dp)) {
            AppMark(Modifier.size(96.dp))
            Spacer(Modifier.height(16.dp))
            Text(stringResource(R.string.setup_welcome), style = MaterialTheme.typography.headlineLarge,
                fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
        }
    }
    Box(Modifier.fillMaxSize().waveReveal(intro).background(MaterialTheme.colorScheme.surfaceContainerLow)) {
        look.aura?.let { AppAuraBackground(it, look.dark, look.glow) }
        androidx.compose.runtime.CompositionLocalProvider(androidx.compose.material3.LocalContentColor provides MaterialTheme.colorScheme.onSurface) {
        Column(Modifier.fillMaxSize().systemBarsPadding().padding(horizontal = 24.dp, vertical = 16.dp)) {
            // Steps follow each other on the shared X axis; the back gesture previews the previous step.
            androidx.navigation3.ui.NavDisplay(
                backStack = stack,
                modifier = Modifier.weight(1f).fillMaxWidth(),
                onBack = { if (stack.size > 1) stack.removeAt(stack.lastIndex) },
                transitionSpec = { sharedAxisX(scheme, distance, forward = true) },
                popTransitionSpec = { sharedAxisX(scheme, distance, forward = false) },
                predictivePopTransitionSpec = { edge -> predictiveBackPop(edge) },
                entryProvider = { s ->
                    androidx.navigation3.runtime.NavEntry(s) {
                        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
                            when (s) {
                                Step.WELCOME -> Welcome(introPlayed)
                                Step.LOOK -> Look()
                                Step.EARBUDS -> Earbuds(model, connection, connected, onRequestPermission)
                                Step.PERSONALIZE -> Personalize(onDone)
                            }
                        }
                    }
                },
            )
            val profiles by model.profiles.collectAsStateWithLifecycle()
            // The first time, the app opens only with earbuds added: without them there is nothing to show, and an
            // EQ made without hearing it would play on the first earbuds that connect.
            Footer(step, steps, ready = connection is Connection.Ready, personalize = personalize,
                waits = step == Step.EARBUDS && profiles.isEmpty(),
                onBack = { if (stack.size > 1) stack.removeAt(stack.lastIndex) },
                onNext = {
                    when {
                        step == Step.PERSONALIZE || (step == Step.EARBUDS && !personalize) -> onDone(null)
                        else -> stack.add(Step.entries[step.ordinal + 1])
                    }
                })
        }
        }
    }
    }
}

// MARK: Steps

@Composable
private fun Welcome(introPlayed: Boolean) {
    val context = LocalContext.current
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()), horizontalAlignment = Alignment.CenterHorizontally) {
        // Per-app language is a system page from Android 13 on; Android 12 follows the system language.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            TextButton(onClick = {
                context.startActivity(Intent(Settings.ACTION_APP_LOCALE_SETTINGS, Uri.fromParts("package", context.packageName, null)))
            }, modifier = Modifier.align(Alignment.End)) {
                Icon(Icons.Rounded.Translate, null, Modifier.size(18.dp))
                Spacer(Modifier.size(8.dp))
                Text(stringResource(R.string.language))
            }
        }
        Spacer(Modifier.height(48.dp))
        // After the intro has said welcome, the first page doesn't say it again.
        if (!introPlayed) {
            AppMark(Modifier.size(112.dp))
            Spacer(Modifier.height(24.dp))
        }
        Text(stringResource(if (introPlayed) R.string.setup_good_to_know else R.string.setup_welcome), style = MaterialTheme.typography.headlineLarge, fontWeight = FontWeight.Bold,
            textAlign = TextAlign.Center)
        Spacer(Modifier.height(8.dp))
        Text(stringResource(R.string.setup_welcome_detail), style = MaterialTheme.typography.bodyLarge,
            color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
        Spacer(Modifier.height(40.dp))
        Column(Modifier.widthIn(max = 420.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Point(Icons.Rounded.Shield, stringResource(R.string.setup_point_safe))
            Point(Icons.Rounded.Bluetooth, stringResource(R.string.setup_point_channel))
        }
    }
}

@Composable
private fun Look() {
    val style by Appearance.style.collectAsState()
    val mode by Appearance.mode.collectAsState()
    val theme by Appearance.theme.collectAsState()
    val custom by Appearance.custom.collectAsState()
    var editing by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).widthIn(max = 460.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(20.dp)) {
        Title(stringResource(R.string.appearance), stringResource(R.string.setup_look_detail))
        // Same height for both cards, whichever description needs more lines.
        Row(Modifier.height(androidx.compose.foundation.layout.IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            StyleCard(AppStyle.STANDARD, style, Appearance.auraTheme(theme, custom), Modifier.weight(1f).fillMaxHeight())
            StyleCard(AppStyle.AURA, style, Appearance.auraTheme(theme, custom), Modifier.weight(1f).fillMaxHeight())
        }
        AnimatedVisibility(style == AppStyle.AURA, enter = fadeIn(), exit = fadeOut()) {
            AuraThemePicker(theme, custom) { editing = true }
        }
        Choice(listOf(AppearanceMode.SYSTEM to R.string.mode_system, AppearanceMode.DARK to R.string.mode_dark,
            AppearanceMode.LIGHT to R.string.mode_light), mode, Appearance::setMode)
    }
    if (editing) AuraColorEditor(custom, Appearance::setCustom) { editing = false }
}

@Composable
private fun Earbuds(model: AppModel, c: Connection, buds: BudsState, onRequestPermission: () -> Unit) {
    val ready = c is Connection.Ready
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).widthIn(max = 460.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Title(stringResource(R.string.setup_earbuds), stringResource(R.string.setup_earbuds_detail))
        StatusPane(model, c, buds)
        val chip = buds.chip
        val newEarbuds by model.newEarbuds.collectAsStateWithLifecycle()
        val offersUnknown by model.offersUnknownReport.collectAsStateWithLifecycle()
        when {
            // New earbuds are added here first (their own profile), then their chip check shows.
            newEarbuds != null -> NewEarbudsCard(model)
            ready && chip != null -> Features(model, chip, buds.writeAccess)
            ready && buds.chipUnknown -> Unsupported(model, null)
            c == Connection.NoPermission -> {
                Hint(stringResource(R.string.hint_permission))
                FilledTonalButton(onClick = onRequestPermission) { Text(stringResource(R.string.allow)) }
            }
            c == Connection.BluetoothOff -> Hint(stringResource(R.string.hint_bluetooth_off))
            c == Connection.Unsupported -> Unit
            !ready -> Hint(stringResource(R.string.hint_searching))
        }
        // Earbuds without RACE never connect: the way to help is the report (the setup waits for earbuds).
        if (offersUnknown && !ready) UnknownDevicesOffer(model)
    }
}

/** Optional: describe a sound, Find my sound or the hearing test, each opening once the setup is finished. */
@Composable
private fun Personalize(onDone: (String?) -> Unit) {
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).widthIn(max = 460.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Title(stringResource(R.string.setup_personalize), stringResource(R.string.setup_personalize_detail))
        Spacer(Modifier.height(4.dp))
        TaskCard(Icons.Rounded.AutoAwesome, stringResource(R.string.describe_sound_title), stringResource(R.string.setup_describe_detail)) { onDone("describe") }
        TaskCard(Icons.Rounded.LibraryMusic, stringResource(R.string.sound_finder_title), stringResource(R.string.setup_sound_detail)) { onDone("sound") }
        TaskCard(Icons.Rounded.Hearing, stringResource(R.string.hearing_title), stringResource(R.string.setup_hearing_detail)) { onDone("hearing") }
    }
}

/** A large choice: icon in an expressive shape, title, what it does, and a chevron. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun TaskCard(icon: ImageVector, title: String, detail: String, onClick: () -> Unit) {
    androidx.compose.material3.Card(
        onClick = onClick,
        shape = RoundedCornerShape(24.dp),
        colors = androidx.compose.material3.CardDefaults.cardColors(containerColor = paneColor()),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            Box(Modifier.size(52.dp).clip(MaterialShapes.Cookie9Sided.toShape()).background(MaterialTheme.colorScheme.primaryContainer),
                contentAlignment = Alignment.Center) {
                Icon(icon, null, Modifier.size(26.dp), tint = MaterialTheme.colorScheme.onPrimaryContainer)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                Text(detail, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

// MARK: Pieces

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun StatusPane(model: AppModel, c: Connection, buds: BudsState) {
    val ready = c is Connection.Ready
    val name = when (c) {
        is Connection.Ready -> c.name
        is Connection.Connecting -> c.name
        is Connection.Reconnecting -> c.name
        else -> stringResource(R.string.earbuds)
    }
    val spin = rememberInfiniteTransition(label = "spin")
    val angle by spin.animateFloat(0f, 360f, infiniteRepeatable(tween(12_000, easing = LinearEasing)), label = "angle")
    val chipPending = ready && buds.chip == null && !buds.chipUnknown
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(paneColor()).padding(16.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        Box(contentAlignment = Alignment.Center) {
            val fill by animateColorAsState(if (ready) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainerHighest, MaterialTheme.motionScheme.defaultEffectsSpec(), label = "fill")
            Box(Modifier.size(52.dp).rotate(if (ready) 0f else angle).clip(MaterialShapes.Cookie9Sided.toShape()).background(fill))
            Icon(budsIcon(model), null, Modifier.size(26.dp),
                tint = if (ready) MaterialTheme.colorScheme.onPrimaryContainer else MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Column(Modifier.weight(1f)) {
            Text(name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, maxLines = 1)
            Text(
                if (!ready) statusText(c, buds)
                else buds.chip?.let { listOfNotNull(it.shortName, it.firmware?.takeIf(String::isNotBlank)).joinToString(" · ") }
                    ?: stringResource(if (buds.chipUnknown) R.string.setup_chip_unknown else R.string.setup_chip_reading),
                // Chip and firmware wrap next to the badge instead of being cut off.
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2)
        }
        AnimatedVisibility(!ready || chipPending, enter = scaleIn() + fadeIn(), exit = scaleOut() + fadeOut()) {
            if (c != Connection.NoPermission && c != Connection.BluetoothOff && c != Connection.Unsupported) LoadingIndicator(Modifier.size(36.dp))
        }
        if (ready && !chipPending) Badge(buds.writeAccess, confirmed = model.modelHasLiveEQ())
    }
}

@Composable
private fun Badge(access: WriteAccess, confirmed: Boolean) {
    val (icon, text, color) = when {
        // A model testers confirmed (Max V3 TB) counts as supported although its chip as a whole is not.
        access == WriteAccess.VERIFIED || access == WriteAccess.EXPERIMENTAL && confirmed ->
            Triple(Icons.Rounded.Verified, R.string.setup_supported, AppColor.good)
        access == WriteAccess.EXPERIMENTAL -> Triple(Icons.Rounded.Science, R.string.setup_experimental, AppColor.warn)
        else -> Triple(Icons.Rounded.Visibility, R.string.setup_read_only, MaterialTheme.colorScheme.onSurfaceVariant)
    }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Icon(icon, null, Modifier.size(18.dp), tint = color)
        Text(stringResource(text), style = MaterialTheme.typography.labelLarge, color = color, maxLines = 1)
    }
}

@Composable
private fun Features(model: AppModel, chip: ChipInfo, access: WriteAccess) {
    when (access) {
        WriteAccess.VERIFIED -> FeatureList(R.string.setup_feature_battery, R.string.setup_feature_noise, R.string.setup_feature_eq, R.string.setup_feature_more)
        WriteAccess.EXPERIMENTAL -> if (chip.name == BesControl.CHIP_NAME) {
            FeatureList(R.string.setup_feature_battery, R.string.bes_feature_eq, R.string.bes_feature_noise)
        } else if (model.modelHasLiveEQ()) {
            FeatureList(R.string.setup_feature_battery, R.string.bes_feature_noise, R.string.setup_feature_eq, R.string.setup_feature_clean_bass)
        } else Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Hint(stringResource(R.string.setup_experimental_detail, chip.shortName), TextAlign.Start)
            Contribute(model)
        }
        WriteAccess.READ_ONLY -> Unsupported(model, chip)
    }
}

@Composable
private fun FeatureList(vararg features: Int) {
    Column(Modifier.fillMaxWidth().padding(horizontal = 4.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        features.forEach {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.CheckCircle, null, Modifier.size(20.dp), tint = AppColor.good)
                Text(stringResource(it), style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}

@Composable
private fun Unsupported(model: AppModel, chip: ChipInfo?) {
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(chip?.let { stringResource(R.string.setup_not_supported, it.shortName) } ?: stringResource(R.string.setup_chip_unreadable),
            style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
        Hint(stringResource(R.string.setup_unsupported_detail), TextAlign.Start)
        Contribute(model)
    }
}

/** The way to a read-only report and a GitHub issue (Android has no guided function test yet). */
@Composable
private fun Contribute(model: AppModel) {
    val context = LocalContext.current
    val export = rememberDiagnosticsExport(model)
    fun open(url: String) = runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(paneColor()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(Icons.Rounded.VolunteerActivism, null, Modifier.size(20.dp), tint = MaterialTheme.colorScheme.primary)
            Text(stringResource(R.string.setup_help), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
        }
        Text(stringResource(R.string.setup_help_detail), style = MaterialTheme.typography.bodyMedium)
        Button(onClick = export.start, enabled = !export.reading, modifier = Modifier.fillMaxWidth()) {
            Text(stringResource(if (export.reading) R.string.diagnostics_reading else R.string.diagnostics_export))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            OutlinedButton(onClick = { open(ISSUE_URL) }, Modifier.weight(1f)) {
                Icon(Icons.AutoMirrored.Rounded.OpenInNew, null, Modifier.size(18.dp)); Spacer(Modifier.size(6.dp))
                Text(stringResource(R.string.setup_open_issue), maxLines = 1)
            }
            OutlinedButton(onClick = { open(GUIDE_URL) }, Modifier.weight(1f)) {
                Icon(Icons.Rounded.MenuBook, null, Modifier.size(18.dp)); Spacer(Modifier.size(6.dp))
                Text(stringResource(R.string.setup_guide), maxLines = 1)
            }
        }
        Text(stringResource(R.string.setup_help_footer), style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun Footer(step: Step, steps: List<Step>, ready: Boolean, personalize: Boolean, waits: Boolean, onBack: () -> Unit, onNext: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(top = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.weight(1f)) {
            if (step != Step.WELCOME) TextButton(onClick = onBack) { Text(stringResource(R.string.back)) }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            steps.forEach {
                val color by animateColorAsState(MaterialTheme.colorScheme.onSurface.copy(alpha = if (it == step) 0.8f else 0.25f), MaterialTheme.motionScheme.defaultEffectsSpec(), label = "dot")
                Box(Modifier.size(7.dp).clip(CircleShape).background(color))
            }
        }
        Box(Modifier.weight(1f), contentAlignment = Alignment.CenterEnd) {
            val label = stringResource(when (step) {
                Step.WELCOME -> R.string.setup_start
                Step.LOOK -> R.string.setup_continue
                Step.EARBUDS -> if (personalize || waits) R.string.setup_continue else if (ready) R.string.done else R.string.setup_later
                Step.PERSONALIZE -> R.string.setup_personalize_later
            })
            // "Later" only skips: outlined, so the two choices above stay the page's main actions.
            if (step == Step.PERSONALIZE) OutlinedButton(onClick = onNext) { Text(label, maxLines = 1) }
            else Button(onClick = onNext, enabled = !waits) { Text(label, maxLines = 1) }
        }
    }
}

@Composable
private fun Title(title: String, detail: String) {
    Column(Modifier.padding(top = 16.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(title, style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
        Text(detail, style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
    }
}

@Composable
private fun Hint(text: String, align: TextAlign = TextAlign.Center) {
    Text(text, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = align,
        modifier = Modifier.fillMaxWidth())
}

@Composable
private fun Point(icon: ImageVector, text: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Icon(icon, null, Modifier.size(22.dp), tint = MaterialTheme.colorScheme.primary)
        Text(text, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** The launcher icon in the device's own icon shape, with a soft blue glow behind it. */
@Composable
private fun AppMark(modifier: Modifier) {
    val context = LocalContext.current
    val px = with(LocalDensity.current) { 112.dp.roundToPx() }
    val bitmap = remember(px) { ContextCompat.getDrawable(context, R.mipmap.ic_launcher)?.toBitmap(px, px)?.asImageBitmap() }
    Box(modifier, contentAlignment = Alignment.Center) {
        Box(Modifier.size(200.dp).background(Brush.radialGradient(listOf(Color(0xFF6673FF).copy(alpha = 0.45f), Color.Transparent))))
        bitmap?.let { Image(it, null, Modifier.fillMaxSize()) }
    }
}

/** One of the two looks with a small mock of the app in it. */
@Composable
private fun StyleCard(style: AppStyle, selected: AppStyle, aura: PresetTheme, modifier: Modifier) {
    val isSelected = style == selected
    val haptics = LocalHapticFeedback.current
    val shape = RoundedCornerShape(24.dp)
    val border by animateColorAsState(if (isSelected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant, MaterialTheme.motionScheme.defaultEffectsSpec(), label = "border")
    // Until Aura is picked, a ring in its colours slowly circles the Aura card: an invitation, not a default.
    val invite = style == AppStyle.AURA && !isSelected
    Box(modifier) {
    Column(
        Modifier.fillMaxSize().then(if (invite) Modifier.inviteRing(aura, shape) else Modifier).clip(shape)
            .background(MaterialTheme.colorScheme.onSurface.copy(alpha = if (isSelected) 0.08f else 0.03f))
            .border(if (isSelected) 2.dp else 1.dp, border, shape)
            .clickable { haptics.performHapticFeedback(HapticFeedbackType.SegmentTick); Appearance.setStyle(style) }
            .semantics { role = Role.RadioButton; this.selected = isSelected }
            .padding(12.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        StylePreview(style, aura, Modifier.fillMaxWidth().height(140.dp))
        Text(stringResource(if (style == AppStyle.AURA) R.string.style_aura else R.string.style_standard),
            style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
        Text(stringResource(if (style == AppStyle.AURA) R.string.setup_aura_detail else R.string.setup_standard_detail),
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
    }
    // The selection reads from the radio, not only the border: the Aura card's ring is colourful too.
    androidx.compose.material3.RadioButton(selected = isSelected, onClick = null, modifier = Modifier.align(Alignment.TopEnd).padding(14.dp))
    }
}

/** A turning ring in the aura's colours just outside the card (static when animations are off). */
@Composable
private fun Modifier.inviteRing(aura: PresetTheme, shape: RoundedCornerShape): Modifier {
    val still = reduceMotion()
    val spin = rememberInfiniteTransition(label = "ring")
    val angle by spin.animateFloat(0f, 360f, infiniteRepeatable(tween(5_000, easing = LinearEasing)), label = "ringAngle")
    val colors = remember(aura) { (listOf(0, 2, 4, 8).map { aura.colors[it] } + aura.colors[0]).map { it.toArgb() }.toIntArray() }
    val matrix = remember { android.graphics.Matrix() }
    return drawWithContent {
        drawContent()
        val shader = android.graphics.SweepGradient(size.width / 2, size.height / 2, colors, null)
        matrix.setRotate(if (still) 0f else angle, size.width / 2, size.height / 2)
        shader.setLocalMatrix(matrix)
        val stroke = 1.5.dp.toPx()
        val outline = shape.createOutline(size, layoutDirection, this)
        val r = (outline as? androidx.compose.ui.graphics.Outline.Rounded)?.roundRect?.topLeftCornerRadius?.x ?: 0f
        drawRoundRect(androidx.compose.ui.graphics.ShaderBrush(shader), topLeft = androidx.compose.ui.geometry.Offset(stroke / 2, stroke / 2),
            size = androidx.compose.ui.geometry.Size(size.width - stroke, size.height - stroke),
            cornerRadius = androidx.compose.ui.geometry.CornerRadius(r - stroke / 2), style = androidx.compose.ui.graphics.drawscope.Stroke(stroke))
    }
}

@Composable
private fun StylePreview(style: AppStyle, aura: PresetTheme, modifier: Modifier) {
    val dark = isAppDark()
    val shape = RoundedCornerShape(16.dp)
    val ink = if (dark) Color.White else Color.Black
    Box(modifier.clip(shape).border(1.dp, ink.copy(alpha = 0.12f), shape)) {
        if (style == AppStyle.AURA) AppAuraBackground(aura, dark, Appearance.DEFAULT_GLOW)
        else Box(Modifier.fillMaxSize().background(Brush.verticalGradient(
            if (dark) listOf(Color(0xFF333333), Color(0xFF1F1F1F)) else listOf(Color(0xFFF5F5F5), Color(0xFFE0E0E0)))))
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(7.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                repeat(3) { Box(Modifier.weight(1f).height(16.dp).clip(CircleShape).background(ink.copy(alpha = 0.22f))) }
            }
            repeat(3) { i ->
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Box(Modifier.size(9.dp).clip(CircleShape).background(ink.copy(alpha = if (i == 0) 0.85f else 0.3f)))
                    Box(Modifier.height(7.dp).fillMaxWidth(0.75f - i * 0.12f).clip(CircleShape).background(ink.copy(alpha = 0.45f)))
                }
            }
        }
    }
}
