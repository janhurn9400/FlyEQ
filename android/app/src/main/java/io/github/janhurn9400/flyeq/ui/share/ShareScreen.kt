package io.github.janhurn9400.flyeq.ui.share

import kotlin.math.roundToInt
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.layout.layout
import io.github.janhurn9400.flyeq.ui.LocalFoldLayout
import io.github.janhurn9400.flyeq.ui.ModelQuestion
import io.github.janhurn9400.flyeq.ui.TextButton
import androidx.compose.material.icons.rounded.GridView
import android.content.ClipData
import android.content.Context
import android.content.Intent
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.RowScope
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.SplitButtonDefaults
import androidx.compose.material3.SplitButtonLayout
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.style.TextOverflow
import io.github.janhurn9400.flyeq.ui.ExpressiveMenu
import io.github.janhurn9400.flyeq.ui.MenuAction
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.Link
import androidx.compose.material.icons.rounded.Share
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.compose.rememberLauncherForActivityResult
import android.widget.Toast
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Image
import androidx.compose.material.icons.rounded.DarkMode
import androidx.compose.material.icons.rounded.LightMode
import androidx.compose.material3.ExperimentalMaterial3Api
import io.github.janhurn9400.flyeq.ui.FilledTonalIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import androidx.compose.runtime.withFrameMillis
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.ui.isWide
import io.github.janhurn9400.flyeq.race.SharedPreset
import io.github.janhurn9400.flyeq.race.displayBands
import io.github.janhurn9400.flyeq.race.effectiveTheme
import io.github.janhurn9400.flyeq.race.shared
import io.github.janhurn9400.flyeq.ui.BackButton
import io.github.janhurn9400.flyeq.ui.fadeThrough
import io.github.janhurn9400.flyeq.ui.popThrough
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

/** Seconds since the screen opened, scaled to about one blob loop every 10 s. */
@Composable
fun blobTime(): Double = produceState(android.os.SystemClock.uptimeMillis() / 1000.0 * 2.6) {
    // One clock for all: two auras next to or over each other always show the same picture.
    while (true) withFrameMillis { value = it / 1000.0 * 2.6 }
}.value

/**
 * Share one EQ (iOS: ShareView): the card in the middle (name and author editable in place, curve, QR code),
 * colour choice below, then image, file and link. The colour blobs move behind it.
 */
