package io.github.janhurn9400.flyeq.ui

import android.content.Intent
import android.os.Build
import androidx.compose.material.icons.rounded.BugReport
import androidx.compose.material.icons.rounded.Code
import androidx.compose.runtime.rememberCoroutineScope
import io.github.janhurn9400.flyeq.BuildConfig
import io.github.janhurn9400.flyeq.ui.share.shareFile
import android.net.Uri
import android.provider.Settings
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.text.TextAutoSize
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
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import io.github.janhurn9400.flyeq.ui.share.TransferSendDialog
import io.github.janhurn9400.flyeq.ui.share.readLimited
import kotlinx.coroutines.launch
import androidx.compose.material.icons.rounded.Terminal
import androidx.compose.material.icons.rounded.Translate
import androidx.compose.material3.ButtonGroupDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilledTonalToggleButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MediumFlexibleTopAppBar
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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

/** Rarely changed settings plus device info, as the iPhone "Einstellungen". */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun SettingsScreen(model: AppModel, padding: PaddingValues, onShowLog: () -> Unit, onScanTransfer: () -> Unit) {
    val buds by model.buds.collectAsStateWithLifecycle()
    val connection by model.connection.collectAsStateWithLifecycle()
    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    val context = LocalContext.current

    /** Shown while not connected (as placeholders); once connected only if the buds report a known value. */
    fun shows(vararg options: BudsOption) = options.any { o ->
        !buds.isReady || buds.settings?.value(o)?.let { it in o.values } == true
    }

    Column(Modifier.fillMaxSize().padding(bottom = padding.calculateBottomPadding()).nestedScroll(scroll.nestedScrollConnection)) {
        MediumFlexibleTopAppBar(
            colors = barColors(),
            title = { Text(stringResource(R.string.tab_settings)) },
            actions = { LogAction(onShowLog) },
            scrollBehavior = scroll,
        )
        LazyColumn(
            contentPadding = PaddingValues(16.dp, 4.dp, 16.dp, 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.fillMaxSize(),
        ) {
            if (!buds.isReady) item { Footer(stringResource(R.string.not_connected_footer)) }
            if (shows(BudsOption.WEAR_DETECTION, BudsOption.GAME_MODE)) item {
                Section(stringResource(R.string.section_playback)) {
                    Column {
                        OptionSwitch(model, buds, BudsOption.WEAR_DETECTION, R.string.option_wear_detection, R.string.option_wear_detection_detail)
                        OptionSwitch(model, buds, BudsOption.GAME_MODE, R.string.option_game_mode, R.string.option_game_mode_detail)
                    }
                }
            }
            if (shows(BudsOption.ANC_FILTER, BudsOption.CONVERSATION_AWARENESS, BudsOption.WIND_NOISE, BudsOption.WIND_SENSITIVITY)) item {
                Section(stringResource(R.string.section_mics)) {
                    Column {
                        if (shows(BudsOption.ANC_FILTER)) {
                            ChoiceRow(model, buds, BudsOption.ANC_FILTER, R.string.option_anc_filter, R.string.option_anc_filter_detail,
                                ANCFilter.entries.map { it.raw to it.title() })
                        }
                        OptionSwitch(model, buds, BudsOption.CONVERSATION_AWARENESS, R.string.option_conversation, R.string.option_conversation_detail)
                        OptionSwitch(model, buds, BudsOption.WIND_NOISE, R.string.option_wind_noise, R.string.option_wind_noise_detail)
                        if (shows(BudsOption.WIND_SENSITIVITY)) {
                            ChoiceRow(model, buds, BudsOption.WIND_SENSITIVITY, R.string.option_wind_sensitivity, R.string.option_wind_sensitivity_detail,
                                listOf(0 to R.string.wind_low, 1 to R.string.wind_medium, 2 to R.string.wind_high))
                        }
                    }
                }
            }
            if (shows(BudsOption.PRESS_SENSITIVITY_LEFT, BudsOption.PRESS_SENSITIVITY_RIGHT, BudsOption.PRESS_TIMING, BudsOption.END_CALL)) item {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Section(stringResource(R.string.section_controls)) {
                        Column {
                            if (shows(BudsOption.PRESS_SENSITIVITY_LEFT)) PressSlider(model, buds, BudsOption.PRESS_SENSITIVITY_LEFT, R.string.option_press_left)
                            if (shows(BudsOption.PRESS_SENSITIVITY_RIGHT)) PressSlider(model, buds, BudsOption.PRESS_SENSITIVITY_RIGHT, R.string.option_press_right)
                            if (shows(BudsOption.PRESS_TIMING)) PressTiming(model, buds)
                            if (shows(BudsOption.END_CALL)) {
                                ChoiceRow(model, buds, BudsOption.END_CALL, R.string.option_end_call, R.string.option_end_call_detail,
                                    listOf(0 to R.string.end_call_once, 1 to R.string.end_call_twice))
                            }
                        }
                    }
                    Footer(stringResource(R.string.controls_footer))
                }
            }
            if (shows(BudsOption.HEAD_TRACKING)) item {
                Section(stringResource(R.string.section_spatial)) {
                    ChoiceRow(model, buds, BudsOption.HEAD_TRACKING, R.string.option_head_tracking, R.string.option_head_tracking_detail,
                        listOf(1 to R.string.head_off, 2 to R.string.head_dynamic, 3 to R.string.head_fixed))
                }
            }
            item { AppearanceSection() }
            item { TransferSection(model, onScanTransfer) }
            item { Footer(stringResource(R.string.transfer_footer)) }
            item {
                Section(stringResource(R.string.section_general)) {
                    Column {
                        // Per-app language is a system page from Android 13 on; Android 12 follows the system language.
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) ListItem(
                            headlineContent = { Text(stringResource(R.string.language)) },
                            supportingContent = { Text(stringResource(R.string.language_detail)) },
                            leadingContent = { Icon(Icons.Rounded.Translate, null) },
                            trailingContent = { Icon(Icons.AutoMirrored.Rounded.OpenInNew, null) },
                            colors = transparentItem(),
                            modifier = Modifier.clickable {
                                context.startActivity(Intent(Settings.ACTION_APP_LOCALE_SETTINGS, Uri.fromParts("package", context.packageName, null)))
                            },
                        )
                        ListItem(
                            headlineContent = { Text(stringResource(R.string.about_github)) },
                            leadingContent = { Icon(Icons.Rounded.Code, null) },
                            trailingContent = { Icon(Icons.AutoMirrored.Rounded.OpenInNew, null) },
                            colors = transparentItem(),
                            modifier = Modifier.clickable {
                                runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(REPO_URL))) }
                            },
                        )
                    }
                }
            }
            item {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Section(stringResource(R.string.section_info)) {
                        Column {
                            val device = when (val c = connection) {
                                is Connection.Ready -> c.name
                                is Connection.Connecting -> c.name
                                is Connection.Reconnecting -> c.name
                                else -> null
                            }
                            InfoRow(R.string.info_device, device)
                            InfoRow(R.string.info_chip, buds.chip?.name)
                            InfoRow(R.string.info_firmware, buds.chip?.firmware)
                            InfoRow(R.string.info_app_version, "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
                            InfoRow(R.string.info_access, if (!buds.isReady) null else stringResource(when (buds.writeAccess) {
                                WriteAccess.VERIFIED -> R.string.access_verified
                                WriteAccess.EXPERIMENTAL -> R.string.access_experimental
                                WriteAccess.READ_ONLY -> R.string.access_read_only
                            }))
                            HorizontalDivider(Modifier.padding(horizontal = 16.dp), color = MaterialTheme.colorScheme.outlineVariant)
                            if (buds.isReady || model.isDemo) DiagnosticsRow(model, enabled = buds.isReady)
                            else UnknownDevicesRow(model)
                            ListItem(
                                headlineContent = { Text(stringResource(R.string.debug_log)) },
                                leadingContent = { Icon(Icons.Rounded.Terminal, null) },
                                colors = transparentItem(),
                                modifier = Modifier.clickable(onClick = onShowLog),
                            )
                        }
                    }
                    if (BudsOption.entries.any { !OutgoingGuard.isApproved(it) }) Footer(stringResource(R.string.locked_footer))
                }
            }
        }
    }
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
        headlineContent = { Text(stringResource(if (export.reading) R.string.diagnostics_reading else R.string.diagnostics_export)) },
        supportingContent = { Text(stringResource(R.string.diagnostics_detail)) },
        leadingContent = { Icon(Icons.Rounded.BugReport, null) },
        colors = transparentItem(),
        modifier = Modifier.clickable(enabled = enabled && !export.reading, onClick = export.start),
    )
}

