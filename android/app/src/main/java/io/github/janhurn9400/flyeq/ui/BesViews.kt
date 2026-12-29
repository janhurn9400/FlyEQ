package io.github.janhurn9400.flyeq.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import java.text.NumberFormat

/** BES2600 earbuds hold an EQ that is neither their saved one nor from this device: say so, and let the user keep it. */
@Composable
fun BesForeignEQNote(model: AppModel, enabled: Boolean) {
    Column(Modifier.padding(16.dp, 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(stringResource(R.string.bes_foreign), style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
        FilledTonalButton(onClick = { model.adoptBesEQ() }, enabled = enabled) { Text(stringResource(R.string.bes_adopt)) }
    }
}

/** BES2600: an EQ never plays louder than the earbuds' own one, so a strong one is only taken in part. */
@Composable
fun BesShareNote(model: AppModel, id: String) {
    val buds by model.buds.collectAsStateWithLifecycle()
    val active by model.activeCustomID.collectAsStateWithLifecycle()
    if (!buds.isReady || !buds.isBES || active != id || buds.customEQShare >= 0.99) return
    val share = NumberFormat.getPercentInstance().format(buds.customEQShare)
    Row(Modifier.padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(Icons.AutoMirrored.Rounded.VolumeUp, null, Modifier.size(16.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        SwapText(stringResource(R.string.bes_share, share), share, style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}