@Composable
fun ShareScreen(model: AppModel, id: String, onBack: () -> Unit) {
    val list by model.customEQs.collectAsStateWithLifecycle()
    val plain = PresetTheme.at(list.firstOrNull { it.id == id }?.effectiveTheme ?: 0).plainDark
    val look = io.github.janhurn9400.flyeq.ui.LocalAppLook.current
    // A plain light or dark card turns the whole screen (bars, buttons, status bar) to that mode, like the image.
    val dark = plain ?: look.dark
    val view = androidx.compose.ui.platform.LocalView.current
    androidx.compose.runtime.DisposableEffect(dark) {
        val window = (view.context as? android.app.Activity)?.window
        val bars = window?.let { androidx.core.view.WindowCompat.getInsetsController(it, view) }
        val before = bars?.isAppearanceLightStatusBars
        bars?.isAppearanceLightStatusBars = !dark
        onDispose { before?.let { bars.isAppearanceLightStatusBars = it } }
    }
    io.github.janhurn9400.flyeq.ui.FlyEQTheme(look.copy(dark = dark, aura = null)) { ShareContent(model, id, onBack) }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ShareContent(model: AppModel, id: String, onBack: () -> Unit) {
    val motion = MaterialTheme.motionScheme
    val list by model.customEQs.collectAsStateWithLifecycle()
    val author by model.shareAuthor.collectAsStateWithLifecycle()
    val eq = list.firstOrNull { it.id == id }
    val theme = PresetTheme.at(eq?.effectiveTheme ?: 0)
    // Plain cards are light or dark whatever the app uses, so the screen matches the image.
    val dark = theme.plainDark ?: io.github.janhurn9400.flyeq.ui.isAppDark()
    val t = blobTime()
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val haptics = LocalHapticFeedback.current
    var copied by remember { mutableStateOf(false) }
    var rendering by remember { mutableStateOf(false) }
    val primary = if (dark) Color.White else Color(0xFF111118)
    val secondary = primary.copy(alpha = 0.62f)

    Box(Modifier.fillMaxSize()) {
        Canvas(Modifier.fillMaxSize()) { drawVeiledBlobs(theme, t, dark) }
        Scaffold(
            containerColor = Color.Transparent,
            topBar = {
                TopAppBar(
                    title = { Text(stringResource(R.string.share_title)) },
                    navigationIcon = { BackButton(onBack) },
                    colors = TopAppBarDefaults.topAppBarColors(containerColor = Color.Transparent),
                )
            },
        ) { padding ->
            if (eq == null) return@Scaffold
            // Recomposes when the model question is answered, so the preset carries the model at once.
            @Suppress("UNUSED_VARIABLE") val picked by model.cloneModels.collectAsStateWithLifecycle()
            val preset = eq.shared(author.ifBlank { null }, model.presetOrigin(eq.base))
            val valid = runCatching { preset.validated() }.getOrNull()
            val link = valid?.let { runCatching { it.link() }.getOrNull() }
            val shown = valid ?: preset
            // The card: what ends up on the image.
            val card: @Composable () -> Unit = {
                Column(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(32.dp))
                        .background(if (dark) Color.White.copy(alpha = 0.09f) else Color.White.copy(alpha = 0.5f))
                        .border(1.dp, Color.White.copy(alpha = if (dark) 0.18f else 0.7f), RoundedCornerShape(32.dp))
                        .padding(24.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    PosterHeader(shown, primary)
                    val nameLabel = stringResource(R.string.share_name)
                    BasicTextField(
                        value = eq.name,
                        onValueChange = { model.renameCustom(id, it.take(SharedPreset.MAX_NAME_LENGTH)) },
                        textStyle = TextStyle(color = primary, fontSize = 26.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center),
                        cursorBrush = SolidColor(primary),
                        modifier = Modifier.fillMaxWidth().semantics { contentDescription = nameLabel },
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(stringResource(R.string.share_base, shown.posterBaseTitle) + " · ", color = secondary, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                        BasicTextField(
                            value = author,
                            onValueChange = model::setShareAuthor,
                            singleLine = true,
                            textStyle = TextStyle(color = secondary, fontSize = 13.sp, fontWeight = FontWeight.Medium),
                            cursorBrush = SolidColor(primary),
                            keyboardOptions = KeyboardOptions(autoCorrectEnabled = false),
                            modifier = Modifier.width(140.dp),
                            decorationBox = { inner ->
                                if (author.isEmpty()) Text(stringResource(R.string.share_author), color = secondary.copy(alpha = 0.45f), fontSize = 13.sp)
                                inner()
                            },
                        )
                    }
                    Canvas(Modifier.fillMaxWidth().height(54.dp)) { drawPresetCurve(shown.displayBands, theme, secondary.copy(alpha = 0.4f)) }
                    Box(Modifier.size(210.dp), contentAlignment = Alignment.Center) {
                        AnimatedContent(link, label = "qr", transitionSpec = { fadeThrough(motion) }) { l ->
                            if (l != null) {
                                Box(Modifier.size(210.dp).clip(RoundedCornerShape(24.dp)).background(Color.White).padding(14.dp)) {
                                    QRCode(l, theme.ink, Modifier.fillMaxSize())
                                }
                            } else {
                                Text(stringResource(R.string.share_needs_name), color = secondary, textAlign = TextAlign.Center)
                            }
                        }
                    }
                }
            }
            val controls: @Composable ColumnScope.() -> Unit = {
                // Colour themes.
                Row(horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically) {
                    // Plain light and dark cards, without aura.
                    listOf(SharedPreset.PLAIN_LIGHT_THEME, SharedPreset.PLAIN_DARK_THEME).forEach { i ->
                        val th = PresetTheme.at(i)
                        val selected = i == eq.effectiveTheme
                        val label = stringResource(th.name)
                        val plainDark = th.plainDark == true
                        Box(
                            Modifier.size(32.dp).clip(CircleShape)
                                .border(if (selected) 2.dp else 0.dp, if (selected) primary else Color.Transparent, CircleShape)
                                .clickable { haptics.performHapticFeedback(HapticFeedbackType.SegmentTick); model.setTheme(id, i) }
                                .semantics { this.selected = selected; contentDescription = label }
                                .padding(5.dp)
                                .clip(CircleShape)
                                .background(baseColor(plainDark))
                                .border(0.5.dp, Color.Gray.copy(alpha = 0.5f), CircleShape),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(if (plainDark) Icons.Rounded.DarkMode else Icons.Rounded.LightMode, null, Modifier.size(13.dp),
                                tint = if (plainDark) Color.White else Color.Black.copy(alpha = 0.7f))
                        }
                    }
                    Box(Modifier.padding(horizontal = 4.dp).size(1.dp, 18.dp).background(secondary.copy(alpha = 0.4f)))
                    PresetTheme.all.forEachIndexed { i, th ->
                        val selected = i == eq.effectiveTheme
                        val label = stringResource(th.name)
                        Box(
                            Modifier.size(32.dp).clip(CircleShape)
                                .border(if (selected) 2.dp else 0.dp, if (selected) primary else Color.Transparent, CircleShape)
                                .clickable { haptics.performHapticFeedback(HapticFeedbackType.SegmentTick); model.setTheme(id, i) }
                                .semantics { this.selected = selected; contentDescription = label }
                                .padding(5.dp)
                                .clip(CircleShape)
                                .background(Brush.sweepGradient(listOf(th.colors[0], th.colors[2], th.colors[4], th.colors[8], th.colors[0]))),
                        )
                    }
                }

                ModelQuestion(model)

                // Image and file each open a small menu: share, or keep a copy (gallery, Files), as on the Mac.
                var imageMenu by remember { mutableStateOf(false) }
                var fileMenu by remember { mutableStateOf(false) }
                val savedImage = stringResource(R.string.share_saved_gallery)
                val savedFile = stringResource(R.string.share_saved_file)
                val failed = stringResource(R.string.share_save_failed)
                val fileName = "${shown.fileBaseName}.${SharedPreset.FILE_EXTENSION}"
                val saveFile = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")) { uri ->
                    val data = valid?.fileData() ?: return@rememberLauncherForActivityResult
                    uri ?: return@rememberLauncherForActivityResult
                    scope.launch {
                        val ok = withContext(Dispatchers.IO) {
                            runCatching { context.contentResolver.openOutputStream(uri)?.use { it.write(data) } != null }.getOrDefault(false)
                        }
                        Toast.makeText(context, if (ok) savedFile else failed, Toast.LENGTH_SHORT).show()
                    }
                }
                fun withPoster(block: suspend (ByteArray) -> Unit) {
                    val l = link ?: return
                    rendering = true
                    scope.launch {
                        try { block(withContext(Dispatchers.Default) { Poster.png(context, shown, l, dark, t) }) } finally { rendering = false }
                    }
                }

                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    // Split buttons (Material 3 Expressive): the main part shares, the arrow opens the other way to keep it.
                    ShareSplitButton(
                        label = stringResource(R.string.share_image), icon = Icons.Rounded.Image, tonal = false,
                        enabled = link != null && !rendering, expanded = imageMenu, onExpandedChange = { imageMenu = it },
                        onShare = { withPoster { shareFile(context, it, "${shown.fileBaseName}.png", "image/png") } },
                        menu = listOf(
                            MenuAction(stringResource(R.string.share_save_gallery), Icons.Rounded.Download) {
                                withPoster { png ->
                                    val ok = withContext(Dispatchers.IO) { saveToGallery(context, png, "${shown.fileBaseName}.png") }
                                    Toast.makeText(context, if (ok) savedImage else failed, Toast.LENGTH_SHORT).show()
                                }
                            },
                        ),
                        modifier = Modifier.weight(1f),
                    )
                    ShareSplitButton(
                        label = stringResource(R.string.share_file), icon = Icons.Rounded.Description, tonal = true,
                        enabled = link != null, expanded = fileMenu, onExpandedChange = { fileMenu = it },
                        onShare = { valid?.let { shareFile(context, it.fileData(), fileName, "application/json") } },
                        menu = listOf(
                            MenuAction(stringResource(R.string.share_save_files), Icons.Rounded.Folder) { saveFile.launch(fileName) },
                        ),
                        modifier = Modifier.weight(1f),
                    )
                    FilledTonalIconButton(
                        onClick = {
                            val l = link ?: return@FilledTonalIconButton
                            val cm = context.getSystemService(android.content.ClipboardManager::class.java)
                            cm.setPrimaryClip(ClipData.newPlainText("FlyEQ", l))
                            haptics.performHapticFeedback(HapticFeedbackType.Confirm)
                            copied = true
                            scope.launch { delay(1500); copied = false }
                        },
                        enabled = link != null,
                    ) {
                        AnimatedContent(copied, label = "copied", transitionSpec = { popThrough(motion) }) { c ->
                            Icon(if (c) Icons.Rounded.Check else Icons.Rounded.Link, stringResource(R.string.share_copy_link))
                        }
                    }
                }
                var submitting by remember { mutableStateOf(false) }
                if (submitting) valid?.let { GallerySubmitDialog(it) { submitting = false } }
                TextButton(onClick = { submitting = true }, enabled = valid != null,
                    modifier = Modifier.align(Alignment.CenterHorizontally)) {
                    Icon(Icons.Rounded.GridView, null, Modifier.padding(end = 8.dp))
                    Text(stringResource(R.string.gallery_submit))
                }
            }
            BoxWithConstraints(Modifier.fillMaxSize().padding(padding)) {
                val fold = LocalFoldLayout.current
                // Half open on the table: the card stands in the upper half, the controls lie in the lower one.
                if (fold.tabletop) Column(Modifier.fillMaxSize()) {
                    Box(Modifier.fillMaxWidth().height((fold.first - padding.calculateTopPadding()).coerceAtLeast(120.dp))
                        .padding(24.dp, 8.dp, 24.dp, 16.dp), Alignment.Center) { Box(Modifier.shrinkToFit().widthIn(max = 480.dp)) { card() } }
                    Column(Modifier.fillMaxSize().padding(top = fold.hinge).verticalScroll(rememberScrollState()).padding(24.dp, 16.dp, 24.dp, 32.dp),
                        Arrangement.spacedBy(18.dp), Alignment.CenterHorizontally) {
                        Column(Modifier.widthIn(max = 480.dp), Arrangement.spacedBy(18.dp), Alignment.CenterHorizontally) { controls() }
                    }
                }
                // Tablets and unfolded foldables: card and controls side by side, nothing runs across the fold.
                else if (isWide(maxWidth, maxHeight + padding.calculateTopPadding())) Row(Modifier.fillMaxSize()) {
                    val side = Modifier.weight(1f).fillMaxHeight().verticalScroll(rememberScrollState()).padding(24.dp, 8.dp, 24.dp, 32.dp)
                    Column(side, Arrangement.Center, Alignment.CenterHorizontally) { Box(Modifier.widthIn(max = 480.dp)) { card() } }
                    Column(side, Arrangement.spacedBy(18.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
                        Column(Modifier.widthIn(max = 480.dp), Arrangement.spacedBy(18.dp), Alignment.CenterHorizontally) { controls() }
                    }
                } else Column(
                    Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(24.dp, 8.dp, 24.dp, 32.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(18.dp),
                ) { card(); controls() }
            }
        }
    }
}

/** Draws the content smaller as a whole when it is higher than the room it has. */
private fun Modifier.shrinkToFit() = layout { measurable, constraints ->
    val whole = measurable.measure(constraints.copy(minHeight = 0, maxHeight = androidx.compose.ui.unit.Constraints.Infinity))
    val scale = minOf(1f, constraints.maxHeight / whole.height.toFloat())
    layout((whole.width * scale).roundToInt(), (whole.height * scale).roundToInt()) {
        whole.placeWithLayer(0, 0) { scaleX = scale; scaleY = scale; transformOrigin = TransformOrigin(0f, 0f) }
    }
}

@Composable
fun PosterHeader(preset: SharedPreset, primary: Color) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        AppMark(Modifier.size(22.dp))
        Text("FlyEQ", color = primary, fontWeight = FontWeight.Bold, fontSize = 14.sp, modifier = Modifier.padding(start = 8.dp))
        Spacer(Modifier.weight(1f))
        Text(preset.posterModeTitle.uppercase(), color = primary, fontSize = 9.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 0.8.sp,
            modifier = Modifier.clip(CircleShape).background(primary.copy(alpha = 0.08f)).padding(horizontal = 8.dp, vertical = 4.dp))
    }
}

