package io.github.janhurn9400.flyeq.ui

import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.os.BatteryManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.List
import androidx.compose.material.icons.automirrored.rounded.MenuBook
import androidx.compose.material.icons.automirrored.rounded.OpenInNew
import androidx.compose.material.icons.automirrored.rounded.Undo
import androidx.compose.material.icons.automirrored.rounded.VolumeDown
import androidx.compose.material.icons.rounded.Battery2Bar
import androidx.compose.material.icons.rounded.Bolt
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.Headphones
import androidx.compose.material.icons.automirrored.rounded.HelpOutline
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.PauseCircle
import androidx.compose.material.icons.rounded.PhoneAndroid
import androidx.compose.material.icons.rounded.RestartAlt
import androidx.compose.material.icons.rounded.SaveAlt
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.ButtonGroupDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilledTonalToggleButton
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RichTooltip
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TooltipAnchorPosition
import androidx.compose.material3.TooltipBox
import androidx.compose.material3.TooltipDefaults
import androidx.compose.material3.rememberTooltipState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.BassFix
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.LogEntry
import io.github.janhurn9400.flyeq.race.MusicLimiterFix
import io.github.janhurn9400.flyeq.race.MusicLimiterReading
import io.github.janhurn9400.flyeq.race.hex
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * The Bass Fix page (Max V3 TB, experimental), behind [BassFixWarning]: everything in one place and in the order it is
 * used. What the headphones hold (read when the page opens), its bytes before and after, the backup, the button that
 * writes (two taps), the log, then Clean Bass. Mirror of FlyEQ/Sources/BassFix/BassFixView.swift.
 */
fun LazyListScope.bassFixPage(model: AppModel, fix: BassFix.State, ready: Boolean, onLog: () -> Unit, onRereadWarning: () -> Unit) {
    val reading = fix.reading
    item(key = "state") { StateSection(model, fix, ready) }
    if (ready && reading != null) {
        item(key = "data") { Section(stringResource(R.string.bf_holds)) { LimiterDataPanel(reading) } }
        if (fix.original != null || fix.cups == MusicLimiterFix.State.UNKNOWN) item(key = "backup") { BackupSection(fix, reading) }
    }
    item(key = "flash") { FlashSection(model, fix, ready) }
    item(key = "log") { LogSection(model, fix, onLog) }
    item(key = "clean") { CleanBassSection(model) }
    item(key = "more") {
        val context = LocalContext.current
        Section(null) {
            Column {
                ListItem(onClick = { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(LIMITER_ANALYSIS_URL))) } },
                    leadingContent = { Icon(Icons.AutoMirrored.Rounded.MenuBook, null) },
                    trailingContent = { Icon(Icons.AutoMirrored.Rounded.OpenInNew, null) },
                    colors = transparentItem()) { Text(stringResource(R.string.bf_how)) }
                ListItem(onClick = onRereadWarning, leadingContent = { Icon(Icons.Rounded.Warning, null) }, colors = transparentItem()) {
                    Text(stringResource(R.string.bf_reread))
                }
            }
        }
    }
}

/** Reads when the page opens or the headphones come back, and keeps the screen on while a write runs. */
@Composable
fun BassFixPageEffects(model: AppModel, fix: BassFix.State, ready: Boolean) {
    val view = LocalView.current
    LaunchedEffect(Unit) { model.bassFix.clearOutcome() }
    LaunchedEffect(ready) { if (ready && model.bassFix.state.value.reading == null) model.bassFix.read() }
    DisposableEffect(fix.isWriting) {
        view.keepScreenOn = fix.isWriting
        onDispose { view.keepScreenOn = false }
    }
}

private class Status(val title: Int, val text: Int, val icon: ImageVector, val tint: Color)

