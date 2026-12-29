package io.github.janhurn9400.flyeq.ui.share

import io.github.janhurn9400.flyeq.race.CustomEQ
import io.github.janhurn9400.flyeq.race.from
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Add
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.DisposableEffect
import android.content.Context
import android.graphics.ImageDecoder
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Notes
import androidx.compose.material.icons.rounded.ContentPaste
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.GridView
import androidx.compose.material.icons.rounded.Image
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.QrCodeScanner
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.AlertDialog
import io.github.janhurn9400.flyeq.ui.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import io.github.janhurn9400.flyeq.ui.FilledTonalButton
import androidx.compose.material3.Icon
import io.github.janhurn9400.flyeq.ui.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import io.github.janhurn9400.flyeq.ui.OutlinedButton
import io.github.janhurn9400.flyeq.ui.Switch
import androidx.compose.material3.Text
import io.github.janhurn9400.flyeq.ui.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.CloneModel
import io.github.janhurn9400.flyeq.race.CloneModels
import io.github.janhurn9400.flyeq.race.PresetLibrary
import io.github.janhurn9400.flyeq.race.STANDARD_PRESET
import io.github.janhurn9400.flyeq.race.SharedPreset
import io.github.janhurn9400.flyeq.race.adaptedTo
import io.github.janhurn9400.flyeq.race.displayBands
import io.github.janhurn9400.flyeq.ui.AppColor
import io.github.janhurn9400.flyeq.ui.ExpressiveMenu
import io.github.janhurn9400.flyeq.ui.MenuAction
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Reads a picked or received file, at most [max] bytes (preset files are small). */
fun readLimited(context: Context, uri: Uri, max: Int = PresetLibrary.MAX_FILE_SIZE): ByteArray? = runCatching {
    context.contentResolver.openInputStream(uri)?.use { input ->
        val out = java.io.ByteArrayOutputStream()
        val buf = ByteArray(8192)
        while (true) {
            val n = input.read(buf)
            if (n < 0) break
            out.write(buf, 0, n)
            if (out.size() > max) return null
        }
        out.toByteArray()
    }
}.getOrNull()

/** The file's display name (e.g. "Model X ParametricEQ.txt"), if the provider gives one. */
fun displayName(context: Context, uri: Uri): String? = runCatching {
    context.contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
        if (c.moveToFirst()) c.getString(0) else null
    }
}.getOrNull()

/** FlyEQ links in the QR codes of a picture. */
fun linksInImage(context: Context, uri: Uri): List<String> = runCatching {
    val bitmap = ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { d, info, _ ->
        d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        val long = maxOf(info.size.width, info.size.height)
        if (long > 3000) d.setTargetSampleSize((long + 2999) / 3000)
    }
    QRReader.links(bitmap)
}.getOrDefault(emptyList())

/**
 * "+" on the Equalizer tab: a new EQ, one found by ear, or one from elsewhere (same menu as on iOS and the Mac). Every
 * import ends in [AppModel.openLink] / [AppModel.openFile], which only parse and validate: the preview still asks before
 * anything is stored or sent.
 */
@Composable
fun AddEQButton(model: AppModel, onScan: () -> Unit, onGallery: () -> Unit, onFindSound: () -> Unit, onNew: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val buds by model.buds.collectAsStateWithLifecycle()
    val profile by model.currentProfileID.collectAsStateWithLifecycle()
    var menu by remember { mutableStateOf(false) }
    var importing by remember { mutableStateOf(false) }
    val noQR = stringResource(R.string.import_no_qr)
    val unreadable = stringResource(R.string.import_not_preset)
    val file = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        uri ?: return@rememberLauncherForActivityResult
        scope.launch {
            val data = withContext(Dispatchers.IO) { readLimited(context, uri) }
            val name = withContext(Dispatchers.IO) { displayName(context, uri) }?.substringBeforeLast('.')
            if (data == null) model.reportImportError(unreadable) else model.openFile(data, false, name)
        }
    }
    val photo = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        uri ?: return@rememberLauncherForActivityResult
        scope.launch {
            val link = withContext(Dispatchers.Default) { linksInImage(context, uri) }.firstOrNull()
            if (link == null) model.reportImportError(noQR) else model.openLink(link, false)
        }
    }
    val pasteLink = rememberPasteLink(model, false)
    Box {
        IconButton(onClick = { menu = true }) { Icon(Icons.Rounded.Add, stringResource(R.string.eq_add)) }
        ExpressiveMenu(menu, { menu = false }, listOf(
            listOf(
                MenuAction(stringResource(R.string.new_eq), Icons.Rounded.Add, enabled = profile != null, onClick = onNew),
                MenuAction(stringResource(R.string.find_my_sound_btn), Icons.Rounded.LibraryMusic, enabled = model.canUseHearing(buds), onClick = onFindSound),
            ),
            listOf(MenuAction(stringResource(R.string.import_preset), Icons.Rounded.Download, opens = true) { importing = true }),
        ))
        // Material has no nested menus on phones: the submenu takes the menu's place.
        ExpressiveMenu(importing, { importing = false }, listOf(
            listOf(MenuAction(stringResource(R.string.import_from_gallery), Icons.Rounded.GridView, onClick = onGallery)),
            listOf(
                MenuAction(stringResource(R.string.import_paste), Icons.Rounded.ContentPaste) { pasteLink() },
                MenuAction(stringResource(R.string.eq_text_paste), Icons.AutoMirrored.Rounded.Notes) { model.importEQText(QRReader.pastedText(context)) },
                MenuAction(stringResource(R.string.import_file), Icons.Rounded.Folder) { file.launch(arrayOf("*/*")) },
                MenuAction(stringResource(R.string.import_scan), Icons.Rounded.QrCodeScanner, onClick = onScan),
                MenuAction(stringResource(R.string.import_image), Icons.Rounded.Image) {
                    photo.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                },
            ),
        ))
    }
}