/** Hands bytes to the system share sheet as a file (cache/shared, via FileProvider). */
/** Saves a PNG to the gallery (Pictures/FlyEQ). No permission needed from Android 10 on. */
fun saveToGallery(context: Context, png: ByteArray, name: String): Boolean = runCatching {
    val resolver = context.contentResolver
    val values = android.content.ContentValues().apply {
        put(android.provider.MediaStore.Images.Media.DISPLAY_NAME, name)
        put(android.provider.MediaStore.Images.Media.MIME_TYPE, "image/png")
        put(android.provider.MediaStore.Images.Media.RELATIVE_PATH, "${android.os.Environment.DIRECTORY_PICTURES}/FlyEQ")
        put(android.provider.MediaStore.Images.Media.IS_PENDING, 1)
    }
    val uri = resolver.insert(android.provider.MediaStore.Images.Media.getContentUri(android.provider.MediaStore.VOLUME_EXTERNAL_PRIMARY), values)
        ?: return false
    try {
        resolver.openOutputStream(uri)?.use { it.write(png) } ?: error("no stream")
        resolver.update(uri, android.content.ContentValues().apply { put(android.provider.MediaStore.Images.Media.IS_PENDING, 0) }, null, null)
        true
    } catch (e: Exception) {
        resolver.delete(uri, null, null)
        false
    }
}.getOrDefault(false)

