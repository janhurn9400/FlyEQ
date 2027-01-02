package io.github.janhurn9400.flyeq.ui

import androidx.compose.material.icons.rounded.BatteryChargingFull
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.compose.rememberLauncherForActivityResult
import io.github.janhurn9400.flyeq.BassFix
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.Spacer
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.Science
import io.github.janhurn9400.flyeq.race.CloneModels
import io.github.janhurn9400.flyeq.cloneModelKey
import android.content.Intent
import android.os.Build
import androidx.compose.material.icons.rounded.BugReport
import androidx.compose.material.icons.rounded.Code
import androidx.compose.material.icons.automirrored.rounded.HelpOutline
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.foundation.selection.toggleable
import androidx.compose.ui.semantics.Role
import io.github.janhurn9400.flyeq.race.DeviceName
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.TouchApp
import androidx.compose.material.icons.rounded.SpatialAudio
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material.icons.rounded.SettingsSuggest
import androidx.compose.material.icons.rounded.SystemUpdate
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.automirrored.rounded.List
import io.github.janhurn9400.flyeq.race.ExtraSetting
import androidx.compose.material3.Scaffold
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.rememberCoroutineScope
import io.github.janhurn9400.flyeq.BuildConfig
import io.github.janhurn9400.flyeq.ui.share.shareFile
import android.net.Uri
import android.provider.Settings
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.OpenInNew
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Upload
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.QrCodeScanner
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.ContentPaste
import androidx.compose.foundation.layout.Box
import io.github.janhurn9400.flyeq.ui.share.TransferSendDialog
import io.github.janhurn9400.flyeq.ui.share.readLimited
import kotlinx.coroutines.launch
import androidx.compose.material.icons.rounded.Terminal
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Translate
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MediumFlexibleTopAppBar
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.Connection
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.ANCFilter
import io.github.janhurn9400.flyeq.race.BudsOption
import io.github.janhurn9400.flyeq.race.BudsState
import io.github.janhurn9400.flyeq.race.OutgoingGuard
import io.github.janhurn9400.flyeq.race.WriteAccess
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

/** Shown while not connected (as placeholders); once connected only if the buds report a known value. */
private fun BudsState.shows(model: AppModel, vararg options: BudsOption) = options.any { o ->
    model.optionShown(o) && (!isReady || settings?.value(o)?.let { it in o.values } == true)
}

/** Settings the buds report that FlyEQ shows but cannot change (read only). */
fun BudsState.extraReadings(): List<ExtraSetting.Reading> =
    settings?.let { ExtraSetting.read(it.raw, deviceInfo) } ?: emptyList()

/** The settings' sub-pages (back stack entries "settings:<name>"), as on the iPhone. */
enum class SettingsPage(val title: Int, val icon: ImageVector) {
    NOISE(R.string.section_noise, Icons.Rounded.GraphicEq),
    PLAYBACK(R.string.section_playback, Icons.Rounded.PlayArrow),
    CONTROLS(R.string.section_controls, Icons.Rounded.TouchApp),
    /** Read only: what the buds report beyond the options FlyEQ can change. */
    MORE(R.string.extra_page, Icons.AutoMirrored.Rounded.List),
    /** The history and intro of "Describe your sound". Opened from the Sound section. */
    DESCRIBE(R.string.ds_history, Icons.Rounded.History),
    POPUP(R.string.popup_title, Icons.Rounded.BatteryChargingFull),
    TRANSFER(R.string.transfer_title, Icons.Rounded.SwapHoriz),
    UPDATES(R.string.section_updates, Icons.Rounded.SystemUpdate),
    /** Only for the Max V3 TB: headphone colour and bass fix (with Clean Bass), same place as on the iPhone. */
    ADVANCED(R.string.advanced_settings, Icons.Rounded.Science),
    ABOUT(R.string.about_buds, Icons.Rounded.Info);