/** Preview of a received preset, in the look of the share card. Nothing is stored or sent before the user confirms. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun IncomingSheets(model: AppModel, onOpenEQ: (String) -> Unit = {}) {
    val preset by model.incomingPreset.collectAsStateWithLifecycle()
    val library by model.incomingLibrary.collectAsStateWithLifecycle()
    val buds by model.buds.collectAsStateWithLifecycle()
    // With the list full: pick an EQ to delete first, the preview stays until then.
    val makeRoom = io.github.janhurn9400.flyeq.ui.rememberMakeRoom(model)

    preset?.let { original ->
        val stock by model.stockCurves.collectAsStateWithLifecycle()
        val other = remember(original, stock, buds) { model.otherModel(original) }
        val adapted = remember(original, stock, buds) { if (other == null) null else original.adaptedTo(model.myModel(), stock) }
        // Off by default: the EQ comes as it was made, the adapted version is there to try.
        var adapts by remember(original) { mutableStateOf(false) }
        val p = if (adapts && adapted != null) adapted else original
        var listening by remember(original) { mutableStateOf(false) }
        val profile by model.currentProfileID.collectAsStateWithLifecycle()
        val noProfile = profile == null
        // Switching "Adapt" while listening is heard at once.
        LaunchedEffect(adapts) { if (listening) listening = model.previewTunerLive(CustomEQ.from(p)) }
        // Closed without adding: the sound from before comes back.
        val stillListening by rememberUpdatedState(listening)
        DisposableEffect(original) { onDispose { if (stillListening) model.stopPreview() } }
        val theme = PresetTheme.at(p.theme)
        val dark = theme.plainDark ?: io.github.janhurn9400.flyeq.ui.isAppDark()
        val primary = if (dark) Color.White else Color(0xFF111118)
        val secondary = primary.copy(alpha = 0.62f)
        val t = blobTime()
        ModalBottomSheet(onDismissRequest = model::dismissIncoming, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
            containerColor = baseColor(dark), dragHandle = null) {
            Box {
                Canvas(Modifier.matchParentSize()) { drawVeiledBlobs(theme, t, dark, base = false) }
                // The sheet's own handle sits on top of the gradient, so it reads as swipeable like every other sheet.
                androidx.compose.material3.BottomSheetDefaults.DragHandle(
                    Modifier.align(Alignment.TopCenter).offset(y = (-10).dp), color = primary.copy(alpha = 0.35f))
                Column(
                    Modifier.fillMaxWidth().navigationBarsPadding().padding(24.dp, 28.dp, 24.dp, 20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    PosterHeader(p, primary)
                    Text(p.name, color = primary, fontSize = 26.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
                    Text(listOfNotNull(stringResource(R.string.share_base, p.posterBaseTitle), p.author).joinToString(" · "),
                        color = secondary, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                    Canvas(Modifier.fillMaxWidth().height(70.dp).padding(vertical = 4.dp)) { drawPresetCurve(p.displayBands, theme, secondary.copy(alpha = 0.4f)) }
                    Text(stringResource(R.string.import_note), color = secondary, style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center)
                    val textNote by model.incomingNote.collectAsStateWithLifecycle()
                    if (textNote != null) {
                        Text(textNote!!, color = secondary, style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center)
                    } else if (!p.matchesChip) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Rounded.Warning, null, Modifier.size(16.dp), tint = AppColor.warn)
                            Text(stringResource(R.string.import_other_chip, p.chip), color = AppColor.warn, style = MaterialTheme.typography.bodySmall,
                                modifier = Modifier.padding(start = 6.dp))
                        }
                    } else if (other != null) {
                        ModelMismatch(original, other, CloneModels.model(model.myModel()), adapted != null, adapts, { adapts = it }, primary, secondary)
                    } else {
                        // Where it was made and what that means here: the curve adds to a factory tuning, so it sounds
                        // as intended only on the same tuning.
                        val device = p.origin?.device
                        val note = when (p.tuningMatch(stock)) {
                            SharedPreset.TuningMatch.FLAT -> device?.let { stringResource(R.string.import_made_on, it) }
                            SharedPreset.TuningMatch.SAME -> stringResource(R.string.import_same_tuning, device.orEmpty())
                            SharedPreset.TuningMatch.DIFFERENT -> stringResource(R.string.import_other_tuning, device.orEmpty())
                            SharedPreset.TuningMatch.UNKNOWN -> device?.let { stringResource(R.string.import_made_on_base, it) }
                                ?: stringResource(R.string.import_base_note)
                        }
                        if (note != null) Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(io.github.janhurn9400.flyeq.ui.budsIcon(CloneModels.model(p.origin?.model)), null, Modifier.size(16.dp), tint = secondary)
                            Text(note, color = secondary, style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center,
                                modifier = Modifier.padding(start = 6.dp))
                        }
                    }
                    io.github.janhurn9400.flyeq.ui.CleanBassNote(model, p.displayBands, io.github.janhurn9400.flyeq.race.EQPreset.of(p.base ?: -1), secondary)
                    if (noProfile) Text(stringResource(R.string.profile_connect_first), color = AppColor.warn, style = MaterialTheme.typography.bodySmall,
                        textAlign = TextAlign.Center)
                    // Cancel | Listen (live, nothing stored) | Add, as on iOS.
                    io.github.janhurn9400.flyeq.ui.ActionGroup({
                        OutlinedButton(onClick = model::dismissIncoming, modifier = it, contentPadding = PaddingValues(horizontal = 12.dp)) { io.github.janhurn9400.flyeq.ui.ButtonLabel(stringResource(R.string.cancel)) }
                    }, {
                        FilledTonalButton(
                            onClick = {
                                if (listening) { model.stopPreview(); listening = false }
                                else if (!model.isBusyWithEarbuds()) listening = model.previewTunerLive(CustomEQ.from(p))
                            },
                            enabled = AppModel.canWrite(buds) && buds.allowsCustomEQ,
                            contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 12.dp),
                            modifier = it,
                        ) {
                            Icon(if (listening) Icons.Rounded.Stop else Icons.Rounded.PlayArrow, null, Modifier.size(18.dp))
                            io.github.janhurn9400.flyeq.ui.SwapText(stringResource(if (listening) R.string.stop_listening else R.string.listen), listening,
                                Modifier.padding(start = 4.dp), style = MaterialTheme.typography.labelLarge,
                                color = androidx.compose.material3.LocalContentColor.current, maxLines = 1)
                        }
                    }, {
                        Button(onClick = {
                            makeRoom {
                                model.importPreset(p)?.let { id ->
                                    // What is heard now stays: it plays on as the added EQ.
                                    if (listening) { listening = false; model.endPreview(); model.applyCustom(id) }
                                }
                            }
                        }, enabled = !noProfile, modifier = it, contentPadding = PaddingValues(horizontal = 12.dp)) { io.github.janhurn9400.flyeq.ui.ButtonLabel(stringResource(R.string.import_add)) }
                    }, modifier = Modifier.padding(top = 8.dp), weights = listOf(1f, 1.3f, 1f))
                }
            }
        }
    }

    library?.let { inc ->
        val names = inc.library.presets.take(6).joinToString(", ") { it.name } + if (inc.count > 6) " …" else ""
        val new = inc.count - inc.existing
        AlertDialog(
            onDismissRequest = model::dismissIncoming,
            title = { Text(if (inc.warn) stringResource(R.string.library_warn_title) else pluralStringResource(R.plurals.library_title, inc.count, inc.count)) },
            text = {
                Text(buildString {
                    append(if (inc.warn) stringResource(R.string.library_warn_msg, inc.count, names) else "$names.")
                    if (inc.existing > 0) append("\n").append(pluralStringResource(R.plurals.library_existing, inc.existing, inc.existing))
                    if (inc.tuning != null) append("\n").append(stringResource(when { inc.warn -> R.string.library_tuning_foreign; inc.replacesTuning -> R.string.library_tuning_replace; else -> R.string.library_tuning_comes }))
                    append("\n").append(stringResource(R.string.library_no_write))
                })
            },
            confirmButton = {
                Row {
                    if (inc.tuning != null && inc.tuningOnRequest && new > 0) TextButton(onClick = { model.importLibrary(inc.library, inc.tuning) }) { Text(stringResource(R.string.library_add_and_tuning)) }
                    if (new > 0) TextButton(onClick = { model.importLibrary(inc.library, inc.confirmTuning) }) { Text(pluralStringResource(R.plurals.library_confirm, new, new)) }
                    else if (inc.tuning != null) TextButton(onClick = { model.importLibrary(inc.library, inc.tuning) }) { Text(stringResource(R.string.library_take_tuning)) }
                }
            },
            dismissButton = { TextButton(onClick = model::dismissIncoming) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

/** Made on another model: said clearly, with the choice to hear it adapted. Adding it as it is stays one tap away. */
@Composable
private fun ModelMismatch(preset: SharedPreset, other: CloneModel, mine: CloneModel?, canAdapt: Boolean, adapts: Boolean,
                          onAdapt: (Boolean) -> Unit, primary: Color, secondary: Color) {
    val name = mine?.name.orEmpty()
    Column(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(AppColor.warn.copy(alpha = 0.14f)).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Icon(Icons.Rounded.Warning, null, Modifier.size(20.dp), tint = AppColor.warn)
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(stringResource(R.string.import_mismatch_title, other.name), color = primary, style = MaterialTheme.typography.titleSmall)
                Text(stringResource(when {
                    // Its curve sits on the standard tuning, and every pair brings its own.
                    preset.base == STANDARD_PRESET.raw -> R.string.import_mismatch_standard
                    other.headphones != (mine?.headphones == true) -> R.string.import_mismatch_kind
                    else -> R.string.import_mismatch_other
                }, name), color = secondary, style = MaterialTheme.typography.bodySmall)
            }
        }
        if (canAdapt) Row(
            Modifier.fillMaxWidth().toggleable(adapts, role = Role.Switch, onValueChange = onAdapt),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(stringResource(R.string.import_adapt), color = primary, style = MaterialTheme.typography.titleSmall)
                Text(stringResource(R.string.import_adapt_detail), color = secondary, style = MaterialTheme.typography.bodySmall)
            }
            Switch(adapts, null)
        }
    }
}