fun shareFile(context: Context, data: ByteArray, name: String, mime: String) {
    val dir = File(context.cacheDir, "shared").apply { mkdirs() }
    dir.listFiles()?.forEach { it.delete() } // only the latest share is kept
    val file = File(dir, name).apply { writeBytes(data) }
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    val send = Intent(Intent.ACTION_SEND).apply {
        // Few apps take "application/json" (on some phones none at all, so the chooser was empty): files other than
        // pictures go out as a generic file, which messengers, mail, Drive and Bluetooth all accept.
        type = if (mime.startsWith("image/")) mime else "application/octet-stream"
        putExtra(Intent.EXTRA_STREAM, uri)
        clipData = ClipData.newRawUri(name, uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    // Phones without messengers, mail or cloud apps may have nothing that takes a file (then Android only says
    // "no app can perform this action"). Text files go out as text instead; otherwise say so.
    if (!mime.startsWith("image/") && shareTargets(context, send) == 0) {
        val text = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_SUBJECT, name)
            putExtra(Intent.EXTRA_TEXT, data.toString(Charsets.UTF_8))
        }
        if (data.size <= 100_000 && shareTargets(context, text) > 0) startChooser(context, text)
        else Toast.makeText(context, context.getString(io.github.janhurn9400.flyeq.R.string.share_no_app), Toast.LENGTH_LONG).show()
        return
    }
    startChooser(context, send)
}

