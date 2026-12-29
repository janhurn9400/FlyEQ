package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.animateContentSize
import androidx.compose.material.icons.rounded.Earbuds
import androidx.compose.foundation.selection.toggleable
import io.github.janhurn9400.flyeq.race.CloneModels
import io.github.janhurn9400.flyeq.flyEQUpdater
import io.github.janhurn9400.flyeq.cloneModelKey
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.togetherWith
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Bolt
import androidx.compose.material.icons.rounded.Hearing
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.NoiseAware
import androidx.compose.material.icons.rounded.NoiseControlOff
import androidx.compose.material.icons.rounded.Science
import androidx.compose.material.icons.rounded.UnfoldMore
import androidx.compose.material3.ButtonGroupDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularWavyProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.MaterialShapes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ProvideTextStyle
import androidx.compose.material3.MediumFlexibleTopAppBar
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.ToggleButton
import androidx.compose.material3.FilledTonalToggleButton
import androidx.compose.material3.ToggleButtonDefaults
import androidx.compose.material3.WavyProgressIndicatorDefaults
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.PullToRefreshDefaults
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material3.toShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.Connection
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.ANCFilter
import io.github.janhurn9400.flyeq.race.Battery
import io.github.janhurn9400.flyeq.race.BudsOption
import io.github.janhurn9400.flyeq.race.BudsState
import io.github.janhurn9400.flyeq.race.Level
import io.github.janhurn9400.flyeq.race.NoiseControl
import io.github.janhurn9400.flyeq.race.WriteAccess

/** Quick settings: connection, battery, noise control and the most used switches (as the iPhone "Overview"). */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun OverviewScreen(model: AppModel, padding: PaddingValues, onRequestPermission: () -> Unit, onBattery: () -> Unit, onExperimental: () -> Unit,
                   bottomInset: androidx.compose.ui.unit.Dp = 0.dp) {
    val buds by model.buds.collectAsStateWithLifecycle()
    val connection by model.connection.collectAsStateWithLifecycle()
    val shows by model.showsConnected.collectAsStateWithLifecycle()
    val newEarbuds by model.newEarbuds.collectAsStateWithLifecycle()
    val connectedID by model.connectedProfileID.collectAsStateWithLifecycle()
    // The connected earbuds' controls only for their own profile (another profile shown, or new earbuds not added).
    val otherShown = newEarbuds != null || (connectedID != null && !shows)
    val profiles by model.profiles.collectAsStateWithLifecycle()
    val noEarbuds = profiles.isEmpty() && newEarbuds == null && connection !is Connection.Ready
    val suggestsFix = suggestsBassFix(model)
    val updater = androidx.compose.ui.platform.LocalContext.current.flyEQUpdater
    val update by updater.state.collectAsStateWithLifecycle()
    val skipped by updater.dismissed.collectAsStateWithLifecycle()
    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    var refreshing by remember { mutableStateOf(false) }
    LaunchedEffect(refreshing) {
        if (refreshing) {
            model.refresh()
            kotlinx.coroutines.delay(700)
            refreshing = false
        }
    }

    Column(Modifier.fillMaxSize().padding(bottom = padding.calculateBottomPadding()).nestedScroll(scroll.nestedScrollConnection)) {
        MediumFlexibleTopAppBar(
            colors = barColors(),
            title = { Text(stringResource(R.string.app_name)) },
            actions = {
                if (model.isDemo && !io.github.janhurn9400.flyeq.DemoMode.screenshots) {
                    Text(stringResource(R.string.demo_badge), style = MaterialTheme.typography.labelLarge,
                        color = MaterialTheme.colorScheme.tertiary, modifier = Modifier.padding(end = 4.dp))
                }
            },
            scrollBehavior = scroll,
        )
        val pull = rememberPullToRefreshState()
        PullToRefreshBox(
            isRefreshing = refreshing, onRefresh = { refreshing = true }, modifier = Modifier.fillMaxSize(), state = pull,
            // Expressive pull indicator: the morphing loading shape instead of the spinner.
            indicator = { PullToRefreshDefaults.LoadingIndicator(pull, refreshing, Modifier.align(Alignment.TopCenter)) },
        ) {
            LazyColumn(
                contentPadding = PaddingValues(16.dp, 4.dp, 16.dp, 24.dp + bottomInset),
                verticalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxSize().fadesUnderBar(scroll),
            ) {
                if (showsUpdate(update, skipped, includeDismissed = false)) item { UpdateCard(updater) }
                item { StatusCard(model, connection, buds, onRequestPermission) }
                if (newEarbuds != null) item { NewEarbudsCard(model) }
                if (otherShown && newEarbuds == null) item { OtherProfileCard(model) }
                if (suggestsFix) item(key = "bass-fix") { BassFixSuggestion(model, onExperimental, Modifier.animateItem()) }
                // No profile and no earbuds yet: what to do, instead of empty controls.
                if (noEarbuds) item { NoEarbudsCard() }
                if (!otherShown && !noEarbuds) item {
                    Section(stringResource(R.string.section_battery)) {
                        BatteryRow(buds.battery, model.isHeadphones(), !model.isBES(buds), rememberBudsColor(model))
                        BatteryRemainingRow(model, onBattery)
                    }
                }
                if (!otherShown && !noEarbuds) item { NoiseSection(model, buds) }
                if (!otherShown && !noEarbuds) item {
                    Section(null) {
                        OptionSwitch(model, buds, BudsOption.GAME_MODE, R.string.option_game_mode)
                    }
                }
            }
        }
    }
}

