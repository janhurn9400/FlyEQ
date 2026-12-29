package io.github.janhurn9400.flyeq.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Science
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R

/** A connected Max V3 TB that still holds bass back, and nobody was told about the fix yet (iOS: `suggestsBassFix`). */
@Composable
fun suggestsBassFix(model: AppModel): Boolean {
    val closed by model.bassFixSuggested.collectAsStateWithLifecycle()
    val buds by model.buds.collectAsStateWithLifecycle()
    val limit by model.musicLimit.collectAsStateWithLifecycle()
    return !closed && buds.isReady && hasBassLimiter(model) && (limit ?: 0.0) < -1 && !model.bassFix.isUnlocked
}

/**
 * Once per pair of Max V3 TB: the headphones hold loud bass back, and FlyEQ has something against it. It only leads to
 * Experimental Settings and says what is there; the warning before the bass fix still comes.
 */
@Composable
fun BassFixSuggestion(model: AppModel, onOpen: () -> Unit, modifier: Modifier = Modifier) {
    Card(modifier, colors = CardDefaults.cardColors(containerColor = paneColor())) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Icon(Icons.Rounded.Science, null, tint = AppColor.warn)
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(stringResource(R.string.bf_suggest), style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                    Text(stringResource(R.string.bf_suggest_d), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedButton(onClick = model::closeBassFixSuggestion, modifier = Modifier.weight(1f)) { Text(stringResource(R.string.not_now), maxLines = 1) }
                FilledTonalButton(onClick = { model.closeBassFixSuggestion(); onOpen() }, modifier = Modifier.weight(1f)) {
                    Text(stringResource(R.string.show_settings), maxLines = 1)
                }
            }
        }
    }
}
