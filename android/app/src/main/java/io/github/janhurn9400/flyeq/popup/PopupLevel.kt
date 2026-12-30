package io.github.janhurn9400.flyeq.popup

import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.NoiseControl
import io.github.janhurn9400.flyeq.race.PopupLayout
import io.github.janhurn9400.flyeq.race.TransparencyGain
import io.github.janhurn9400.flyeq.ui.TransparencySlider
import io.github.janhurn9400.flyeq.ui.TransparencyStops
import kotlin.math.roundToInt

/**
 * The transparency level on the card. The earbuds take it only while transparency plays, so in every other mode it is
 * greyed out: the first tap says so, the second one switches transparency on. Without [controls] (editor) only a picture.
 */
@Composable
internal fun LevelWidget(content: PopupContent, controls: PopupControls?, size: PopupLayout.Size) {
    val tall = size.h > 1
    val narrow = size.w < 4 && !tall
    val haptics = LocalHapticFeedback.current
    val active = (if (controls != null) controls.noise else content.noise) == NoiseControl.TRANSPARENCY
    var asked by remember { mutableStateOf(false) }
    var dragging by remember { mutableStateOf<Float?>(null) }
    LaunchedEffect(active) { if (active) asked = false }
    val level = dragging ?: ((if (controls != null) controls.level else content.level) ?: 0) / 100f
    val name = stringResource(R.string.transparency_level)
    val switchOn = stringResource(R.string.popup_level_switch)
    val busy = controls?.busy == true
    val caption = when {
        busy && !active -> if (narrow) R.string.popup_level_connecting_short else R.string.popup_level_connecting
        controls?.failed == true -> if (narrow) R.string.popup_level_failed_short else R.string.popup_level_failed
        asked -> if (narrow) R.string.popup_level_hint_short else R.string.popup_level_hint
        else -> R.string.transparency_level
    }
    Box(Modifier.fillMaxSize().then(if (controls == null) Modifier.clearAndSetSemantics {} else Modifier)) {
        Column(Modifier.fillMaxSize().padding(start = 16.dp, end = 16.dp, top = 6.dp, bottom = 6.dp), if (tall) Arrangement.SpaceEvenly else Arrangement.SpaceBetween) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                AnimatedContent(caption, Modifier.weight(1f), label = "level") {
                    Text(stringResource(it), Modifier.fillMaxWidth().semantics { liveRegion = LiveRegionMode.Polite }, maxLines = if (!tall) 1 else if (size.w > 2) 2 else 3,
                        overflow = TextOverflow.Ellipsis, style = if (tall) MaterialTheme.typography.labelMedium else MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                if (active) Text(TransparencyGain.label((level * 100).roundToInt()),
                    style = if (tall) MaterialTheme.typography.titleSmall else MaterialTheme.typography.labelMedium)
            }
            TransparencySlider(level, enabled = active, modifier = Modifier.semantics { contentDescription = name }, track = if (tall) 40.dp else 16.dp,
                onChange = { dragging = it }, onDone = {
                    dragging?.let { controls?.setLevel((it * 100).roundToInt()) }
                    dragging = null
                })
            if (tall && size.w > 3) TransparencyStops(level)
        }
        // On top, so the greyed out slider does not swallow the tap, and so the editor can pick up the whole widget.
        if (controls == null) Box(Modifier.fillMaxSize().pointerInput(Unit) {})
        else if (!active) Box(Modifier.fillMaxSize()
            .clickable(remember { MutableInteractionSource() }, indication = null, enabled = !busy, role = Role.Button, onClickLabel = switchOn) {
                if (asked) {
                    haptics.performHapticFeedback(HapticFeedbackType.Confirm)
                    controls.transparencyOn()
                } else {
                    haptics.performHapticFeedback(HapticFeedbackType.Reject)
                    asked = true
                }
            }
            .semantics { contentDescription = name })
    }
}