    /** The page has something to show for these buds (the buds' groups hide while they report none of their options). */
    fun shows(buds: BudsState, model: AppModel) = when (this) {
        NOISE -> buds.shows(model, BudsOption.ANC_FILTER, BudsOption.CONVERSATION_AWARENESS, BudsOption.WIND_NOISE, BudsOption.WIND_SENSITIVITY)
        PLAYBACK -> buds.shows(model, BudsOption.WEAR_DETECTION, BudsOption.GAME_MODE, BudsOption.HEAD_TRACKING)
        CONTROLS -> buds.shows(model, BudsOption.PRESS_SENSITIVITY_LEFT, BudsOption.PRESS_SENSITIVITY_RIGHT, BudsOption.PRESS_TIMING, BudsOption.END_CALL)
        MORE -> buds.extraReadings().isNotEmpty()
        else -> true
    }
}

/**
 * Settings, like the system Settings app (and FlyEQ on the iPhone): sound on top (used most), the earbuds' options
 * and the app's own settings one level down, each on its own page.
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun SettingsScreen(model: AppModel, padding: PaddingValues, onShowLog: () -> Unit, onHelp: () -> Unit, onOpen: (SettingsPage) -> Unit,
                   onHearing: (adjust: Boolean) -> Unit, onFindSound: () -> Unit) {
    val buds by model.buds.collectAsStateWithLifecycle()
    val connectedID by model.connectedProfileID.collectAsStateWithLifecycle()
    val current by model.currentProfileID.collectAsStateWithLifecycle()
    // Another profile shown while other earbuds are connected: their settings would be the wrong ones.
    val otherShown = connectedID != null && connectedID != current
    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    val context = LocalContext.current
    val experimental = hasBassLimiter(model)

    Column(Modifier.fillMaxSize().padding(bottom = padding.calculateBottomPadding()).nestedScroll(scroll.nestedScrollConnection)) {
        MediumFlexibleTopAppBar(
            title = { Text(stringResource(R.string.tab_settings)) },
            scrollBehavior = scroll,
        )
        LazyColumn(
            contentPadding = PaddingValues(16.dp, 4.dp, 16.dp, 24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier.fillMaxSize(),
        ) {
            item(key = "sound") { HearingSection(model, buds, onHearing, onFindSound) { onOpen(SettingsPage.DESCRIBE) } }
            item(key = "buds") {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (otherShown) OtherProfileCard(model)
                    Section(stringResource(R.string.section_earbuds)) {
                        if (!otherShown) listOf(SettingsPage.NOISE, SettingsPage.PLAYBACK, SettingsPage.CONTROLS, SettingsPage.MORE)
                            .filter { it.shows(buds, model) }.forEach { PageRow(it, onOpen) }
                        // Where the tips were tried or reported: the models with the Max V3 TB's firmware.
                        if (experimental) PageRow(R.string.hp_help, Icons.AutoMirrored.Rounded.HelpOutline, onHelp)
                        PageRow(SettingsPage.ABOUT, onOpen)
                    }
                    if (!buds.isReady && !otherShown) Footer(stringResource(R.string.not_connected_footer))
                    if (BudsOption.entries.any { !OutgoingGuard.isApproved(it) }) Footer(stringResource(R.string.locked_footer))
                }
            }
            item(key = "app") {
                Section(stringResource(R.string.section_app)) {
                    AppearanceRow()
                    PageRow(SettingsPage.POPUP, onOpen)
                    PageRow(SettingsPage.TRANSFER, onOpen)
                    // Per-app language is a system page from Android 13 on; Android 12 follows the system language.
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) ListItem(
                        onClick = { context.startActivity(Intent(Settings.ACTION_APP_LOCALE_SETTINGS, Uri.fromParts("package", context.packageName, null))) },
                        leadingContent = { Icon(Icons.Rounded.Translate, null) },
                        trailingContent = { Icon(Icons.AutoMirrored.Rounded.OpenInNew, null) },
                        colors = transparentItem(),
                    ) { Text(stringResource(R.string.language)) }
                    if (experimental) PageRow(SettingsPage.ADVANCED, onOpen)
                }
            }
            item(key = "about") {
                Section(stringResource(R.string.section_about_flyeq)) {
                    InfoRow(R.string.info_app_version, "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
                    // The first-launch setup with its intro, again. Nothing is reset.
                    val showSetup = LocalShowSetup.current
                    ListItem(
                        onClick = showSetup,
                        leadingContent = { Icon(Icons.Rounded.AutoAwesome, null) },
                        colors = transparentItem(),
                    ) { Text(stringResource(R.string.show_setup_again)) }
                    ListItem(
                        onClick = onShowLog,
                        leadingContent = { Icon(Icons.Rounded.Terminal, null) },
                        trailingContent = { Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null) },
                        colors = transparentItem(),
                    ) { Text(stringResource(R.string.debug_log)) }
                    PageRow(SettingsPage.UPDATES, onOpen)
                    ListItem(
                        onClick = { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(REPO_URL))) } },
                        leadingContent = { Icon(Icons.Rounded.Code, null) },
                        trailingContent = { Icon(Icons.AutoMirrored.Rounded.OpenInNew, null) },
                        colors = transparentItem(),
                    ) { Text(stringResource(R.string.about_github)) }
                }
            }
        }
    }
}

/** A row that opens a settings page: icon, title, chevron (Material 3 list). */
@Composable
private fun PageRow(page: SettingsPage, onOpen: (SettingsPage) -> Unit) = PageRow(page.title, page.icon) { onOpen(page) }

