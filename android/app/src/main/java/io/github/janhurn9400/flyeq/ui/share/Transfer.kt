package io.github.janhurn9400.flyeq.ui.share

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material3.AlertDialog
import io.github.janhurn9400.flyeq.ui.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import io.github.janhurn9400.flyeq.ui.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.PresetLibrary

/** "Transfer to another device": all own EQs as one QR code (if small enough) and as a `.flyeqlib` file. */
@Composable
fun TransferSendDialog(model: AppModel, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val library = remember { model.libraryForTransfer() }
    val link = remember(library) { library?.qrLink() }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.transfer_title)) },
        text = {
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                if (library == null) return@Column
                Text(pluralStringResource(R.plurals.transfer_count, library.presets.size, library.presets.size),
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                if (link != null) {
                    Box(Modifier.size(250.dp).clip(RoundedCornerShape(18.dp)).background(Color.White).padding(14.dp)) {
                        QRCode(link, Color.Black, Modifier.size(222.dp), logo = false)
                    }
                    Text(stringResource(R.string.transfer_scan_hint), style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center)
                } else {
                    Text(stringResource(R.string.transfer_too_many), style = MaterialTheme.typography.bodySmall)
                }
                FilledTonalButton(onClick = {
                    runCatching { library.fileData() }.getOrNull()?.let { shareFile(context, it, "FlyEQ-EQs.${PresetLibrary.FILE_EXTENSION}", "application/json") }
                }) {
                    Icon(Icons.Rounded.Share, null, Modifier.size(18.dp))
                    Text(stringResource(R.string.transfer_file), modifier = Modifier.padding(start = 8.dp))
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.done)) } },
    )
}