@Composable
private fun status(model: AppModel, fix: BassFix.State, ready: Boolean): Status {
    val quiet = MaterialTheme.colorScheme.onSurfaceVariant
    if (!ready) return Status(R.string.bf_st_offline, R.string.bf_st_offline_d, Icons.Rounded.Headphones, quiet)
    if (fix.isWriting) return Status(R.string.bf_writing, R.string.bf_writing_d, Icons.Rounded.Bolt, AppColor.warn)
    if (fix.readFailed) return Status(R.string.bf_st_failed, R.string.bf_st_failed_d, Icons.Rounded.Warning, AppColor.warn)
    return when (fix.cups) {
        null -> Status(R.string.bf_st_reading, R.string.bf_st_reading_d, Icons.Rounded.MoreHoriz, quiet)
        MusicLimiterFix.State.ORIGINAL -> Status(R.string.bf_st_original, R.string.bf_st_original_d, Icons.AutoMirrored.Rounded.VolumeDown, quiet)
        MusicLimiterFix.State.FIXED -> Status(R.string.bf_st_fixed, R.string.bf_st_fixed_d, Icons.Rounded.CheckCircle, AppColor.good)
        MusicLimiterFix.State.MIXED -> Status(R.string.bf_st_mixed, R.string.bf_st_mixed_d, Icons.Rounded.Warning, AppColor.warn)
        MusicLimiterFix.State.ONE_CUP_MISSING -> Status(R.string.bf_st_missing, R.string.bf_st_missing_d, Icons.Rounded.Warning, AppColor.warn)
        MusicLimiterFix.State.UNKNOWN -> when {
            model.bassFix.brokeOffElsewhere() -> Status(R.string.bf_st_unknown, R.string.bf_st_elsewhere_d, Icons.AutoMirrored.Rounded.HelpOutline, AppColor.warn)
            model.bassFix.canRecover() -> Status(R.string.bf_st_damaged, R.string.bf_st_damaged_d, Icons.Rounded.Warning, AppColor.warn)
            else -> Status(R.string.bf_st_unknown, R.string.bf_st_unknown_d, Icons.AutoMirrored.Rounded.HelpOutline, quiet)
        }
    }
}

@Composable
private fun StateSection(model: AppModel, fix: BassFix.State, ready: Boolean) {
    val s = status(model, fix, ready)
    val scheme = MaterialTheme.motionScheme
    Section(null) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(Modifier.semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                AnimatedContent(s.icon to s.tint, label = "icon", transitionSpec = { popThrough(scheme) }) { (icon, tint) ->
                    Icon(icon, null, Modifier.size(28.dp), tint = tint)
                }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    SwapText(stringResource(s.title), s.title, style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.SemiBold),
                        color = MaterialTheme.colorScheme.onSurface)
                    SwapText(stringResource(s.text), s.text)
                }
            }
            AnimatedVisibility(fix.needsRestart && fix.outcome == null, enter = expandIn(), exit = collapseOut()) {
                NoteRow(Icons.Rounded.RestartAlt, stringResource(R.string.bf_restart))
            }
            if (fix.readFailed && ready) FilledTonalButton(onClick = model.bassFix::read) { Text(stringResource(R.string.bf_try_again)) }
        }
    }
}

@Composable
private fun NoteRow(icon: ImageVector, text: String, tint: Color = MaterialTheme.colorScheme.onSurfaceVariant) {
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(icon, null, Modifier.size(18.dp), tint = tint)
        Text(text, style = MaterialTheme.typography.bodySmall, color = tint)
    }
}

// ---- Backup

@Composable
private fun BackupSection(fix: BassFix.State, reading: MusicLimiterReading) {
    val context = LocalContext.current
    val original = fix.original
    var text by remember { mutableStateOf("") }
    val save = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/plain")) { uri ->
        if (uri != null) runCatching { context.contentResolver.openOutputStream(uri)?.use { it.write(text.toByteArray()) } }
    }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Section(null) {
            ListItem(
                onClick = {
                    text = BassFix.backupText(original ?: reading, known = original != null)
                    save.launch("FlyEQ-Backup-0xE106.txt")
                },
                enabled = !fix.isWriting,
                leadingContent = { Icon(Icons.Rounded.SaveAlt, null) }, colors = transparentItem(),
            ) { Text(stringResource(if (original != null) R.string.bf_save_backup else R.string.bf_save_data)) }
        }
        Footer(stringResource(when {
            original == null -> R.string.bf_save_data_d
            fix.cups == MusicLimiterFix.State.ORIGINAL -> R.string.bf_backup_now
            else -> R.string.bf_backup_back
        }))
    }
}

