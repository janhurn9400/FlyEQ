package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonGroup
import androidx.compose.material3.FilledTonalToggleButton
import androidx.compose.material3.ToggleButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.ui.model.BudsModel
import io.github.janhurn9400.flyeq.ui.model.ModelPicture
import io.github.janhurn9400.flyeq.ui.model.cup
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.DeviceProfile
import io.github.janhurn9400.flyeq.race.HeadsetColor

internal fun HeadsetColor.title(): Int = when (this) {
    HeadsetColor.SPACE_GRAY -> R.string.color_space_gray
    HeadsetColor.SILVER -> R.string.color_silver
    HeadsetColor.GREEN -> R.string.color_green
    HeadsetColor.SKY_BLUE -> R.string.color_sky_blue
    HeadsetColor.PINK -> R.string.color_pink
    HeadsetColor.MIDNIGHT -> R.string.color_midnight
    HeadsetColor.STARLIGHT -> R.string.color_starlight
    HeadsetColor.BLUE -> R.string.color_blue
    HeadsetColor.ORANGE -> R.string.color_orange
    HeadsetColor.PURPLE -> R.string.color_purple
}

/** Dark ones are lighter in dark mode and light ones deeper in light mode, else they would vanish against the background. */
private fun HeadsetColor.color(dark: Boolean): Color = Color(when (this) {
    HeadsetColor.SPACE_GRAY -> if (dark) 0xFF85868A else 0xFF4A4B4E
    HeadsetColor.SILVER -> if (dark) 0xFFDEDFDF else 0xFFBFC1C3
    HeadsetColor.GREEN -> if (dark) 0xFFC9D3C1 else 0xFFAEBDA2
    HeadsetColor.SKY_BLUE -> if (dark) 0xFF5F83A3 else 0xFF3F5F7C
    HeadsetColor.PINK -> 0xFFC95A4D
    HeadsetColor.MIDNIGHT -> if (dark) 0xFF7B838B else 0xFF353A3F
    HeadsetColor.STARLIGHT -> if (dark) 0xFFD1C5B9 else 0xFFC6B5A4
    HeadsetColor.BLUE -> 0xFF6F7D8B
    HeadsetColor.ORANGE -> if (dark) 0xFFFDC3A6 else 0xFFF3AC88
    HeadsetColor.PURPLE -> if (dark) 0xFFD8D2E1 else 0xFFBDB3CE
})

/** The user's headphones in their colour. One flat shape for all colours. */
@Composable
fun HeadphonesPicture(color: HeadsetColor, modifier: Modifier = Modifier) {
    val tint by animateColorAsState(color.color(isAppDark()), MaterialTheme.motionScheme.defaultEffectsSpec(), label = "headphones")
    Icon(painterResource(R.drawable.headphones_shape), null, modifier, tint = tint)
}

/** Observed colour for the headphones shown (null: earbuds, or none known). */
@Composable
fun rememberBudsColor(model: AppModel): HeadsetColor? {
    val buds by model.buds.collectAsStateWithLifecycle()
    val profiles by model.profiles.collectAsStateWithLifecycle()
    val current by model.currentProfileID.collectAsStateWithLifecycle()
    val picked by model.cloneModels.collectAsStateWithLifecycle()
    return androidx.compose.runtime.remember(buds.settings, buds.deviceInfo, buds.chip, buds.isReady, profiles, current, picked) {
        model.budsColor(buds, profiles.firstOrNull { it.id == current })
    }
}

/** Profile menu: the reported colour, or one the user picks (the maker's value can be wrong). FlyEQ's picture only. */
@Composable
internal fun HeadphonesColorDialog(profile: DeviceProfile, onPick: (HeadsetColor?) -> Unit, onDismiss: () -> Unit) {
    val picked = HeadsetColor.of(profile.color)
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.color_title)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                ColorRow(null, picked == null) { onPick(null) }
                HorizontalDivider(Modifier.padding(vertical = 4.dp), color = MaterialTheme.colorScheme.outlineVariant)
                HeadsetColor.entries.filter { it.isUSBC }.forEach { c -> ColorRow(c, picked == c) { onPick(c) } }
                HorizontalDivider(Modifier.padding(vertical = 4.dp), color = MaterialTheme.colorScheme.outlineVariant)
                HeadsetColor.entries.filter { !it.isUSBC }.forEach { c -> ColorRow(c, picked == c) { onPick(c) } }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.done)) } },
    )
}

@Composable
private fun ColorRow(color: HeadsetColor?, selected: Boolean, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().selectable(selected, role = Role.RadioButton, onClick = onClick).padding(vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        if (color != null) ModelPicture(BudsModel(BudsModel.Shape.HEADPHONES, color = color), Modifier.size(32.dp)) { HeadphonesPicture(color, Modifier.size(28.dp)) } else Icon(Icons.Rounded.AutoAwesome, null, Modifier.size(28.dp).padding(2.dp))
        Text(stringResource(color?.title() ?: R.string.color_automatic), Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge,
            color = MaterialTheme.colorScheme.onSurface)
        RadioButton(selected, onClick = null)
    }
}