@Composable
private fun PageRow(title: Int, icon: ImageVector, onClick: () -> Unit) {
    ListItem(
        onClick = onClick,
        leadingContent = { Icon(icon, null) },
        trailingContent = { Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null) },
        colors = transparentItem(),
    ) { Text(stringResource(title)) }
}

/** One settings page over the tabs, with the lifting top bar of the other pages. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsPageScreen(model: AppModel, page: SettingsPage, onBack: () -> Unit, onScanTransfer: () -> Unit, onOpen: (String) -> Unit) {
    val buds by model.buds.collectAsStateWithLifecycle()
    val connection by model.connection.collectAsStateWithLifecycle()
    val scroll = TopAppBarDefaults.pinnedScrollBehavior()
    Scaffold(Modifier.nestedScroll(scroll.nestedScrollConnection), containerColor = Color.Transparent,
        topBar = { BackTopBar(stringResource(page.title), onBack, scroll) }) { padding ->
        LazyColumn(
            contentPadding = PaddingValues(16.dp, padding.calculateTopPadding() + 4.dp, 16.dp, padding.calculateBottomPadding() + 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.fillMaxSize(),
        ) {
            if (!buds.isReady && page.ordinal <= SettingsPage.MORE.ordinal) item { Footer(stringResource(R.string.not_connected_footer)) }
            when (page) {
                SettingsPage.PLAYBACK -> item {
                    Section(null) {
                        OptionSwitch(model, buds, BudsOption.WEAR_DETECTION, R.string.option_wear_detection, R.string.option_wear_detection_detail)
                        OptionSwitch(model, buds, BudsOption.GAME_MODE, R.string.option_game_mode, R.string.option_game_mode_detail)
                    }
                    if (buds.shows(model, BudsOption.HEAD_TRACKING)) {
                        Spacer(Modifier.height(12.dp))
                        Section(stringResource(R.string.section_spatial)) {
                            ChoiceRow(model, buds, BudsOption.HEAD_TRACKING, R.string.option_head_tracking, R.string.option_head_tracking_detail,
                                listOf(1 to R.string.head_off, 2 to R.string.head_dynamic, 3 to R.string.head_fixed))
                        }
                    }
                }
                SettingsPage.NOISE -> item {
                    Section(null) {
                        if (buds.shows(model, BudsOption.ANC_FILTER)) {
                            ChoiceRow(model, buds, BudsOption.ANC_FILTER, R.string.option_anc_filter, R.string.option_anc_filter_detail,
                                ANCFilter.entries.map { it.raw to it.title() })
                        }
                        if (model.showsTransparencyLevel(buds)) {
                            Box(Modifier.padding(vertical = 8.dp)) { TransparencyLevel(model, buds) }
                        }
                        OptionSwitch(model, buds, BudsOption.CONVERSATION_AWARENESS, R.string.option_conversation, R.string.option_conversation_detail)
                        OptionSwitch(model, buds, BudsOption.WIND_NOISE, R.string.option_wind_noise, R.string.option_wind_noise_detail)
                        if (buds.shows(model, BudsOption.WIND_SENSITIVITY)) {
                            ChoiceRow(model, buds, BudsOption.WIND_SENSITIVITY, R.string.option_wind_sensitivity, R.string.option_wind_sensitivity_detail,
                                listOf(0 to R.string.wind_low, 1 to R.string.wind_medium, 2 to R.string.wind_high))
                        }
                    }
                }
                SettingsPage.CONTROLS -> item {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Section(null) {
                            if (buds.shows(model, BudsOption.PRESS_SENSITIVITY_LEFT)) PressSlider(model, buds, BudsOption.PRESS_SENSITIVITY_LEFT, R.string.option_press_left)
                            if (buds.shows(model, BudsOption.PRESS_SENSITIVITY_RIGHT)) PressSlider(model, buds, BudsOption.PRESS_SENSITIVITY_RIGHT, R.string.option_press_right)
                            if (buds.shows(model, BudsOption.PRESS_TIMING)) PressTiming(model, buds)
                            if (buds.shows(model, BudsOption.END_CALL)) {
                                ChoiceRow(model, buds, BudsOption.END_CALL, R.string.option_end_call, R.string.option_end_call_detail,
                                    listOf(0 to R.string.end_call_once, 1 to R.string.end_call_twice))
                            }
                        }
                        if (!model.isHeadphones()) Footer(stringResource(R.string.controls_footer))
                    }
                }
                SettingsPage.MORE -> {
                    val readings = buds.extraReadings()
                    for (g in ExtraSetting.Group.entries) {
                        val rows = readings.filter { it.setting.group == g }
                        if (rows.isNotEmpty()) item(key = "extra-$g") { Column {
                            Section(extraGroupTitle(g)) {
                                rows.forEach { r ->
                                    if (r.setting in ExtraSetting.TOGGLES && buds.isReady && !buds.isBES &&
                                        buds.writeAccess != WriteAccess.READ_ONLY) {
                                        FeatureSwitch(model, r)
                                    } else {
                                        ListItem(
                                            trailingContent = {
                                                Text(extraValue(r.value), style = MaterialTheme.typography.bodyMedium,
                                                    color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.End)
                                            },
                                            colors = transparentItem(),
                                        ) { Text(extraTitle(r.setting)) }
                                    }
                                }
                            }
                            // S705 test 2026-12-16: the stored press-and-hold bytes did not change the press while the
                            // buds were connected to a Mac; the Apple side decides.
                            if (g == ExtraSetting.Group.CONTROLS) Footer(stringResource(R.string.extra_controls_footer))
                        } }
                    }
                    item { Footer(stringResource(R.string.extra_footer)) }
                }
                SettingsPage.DESCRIBE -> item { DescribeSettingsSection() }
                SettingsPage.POPUP -> popupPage(model)
                SettingsPage.TRANSFER -> {
                    item { TransferSection(model, onScanTransfer) }
                    item { Footer(stringResource(R.string.transfer_footer)) }
                }
                SettingsPage.UPDATES -> item { UpdateSection(title = false) }
                SettingsPage.ADVANCED -> item { ExperimentalSection(model, onOpen) }
                SettingsPage.ABOUT -> {
                    item {
                        Section(null) {
                            val profile = model.currentProfile()
                            InfoRow(R.string.info_device, profile?.name ?: when (val c = connection) {
                                is Connection.Ready -> c.name
                                is Connection.Connecting -> c.name
                                is Connection.Reconnecting -> c.name
                                else -> null
                            })
                            if (buds.isReady && !buds.isBES && buds.writeAccess != WriteAccess.READ_ONLY) DeviceNameRow(model)
                            // Not connected (or other earbuds are): what the profile remembers.
                            InfoRow(R.string.info_chip, buds.chip?.name ?: profile?.chip)
                            InfoRow(R.string.info_firmware, buds.chip?.firmware ?: profile?.firmware)
                            buds.buildInfo?.summary?.takeIf(String::isNotEmpty)?.let { InfoRow(R.string.info_firmware_build, it) }
                            if (buds.isReady && buds.isBES) InfoRow(R.string.info_connection, stringResource(R.string.info_connection_ble))
                            else if (buds.isReady) {
                                // The codec answer is only valid while audio plays, so ask again now and then.
                                LaunchedEffect(Unit) {
                                    while (true) {
                                        // Slower while no codec is reported (no audio, or buds that answer FF),
                                        // so the log in the diagnostics report is not filled with it.
                                        val link = model.session.readAudioLink()
                                        delay(if (link == null) 30_000 else 5_000)
                                    }
                                }
                                InfoRow(R.string.info_audio, buds.audioLink?.summary ?: stringResource(R.string.info_audio_idle))
                                InfoRow(R.string.info_connection, stringResource(R.string.info_connection_rfcomm))
                            }
                            InfoRow(R.string.info_access, if (!buds.isReady) null else stringResource(when (buds.writeAccess) {
                                WriteAccess.VERIFIED -> R.string.access_verified
                                WriteAccess.EXPERIMENTAL ->
                                    if (CloneModels.model(model.myModel())?.liveEQ == true) R.string.access_supported else R.string.access_experimental
                                WriteAccess.READ_ONLY -> R.string.access_read_only
                            }))
                            // Always offered: besides the diagnostics report, the gallery's "My earbuds" filter goes by the model.
                            if (buds.isReady) cloneModelKey(buds.chip?.name)?.let { key ->
                                Box(Modifier.padding(16.dp, 8.dp)) { ModelPicker(model, key, CloneModels.candidates(buds.chip?.name), model.detectedModel()) }
                            }
                            DiagnosticsRow(model, enabled = buds.isReady)
                            if (!buds.isReady) UnknownDevicesRow(model)
                            // Earbuds not verified yet: the guided test (same steps and report as on iOS and the Mac).
                            if (buds.isReady && buds.writeAccess != WriteAccess.VERIFIED && !buds.isBES) FunctionTestRow(model)
                        }
                    }
                    if (buds.isReady && buds.writeAccess != WriteAccess.VERIFIED && !buds.isBES && model.mightBeHR(buds.chip?.name)) item { HRCheck(model) }
                }
            }
        }
    }
}

/** Settings › About: rename the earbuds themselves (the name they store, Flycc's rename; see DeviceName). */
@Composable
private fun DeviceNameRow(model: AppModel) {
    var editing by remember { mutableStateOf(false) }
    var current by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { current = model.session.readDeviceName() }
    ListItem(
        onClick = { editing = true },
        leadingContent = { Icon(Icons.Rounded.Edit, null) },
        trailingContent = { Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null) },
        colors = transparentItem(),
    ) { Text(stringResource(R.string.device_name)) }
    if (editing) {
        var name by remember { mutableStateOf(current ?: "") }
        AlertDialog(
            onDismissRequest = { editing = false },
            title = { Text(stringResource(R.string.device_name)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(stringResource(R.string.device_name_detail))
                    OutlinedTextField(name, { name = it }, singleLine = true, label = { Text(stringResource(R.string.device_name)) })
                }
            },
            confirmButton = {
                TextButton(onClick = { model.renameDevice(name); editing = false }, enabled = DeviceName.encode(name) != null) {
                    Text(stringResource(R.string.profile_ok))
                }
            },
            dismissButton = { TextButton(onClick = { editing = false }) { Text(stringResource(android.R.string.cancel)) } },
        )
    }
}