/** "Paste link": a FlyEQ link on the clipboard opens right away, otherwise a dialog takes the link (paste or type). */
@androidx.compose.runtime.Composable
fun rememberPasteLink(model: AppModel, transfer: Boolean): () -> Unit {
    val context = androidx.compose.ui.platform.LocalContext.current
    var entering by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(false) }
    if (entering) LinkEntryDialog(onOpen = { entering = false; model.openLink(it, transfer) }, onDismiss = { entering = false })
    return { QRReader.pastedLink(context)?.let { model.openLink(it, transfer) } ?: run { entering = true } }
}

@androidx.compose.runtime.Composable
private fun LinkEntryDialog(onOpen: (String) -> Unit, onDismiss: () -> Unit) {
    var text by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf("") }
    var invalid by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(false) }
    val focus = androidx.compose.runtime.remember { androidx.compose.ui.focus.FocusRequester() }
    fun submit() { QRReader.linkInText(text)?.let(onOpen) ?: run { invalid = true } }
    androidx.compose.material3.AlertDialog(
        onDismissRequest = onDismiss,
        icon = { Icon(Icons.Rounded.ContentPaste, null) },
        title = { Text(stringResource(R.string.import_paste)) },
        text = {
            androidx.compose.foundation.layout.Column(verticalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(12.dp)) {
                Text(stringResource(R.string.import_no_link))
                androidx.compose.material3.OutlinedTextField(
                    value = text, onValueChange = { text = it; invalid = false },
                    modifier = Modifier.fillMaxWidth().focusRequester(focus),
                    placeholder = { Text("flyeq://preset?d=…") },
                    singleLine = true, isError = invalid,
                    supportingText = if (invalid) ({ Text(stringResource(R.string.import_not_link)) }) else null,
                    keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(
                        keyboardType = androidx.compose.ui.text.input.KeyboardType.Uri,
                        imeAction = androidx.compose.ui.text.input.ImeAction.Go, autoCorrectEnabled = false),
                    keyboardActions = androidx.compose.foundation.text.KeyboardActions(onGo = { submit() }),
                )
            }
        },
        confirmButton = { io.github.janhurn9400.flyeq.ui.TextButton(onClick = ::submit, enabled = text.isNotBlank()) { Text(stringResource(R.string.import_link_open)) } },
        dismissButton = { io.github.janhurn9400.flyeq.ui.TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) } },
    )
    androidx.compose.runtime.LaunchedEffect(Unit) { focus.requestFocus() }
}
