package io.github.janhurn9400.flyeq.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.MenuBook
import androidx.compose.material.icons.automirrored.rounded.Undo
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.Memory
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import io.github.janhurn9400.flyeq.R
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The write-up of the Max V3 TB's bass: cause, tests, wrong turns, risks. */
const val LIMITER_ANALYSIS_URL = "https://github.com/janhurn9400/FlyEQ/blob/main/docs/max-v3-bass.md"

/** The same in every language, to be typed exactly: spelling and capitals count. */
private const val SENTENCE = "I UNDERSTAND THESE RISKS"

/**
 * The warning before the Bass Fix page: large and calm on a still, muted red, the risks first. The lines only fade in one
 * after the other; no moving aura, so it is not taken for one of the app's playful pages. It opens the page only after the
 * sentence was typed exactly. [onAccept] null: only read again, nothing to confirm.
 * Mirror of FlyEQ/Sources/BassFix/BassFixWarning.swift.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BassFixWarning(onDismiss: () -> Unit, onAccept: (() -> Unit)?) {
    val dark = isAppDark()
    val red = if (dark) Color(0xFFFF736B) else Color(0xFFBD2126)
    val top = if (dark) Color(0xFF5C1217) else Color(0xFFF7CCC9)
    val bottom = if (dark) Color(0xFF260A0D) else Color(0xFFFCEDEB)
    val ink = if (dark) Color(0xFFFBEDEC) else Color(0xFF2B1111)
    val soft = ink.copy(alpha = 0.75f)
    val state = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val haptics = LocalHapticFeedback.current
    var typed by rememberSaveable { mutableStateOf("") }
    val entry = typed.trim()
    val confirmed = entry == SENTENCE
    /** So far every letter is right. */
    val onTrack = SENTENCE.startsWith(entry)
    fun close(then: () -> Unit = {}) { scope.launch { state.hide() }.invokeOnCompletion { then(); onDismiss() } }
    fun accept() { if (confirmed) close { onAccept?.invoke() } }
    LaunchedEffect(Unit) { haptics.performHapticFeedback(HapticFeedbackType.Reject) }

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = state, containerColor = top, contentColor = ink,
        contentWindowInsets = { androidx.compose.foundation.layout.WindowInsets(0) },
        modifier = Modifier.statusBarsPadding().padding(top = 8.dp)) {
        Column(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(top, bottom))).imePadding().navigationBarsPadding(),
            horizontalAlignment = Alignment.CenterHorizontally) {
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 28.dp).padding(top = 12.dp, bottom = 24.dp).widthIn(max = 560.dp),
                verticalArrangement = Arrangement.spacedBy(20.dp)) {
                Column(Modifier.fillMaxWidth().entrance(0), horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Icon(Icons.Rounded.Warning, null, Modifier.size(84.dp), tint = red)
                    Text(stringResource(R.string.bw_title), Modifier.semantics { heading() }, style = MaterialTheme.typography.displaySmall, fontWeight = FontWeight.Bold)
                    Text(stringResource(R.string.bw_sub), style = MaterialTheme.typography.titleMedium, color = soft, textAlign = TextAlign.Center)
                }
                Point(1, Icons.Rounded.Warning, red, soft, R.string.bw_risks, R.string.bw_risks_d)
                Point(2, Icons.AutoMirrored.Rounded.VolumeUp, red, soft, R.string.bw_what, R.string.bw_what_d)
                Point(3, Icons.Rounded.Memory, red, soft, R.string.bw_written, R.string.bw_written_d)
                Point(4, Icons.AutoMirrored.Rounded.Undo, red, soft, R.string.bw_back, R.string.bw_back_d)
                Point(5, Icons.Rounded.Search, red, soft, R.string.bw_know, R.string.bw_know_d)
                TextButton(onClick = { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(LIMITER_ANALYSIS_URL))) } },
                    colors = ButtonDefaults.textButtonColors(contentColor = red), modifier = Modifier.padding(start = 28.dp).entrance(6)) {
                    Icon(Icons.AutoMirrored.Rounded.MenuBook, null, Modifier.size(18.dp))
                    Text(stringResource(R.string.bw_read), Modifier.padding(start = 8.dp))
                }
            }
            // Always in sight, so nobody looks for the way on; only the explanation scrolls.
            HorizontalDivider(color = red.copy(alpha = 0.3f))
            Column(Modifier.widthIn(max = 560.dp).padding(horizontal = 28.dp, vertical = 16.dp), horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(10.dp)) {
                if (onAccept != null) {
                    Text(stringResource(R.string.bw_type), style = MaterialTheme.typography.bodyMedium, color = soft)
                    Text(SENTENCE, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
                    val hint by animateColorAsState(if (onTrack) soft else red, MaterialTheme.motionScheme.defaultEffectsSpec(), label = "hint")
                    OutlinedTextField(
                        typed, { typed = it }, Modifier.fillMaxWidth(), singleLine = true,
                        placeholder = { Text(stringResource(R.string.bw_type_here), Modifier.fillMaxWidth(), textAlign = TextAlign.Center) },
                        isError = !onTrack,
                        supportingText = {
                            SwapText(stringResource(if (onTrack) R.string.bw_match else R.string.bw_wrong), onTrack, Modifier.fillMaxWidth(), color = hint)
                        },
                        textStyle = MaterialTheme.typography.bodyLarge.copy(textAlign = TextAlign.Center, fontWeight = FontWeight.SemiBold),
                        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false, imeAction = ImeAction.Done),
                        keyboardActions = KeyboardActions(onDone = { accept() }),
                        colors = OutlinedTextFieldDefaults.colors(focusedBorderColor = red, unfocusedBorderColor = red.copy(alpha = if (confirmed) 0.9f else 0.4f),
                            cursorColor = red, errorBorderColor = red, focusedTextColor = ink, unfocusedTextColor = ink, errorTextColor = ink,
                            errorCursorColor = red, focusedPlaceholderColor = soft, unfocusedPlaceholderColor = soft, errorPlaceholderColor = soft),
                    )
                }
                val filled = ButtonDefaults.buttonColors(containerColor = red, contentColor = if (dark) Color(0xFF3A0508) else Color.White)
                if (onAccept == null) {
                    Button(onClick = { close() }, Modifier.fillMaxWidth(), colors = filled) { Text(stringResource(R.string.done)) }
                } else {
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        OutlinedButton(onClick = { close() }, Modifier.weight(1f), colors = ButtonDefaults.outlinedButtonColors(contentColor = red)) {
                            Text(stringResource(R.string.cancel))
                        }
                        Button(onClick = ::accept, Modifier.weight(1f), enabled = confirmed, colors = filled) { Text(stringResource(R.string.bw_continue)) }
                    }
                }
            }
        }
    }
}

/** Fades in and settles the last few points, line by line (still with "Remove animations"). */
@Composable
private fun Modifier.entrance(index: Int): Modifier {
    val shown = remember { Animatable(0f) }
    val spec = MaterialTheme.motionScheme.slowEffectsSpec<Float>()
    LaunchedEffect(Unit) { delay(100L + index * 70L); shown.animateTo(1f, spec) }
    return graphicsLayer { alpha = shown.value; translationY = (1 - shown.value) * 10.dp.toPx() }
}

@Composable
private fun Point(index: Int, icon: ImageVector, tint: Color, soft: Color, title: Int, text: Int) {
    Row(Modifier.fillMaxWidth().entrance(index).semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        Icon(icon, null, Modifier.size(26.dp), tint = tint)
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(stringResource(title), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(stringResource(text), style = MaterialTheme.typography.bodyMedium, color = soft)
        }
    }
}
