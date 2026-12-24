package io.github.janhurn9400.flyeq.ui

import android.content.Intent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.HelpOutline
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.content.edit

/**
 * Settings › Sound › Describe Your Sound: replay the intro on every open, a local-only history of described wishes
 * with what FlyEQ recognised, and an opt-in way to share the ones it couldn't read. Mirror of the iOS
 * `DescribeTunerSection`. Everything stays on the device; nothing is ever sent automatically.
 */
@Composable
fun DescribeSettingsSection() {
    val context = LocalContext.current
    val prefs = remember { context.getSharedPreferences("describe", 0) }
    var always by remember { mutableStateOf(prefs.getBoolean(DescribeHistory.KEY_ALWAYS_INTRO, false)) }
    var keep by remember { mutableStateOf(DescribeHistory.keeps(context)) }
    var entries by remember { mutableStateOf(DescribeHistory.all(context)) }

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Section("Introduction") {
            ListItem(
                headlineContent = { Text("Show the intro every time") },
                supportingContent = { Text("Replay the welcome animation whenever you open it.") },
                trailingContent = {
                    Switch(checked = always, onCheckedChange = {
                        always = it; prefs.edit { putBoolean(DescribeHistory.KEY_ALWAYS_INTRO, it) }
                    })
                },
                colors = transparentItem(),
            )
        }

        Section("Your Descriptions") {
            Column {
                ListItem(
                    headlineContent = { Text("Keep a history") },
                    supportingContent = { Text("Kept only on this device.") },
                    trailingContent = {
                        Switch(checked = keep, onCheckedChange = {
                            keep = it; prefs.edit { putBoolean(DescribeHistory.KEY_KEEP, it) }
                        })
                    },
                    colors = transparentItem(),
                )
                if (entries.isEmpty()) {
                    Text(
                        "Nothing yet — your described wishes and the changes FlyEQ recognised will show up here.",
                        style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                    )
                } else {
                    entries.forEach { e -> HistoryRow(e) }
                    Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 4.dp), horizontalArrangement = Arrangement.End) {
                        TextButton(onClick = { DescribeHistory.clear(context); entries = emptyList() }) {
                            Text("Clear History", color = MaterialTheme.colorScheme.error)
                        }
                    }
                }
            }
        }

        val misses = entries.filter { !it.understood }
        if (misses.isNotEmpty()) {
            Section(null) {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = {
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, DescribeHistory.notUnderstoodExport(entries))
                        }
                        context.startActivity(Intent.createChooser(send, null))
                    }, modifier = Modifier.fillMaxWidth()) {
                        Text("Share the ones we couldn't read")
                    }
                    Text(
                        "Nothing is ever sent automatically — this just lets you share them, e.g. to help improve the word list.",
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
    }
}

@Composable
private fun HistoryRow(entry: DescribeHistory.Entry) {
    ListItem(
        leadingContent = {
            Icon(
                if (entry.understood) Icons.Rounded.CheckCircle else Icons.Rounded.HelpOutline,
                null,
                tint = if (entry.understood) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.size(22.dp),
            )
        },
        headlineContent = { Text(entry.text) },
        supportingContent = {
            Text(
                entry.summary.ifEmpty { "Not understood" },
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        },
        colors = transparentItem(),
    )
}