/** Apps other than FlyEQ that take this share. */
private fun shareTargets(context: Context, intent: Intent): Int =
    context.packageManager.queryIntentActivities(intent, 0).count { it.activityInfo.packageName != context.packageName }

private fun startChooser(context: Context, send: Intent) {
    val chooser = Intent.createChooser(send, null).apply {
        // FlyEQ accepts presets and pictures itself; sharing back into the app is never what is meant here.
        putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS, arrayOf(android.content.ComponentName(context, io.github.janhurn9400.flyeq.MainActivity::class.java)))
    }
    context.startActivity(chooser)
}

/**
 * Material 3 Expressive split button: the leading part runs [onShare], the trailing arrow toggles a menu with
 * [menu] (the arrow turns while it is open).
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun ShareSplitButton(
    label: String, icon: ImageVector, tonal: Boolean, enabled: Boolean,
    expanded: Boolean, onExpandedChange: (Boolean) -> Unit, onShare: () -> Unit, menu: List<MenuAction>,
    modifier: Modifier = Modifier,
) {
    val more = stringResource(R.string.share_more)
    SplitButtonLayout(
        modifier = modifier,
        leadingButton = {
            val content: @Composable RowScope.() -> Unit = {
                Icon(icon, null, Modifier.size(SplitButtonDefaults.LeadingIconSize))
                Spacer(Modifier.width(8.dp))
                Text(label, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            if (tonal) SplitButtonDefaults.TonalLeadingButton(onClick = onShare, enabled = enabled, content = content)
            else SplitButtonDefaults.LeadingButton(onClick = onShare, enabled = enabled, content = content)
        },
        trailingButton = {
            Box {
                val rotation by animateFloatAsState(if (expanded) 180f else 0f, MaterialTheme.motionScheme.fastSpatialSpec(), label = "arrow")
                val arrow: @Composable RowScope.() -> Unit = {
                    Icon(Icons.Rounded.KeyboardArrowDown, more,
                        Modifier.size(SplitButtonDefaults.TrailingIconSize).graphicsLayer { rotationZ = rotation })
                }
                if (tonal) SplitButtonDefaults.TonalTrailingButton(checked = expanded, onCheckedChange = onExpandedChange,
                    enabled = enabled, content = arrow)
                else SplitButtonDefaults.TrailingButton(checked = expanded, onCheckedChange = onExpandedChange,
                    enabled = enabled, content = arrow)
                ExpressiveMenu(expanded, { onExpandedChange(false) }, listOf(menu))
            }
        },
    )
}