// ---- Flashing

@OptIn(androidx.compose.material3.ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun FlashSection(model: AppModel, fix: BassFix.State, ready: Boolean) {
    val buds by model.buds.collectAsStateWithLifecycle()
    val context = LocalContext.current
    var music by remember { mutableStateOf(false) }
    // The phone itself is nearly empty and not charging: only a warning, the write takes seconds.
    var phoneLow by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        val battery = context.getSystemService(BatteryManager::class.java)
        while (true) {
            music = model.isMusicPlaying()
            phoneLow = battery != null && !battery.isCharging && battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) in 1..19
            delay(1000)
        }
    }
    // Too little charge to be sure the write gets through. The weaker cup counts; 0 means it reports none, and without
    // a reading it does not stand in the way.
    val batteryLow = buds.battery?.let { b -> listOf(b.left.percent, b.right.percent).any { it in 1..19 } } == true
    val canFix = fix.cups == MusicLimiterFix.State.ORIGINAL || fix.cups == MusicLimiterFix.State.MIXED
    val canGoBack = fix.cups == MusicLimiterFix.State.FIXED || fix.cups == MusicLimiterFix.State.MIXED || model.bassFix.canRecover()
    val done = fix.outcome as? BassFix.Outcome.Done
    if (!fix.isWriting && fix.outcome == null && !(ready && (canFix || canGoBack))) return
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Section(null) {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                if (fix.isWriting) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    LoadingIndicator(Modifier.size(32.dp))
                    Text(stringResource(R.string.bf_writing), style = MaterialTheme.typography.titleSmall)
                }
                if (done != null) {
                    ResultPoint(Icons.Rounded.CheckCircle, if (done.fixed) R.string.bf_done else R.string.bf_done_back, R.string.bf_done_d)
                    if (done.fixed) ResultPoint(Icons.AutoMirrored.Rounded.VolumeDown, R.string.bf_quiet, R.string.bf_quiet_d)
                }
                (fix.outcome as? BassFix.Outcome.Failed)?.let {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Icon(Icons.Rounded.Warning, null, Modifier.size(24.dp), tint = AppColor.warn)
                        Text(it.why, style = MaterialTheme.typography.bodyMedium)
                    }
                }
                // After a write the headphones restart first; the next buttons come with the new connection.
                if (ready && !fix.isWriting && done == null && (canFix || canGoBack)) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        NoteRow(Icons.Rounded.Headphones, stringResource(R.string.bf_pre_on))
                        NoteRow(Icons.Rounded.PhoneAndroid, stringResource(R.string.bf_pre_open))
                        AnimatedVisibility(phoneLow, enter = expandIn(), exit = collapseOut()) { NoteRow(Icons.Rounded.Battery2Bar, stringResource(R.string.bf_pre_phone), AppColor.warn) }
                        AnimatedVisibility(music, enter = expandIn(), exit = collapseOut()) { NoteRow(Icons.Rounded.PauseCircle, stringResource(R.string.bf_pre_music), AppColor.warn) }
                        AnimatedVisibility(batteryLow, enter = expandIn(), exit = collapseOut()) { NoteRow(Icons.Rounded.Battery2Bar, stringResource(R.string.bf_pre_battery), AppColor.warn) }
                    }
                    if (canFix) FlashButton(if (fix.cups == MusicLimiterFix.State.MIXED) R.string.bf_finish else R.string.bf_flash, R.string.bf_flash_confirm,
                        R.string.bf_flash_note, Icons.Rounded.Bolt, Color(0xFFCC2426), Color.White, !batteryLow) { model.bassFix.write(true) }
                    if (canGoBack) FlashButton(R.string.bf_restore, R.string.bf_restore_confirm, R.string.bf_restore_note, Icons.AutoMirrored.Rounded.Undo,
                        MaterialTheme.colorScheme.primary, MaterialTheme.colorScheme.onPrimary, !batteryLow) { model.bassFix.write(false) }
                }
            }
        }
        Footer(stringResource(R.string.bf_flash_footer))
    }
}