/** Settings › More from the Earbuds: one of the four writable feature toggles as a switch row (the row is the control, as in OptionSwitch). */
@Composable
private fun FeatureSwitch(model: AppModel, reading: ExtraSetting.Reading) {
    val on = reading.isOn
    val haptics = androidx.compose.ui.platform.LocalHapticFeedback.current
    ListItem(
        trailingContent = { Switch(checked = on, onCheckedChange = null) },
        colors = transparentItem(),
        modifier = Modifier.toggleable(value = on, role = Role.Switch) { v ->
            haptics.performHapticFeedback(
                if (v) androidx.compose.ui.hapticfeedback.HapticFeedbackType.ToggleOn
                else androidx.compose.ui.hapticfeedback.HapticFeedbackType.ToggleOff)
            model.setExtraFeature(reading.setting, v)
        },
    ) { Text(extraTitle(reading.setting)) }
}

/** Settings › Experimental Settings: headphone colour and bass fix; the warning comes before the fix's page. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun ExperimentalSection(model: AppModel, onOpen: (String) -> Unit) {
    var warns by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Section(null) {
            ListItem(
                onClick = { onOpen("headcolor") },
                leadingContent = { Icon(Icons.Rounded.Palette, null) },
                trailingContent = { Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null) },
                colors = transparentItem(),
            ) { Text(stringResource(R.string.cw_title)) }
        }
        Footer(stringResource(R.string.exp_footer_color))
        Spacer(Modifier.height(8.dp))
        Section(null) {
            ListItem(
                onClick = { if (model.bassFix.isUnlocked) onOpen("bassfix") else warns = true },
                leadingContent = { Icon(Icons.Rounded.Science, null) },
                trailingContent = { Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null) },
                colors = transparentItem(),
            ) { Text(stringResource(R.string.bf_entry)) }
        }
        Footer(stringResource(R.string.exp_footer_fix))
    }
    if (warns) BassFixWarning(onDismiss = { warns = false }) { warns = false; model.bassFix.unlock(); onOpen("bassfix") }
}

/** The pages behind Experimental Settings: "headcolor", "bassfix" and its log "bassfix:log". */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ExperimentalPageScreen(model: AppModel, page: String, onBack: () -> Unit, onOpen: (String) -> Unit) {
    val buds by model.buds.collectAsStateWithLifecycle()
    val fix by model.bassFix.state.collectAsStateWithLifecycle()
    val sessionLog by model.log.collectAsStateWithLifecycle()
    val scroll = TopAppBarDefaults.pinnedScrollBehavior()
    var rereads by remember { mutableStateOf(false) }
    // What was written last, while the way through the restart is shown for it.
    var restart by remember { mutableStateOf<Boolean?>(null) }
    if (page == "bassfix") LaunchedEffect(fix.outcome) { (fix.outcome as? BassFix.Outcome.Done)?.let { restart = it.fixed } }
    var everything by remember { mutableStateOf(false) }
    // While a write runs the page stays: it says when both ear cups are done.
    androidx.activity.compose.BackHandler(enabled = fix.isWriting) {}
    val list = androidx.compose.foundation.lazy.rememberLazyListState()
    // The card with the button gets shorter when the write starts and longer with its result: keep it in view.
    LaunchedEffect(fix.isWriting, fix.outcome) {
        if (page == "bassfix" && (fix.isWriting || fix.outcome != null)) {
            list.layoutInfo.visibleItemsInfo.firstOrNull { it.key == "flash" }?.let { list.animateScrollToItem(it.index) }
        }
    }
    if (page == "bassfix") BassFixPageEffects(model, fix, buds.isReady)
    Scaffold(Modifier.nestedScroll(scroll.nestedScrollConnection), containerColor = Color.Transparent,
        topBar = {
            BackTopBar(stringResource(when (page) { "headcolor" -> R.string.cw_title; "bassfix:log" -> R.string.bf_log; else -> R.string.bf_title }),
                onBack = { if (!fix.isWriting) onBack() }, scroll)
        }) { padding ->
        LazyColumn(
            state = list,
            contentPadding = PaddingValues(16.dp, padding.calculateTopPadding() + 4.dp, 16.dp, padding.calculateBottomPadding() + 24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier.fillMaxSize(),
        ) {
            when (page) {
                "headcolor" -> item { HeadphonesColorPage(model) }
                "bassfix:log" -> limiterLogPage(BassFix.log(fix.steps, sessionLog, everything), everything) { everything = it }
                else -> bassFixPage(model, fix, buds.isReady, onLog = { onOpen("bassfix:log") }, onRereadWarning = { rereads = true }, onRestart = { restart = it })
            }
        }
    }
    restart?.let { RestartGuideSheet(model, it) { restart = null } }
    if (rereads) BassFixWarning(onDismiss = { rereads = false }, onAccept = null)
}

const val REPO_URL = "https://github.com/janhurn9400/FlyEQ"

/** Diagnostics export: reads chip, firmware and raw answers (read only) and shares them as a JSON file for a GitHub issue. */
class DiagnosticsExport(val reading: Boolean, val start: () -> Unit)

@Composable
fun rememberDiagnosticsExport(model: AppModel): DiagnosticsExport {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var reading by remember { mutableStateOf(false) }
    return DiagnosticsExport(reading) {
        if (!reading) {
            reading = true
            scope.launch {
                try {
                    model.makeDiagnostics()?.let { shareFile(context, it.jsonData(), it.fileName, "application/json") }
                } finally {
                    reading = false
                }
            }
        }
    }
}

@Composable
fun DiagnosticsRow(model: AppModel, enabled: Boolean) {
    val export = rememberDiagnosticsExport(model)
    ListItem(
        onClick = export.start,
        enabled = enabled && !export.reading,
        supportingContent = { Text(stringResource(R.string.diagnostics_detail)) },
        leadingContent = { Icon(Icons.Rounded.BugReport, null) },
        colors = transparentItem(),
    ) { Text(stringResource(if (export.reading) R.string.diagnostics_reading else R.string.diagnostics_export)) }
}

@Composable
fun transparentItem() = ListItemDefaults.colors(containerColor = Color.Transparent, disabledContainerColor = Color.Transparent)

@Composable
internal fun Footer(text: String) {
    Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(horizontal = 4.dp))
}