@Composable
fun statusText(c: Connection, buds: BudsState): String = when (c) {
    Connection.Starting -> stringResource(R.string.status_starting)
    Connection.NoPermission -> stringResource(R.string.status_no_permission)
    Connection.BluetoothOff -> stringResource(R.string.status_bluetooth_off)
    Connection.Unsupported -> stringResource(R.string.status_unsupported)
    Connection.Searching -> stringResource(R.string.status_searching)
    is Connection.Connecting -> stringResource(R.string.status_connecting)
    is Connection.Ready -> if (buds.isSilent) stringResource(R.string.status_no_answer)
        else buds.chip?.let { stringResource(R.string.status_connected_chip, it.shortName) }
            ?: stringResource(R.string.status_connected)
    is Connection.Reconnecting -> stringResource(R.string.status_reconnecting)
}

/** No earbuds were added yet (iOS: NoEarbudsCard). */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun NoEarbudsCard() {
    Card(shape = cardShape, colors = CardDefaults.cardColors(containerColor = paneColor())) {
        Column(Modifier.fillMaxWidth().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.size(64.dp).clip(MaterialShapes.Cookie9Sided.toShape()).background(MaterialTheme.colorScheme.primaryContainer),
                contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.Earbuds, null, Modifier.size(30.dp), tint = MaterialTheme.colorScheme.onPrimaryContainer)
            }
            Text(stringResource(R.string.setup_earbuds), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(stringResource(R.string.no_earbuds_detail), style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        }
    }
}

