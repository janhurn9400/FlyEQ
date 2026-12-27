package io.github.janhurn9400.flyeq.ui

import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ManageSearch
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.foundation.layout.size
import androidx.compose.ui.Alignment
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.HR
import androidx.compose.foundation.layout.Box
import io.github.janhurn9400.flyeq.race.CloneModels
import io.github.janhurn9400.flyeq.race.CloneModel
import io.github.janhurn9400.flyeq.race.Bes
import io.github.janhurn9400.flyeq.race.Bluetrum
import io.github.janhurn9400.flyeq.race.Huilian
import io.github.janhurn9400.flyeq.race.UnknownDevicesReport
import io.github.janhurn9400.flyeq.race.UnknownDevicesReport.CloneAnswer
import io.github.janhurn9400.flyeq.race.UnknownDevicesReport.Gate
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material3.RadioButton
import androidx.compose.ui.semantics.Role
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.ui.share.shareFile
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Report for earbuds without RACE (e.g. other chips in AirPods clones): lists the paired audio devices with what the
 * system has cached about them (name, class, SDP UUIDs). Read only: nothing is sent to the devices.
 */
@Composable
fun UnknownDevicesDialog(model: AppModel, onDismiss: () -> Unit) {
    val context = LocalContext.current
    var earbuds by rememberSaveable { mutableStateOf("") }
    // Preview of what goes into the file; built from the system's cache, so it is cheap.
    val entries = remember { model.unknownDeviceEntries() }
    val preview = entries.map { it.second }
    val scope = rememberCoroutineScope()
    // Huilian read test: which device is asked about / running, and the readable answers per address.
    var probeAsk by remember { mutableStateOf<String?>(null) }
    var probeRunning by remember { mutableStateOf<String?>(null) }
    var probeLines by remember { mutableStateOf(mapOf<String, List<String>>()) }
    // BES read test (BLE GATT): which device is asked about / running.
    var besAsk by remember { mutableStateOf<String?>(null) }
    var besRunning by remember { mutableStateOf<String?>(null) }
    // Bluetrum read test (Pro 3 SE / XiaoBai, classic SPP): which device is asked about / running.
    var bluetrumAsk by remember { mutableStateOf<String?>(null) }
    var bluetrumRunning by remember { mutableStateOf<String?>(null) }
    val noAnswer = stringResource(R.string.unknown_probe_no_answer)
    var issue by remember { mutableStateOf<io.github.janhurn9400.flyeq.race.IssueLink?>(null) }
    // "Are these AirPods-style earbuds?": FlyEQ is made for clones; brand headphones open no issue.
    var clone by rememberSaveable { mutableStateOf<CloneAnswer?>(null) }
    var reported by remember { mutableStateOf(model.reportedUnknown()) }
    val gate = UnknownDevicesReport.gate(preview, clone, reported)
    val savedText = stringResource(R.string.share_saved_file)
    val failedText = stringResource(R.string.share_save_failed)
    // "Save to Files …": the system file picker, so the report can be attached to an issue later from anywhere.
    val saveFile = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri ->
        uri ?: return@rememberLauncherForActivityResult
        val data = model.makeUnknownDevicesReport(earbuds)?.jsonData() ?: return@rememberLauncherForActivityResult
        scope.launch {
            val ok = withContext(Dispatchers.IO) {
                runCatching { context.contentResolver.openOutputStream(uri)?.use { it.write(data) } != null }.getOrDefault(false)
            }
            Toast.makeText(context, if (ok) savedText else failedText, Toast.LENGTH_SHORT).show()
            if (ok) onDismiss()
        }
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        icon = { Icon(Icons.AutoMirrored.Rounded.ManageSearch, null) },
        title = { Text(stringResource(R.string.unknown_title)) },
        text = {
            Column(Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                if (gate is Gate.OtherChip) QualcommNotice()
                else if (preview.any { it.guess == "huilian" }) HuilianNotice()
                else if (preview.any { it.guess == "xiaobai" }) XiaoBaiNotice()
                Text(stringResource(R.string.unknown_scope), style = MaterialTheme.typography.bodyMedium)
                Text(stringResource(R.string.unknown_intro))
                Text(stringResource(R.string.unknown_read_only), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                if (preview.isEmpty()) {
                    Text(stringResource(R.string.unknown_none), style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.error)
                } else {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        entries.forEach { (address, d) ->
                            val uuids = d.uuids?.size ?: 0
                            val parts = listOfNotNull(
                                if (d.connected == true) stringResource(R.string.unknown_connected) else null,
                                if (d.uuids == null) stringResource(R.string.unknown_no_sdp)
                                else pluralStringResource(R.plurals.unknown_services, uuids, uuids),
                                if (d.race) "Airoha RACE" else null,
                            )
                            Text("${d.name ?: "–"} · ${parts.joinToString(" · ")}", style = MaterialTheme.typography.bodyMedium)
                            if (d.guess == "huilian") {
                                Text(stringResource(R.string.unknown_huilian_guess), color = AppColor.warn,
                                    style = MaterialTheme.typography.labelLarge)
                            } else if (d.guess == "xiaobai") {
                                Text(stringResource(R.string.unknown_xiaobai_guess), color = AppColor.warn,
                                    style = MaterialTheme.typography.labelLarge)
                            } else if (d.guess == "qualcomm") {
                                Text(stringResource(R.string.unknown_qualcomm_guess), color = AppColor.warn,
                                    style = MaterialTheme.typography.labelLarge)
                            }
                            CloneModels.detect(d)?.let { Text(it.name, style = MaterialTheme.typography.labelLarge) }
                            // Read test only for connected devices with SPP and without the Airoha channel. Both the
                            // Huilian and the Pro 3 SE (Bluetrum) buds use the same serial port, so FlyEQ can't tell
                            // them apart here; it offers both and the user picks the one that matches their earbuds.
                            if (d.connected == true && Huilian.canProbe(d.uuids)) {
                                val busy = probeRunning != null || bluetrumRunning != null || besRunning != null
                                if (probeRunning == address) {
                                    Text(stringResource(R.string.unknown_probe_running), style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                                } else {
                                    OutlinedButton(enabled = !busy, onClick = { probeAsk = address }) {
                                        Text(stringResource(R.string.unknown_probe))
                                    }
                                }
                                if (bluetrumRunning == address) {
                                    Text(stringResource(R.string.unknown_probe_running), style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                                } else {
                                    OutlinedButton(enabled = !busy, onClick = { bluetrumAsk = address }) {
                                        Text(stringResource(R.string.unknown_bluetrum_probe))
                                    }
                                }
                                probeLines[address]?.forEach { line ->
                                    Text(line, style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                            } else if (d.connected == true && !d.race) {
                                // Best-effort BES2600 read test over BLE GATT (issue #13), for a connected non-Airoha device.
                                if (besRunning == address) {
                                    Text(stringResource(R.string.unknown_probe_running), style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                                } else {
                                    OutlinedButton(enabled = besRunning == null && probeRunning == null, onClick = { besAsk = address }) {
                                        Text(stringResource(R.string.unknown_bes_probe))
                                    }
                                }
                                probeLines[address]?.forEach { line ->
                                    Text(line, style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                            }
                        }
                        if (preview.any { it.guess == "huilian" }) {
                            ModelPicker(model, "huilian", CloneModels.candidatesForGuess("huilian"))
                        }
                    }
                }
                if (preview.isNotEmpty() && gate !is Gate.OtherChip) CloneQuestion(clone) { clone = it }
                when (gate) {
                    Gate.NotAClone -> GateNote(R.string.unknown_not_clone)
                    Gate.AlreadyReported -> GateNote(R.string.unknown_already_reported)
                    is Gate.OtherChip -> Unit
                    Gate.Open -> FilledTonalButton(enabled = preview.isNotEmpty() && clone != null, onClick = {
                        issue = model.makeUnknownDevicesReport(earbuds, clone?.key)
                            ?.let { io.github.janhurn9400.flyeq.race.IssueLink.unknownEarbuds(it) }
                    }) { Text(stringResource(R.string.unknown_issue)) }
                }
                OutlinedTextField(earbuds, { earbuds = it.take(120) }, label = { Text(stringResource(R.string.unknown_earbuds)) },
                    singleLine = true)
                Text(stringResource(R.string.unknown_privacy), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        },
        confirmButton = {
            Row {
                TextButton(
                    enabled = preview.isNotEmpty(),
                    onClick = { model.makeUnknownDevicesReport(earbuds)?.let { saveFile.launch(it.fileName) } },
                ) { Text(stringResource(R.string.share_save_files)) }
                TextButton(
                    enabled = preview.isNotEmpty(),
                    onClick = {
                        // shareFile sends it as a generic file (application/octet-stream): hardly any app takes JSON.
                        model.makeUnknownDevicesReport(earbuds)?.let { shareFile(context, it.jsonData(), it.fileName, "application/json") }
                        onDismiss()
                    },
                ) { Text(stringResource(R.string.unknown_share)) }
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) } },
    )
    probeAsk?.let { address ->
        // Explicit consent: the only place where FlyEQ sends anything to earbuds without RACE (four reads, no writes).
        AlertDialog(
            onDismissRequest = { probeAsk = null },
            title = { Text(stringResource(R.string.unknown_probe_title)) },
            text = { Text(stringResource(R.string.unknown_probe_hint)) },
            confirmButton = {
                TextButton(onClick = {
                    probeAsk = null
                    probeRunning = address
                    scope.launch {
                        val lines = try {
                            model.probeHuilian(address).map { a ->
                                val anc = a.payload?.takeIf { a.cmd == 0x59 }?.firstOrNull()?.let { b ->
                                    when (b.toInt() and 0xFF) {
                                        0 -> R.string.unknown_probe_anc_off
                                        1 -> R.string.unknown_probe_anc_on
                                        2 -> R.string.unknown_probe_anc_transparency
                                        3, 5 -> R.string.unknown_probe_anc_adaptive
                                        else -> null
                                    }
                                }?.let(context::getString)
                                val text = anc ?: a.payload?.let { Huilian.describe(a.cmd, it) }
                                    ?: a.raw?.joinToString(" ") { "%02X".format(it) } ?: noAnswer
                                val label = when (a.cmd) {
                                    0x03 -> R.string.unknown_probe_model
                                    0x05 -> R.string.unknown_probe_firmware
                                    0x09 -> R.string.unknown_probe_battery
                                    0x59 -> R.string.unknown_probe_anc
                                    else -> null
                                }?.let(context::getString) ?: a.label
                                "$label: $text"
                            }
                        } catch (e: Exception) {
                            listOf(context.getString(R.string.unknown_probe_failed, e.message ?: e.javaClass.simpleName))
                        }
                        probeLines = probeLines + (address to lines)
                        probeRunning = null
                    }
                }) { Text(stringResource(R.string.unknown_probe_start)) }
            },
            dismissButton = { TextButton(onClick = { probeAsk = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }
    besAsk?.let { address ->
        // Explicit consent: a best-effort BES read test over BLE GATT (five reads, no writes), unconfirmed on BES buds.
        AlertDialog(
            onDismissRequest = { besAsk = null },
            title = { Text(stringResource(R.string.unknown_bes_probe_title)) },
            text = { Text(stringResource(R.string.unknown_bes_probe_hint)) },
            confirmButton = {
                TextButton(onClick = {
                    besAsk = null
                    besRunning = address
                    scope.launch {
                        val lines = try {
                            model.probeBes(address).answers.map { a ->
                                val text = a.raw?.let { raw ->
                                    if (a.read == Bes.Read.Battery) Bes.parseBattery(raw)?.describe()
                                        ?: raw.joinToString(" ") { "%02X".format(it) }
                                    else raw.joinToString(" ") { "%02X".format(it) }
                                } ?: noAnswer
                                "${a.read.label}: $text"
                            }
                        } catch (e: Exception) {
                            listOf(context.getString(R.string.unknown_probe_failed, e.message ?: e.javaClass.simpleName))
                        }
                        probeLines = probeLines + (address to lines)
                        besRunning = null
                    }
                }) { Text(stringResource(R.string.unknown_probe_start)) }
            },
            dismissButton = { TextButton(onClick = { besAsk = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }
    bluetrumAsk?.let { address ->
        // Explicit consent: the Pro 3 SE (Bluetrum) read test over classic SPP (four ASCII queries, no writes, never
        // the FOT/OTA magic), ported from AirReps Studio and not yet verified on these earbuds.
        AlertDialog(
            onDismissRequest = { bluetrumAsk = null },
            title = { Text(stringResource(R.string.unknown_bluetrum_probe_title)) },
            text = { Text(stringResource(R.string.unknown_bluetrum_probe_hint)) },
            confirmButton = {
                TextButton(onClick = {
                    bluetrumAsk = null
                    bluetrumRunning = address
                    scope.launch {
                        val lines = try {
                            model.probeBluetrum(address).map { a ->
                                val text = a.raw?.let { Bluetrum.describe(a.label, it) ?: it.joinToString(" ") { b -> "%02X".format(b) } }
                                    ?: noAnswer
                                "${a.label}: $text"
                            }
                        } catch (e: Exception) {
                            listOf(context.getString(R.string.unknown_probe_failed, e.message ?: e.javaClass.simpleName))
                        }
                        probeLines = probeLines + (address to lines)
                        bluetrumRunning = null
                    }
                }) { Text(stringResource(R.string.unknown_probe_start)) }
            },
            dismissButton = { TextButton(onClick = { bluetrumAsk = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }
    issue?.let { link ->
        // The issue is public: say so before the browser opens. Nothing is sent; the user presses "Create" on GitHub.
        AlertDialog(
            onDismissRequest = { issue = null },
            title = { Text(stringResource(R.string.unknown_issue_title)) },
            text = { Text(stringResource(if (link.shortened) R.string.unknown_issue_hint_short else R.string.unknown_issue_hint)) },
            confirmButton = {
                Row {
                    if (link.shortened) {
                        TextButton(onClick = { model.makeUnknownDevicesReport(earbuds)?.let { saveFile.launch(it.fileName) } }) {
                            Text(stringResource(R.string.share_save_files))
                        }
                    }
                    TextButton(onClick = {
                        issue = null
                        // Remembered, so the same earbuds aren't reported twice (issues #7 and #8).
                        model.markUnknownReported(UnknownDevicesReport.reportKeys(preview))
                        reported = model.reportedUnknown()
                        val intent = android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(link.url))
                            .addCategory(android.content.Intent.CATEGORY_BROWSABLE)
                        try {
                            context.startActivity(intent)
                        } catch (_: android.content.ActivityNotFoundException) {
                            Toast.makeText(context, context.getString(R.string.unknown_issue_no_browser), Toast.LENGTH_LONG).show()
                        }
                    }) { Text(stringResource(R.string.unknown_issue_open)) }
                }
            },
            dismissButton = { TextButton(onClick = { issue = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

/** "Huilian earbuds detected (StarFun app): not supported yet, a report helps." */
@Composable
private fun HuilianNotice() = NotSupportedNotice(R.string.unknown_huilian_title, R.string.unknown_huilian_detail)

@Composable
private fun XiaoBaiNotice() = NotSupportedNotice(R.string.unknown_xiaobai_title, R.string.unknown_xiaobai_detail)

/** Brand headphones with a Qualcomm chip (e.g. SOUNDPEATS H3): FlyEQ can't control them, no issue is opened. */
@Composable
private fun QualcommNotice() = NotSupportedNotice(R.string.unknown_qualcomm_title, R.string.unknown_qualcomm_detail)

/** "Are these AirPods-style earbuds?" Yes / No, other headphones / Not sure. */
@Composable
private fun CloneQuestion(answer: CloneAnswer?, onAnswer: (CloneAnswer) -> Unit) {
    Column(Modifier.selectableGroup()) {
        Text(stringResource(R.string.unknown_clone_question), style = MaterialTheme.typography.titleSmall)
        listOf(
            CloneAnswer.YES to R.string.unknown_clone_yes,
            CloneAnswer.NO to R.string.unknown_clone_no,
            CloneAnswer.UNSURE to R.string.unknown_clone_unsure,
        ).forEach { (value, label) ->
            Row(
                Modifier.selectable(selected = answer == value, role = Role.RadioButton, onClick = { onAnswer(value) })
                    .padding(vertical = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                RadioButton(selected = answer == value, onClick = null)
                Text(stringResource(label), Modifier.padding(start = 8.dp), style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}

@Composable
private fun GateNote(text: Int) = Text(stringResource(text), style = MaterialTheme.typography.bodySmall,
    color = MaterialTheme.colorScheme.onSurfaceVariant)

/** Offer shown while no RACE earbuds are found; names Huilian earbuds when the system's cache points to them. */
@Composable
fun UnknownDevicesOffer(model: AppModel) {
    var open by remember { mutableStateOf(false) }
    val huilian = remember { model.unknownDeviceEntries().any { it.second.connected == true && it.second.guess == "huilian" } }
    if (huilian) HuilianNotice()
    else Text(stringResource(R.string.unknown_offer), style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant)
    FilledTonalButton(onClick = { open = true }) { Text(stringResource(R.string.unknown_button)) }
    if (open) UnknownDevicesDialog(model) { open = false }
}

/** Settings row, shown while not connected. */
@Composable
fun UnknownDevicesRow(model: AppModel) {
    var open by remember { mutableStateOf(false) }
    ListItem(
        onClick = { open = true },
        supportingContent = { Text(stringResource(R.string.unknown_row_detail)) },
        leadingContent = { Icon(Icons.AutoMirrored.Rounded.ManageSearch, null) },
        colors = transparentItem(),
    ) { Text(stringResource(R.string.unknown_button)) }
    if (open) UnknownDevicesDialog(model) { open = false }
}

/**
 * HR check for connected buds in read-only mode (docs/protocol.md → "HR builds"): after the user's consent FlyEQ
 * sends only `AT+CB` on classic SPP. An HR answer shows the amber "not supported yet" notice; the result goes into the
 * diagnostics export.
 */
@Composable
fun HRCheck(model: AppModel) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val result by model.hrResult.collectAsStateWithLifecycle()
    var ask by remember { mutableStateOf(false) }
    var running by remember { mutableStateOf(false) }
    var failure by remember { mutableStateOf<String?>(null) }
    when {
        result?.isHR == true -> {
            NotSupportedNotice(R.string.hr_detected_title, R.string.hr_detected_detail)
            HR.battery(result!!.answer)?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        running -> Text(stringResource(R.string.hr_check_running), style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
        else -> {
            Text(stringResource(R.string.hr_maybe), style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            OutlinedButton(onClick = { ask = true }) { Text(stringResource(R.string.hr_check)) }
            val message = failure ?: if (result != null) stringResource(R.string.hr_not_detected) else null
            message?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
    if (ask) {
        AlertDialog(
            onDismissRequest = { ask = false },
            title = { Text(stringResource(R.string.hr_check_title)) },
            text = { Text(stringResource(R.string.hr_check_hint)) },
            confirmButton = {
                TextButton(onClick = {
                    ask = false
                    running = true
                    failure = null
                    scope.launch {
                        try {
                            model.probeHR()
                        } catch (e: Exception) {
                            failure = context.getString(R.string.hr_failed, e.message ?: e.javaClass.simpleName)
                        }
                        running = false
                    }
                }) { Text(stringResource(R.string.hr_check_start)) }
            },
            dismissButton = { TextButton(onClick = { ask = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

/** Amber "detected, not supported yet" notice (Huilian, HR). */
@Composable
private fun NotSupportedNotice(title: Int, detail: Int) {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Rounded.Warning, null, tint = AppColor.warn, modifier = Modifier.size(18.dp))
            Text(stringResource(title), style = MaterialTheme.typography.titleSmall, color = AppColor.warn)
        }
        Text(stringResource(detail), style = MaterialTheme.typography.bodySmall)
    }
}

/**
 * "Which model do you have?" from the community table ([CloneModels]): the models that use the detected chip (or the
 * detection guess), plus "I don't know". The choice only goes into the diagnostics report; it never unlocks anything.
 */
@Composable
fun ModelPicker(model: AppModel, key: String, candidates: List<CloneModel>, detected: CloneModel? = null) {
    if (candidates.isEmpty()) return
    val chosen by model.cloneModels.collectAsStateWithLifecycle()
    val id = chosen[key]
    var open by remember { mutableStateOf(false) }
    // Until the user picks, the model the buds give away themselves (CloneModels.detect) stands in.
    val picked = CloneModels.model(id) ?: detected.takeIf { id.isNullOrEmpty() }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(stringResource(R.string.model_pick_title), style = MaterialTheme.typography.titleSmall)
        Box {
            OutlinedButton(onClick = { open = true }) {
                Text(when {
                    picked != null && picked === detected && id.isNullOrEmpty() -> stringResource(R.string.model_recognised, picked.name)
                    picked != null -> picked.name
                    id == CloneModels.UNKNOWN -> stringResource(R.string.model_unknown)
                    else -> stringResource(R.string.model_pick)
                })
            }
            ExpressiveMenu(open, { open = false }, listOf(
                candidates.map { m -> MenuAction(m.name, selected = id == m.id) { model.chooseCloneModel(key, m.id) } },
                listOf(MenuAction(stringResource(R.string.model_unknown), selected = id == CloneModels.UNKNOWN) {
                    model.chooseCloneModel(key, CloneModels.UNKNOWN)
                }),
            ))
        }
        val features = picked?.features.orEmpty()
        val labels = features.map { stringResource(featureLabel(it)) }
        Text(
            if (features.isNotEmpty()) stringResource(R.string.model_expected,
                labels.joinToString(", "))
            else stringResource(R.string.model_pick_hint),
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

private fun featureLabel(key: String): Int = when (key) {
    CloneModels.F.eq -> R.string.feature_eq
    CloneModels.F.customEQ -> R.string.feature_custom_eq
    CloneModels.F.anc -> R.string.feature_anc
    CloneModels.F.touch -> R.string.feature_touch
    CloneModels.F.pressureSensitivity -> R.string.feature_pressure
    CloneModels.F.headTracking -> R.string.feature_head_tracking
    else -> R.string.feature_anc_balance
}

/**
 * Asked once where the model matters (sharing, the gallery's "My earbuds"), and only when the chip fits more than one
 * model: a single one is taken without asking. Gone once answered ("I don't know" counts); Settings can change it.
 */
@Composable
fun ModelQuestion(model: AppModel) {
    val picked by model.cloneModels.collectAsStateWithLifecycle()
    val buds by model.buds.collectAsStateWithLifecycle()
    val question = remember(picked, buds.chip, buds.isReady) { model.modelQuestion() }
    androidx.compose.animation.AnimatedVisibility(question != null) {
        val q = question ?: return@AnimatedVisibility
        var open by remember { mutableStateOf(false) }
        androidx.compose.material3.Card(colors = androidx.compose.material3.CardDefaults.cardColors(containerColor = paneColor())) {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(stringResource(R.string.model_pick_title), style = MaterialTheme.typography.titleSmall)
                Text(stringResource(R.string.model_question_detail), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                Box {
                    OutlinedButton(onClick = { open = true }) { Text(stringResource(R.string.model_pick)) }
                    ExpressiveMenu(open, { open = false }, listOf(
                        q.second.map { m -> MenuAction(m.name) { model.chooseCloneModel(q.first, m.id) } },
                        listOf(MenuAction(stringResource(R.string.model_unknown)) { model.chooseCloneModel(q.first, CloneModels.UNKNOWN) }),
                    ))
                }
            }
        }
    }
}
