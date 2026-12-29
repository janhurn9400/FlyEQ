package io.github.janhurn9400.flyeq.ui

import io.github.janhurn9400.flyeq.race.IssueLink
import io.github.janhurn9400.flyeq.BuildConfig
import androidx.compose.ui.graphics.Color
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material.icons.rounded.Feedback
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.animation.AnimatedVisibility
import android.net.Uri
import androidx.compose.ui.res.stringResource
import io.github.janhurn9400.flyeq.R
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

    val misses = entries.filter { !it.understood }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Section(null) {
            Column {
                ListItem(
                    headlineContent = { Text(stringResource(R.string.ds_keep)) },
                    trailingContent = {
                        Switch(checked = keep, onCheckedChange = {
                            keep = it; prefs.edit { putBoolean(DescribeHistory.KEY_KEEP, it) }
                        })
                    },
                    colors = transparentItem(),
                )
                AnimatedVisibility(keep, enter = expandIn(), exit = collapseOut()) {
                    Column {
                        if (entries.isEmpty()) Text(
                            stringResource(R.string.ds_empty),
                            style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
                        ) else {
                            entries.forEach { e -> HistoryRow(e) }
                            ActionRow(R.string.ds_clear, Icons.Rounded.Delete, MaterialTheme.colorScheme.error) {
                                DescribeHistory.clear(context); entries = emptyList()
                            }
                        }
                    }
                }
            }
        }
        Footer(stringResource(R.string.ds_footer))
        AnimatedVisibility(misses.isNotEmpty(), enter = expandIn(), exit = collapseOut()) {
            Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Section(null) {
                    Column {
                        // One prefilled issue with all of them; the user creates it on GitHub.
                        ActionRow(R.string.ds_report, Icons.Rounded.Feedback) {
                            val issue = IssueLink.unreadWishes(misses.map { it.text }, "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE}), Android")
                            runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(issue.url))) }
                        }
                        ActionRow(R.string.ds_share, Icons.Rounded.Share) {
                            val send = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_TEXT, DescribeHistory.notUnderstoodExport(entries))
                            }
                            context.startActivity(Intent.createChooser(send, null))
                        }
                    }
                }
                Footer(stringResource(R.string.ds_share_sub))
            }
        }
        Section(stringResource(R.string.ds_intro)) {
            ListItem(
                headlineContent = { Text(stringResource(R.string.ds_intro_always)) },
                trailingContent = {
                    Switch(checked = always, onCheckedChange = {
                        always = it; prefs.edit { putBoolean(DescribeHistory.KEY_ALWAYS_INTRO, it) }
                    })
                },
                colors = transparentItem(),
            )
        }
        Footer(stringResource(R.string.ds_intro_always_sub))
    }
}

@OptIn(androidx.compose.material3.ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun ActionRow(title: Int, icon: androidx.compose.ui.graphics.vector.ImageVector, color: Color = MaterialTheme.colorScheme.primary, onClick: () -> Unit) {
    ListItem(onClick = onClick, leadingContent = { Icon(icon, null, tint = color) }, colors = transparentItem()) { Text(stringResource(title), color = color) }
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
                entry.summary.ifEmpty { stringResource(R.string.ds_unknown) },
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        },
        colors = transparentItem(),
    )
}
