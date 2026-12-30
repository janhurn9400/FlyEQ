package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.BiasAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.BudsState
import io.github.janhurn9400.flyeq.race.TransparencyGain
import kotlin.math.abs
import kotlin.math.roundToInt

/** dB values that snap: within this distance of one the thumb sticks to it. */
private const val SNAP_RADIUS = 0.75f
private val DETENTS = TransparencyGain.detents.map { it / 100f }
private val RANGE = TransparencyGain.range.first / 100f..TransparencyGain.range.last / 100f

private fun snapped(v: Float): Float = DETENTS.firstOrNull { abs(it - v) <= SNAP_RADIUS } ?: v.roundToInt().toFloat()

private fun detentTitle(db: Float): Int = when (db) { 3f -> R.string.transparency_clearer; 6f -> R.string.transparency_clearest; else -> R.string.transparency_standard }

private fun detail(db: Float): Int = when {
    db < 0f -> R.string.transparency_detail_softer
    db == 0f -> R.string.transparency_detail_standard
    db <= 3f -> R.string.transparency_detail_clearer
    else -> R.string.transparency_detail_clearest
}

/**
 * Transparency level ([TransparencyGain]): −6 … +6 dB in 1 dB steps, snapping to Standard (0), Clearer (+3) and
 * Clearest (+6) with a firmer haptic there. Written when the slider is released. Lives in Settings (set once: the
 * buds keep it, or FlyEQ does for the Max V3 TB); changeable only while transparency is on, because the buds apply the gain to the mode that plays.
 * Mirror of `TransparencyLevelSlider` in the Apple app.
 */
@Composable
fun TransparencyLevel(model: AppModel, buds: BudsState) {
    val pending by model.pendingTransparency.collectAsStateWithLifecycle()
    var dragging by remember { mutableStateOf<Float?>(null) }
    val stored = model.transparencyLevel(buds)?.let { it / 100f }
    val shown = dragging ?: pending?.let { it / 100f } ?: stored ?: 0f
    val active = buds.noiseControl == io.github.janhurn9400.flyeq.race.NoiseControl.TRANSPARENCY
    val enabled = stored != null && active

    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(R.string.transparency_level), style = MaterialTheme.typography.titleSmall,
                modifier = Modifier.weight(1f))
            Text(TransparencyGain.label((shown * 100).roundToInt()), style = MaterialTheme.typography.labelLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            TextButton(onClick = { model.setTransparencyGain(0) }, enabled = enabled && shown != 0f) {
                Text(stringResource(R.string.transparency_standard))
            }
        }
        TransparencySlider(shown, enabled, onChange = { dragging = it }, onDone = {
            dragging?.let { model.setTransparencyGain((it * 100).roundToInt()) }
            dragging = null
        })
        TransparencyStops(shown)
        AnimatedContent(if (active) detail(shown) else R.string.transparency_inactive, label = "detail") { res ->
            Text(stringResource(res), style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 4.dp))
        }
        if (buds.forgetsTransparencyGain) {
            Text(stringResource(R.string.transparency_forgets), style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 4.dp))
        }
    }
}

/** The slider alone, in dB: also on the battery pop-up. Snaps with a firmer haptic at the three named levels. */
@Composable
internal fun TransparencySlider(shown: Float, enabled: Boolean, modifier: Modifier = Modifier, track: Dp = 24.dp, onChange: (Float) -> Unit, onDone: () -> Unit) {
    val haptics = LocalHapticFeedback.current
    ValueSlider(
        value = shown,
        onValueChange = { raw ->
            val v = snapped(raw)
            if (v != shown) {
                haptics.performHapticFeedback(if (v in DETENTS) HapticFeedbackType.SegmentTick else HapticFeedbackType.SegmentFrequentTick)
            }
            onChange(v)
        },
        modifier = modifier,
        valueRange = RANGE,
        steps = ((RANGE.endInclusive - RANGE.start).roundToInt() - 1),
        enabled = enabled,
        ticks = false,
        track = track,
        onValueChangeFinished = onDone,
    )
}

/** Standard / Clearer / Clearest under their places on the track. */
@Composable
internal fun TransparencyStops(shown: Float) = Box(Modifier.fillMaxWidth().clearAndSetSemantics {}) {
    DETENTS.forEach { db ->
        val bias = (db - RANGE.start) / (RANGE.endInclusive - RANGE.start) * 2 - 1
        Text(
            stringResource(detentTitle(db)),
            style = MaterialTheme.typography.labelSmall,
            color = if (abs(shown - db) < 0.01f) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.align(BiasAlignment(bias, 0f)),
        )
    }
}