@Composable
private fun ResultPoint(icon: ImageVector, title: Int, text: Int) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Icon(icon, null, Modifier.size(24.dp), tint = MaterialTheme.colorScheme.primary)
        Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(stringResource(title), style = MaterialTheme.typography.titleSmall)
            Text(stringResource(text), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

/**
 * Writing takes two taps on the same button: small and quiet first, then it grows into a wide coloured one that says what
 * the second tap does. It shrinks back by itself when nothing follows. A control of its own because no Material button
 * asks twice in place; it protects the user.
 */
@Composable
private fun FlashButton(title: Int, confirm: Int, note: Int, icon: ImageVector, color: Color, onColor: Color, enabled: Boolean, action: () -> Unit) {
    var armed by remember { mutableStateOf(false) }
    var armedAt by remember { mutableStateOf(0L) }
    val haptics = LocalHapticFeedback.current
    val scheme = MaterialTheme.motionScheme
    LaunchedEffect(enabled) { if (!enabled) armed = false }
    LaunchedEffect(armed) { if (armed) { haptics.performHapticFeedback(HapticFeedbackType.LongPress); delay(10_000); armed = false } }
    val fill by animateColorAsState(if (armed) color else MaterialTheme.colorScheme.surfaceContainerHighest, scheme.defaultEffectsSpec(), label = "fill")
    val ink by animateColorAsState(if (armed) onColor else MaterialTheme.colorScheme.onSurface, scheme.defaultEffectsSpec(), label = "ink")
    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(Modifier.heightIn(min = 60.dp), contentAlignment = Alignment.Center) {
            Surface(
                onClick = {
                    val now = android.os.SystemClock.elapsedRealtime()
                    // A double tap is not two decisions.
                    if (!armed) { armedAt = now; armed = true } else if (now - armedAt > 600) { armed = false; action() }
                },
                enabled = enabled, shape = CircleShape, color = fill, contentColor = ink, modifier = Modifier.alpha(if (enabled) 1f else 0.45f),
            ) {
                // One text leaves before the other comes, so they are never read on top of each other.
                AnimatedContent(armed, contentAlignment = Alignment.Center, label = "flash", transitionSpec = {
                    fadeIn(tween(200, delayMillis = 140)) togetherWith fadeOut(tween(120)) using SizeTransform(clip = false) { _, _ -> scheme.defaultSpatialSpec() }
                }) { on ->
                    Row(if (on) Modifier.fillMaxWidth().height(60.dp) else Modifier.height(40.dp).padding(horizontal = 20.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
                        Icon(if (on) Icons.Rounded.Warning else icon, null, Modifier.size(if (on) 24.dp else 18.dp))
                        Text(stringResource(if (on) confirm else title), maxLines = 1,
                            style = if (on) MaterialTheme.typography.titleMedium else MaterialTheme.typography.labelLarge, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }
        AnimatedContent(armed, contentAlignment = Alignment.TopCenter, label = "note", transitionSpec = {
            fadeIn(tween(200, delayMillis = 140)) togetherWith fadeOut(tween(120))
        }) { on ->
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Text(stringResource(if (on) note else R.string.bf_first_tap), textAlign = TextAlign.Center,
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                if (on) TextButton(onClick = { armed = false }) { Text(stringResource(R.string.cancel)) }
            }
        }
    }
}

// ---- The bytes

/** A few choices side by side, as everywhere in the app. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun <T> Segments(options: List<Pair<T, String>>, selected: T, enabled: Boolean = true, onPick: (T) -> Unit) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(ButtonGroupDefaults.ConnectedSpaceBetween)) {
        options.forEachIndexed { i, (value, label) ->
            FilledTonalToggleButton(
                checked = value == selected, onCheckedChange = { onPick(value) }, enabled = enabled,
                shapes = when (i) {
                    0 -> ButtonGroupDefaults.connectedLeadingButtonShapes()
                    options.lastIndex -> ButtonGroupDefaults.connectedTrailingButtonShapes()
                    else -> ButtonGroupDefaults.connectedMiddleButtonShapes()
                },
                contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 6.dp),
                modifier = Modifier.weight(1f),
            ) { Text(label, maxLines = 1, softWrap = false, style = MaterialTheme.typography.labelMedium) }
        }
    }
}

/**
 * All 960 bytes of the headphones' music limiter (`0xE106`) as they were read, in a box to scroll through, and a second tab
 * with what the write would make of them. The bytes that change are coloured; a tap says what they do.
 */
@Composable
private fun LimiterDataPanel(reading: MusicLimiterReading) {
    var secondCup by remember { mutableStateOf(false) }
    // The other version instead of what is on the headphones; after a write the tabs start again.
    var other by remember(reading) { mutableStateOf(false) }
    val value = (if (secondCup) reading.partner else null) ?: reading.agent
    val versions = remember(value) { MusicLimiterFix.versions(value) }
    val holdsFix = versions?.fixed?.contentEquals(value) == true
    val showsFix = holdsFix != other
    val shown = versions?.let { if (showsFix) it.fixed else it.original } ?: value
    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (versions != null) Segments(listOf(false to stringResource(R.string.ld_on),
            true to stringResource(if (holdsFix) R.string.ld_factory else R.string.ld_fix)), other) { other = it }
        // A fixed height, so the box scrolls on its own inside the page.
        LazyColumn(Modifier.fillMaxWidth().height(250.dp).clip(RoundedCornerShape(16.dp)).background(MaterialTheme.colorScheme.surfaceContainerHighest),
            contentPadding = androidx.compose.foundation.layout.PaddingValues(10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            items((0 until shown.size step 8).toList()) { row ->
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("%03X".format(row), style = MaterialTheme.typography.bodySmall, fontFamily = FontFamily.Monospace,
                        color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f))
                    for (at in row until minOf(row + 8, shown.size) step 4) {
                        val bytes = shown.copyOfRange(at, minOf(at + 4, shown.size)).hex()
                        val field = if (versions == null) null else MusicLimiterFix.fields.firstOrNull { it.offset == at }
                        if (field != null && versions != null) LevelBytes(field, bytes, versions, showsFix)
                        else Text(bytes, Modifier.padding(5.dp, 3.dp), style = MaterialTheme.typography.bodySmall, fontFamily = FontFamily.Monospace,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
        }
        if (reading.partner != null) Segments(listOf(false to stringResource(R.string.ld_cup1), true to stringResource(R.string.ld_cup2)), secondCup) { secondCup = it }
        val note = if (versions == null) R.string.ld_unknown else if (other) R.string.ld_calc else R.string.ld_read
        SwapText(if (versions == null) stringResource(note) else stringResource(note, value.size), note)
    }
}

/** One level the fix changes: coloured, with its explanation in Material's rich tooltip. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun LevelBytes(field: MusicLimiterFix.Field, bytes: String, versions: MusicLimiterFix.Versions, fixed: Boolean) {
    val state = rememberTooltipState(isPersistent = true)
    val scope = rememberCoroutineScope()
    val (title, text) = when (field.role) {
        MusicLimiterFix.Role.THRESHOLD -> R.string.ld_threshold to R.string.ld_threshold_d
        MusicLimiterFix.Role.OUTPUT -> R.string.ld_output to R.string.ld_output_d
        MusicLimiterFix.Role.UNDECODED -> R.string.ld_other to R.string.ld_other_d
    }
    fun level(v: ByteArray) = java.text.DecimalFormat("0.#").format(field.levelDB(v) ?: 0.0).replace("-", "−") + " dB"
    fun hexOf(v: ByteArray) = v.copyOfRange(field.offset, field.offset + 4).hex()
    TooltipBox(
        positionProvider = TooltipDefaults.rememberTooltipPositionProvider(TooltipAnchorPosition.Above), state = state,
        tooltip = {
            RichTooltip(title = { Text(stringResource(title)) }) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text("${level(versions.original)}  →  ${level(versions.fixed)}", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                    Text(stringResource(text), style = MaterialTheme.typography.bodySmall)
                    Text("0x%02X  %s  →  %s".format(field.offset, hexOf(versions.original), hexOf(versions.fixed)),
                        style = MaterialTheme.typography.labelSmall, fontFamily = FontFamily.Monospace)
                }
            }
        },
    ) {
        val tint by animateColorAsState(if (fixed) AppColor.good else AppColor.warn, MaterialTheme.motionScheme.defaultEffectsSpec(), label = "level")
        SwapText(bytes, bytes, Modifier.clip(RoundedCornerShape(7.dp)).background(tint.copy(alpha = 0.35f)).clickable { scope.launch { state.show() } }.padding(5.dp, 3.dp),
            style = MaterialTheme.typography.bodySmall.copy(fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold), color = LocalContentColor.current, maxLines = 1)
    }
}

// ---- Log

private val logTime = SimpleDateFormat("HH:mm:ss", Locale.ROOT)

private fun line(e: LogEntry, compact: Boolean) = if (compact) "${logTime.format(Date(e.time))}  ${e.text}"
    else "${logTime.format(Date(e.time))} ${e.direction.name.lowercase()} ${e.text}" + if (e.bytes.isEmpty()) "" else "\n    ${e.bytes.hex()}"

@Composable
private fun LogLine(e: LogEntry, compact: Boolean) = Text(line(e, compact), style = MaterialTheme.typography.labelSmall, fontFamily = FontFamily.Monospace,
    maxLines = if (compact) 2 else Int.MAX_VALUE,
    color = if (e.direction == LogEntry.Direction.INFO) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant)

@Composable
private fun LogSection(model: AppModel, fix: BassFix.State, onLog: () -> Unit) {
    val session by model.log.collectAsStateWithLifecycle()
    val entries = remember(fix.steps, session) { BassFix.log(fix.steps, session, everything = false) }
    val list = rememberLazyListState()
    LaunchedEffect(entries.size) { if (entries.isNotEmpty()) list.scrollToItem(entries.lastIndex) }
    Section(stringResource(R.string.bf_log)) {
        Column {
            Box(Modifier.padding(16.dp, 16.dp, 16.dp, 4.dp).fillMaxWidth().height(130.dp).clip(RoundedCornerShape(16.dp))
                .background(MaterialTheme.colorScheme.surfaceContainerHighest), contentAlignment = Alignment.Center) {
                if (entries.isEmpty()) Text(stringResource(R.string.bf_log_empty), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                LazyColumn(Modifier.matchParentSize(), list, contentPadding = androidx.compose.foundation.layout.PaddingValues(10.dp),
                    verticalArrangement = Arrangement.spacedBy(5.dp)) { items(entries, key = { it.id }) { LogLine(it, compact = true) } }
            }
            ListItem(onClick = onLog, leadingContent = { Icon(Icons.AutoMirrored.Rounded.List, null) },
                trailingContent = { Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null) }, colors = transparentItem()) {
                Text(stringResource(R.string.bf_log_full))
            }
        }
    }
}

/** The fix's own steps and frames, or everything FlyEQ sent and received, to read along and copy. */
fun LazyListScope.limiterLogPage(entries: List<LogEntry>, everything: Boolean, onEverything: (Boolean) -> Unit) {
    item { Segments(listOf(false to stringResource(R.string.bf_log_fix), true to stringResource(R.string.bf_log_all)), everything, onPick = onEverything) }
    if (entries.isEmpty()) item {
        Column(Modifier.fillMaxWidth().padding(top = 80.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(stringResource(R.string.bf_log_none), style = MaterialTheme.typography.titleMedium)
            Text(stringResource(R.string.bf_log_empty), color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    } else {
        item {
            val clipboard = LocalClipboard.current
            val scope = rememberCoroutineScope()
            var copied by remember(everything, entries.size) { mutableStateOf(false) }
            FilledTonalButton(onClick = {
                scope.launch {
                    clipboard.setClipEntry(ClipEntry(ClipData.newPlainText("FlyEQ log", entries.joinToString("\n") { line(it, false) })))
                    copied = true
                }
            }) {
                val scheme = MaterialTheme.motionScheme
                AnimatedContent(copied, label = "copied", transitionSpec = { popThrough(scheme) }) { Icon(if (it) Icons.Rounded.Check else Icons.Rounded.ContentCopy, null, Modifier.size(18.dp)) }
                SwapText(stringResource(if (copied) R.string.bf_copied else R.string.bf_copy), copied, Modifier.padding(start = 8.dp),
                    style = MaterialTheme.typography.labelLarge, color = LocalContentColor.current)
            }
        }
        items(entries, key = { it.id }) { SelectionContainer { LogLine(it, compact = false) } }
    }
}