/** Earbuds in a Material shape; it turns slowly and a loading indicator morphs beside it while not connected. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun StatusCard(model: AppModel, c: Connection, buds: BudsState, onRequestPermission: () -> Unit) {
    val shows by model.showsConnected.collectAsStateWithLifecycle()
    val profiles by model.profiles.collectAsStateWithLifecycle()
    val current by model.currentProfileID.collectAsStateWithLifecycle()
    val newEarbuds by model.newEarbuds.collectAsStateWithLifecycle()
    // Ready for the profile shown; another profile or new earbuds before "Add" read as not connected here.
    val ready = c is Connection.Ready && shows
    val profileName = profiles.firstOrNull { it.id == current }?.name
    val name = profileName ?: when (c) {
        is Connection.Ready -> c.name
        is Connection.Connecting -> c.name
        is Connection.Reconnecting -> c.name
        else -> stringResource(R.string.earbuds)
    }
    // Earbuds that answer nothing are not recognised either, but the hint says what to do.
    val connectedID by model.connectedProfileID.collectAsStateWithLifecycle()
    // Linked, but still reading which earbuds these are.
    val resolving = c is Connection.Ready && !buds.isSilent && newEarbuds == null && connectedID == null
    val offline = c is Connection.Ready && !shows && !resolving && !buds.isSilent && (newEarbuds != null || profileName != null)
    val status = if (resolving) stringResource(R.string.status_connecting) else if (offline || (profileName != null && c !is Connection.Ready && c !is Connection.Connecting)) offlineStatus(model) else statusText(c, buds)
    val spin = rememberInfiniteTransition(label = "spin")
    val angle by spin.animateFloat(0f, 360f, infiniteRepeatable(tween(12_000, easing = LinearEasing)), label = "angle")
    val settle by animateFloatAsState(if (ready) 0f else 1f, MaterialTheme.motionScheme.slowSpatialSpec(), label = "settle")

    Card(shape = cardShape, colors = CardDefaults.cardColors(containerColor = paneColor())) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                Box(contentAlignment = Alignment.Center) {
                    Box(
                        Modifier.size(52.dp).rotate(angle * settle)
                            .clip(MaterialShapes.Cookie9Sided.toShape())
                            .background(if (ready) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainerHighest),
                    )
                    Icon(budsIcon(model), null, Modifier.size(26.dp),
                        tint = if (ready) MaterialTheme.colorScheme.onPrimaryContainer else MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Column(Modifier.weight(1f)) {
                    if (profiles.isEmpty()) {
                        Text(name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, maxLines = 1)
                    } else {
                        ProfileMenu(model) { open ->
                            TextButton(onClick = open, contentPadding = PaddingValues(0.dp)) {
                                Text(name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, maxLines = 1,
                                    color = MaterialTheme.colorScheme.onSurface)
                                Icon(Icons.Rounded.UnfoldMore, null, Modifier.size(18.dp),
                                    tint = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                        }
                    }
                    SwapText(status, status, style = MaterialTheme.typography.bodyMedium)
                }
                AnimatedVisibility(c is Connection.Connecting || c is Connection.Searching || c is Connection.Reconnecting || c == Connection.Starting,
                    enter = popIn(), exit = popOut()) {
                    LoadingIndicator(Modifier.size(40.dp))
                }
            }
            val connected by model.connectedBuds.collectAsStateWithLifecycle()
            if (!offline && !resolving) Hint(model, c, connected, onRequestPermission)
        }
    }
}

@Composable
private fun Hint(model: AppModel, c: Connection, buds: BudsState, onRequestPermission: () -> Unit) {
    val chip = buds.chip
    val needsScan by model.needsScanPermission.collectAsStateWithLifecycle()
    val (icon, text) = when {
        c is Connection.Ready && buds.isSilent -> null to stringResource(if (model.linkIsBES) R.string.bes_no_answer else R.string.hint_no_answer)
        c is Connection.Ready && buds.chipUnknown -> Icons.Rounded.Lock to stringResource(R.string.notice_read_only_unknown)
        c is Connection.Ready && chip != null && buds.writeAccess == WriteAccess.READ_ONLY ->
            Icons.Rounded.Lock to stringResource(R.string.notice_read_only, chip.shortName)
        c is Connection.Ready && buds.isBES -> Icons.Rounded.Science to stringResource(R.string.bes_notice)
        c is Connection.Ready && chip != null && buds.writeAccess == WriteAccess.EXPERIMENTAL && !model.modelHasLiveEQ() ->
            Icons.Rounded.Science to stringResource(R.string.notice_experimental, chip.shortName)
        c == Connection.NoPermission -> null to stringResource(R.string.hint_permission)
        c == Connection.BluetoothOff -> null to stringResource(R.string.hint_bluetooth_off)
        needsScan && c !is Connection.Ready -> null to stringResource(R.string.bes_scan_permission)
        c == Connection.Searching || c is Connection.Reconnecting -> null to stringResource(R.string.hint_searching)
        else -> null to null
    }
    if (text != null) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        if (icon != null) Icon(icon, null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.tertiary)
        Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    if (c == Connection.NoPermission || (needsScan && c !is Connection.Ready)) {
        FilledTonalButton(onClick = onRequestPermission) { Text(stringResource(R.string.allow)) }
    }
    // Earbuds without RACE are never found: offer a read-only report on what the phone knows about them.
    val offersUnknown by model.offersUnknownReport.collectAsStateWithLifecycle()
    if (offersUnknown && c !is Connection.Ready) UnknownDevicesOffer(model)
    // Which model these are, only while that is open; Settings › About These Earbuds always has the picker.
    val other = c is Connection.Ready && !buds.isSilent && buds.writeAccess != WriteAccess.VERIFIED
    val picked by model.cloneModels.collectAsStateWithLifecycle()
    val shownBuds by model.buds.collectAsStateWithLifecycle()
    val shows by model.showsConnected.collectAsStateWithLifecycle()
    val asks = other && remember(picked, buds, shownBuds) { model.modelQuestion() } != null
    val key = cloneModelKey(buds.chip?.name)
    if (key != null) AnimatedVisibility(asks, enter = expandIn(), exit = collapseOut()) {
        ModelPicker(model, key, CloneModels.candidates(buds.chip?.name), model.detectedModel())
    }
    // Earbuds without full support: a read-only report helps to unlock them (GitHub issue).
    if (other && !remember(picked, buds, shownBuds, shows) { model.modelHasLiveEQ() }) {
        val export = rememberDiagnosticsExport(model)
        FilledTonalButton(onClick = export.start, enabled = !export.reading) {
            Text(stringResource(if (export.reading) R.string.diagnostics_reading else R.string.diagnostics_export))
        }
    }
}

/** A titled card (the Android counterpart of an inset-grouped list section). */
@Composable
fun Section(title: String?, animated: Boolean = false, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (title != null) {
            Text(title, style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.primary,
                modifier = Modifier.padding(start = 4.dp))
        }
        // animated: rows come and go in this list.
        SegmentedColumn(if (animated) Modifier.fillMaxWidth().animateContentSize(MaterialTheme.motionScheme.defaultSpatialSpec()) else Modifier.fillMaxWidth(),
            content = content)
    }
}