/**
 * Settings › Experimental Settings › "Headphone Color": writes the real colour into a Max V3 TB whose maker stored a wrong
 * one, so that iPhone and Mac show the right picture too. Only the USB-C colours ([HeadsetColor.canChange]).
 * Mirror of FlyEQ/Sources/Profiles/HeadphonesColorPage.swift.
 */
@OptIn(androidx.compose.material3.ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun HeadphonesColorPage(model: AppModel) {
    val buds by model.buds.collectAsStateWithLifecycle()
    val profiles by model.profiles.collectAsStateWithLifecycle()
    val current by model.currentProfileID.collectAsStateWithLifecycle()
    val writing by model.isWritingColor.collectAsStateWithLifecycle()
    val profile = profiles.firstOrNull { it.id == current }
    val stored = model.reportedColor(buds)
    var choice by rememberSaveable { mutableStateOf(HeadsetColor.of(profile?.color)?.takeIf { it.isUSBC }) }
    var asks by remember { mutableStateOf(false) }
    var written by remember { mutableStateOf(false) }
    var failure by remember { mutableStateOf<String?>(null) }
    val haptics = androidx.compose.ui.platform.LocalHapticFeedback.current
    val shown = choice ?: stored ?: HeadsetColor.STARLIGHT
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Section(null) {
            Column(Modifier.fillMaxWidth().padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(18.dp)) {
                // Cups, cushions and headband in their own tones, to hold next to the real ones.
                ModelPicture(BudsModel(BudsModel.Shape.HEADPHONES, color = shown), Modifier.size(160.dp)) { HeadphonesPicture(shown, Modifier.size(150.dp)) }
                // Loose swatches, not a switch with fixed places: Material's standard group, where the neighbours give way.
                ButtonGroup(overflowIndicator = {}, modifier = Modifier.widthIn(max = 340.dp).fillMaxWidth()) {
                    HeadsetColor.usbC.forEach { c ->
                        customItem(buttonGroupContent = {
                            val name = stringResource(c.title())
                            val presses = remember { MutableInteractionSource() }
                            FilledTonalToggleButton(
                                checked = c == shown, enabled = !writing,
                                onCheckedChange = {
                                    haptics.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.SegmentTick)
                                    choice = c; written = false; failure = null
                                },
                                shapes = ToggleButtonDefaults.shapesFor(52.dp),
                                contentPadding = PaddingValues(0.dp),
                                interactionSource = presses,
                                modifier = Modifier.weight(1f).animateWidth(presses).height(52.dp).semantics { contentDescription = name },
                            ) {
                                Box(Modifier.size(28.dp).background(c.cup, CircleShape)
                                    .border(1.dp, MaterialTheme.colorScheme.onSurface.copy(alpha = 0.15f), CircleShape))
                            }
                        }, menuContent = {})
                    }
                }
                SwapText(stringResource(shown.title()), shown, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.onSurface)
            }
        }
        Footer(stringResource(R.string.cw_intro))
        Section(null) {
            if (stored != null) ColorInfo(R.string.cw_stored, stored)
            HeadsetColor.of(profile?.originalColor)?.takeIf { it != stored }?.let { ColorInfo(R.string.cw_before, it) }
            androidx.compose.material3.ListItem(
                onClick = { asks = true },
                enabled = model.canWriteColor(buds) && !writing && choice != null && choice != stored,
                trailingContent = { if (writing) androidx.compose.material3.LoadingIndicator(Modifier.size(28.dp)) },
                colors = transparentItem(),
            ) { Text(stringResource(R.string.cw_write)) }
        }
        val (text, tint) = when {
            failure != null -> failure!! to AppColor.warn
            written -> stringResource(R.string.cw_done) to AppColor.good
            !buds.isReady -> stringResource(R.string.cw_connect) to MaterialTheme.colorScheme.onSurfaceVariant
            !model.canWriteColor(buds) && !writing -> stringResource(R.string.cw_not_yet) to MaterialTheme.colorScheme.onSurfaceVariant
            else -> stringResource(R.string.cw_reads_back) to MaterialTheme.colorScheme.onSurfaceVariant
        }
        SwapText(text, text, Modifier.padding(horizontal = 4.dp), color = tint)
    }
    if (asks) AlertDialog(
        onDismissRequest = { asks = false },
        title = { Text(stringResource(R.string.cw_ask)) },
        text = { Text(stringResource(R.string.cw_ask_d)) },
        confirmButton = {
            TextButton(onClick = {
                asks = false
                choice?.let { c -> model.writeColor(c) { problem ->
                    failure = problem
                    written = problem == null
                    if (problem == null) haptics.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.Confirm)
                } }
            }) { Text(stringResource(R.string.cw_write)) }
        },
        dismissButton = { TextButton(onClick = { asks = false }) { Text(stringResource(R.string.cancel)) } },
    )
}

@OptIn(androidx.compose.material3.ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun ColorInfo(title: Int, color: HeadsetColor) {
    androidx.compose.material3.ListItem(
        trailingContent = { SwapText(stringResource(color.title()), color, style = MaterialTheme.typography.bodyMedium) },
        colors = transparentItem(),
    ) { Text(stringResource(title)) }
}