@Composable
fun transparentItem() = ListItemDefaults.colors(containerColor = Color.Transparent)

@Composable
private fun Footer(text: String) {
    Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(horizontal = 4.dp))
}

@Composable
private fun InfoRow(title: Int, value: String?) {
    ListItem(
        headlineContent = { Text(stringResource(title)) },
        trailingContent = {
            Text(value ?: "–", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.End)
        },
        colors = transparentItem(),
    )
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
        androidx.compose.animation.AnimatedVisibility(saved,
            enter = androidx.compose.animation.scaleIn() + androidx.compose.animation.fadeIn(),
            exit = androidx.compose.animation.fadeOut()) {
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
    Column(Modifier.padding(bottom = 12.dp)) {
        ListItem(
            headlineContent = { OptionTitle(option, title, isSaved(model, option)) },
            supportingContent = detail?.let { { Text(stringResource(it)) } },
            colors = transparentItem(),
        )
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(ButtonGroupDefaults.ConnectedSpaceBetween),
        ) {
            choices.forEachIndexed { i, (value, name) ->
                FilledTonalToggleButton(
                    checked = shown == value,
                    onCheckedChange = { onPick(value) },
                    enabled = enabled,
                    shapes = when (i) {
                        0 -> ButtonGroupDefaults.connectedLeadingButtonShapes()
                        choices.lastIndex -> ButtonGroupDefaults.connectedTrailingButtonShapes()
                        else -> ButtonGroupDefaults.connectedMiddleButtonShapes()
                    },
                    contentPadding = PaddingValues(horizontal = 8.dp),
                    modifier = Modifier.weight(1f),
                ) {
                    Text(stringResource(name), maxLines = 1, softWrap = false,
                        autoSize = TextAutoSize.StepBased(minFontSize = 10.sp, maxFontSize = MaterialTheme.typography.labelLarge.fontSize))
                }
            }
        }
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
            headlineContent = { OptionTitle(option, title, isSaved(model, option)) },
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
        )
        val range = BudsOption.PRESS_SENSITIVITY_RANGE
        Slider(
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
            headlineContent = { Text(stringResource(R.string.transfer_send)) },
            leadingContent = { Icon(Icons.Rounded.Upload, null) },
            colors = transparentItem(),
            modifier = Modifier.clickable(enabled = custom.isNotEmpty()) { sending = true },
        )
        Box {
            ListItem(
                headlineContent = { Text(stringResource(R.string.transfer_receive)) },
                leadingContent = { Icon(Icons.Rounded.Download, null) },
                colors = transparentItem(),
                modifier = Modifier.clickable { menu = true },
            )
            DropdownMenu(menu, { menu = false }, offset = androidx.compose.ui.unit.DpOffset(56.dp, 0.dp)) {
                DropdownMenuItem({ Text(stringResource(R.string.import_paste)) }, {
                    menu = false
                    pasteLink()
                }, leadingIcon = { Icon(Icons.Rounded.ContentPaste, null) })
                DropdownMenuItem({ Text(stringResource(R.string.import_scan)) }, { menu = false; onScan() },
                    leadingIcon = { Icon(Icons.Rounded.QrCodeScanner, null) })
                DropdownMenuItem({ Text(stringResource(R.string.import_file)) }, { menu = false; file.launch(arrayOf("*/*")) },
                    leadingIcon = { Icon(Icons.Rounded.Folder, null) })
            }
        }
    }
    if (sending) TransferSendDialog(model) { sending = false }
}