@Composable
private fun BatteryRow(battery: Battery?, headphones: Boolean, showsLid: Boolean, color: io.github.janhurn9400.flyeq.race.HeadsetColor?) {
    Row(Modifier.fillMaxWidth().padding(vertical = 16.dp, horizontal = 8.dp), horizontalArrangement = Arrangement.SpaceEvenly) {
        if (headphones) {
            // Over-ear headphones report their one battery in the right slot (Max V3 TB, checked against macOS).
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                AnimatedVisibility(color != null, enter = popIn(), exit = popOut()) {
                    // As tall as the ring next to it.
                    if (color != null) HeadphonesPicture(color, Modifier.size(62.dp, 68.dp))
                }
                BatteryGauge(stringResource(R.string.battery_headphones), battery?.right, null)
            }
        } else {
            BatteryGauge(stringResource(R.string.battery_left), battery?.left, null)
            BatteryGauge(stringResource(R.string.battery_right), battery?.right, null)
            BatteryGauge(stringResource(R.string.battery_case), battery?.case,
                battery?.takeIf { showsLid }?.let { stringResource(if (it.lidOpen) R.string.lid_open else R.string.lid_closed) })
        }
    }
}

/** Ring with the percentage inside; while charging it turns wavy (Material 3 Expressive) and shows a bolt. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun BatteryGauge(label: String, level: Level?, detail: String?) {
    val progress by animateFloatAsState((level?.percent ?: 0) / 100f, MaterialTheme.motionScheme.defaultSpatialSpec(), label = "battery")
    val charging = level?.charging == true
    val value = level?.let {
        stringResource(if (it.charging) R.string.battery_value_charging else R.string.battery_value, it.percent)
    } ?: stringResource(R.string.unknown)
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = Modifier.width(96.dp).semantics(mergeDescendants = true) {
            contentDescription = label
            stateDescription = value
        },
    ) {
        Box(contentAlignment = Alignment.Center) {
            CircularWavyProgressIndicator(
                progress = { progress },
                modifier = Modifier.size(68.dp),
                color = level?.let { AppColor.battery(it.percent) } ?: MaterialTheme.colorScheme.outline,
                // The wave means "charging" (and travels); otherwise a smooth ring at any level. The default
                // flattens only below 10 % / above 95 %, which looked random after switching tabs.
                amplitude = { if (charging) 1f else 0f },
                waveSpeed = if (charging) WavyProgressIndicatorDefaults.CircularWavelength else 0.dp,
            )
            // The digits roll in the direction of the change: up while charging, down while playing.
            val scheme = MaterialTheme.motionScheme
            androidx.compose.animation.AnimatedContent(level?.percent, label = "percent", transitionSpec = {
                val up = (targetState ?: 0) > (initialState ?: 0)
                (androidx.compose.animation.slideInVertically(scheme.fastSpatialSpec()) { if (up) it else -it } +
                    fadeIn(scheme.fastEffectsSpec())) togetherWith
                    (androidx.compose.animation.slideOutVertically(scheme.fastSpatialSpec()) { if (up) -it else it } +
                        fadeOut(scheme.fastEffectsSpec()))
            }) { percent ->
                Text(percent?.toString() ?: "–", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            }
            androidx.compose.animation.AnimatedVisibility(level?.charging == true, Modifier.align(Alignment.TopEnd),
                enter = popIn(), exit = popOut()) {
                // The bolt breathes gently while charging (still with "Remove animations").
                val still = animationsOff()
                val breath = if (still) null else androidx.compose.animation.core.rememberInfiniteTransition(label = "bolt")
                    .animateFloat(1f, 0.55f, infiniteRepeatable(tween(1400), RepeatMode.Reverse), label = "breath")
                Surface(shape = CircleShape, color = MaterialTheme.colorScheme.secondaryContainer) {
                    Icon(Icons.Rounded.Bolt, null, Modifier.padding(2.dp).size(14.dp)
                        .graphicsLayer { alpha = breath?.value ?: 1f }, tint = AppColor.good)
                }
            }
        }
        Spacer(Modifier.height(6.dp))
        Text(detail?.let { "$label · $it" } ?: label, style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

fun NoiseControl.icon(): ImageVector = when (this) {
    NoiseControl.OFF -> Icons.Rounded.NoiseControlOff
    NoiseControl.ANC -> Icons.Rounded.NoiseAware
    NoiseControl.TRANSPARENCY -> Icons.Rounded.Hearing
    NoiseControl.ADAPTIVE -> Icons.Rounded.AutoAwesome
}

fun NoiseControl.title(): Int = when (this) {
    NoiseControl.OFF -> R.string.noise_off
    NoiseControl.ANC -> R.string.noise_anc
    NoiseControl.TRANSPARENCY -> R.string.noise_transparency
    NoiseControl.ADAPTIVE -> R.string.noise_adaptive
}

fun ANCFilter.title(): Int = when (this) {
    ANCFilter.TRAFFIC -> R.string.anc_traffic
    ANCFilter.INDOOR -> R.string.anc_indoor
    ANCFilter.MEDITATION -> R.string.anc_meditation
}

/** Noise control as a connected button group; the ANC filter appears below while ANC is on. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun NoiseSection(model: AppModel, buds: BudsState) {
    val pending by model.pendingNoise.collectAsStateWithLifecycle()
    val pendingOption by model.pendingOption.collectAsStateWithLifecycle()
    val current = pending ?: buds.noiseControl
    val enabled = model.canSetNoise(buds)
    val haptics = LocalHapticFeedback.current
    LaunchedEffect(buds.noiseControl) { if (buds.noiseControl != null) haptics.performHapticFeedback(HapticFeedbackType.SegmentTick) }

    Section(stringResource(R.string.section_noise)) {
        Column(Modifier.padding(vertical = 12.dp)) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(ButtonGroupDefaults.ConnectedSpaceBetween),
            ) {
                val all = model.noiseModes()
                all.forEachIndexed { i, mode ->
                    ToggleButton(
                        checked = current == mode,
                        onCheckedChange = { model.setNoise(mode) },
                        enabled = enabled,
                        shapes = when (i) {
                            0 -> ButtonGroupDefaults.connectedLeadingButtonShapes()
                            all.lastIndex -> ButtonGroupDefaults.connectedTrailingButtonShapes()
                            else -> ButtonGroupDefaults.connectedMiddleButtonShapes()
                        },
                        colors = ToggleButtonDefaults.colors(
                            containerColor = MaterialTheme.colorScheme.surfaceContainerHighest,
                            contentColor = MaterialTheme.colorScheme.onSurfaceVariant,
                        ),
                        modifier = Modifier.weight(1f).height(56.dp),
                        contentPadding = PaddingValues(0.dp),
                    ) {
                        Icon(mode.icon(), contentDescription = stringResource(mode.title()))
                    }
                }
            }
            SwapText(current?.let { stringResource(it.title()) } ?: "–", current,
                Modifier.align(Alignment.CenterHorizontally).padding(top = 8.dp), style = MaterialTheme.typography.labelLarge)
            AnimatedVisibility(current == NoiseControl.ANC && model.optionShown(BudsOption.ANC_FILTER), enter = expandIn(), exit = collapseOut()) {
                Column(Modifier.padding(top = 8.dp)) {
                    Row(Modifier.padding(start = 16.dp, top = 4.dp, bottom = 8.dp)) {
                        ProvideTextStyle(MaterialTheme.typography.titleSmall) {
                            OptionTitle(BudsOption.ANC_FILTER, R.string.option_anc_filter, isSaved(model, BudsOption.ANC_FILTER))
                        }
                    }
                    val filter = model.shownValue(BudsOption.ANC_FILTER, buds, pendingOption)?.let(ANCFilter::of)
                    val canFilter = model.optionWritable(BudsOption.ANC_FILTER, buds)
                    Row(
                        Modifier.fillMaxWidth().padding(horizontal = 12.dp),
                        horizontalArrangement = Arrangement.spacedBy(ButtonGroupDefaults.ConnectedSpaceBetween),
                    ) {
                        ANCFilter.entries.forEachIndexed { i, f ->
                            FilledTonalToggleButton(
                                checked = filter == f,
                                onCheckedChange = { haptics.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.SegmentTick); model.setOption(BudsOption.ANC_FILTER, f.raw) },
                                enabled = canFilter,
                                shapes = when (i) {
                                    0 -> ButtonGroupDefaults.connectedLeadingButtonShapes()
                                    ANCFilter.entries.lastIndex -> ButtonGroupDefaults.connectedTrailingButtonShapes()
                                    else -> ButtonGroupDefaults.connectedMiddleButtonShapes()
                                },
                                modifier = Modifier.weight(1f),
                            ) { Text(stringResource(f.title()), maxLines = 1) }
                        }
                    }
                }
            }
            Spacer(Modifier.height(4.dp))
            OptionSwitch(model, buds, BudsOption.CONVERSATION_AWARENESS, R.string.option_conversation)
        }
    }
}

/** An on/off setting as a list row with a switch; disabled while another setting is being written. */
@Composable
fun OptionSwitch(model: AppModel, buds: BudsState, option: BudsOption, title: Int, detail: Int? = null) {
    val pending by model.pendingOption.collectAsStateWithLifecycle()
    val shown = model.shownValue(option, buds, pending)
    val on = shown?.let { it == option.onValue }
    // Connected but the buds report no known value (e.g. FF): the function is missing, so the row is hidden.
    if (buds.isReady && buds.settings?.value(option)?.let { it in option.values } != true) return
    if (!model.optionShown(option)) return // not on this model (e.g. conversation awareness on the Max V3 TB)
    val enabled = model.optionWritable(option, buds) && on != null
    val haptics = androidx.compose.ui.platform.LocalHapticFeedback.current
    ListItem(
        supportingContent = detail?.let { { Text(stringResource(it)) } },
        trailingContent = {
            // The row is the control (as in the system settings): the switch only shows the state.
            Switch(
                checked = on == true,
                onCheckedChange = null,
                enabled = enabled,
            )
        },
        colors = ListItemDefaults.colors(containerColor = androidx.compose.ui.graphics.Color.Transparent),
        modifier = Modifier.toggleable(value = on == true, enabled = enabled, role = androidx.compose.ui.semantics.Role.Switch) { v ->
            haptics.performHapticFeedback(if (v) androidx.compose.ui.hapticfeedback.HapticFeedbackType.ToggleOn else androidx.compose.ui.hapticfeedback.HapticFeedbackType.ToggleOff)
            model.setOption(option, if (v) option.onValue!! else option.offValue!!)
        },
    ) { OptionTitle(option, title, isSaved(model, option)) }
}

