package io.github.janhurn9400.flyeq.ui.share

import android.content.ClipData
import android.content.Context
import android.content.Intent
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.Canvas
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
import androidx.compose.material.icons.rounded.DarkMode
import androidx.compose.material.icons.rounded.LightMode
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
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
import io.github.janhurn9400.flyeq.race.SharedPreset
import io.github.janhurn9400.flyeq.race.displayBands
import io.github.janhurn9400.flyeq.race.effectiveTheme
import io.github.janhurn9400.flyeq.race.shared
import io.github.janhurn9400.flyeq.ui.BackButton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

/** Seconds since the screen opened, scaled to about one blob loop every 10 s. */
@Composable
fun blobTime(): Double = produceState(0.0) {
    val start = withFrameMillis { it }
    while (true) withFrameMillis { value = (it - start) / 1000.0 * 2.6 }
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
        Canvas(Modifier.fillMaxSize()) { drawBlobs(theme, t, dark) }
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
            val preset = eq.shared(author.ifBlank { null })
            val valid = runCatching { preset.validated() }.getOrNull()
            val link = valid?.let { runCatching { it.link() }.getOrNull() }
            val shown = valid ?: preset
            Column(
                Modifier.fillMaxSize().padding(padding).verticalScroll(rememberScrollState()).padding(24.dp, 8.dp, 24.dp, 32.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(18.dp),
            ) {
                // The card: what ends up on the image.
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
                        AnimatedContent(link, label = "qr") { l ->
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

                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Button(
                        onClick = {
                            val l = link ?: return@Button
                            rendering = true
                            scope.launch {
                                val png = withContext(Dispatchers.Default) { Poster.png(context, shown, l, dark, t) }
                                shareFile(context, png, "${shown.fileBaseName}.png", "image/png")
                                rendering = false
                            }
                        },
                        enabled = link != null && !rendering,
                        modifier = Modifier.weight(1f),
                    ) {
                        Icon(Icons.Rounded.Share, null, Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(stringResource(R.string.share_image), maxLines = 1)
                    }
                    FilledTonalButton(
                        onClick = { valid?.let { shareFile(context, it.fileData(), "${it.fileBaseName}.${SharedPreset.FILE_EXTENSION}", "application/json") } },
                        enabled = link != null,
                        modifier = Modifier.weight(1f),
                    ) {
                        Icon(Icons.Rounded.Description, null, Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(stringResource(R.string.share_file), maxLines = 1)
                    }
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
                        AnimatedContent(copied, label = "copied") { c ->
                            Icon(if (c) Icons.Rounded.Check else Icons.Rounded.Link, stringResource(R.string.share_copy_link))
                        }
                    }
                }
            }
        }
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
fun shareFile(context: Context, data: ByteArray, name: String, mime: String) {
    val dir = File(context.cacheDir, "shared").apply { mkdirs() }
    dir.listFiles()?.forEach { it.delete() } // only the latest share is kept
    val file = File(dir, name).apply { writeBytes(data) }
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    val send = Intent(Intent.ACTION_SEND).apply {
        type = mime
        putExtra(Intent.EXTRA_STREAM, uri)
        clipData = ClipData.newRawUri(name, uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    val chooser = Intent.createChooser(send, null).apply {
        // FlyEQ accepts presets and pictures itself; sharing back into the app is never what is meant here.
        putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS, arrayOf(android.content.ComponentName(context, io.github.janhurn9400.flyeq.MainActivity::class.java)))
    }
    context.startActivity(chooser)
}
