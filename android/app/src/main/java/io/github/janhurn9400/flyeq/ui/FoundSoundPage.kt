package io.github.janhurn9400.flyeq.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Undo
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Hearing
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.ButtonGroupDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilledTonalToggleButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialShapes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.toShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.CustomEQ
import io.github.janhurn9400.flyeq.race.EQMode
import io.github.janhurn9400.flyeq.race.FoundSound
import java.text.DateFormat
import java.util.Date

/**
 * The first page of an EQ that "Find my sound" made: the result as found, not the controls. "Adjust" in the editor
 * switches to the normal controls; this page then tells that the EQ was adjusted and can go back.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
internal fun FoundSoundPage(model: AppModel, eq: CustomEQ, found: FoundSound, onFindSound: () -> Unit = {}) {
    val buds by model.buds.collectAsStateWithLifecycle()
    var comparing by remember { mutableStateOf(false) }
    /** The comparison was used, so its preview has to end (also when "Your sound" is the side playing last). */
    var compared by remember { mutableStateOf(false) }
    val scheme = MaterialTheme.colorScheme
    val currentCompared by rememberUpdatedState(compared)
    DisposableEffect(eq.id) { onDispose { if (currentCompared) model.compareFound(eq.id, null) } }

    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.Top) {
            Box(Modifier.size(52.dp).clip(MaterialShapes.Cookie9Sided.toShape()).background(scheme.primaryContainer),
                contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.LibraryMusic, null, Modifier.size(26.dp), tint = scheme.onPrimaryContainer)
            }
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(stringResource(R.string.sound_finder_result_title), style = MaterialTheme.typography.headlineSmall,
                    fontWeight = FontWeight.Bold)
                Text(stringResource(R.string.found_summary, DateFormat.getDateInstance(DateFormat.MEDIUM).format(Date(found.date)),
                    model.presetName(found.base, buds)), style = MaterialTheme.typography.bodyMedium, color = scheme.onSurfaceVariant)
            }
        }
        Card(shape = RoundedCornerShape(20.dp), colors = CardDefaults.cardColors(containerColor = scheme.surfaceContainerHigh)) {
            EQGraph(eq.bands, Modifier.fillMaxWidth().height(130.dp).padding(8.dp))
        }
        Card(shape = RoundedCornerShape(20.dp), colors = CardDefaults.cardColors(containerColor = scheme.surfaceContainerHigh)) {
            Row(Modifier.fillMaxWidth().padding(vertical = 12.dp)) {
                (if (found.axes == 1) toneNames else soundNames).forEachIndexed { i, n ->
                    Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(stringResource(n), style = MaterialTheme.typography.labelMedium, color = scheme.onSurfaceVariant)
                        val v = (found.tone.getOrNull(i) ?: 0.0).toInt()
                        Text(if (v > 0) "+$v dB" else "$v dB", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                    }
                }
            }
        }
        // Recorded since 2026-12-16; only for the bass/vocals/treble axes.
        found.chosen?.takeIf { found.axes == 2 && it.any { v -> v != 0.0 } }?.let { FoundChoices(it) }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(ButtonGroupDefaults.ConnectedSpaceBetween)) {
            listOf(false to R.string.sound_finder_yours, true to R.string.sound_finder_factory).forEachIndexed { i, (factory, label) ->
                FilledTonalToggleButton(
                    checked = comparing == factory,
                    onCheckedChange = { comparing = factory; compared = true; model.compareFound(eq.id, factory) },
                    enabled = AppModel.canWrite(buds),
                    shapes = if (i == 0) ButtonGroupDefaults.connectedLeadingButtonShapes() else ButtonGroupDefaults.connectedTrailingButtonShapes(),
                    contentPadding = PaddingValues(horizontal = 8.dp),
                    modifier = Modifier.weight(1f),
                ) { Text(stringResource(label)) }
            }
        }
        val hearing by model.hearing.collectAsStateWithLifecycle()
        if (remember(found, hearing) { model.tuningChanged(found) }) {
            FoundNote(Icons.Rounded.Hearing, stringResource(if (found.tuning?.isEmpty() == true) R.string.found_tuning_added else R.string.found_tuning_changed))
            // A full list is handled on the result (pick an EQ to make room), so the search is never lost.
            OutlinedButton(onClick = {
                if (compared) { comparing = false; compared = false; model.compareFound(eq.id, null) }
                onFindSound()
            }, enabled = model.canUseHearing(buds)) {
                Text(stringResource(R.string.found_find_again))
            }
        }
        if (eq.isUnchangedFind) {
            FoundNote(Icons.Rounded.Tune, stringResource(R.string.found_unchanged))
        } else {
            FoundNote(Icons.Rounded.Edit, stringResource(R.string.found_adjusted))
            OutlinedButton(onClick = {
                comparing = false
                compared = false
                model.compareFound(eq.id, null)
                model.updateCustom(eq.copy(base = found.base, mode = found.mode, tone = if (found.axes == 1) found.tone else eq.tone, bands = found.bands))
            }) {
                Icon(Icons.AutoMirrored.Rounded.Undo, null)
                Text(stringResource(R.string.found_restore), Modifier.padding(start = 8.dp))
            }
        }
    }
}

@Composable
private fun FoundNote(icon: ImageVector, text: String) {
    Row(verticalAlignment = Alignment.Top) {
        Icon(icon, null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(text, Modifier.padding(start = 10.dp), style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}