@Composable
private fun InfoRow(title: Int, value: String?) {
    ListItem(
        trailingContent = {
            Text(value ?: "–", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.End)
        },
        colors = transparentItem(),
    ) { Text(stringResource(title)) }
}

/** Title with a lock while the command is not approved yet (tested on the buds first). */
@Composable
fun OptionTitle(option: BudsOption, title: Int, saved: Boolean = false) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(stringResource(title))
        if (!OutgoingGuard.isApproved(option)) {
            Icon(Icons.Rounded.Lock, null, Modifier.size(14.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        // The buds confirmed the new value (read back): a short check instead of a toast.
        androidx.compose.animation.AnimatedVisibility(saved, enter = popIn(), exit = popOut()) {
            Icon(Icons.Rounded.CheckCircle, stringResource(R.string.setting_saved), Modifier.size(16.dp), tint = MaterialTheme.colorScheme.primary)
        }
    }
}

@Composable
fun isSaved(model: AppModel, option: BudsOption): Boolean = model.savedOption.collectAsStateWithLifecycle().value == option

/** A setting with a few values as a connected button group under its title. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun ChoiceRow(
    model: AppModel, buds: BudsState, option: BudsOption, title: Int, detail: Int?, choices: List<Pair<Int, Int>>,
    current: Int? = null, onPick: (Int) -> Unit = { model.setOption(option, it) },
) {
    val pending by model.pendingOption.collectAsStateWithLifecycle()
    val shown = current ?: model.shownValue(option, buds, pending)
    val enabled = model.optionWritable(option, buds) && shown != null
    val haptics = androidx.compose.ui.platform.LocalHapticFeedback.current
    Column(Modifier.padding(bottom = 12.dp)) {
        ListItem(
            supportingContent = detail?.let { { Text(stringResource(it)) } },
            colors = transparentItem(),
        ) { OptionTitle(option, title, isSaved(model, option)) }
        ConnectedChoice(choices.map { stringResource(it.second) }, choices.indexOfFirst { it.first == shown },
            Modifier.padding(horizontal = 12.dp), enabled) { onPick(choices[it].first) }
    }
}

/** Press speed and press-and-hold duration share one settings byte (`0x13`): low nibble speed, high nibble hold. */
@Composable
private fun PressTiming(model: AppModel, buds: BudsState) {
    val pending by model.pendingOption.collectAsStateWithLifecycle()
    val raw = model.shownValue(BudsOption.PRESS_TIMING, buds, pending)?.takeIf { it in BudsOption.PRESS_TIMING.values }
    ChoiceRow(model, buds, BudsOption.PRESS_TIMING, R.string.option_press_speed, R.string.press_timing_detail,
        listOf(0 to R.string.speed_default, 1 to R.string.speed_slower, 2 to R.string.speed_slowest),
        current = raw?.and(0x0F)) { v -> raw?.let { model.setOption(BudsOption.PRESS_TIMING, BudsOption.pressTiming(v, it shr 4)) } }
    ChoiceRow(model, buds, BudsOption.PRESS_TIMING, R.string.option_long_press, null,
        listOf(0 to R.string.hold_default, 1 to R.string.hold_shorter, 2 to R.string.hold_shortest),
        current = raw?.shr(4)) { v -> raw?.let { model.setOption(BudsOption.PRESS_TIMING, BudsOption.pressTiming(it and 0x0F, v)) } }
}

/** Press sensitivity of one stem (50–100 %, default 75). Written when the slider is released. */
@Composable
private fun PressSlider(model: AppModel, buds: BudsState, option: BudsOption, title: Int) {
    val pending by model.pendingOption.collectAsStateWithLifecycle()
    val stored = model.shownValue(option, buds, pending)?.takeIf { it in BudsOption.PRESS_SENSITIVITY_RANGE }
    var dragging by remember { mutableStateOf<Float?>(null) }
    val enabled = model.optionWritable(option, buds) && stored != null
    val shown = dragging ?: stored?.toFloat()
    Column(Modifier.padding(bottom = 8.dp)) {
        ListItem(
            supportingContent = { Text(stringResource(R.string.option_press_detail)) },
            trailingContent = {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(shown?.let { stringResource(R.string.percent, it.roundToInt()) } ?: "–",
                        style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    TextButton(
                        onClick = { model.setOption(option, BudsOption.PRESS_SENSITIVITY_DEFAULT) },
                        enabled = enabled && stored != BudsOption.PRESS_SENSITIVITY_DEFAULT,
                    ) { Text(stringResource(R.string.standard)) }
                }
            },
            colors = transparentItem(),
        ) { OptionTitle(option, title, isSaved(model, option)) }
        val range = BudsOption.PRESS_SENSITIVITY_RANGE
        ValueSlider(
            value = shown ?: BudsOption.PRESS_SENSITIVITY_DEFAULT.toFloat(),
            onValueChange = { dragging = it },
            onValueChangeFinished = {
                dragging?.let { model.setOption(option, it.roundToInt()) }
                dragging = null
            },
            valueRange = range.first.toFloat()..range.last.toFloat(),
            steps = (range.last - range.first) / 5 - 1,
            enabled = enabled,
            modifier = Modifier.padding(horizontal = 16.dp),
        )
    }
}

/** "Transfer to another device": send all own EQs (QR code or file), or receive them. */
@Composable
private fun TransferSection(model: AppModel, onScan: () -> Unit) {
    val custom by model.customEQs.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    var sending by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    val unreadable = stringResource(R.string.import_not_preset)
    val pasteLink = io.github.janhurn9400.flyeq.ui.share.rememberPasteLink(model, transfer = true)
    val file = androidx.activity.compose.rememberLauncherForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.OpenDocument()) { uri ->
        uri ?: return@rememberLauncherForActivityResult
        scope.launch {
            val data = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { readLimited(context, uri) }
            if (data == null) model.reportImportError(unreadable) else model.openFile(data, transfer = true)
        }
    }
    Section(stringResource(R.string.transfer_title)) {
        ListItem(
            onClick = { sending = true },
            enabled = custom.isNotEmpty(),
            leadingContent = { Icon(Icons.Rounded.Upload, null) },
            colors = transparentItem(),
        ) { Text(stringResource(R.string.transfer_send)) }
        Box {
            ListItem(
                onClick = { menu = true },
                leadingContent = { Icon(Icons.Rounded.Download, null) },
                colors = transparentItem(),
            ) { Text(stringResource(R.string.transfer_receive)) }
            ExpressiveMenu(menu, { menu = false }, listOf(listOf(
                MenuAction(stringResource(R.string.import_scan), Icons.Rounded.QrCodeScanner, onClick = onScan),
                MenuAction(stringResource(R.string.import_paste), Icons.Rounded.ContentPaste) { pasteLink() },
                MenuAction(stringResource(R.string.import_file), Icons.Rounded.Folder) { file.launch(arrayOf("*/*")) },
            )), offset = androidx.compose.ui.unit.DpOffset(56.dp, 0.dp))
        }
    }
    if (sending) TransferSendDialog(model) { sending = false }
}
