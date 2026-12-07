package io.github.janhurn9400.flyeq.ui

import android.content.Intent
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import android.net.Uri
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.SystemUpdate
import androidx.compose.material.icons.rounded.Update
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearWavyProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.BuildConfig
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.flyEQUpdater
import io.github.janhurn9400.flyeq.update.Updater
import io.github.janhurn9400.flyeq.update.Updater.State

/** Whether the update card has something to show. A closed offer stays hidden on the overview (not in Settings). */
fun showsUpdate(state: State, dismissed: String?, includeDismissed: Boolean): Boolean = when (state) {
    is State.Available -> includeDismissed || state.release.version != dismissed
    is State.Downloading, is State.Installing -> true
    is State.Failed -> state.release != null
    else -> false
}

/**
 * The offer of a newer FlyEQ from the GitHub releases: update (download, check, system installer), what's new, or
 * skip this version. While downloading it shows a wavy progress bar.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun UpdateCard(updater: Updater, allowDismiss: Boolean = true) {
    val state by updater.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val release = when (val s = state) {
        is State.Available -> s.release
        is State.Downloading -> s.release
        is State.Installing -> s.release
        is State.Failed -> s.release
        else -> null
    } ?: return
    fun open(url: String) = runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
    // Installing needs "Install unknown apps" for FlyEQ once: ask for it first and continue when it was allowed.
    val allowInstalls = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        if (context.packageManager.canRequestPackageInstalls()) updater.install(release)
    }
    fun install() {
        if (context.packageManager.canRequestPackageInstalls()) updater.install(release)
        else runCatching {
            allowInstalls.launch(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}")))
        }.onFailure { updater.install(release) }
    }

    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.primaryContainer)) {
        Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 8.dp, top = 12.dp, bottom = 12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.SystemUpdate, null, tint = MaterialTheme.colorScheme.onPrimaryContainer)
                Text(stringResource(R.string.update_available_title, release.version),
                    style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.onPrimaryContainer,
                    modifier = Modifier.weight(1f).padding(start = 12.dp))
                if (allowDismiss && state is State.Available) {
                    IconButton(onClick = { updater.dismiss(release.version) }) {
                        Icon(Icons.Rounded.Close, stringResource(R.string.update_skip), tint = MaterialTheme.colorScheme.onPrimaryContainer)
                    }
                }
            }
            val motion = androidx.compose.material3.MaterialTheme.motionScheme
            AnimatedContent(state::class, label = "update", transitionSpec = { fadeThrough(motion) }) { _ ->
                val s = state
                Column(Modifier.padding(top = 6.dp, end = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    val detail = when {
                        s is State.Downloading -> stringResource(R.string.update_downloading)
                        s is State.Installing -> stringResource(R.string.update_installing)
                        s is State.Failed -> stringResource(when (s.reason) {
                            Updater.Reason.NETWORK -> R.string.update_failed_network
                            Updater.Reason.CHECKSUM -> R.string.update_failed_checksum
                            Updater.Reason.SIGNATURE -> R.string.update_failed_signature
                            Updater.Reason.INSTALL -> R.string.update_failed_install
                        })
                        !updater.canInstall -> stringResource(R.string.update_debug_detail)
                        else -> stringResource(R.string.update_available_detail)
                    }
                    Text(detail, style = MaterialTheme.typography.bodyMedium,
                        color = if (s is State.Failed) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onPrimaryContainer)
                    when (s) {
                        is State.Downloading -> {
                            val p = s.progress
                            if (p != null) LinearWavyProgressIndicator(progress = { p }, modifier = Modifier.fillMaxWidth())
                            else LinearWavyProgressIndicator(Modifier.fillMaxWidth())
                        }
                        is State.Installing -> Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                            LoadingIndicator(Modifier.size(40.dp))
                        }
                        else -> Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                            if (updater.canInstall && release.apkUrl != null) {
                                Button(onClick = ::install) {
                                    Text(stringResource(if (s is State.Failed) R.string.update_retry else R.string.update_install))
                                }
                            } else {
                                Button(onClick = { open(release.pageUrl) }) { Text(stringResource(R.string.update_download)) }
                            }
                            TextButton(onClick = { open(release.pageUrl) }) { Text(stringResource(R.string.update_whats_new)) }
                        }
                    }
                }
            }
        }
    }
}

/** Settings: automatic check on/off, check now (with the result), and the offer itself. */
@Composable
fun UpdateSection(title: Boolean = true) {
    val updater = LocalContext.current.flyEQUpdater
    val auto by updater.autoCheck.collectAsStateWithLifecycle()
    val state by updater.state.collectAsStateWithLifecycle()
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Section(if (title) stringResource(R.string.section_updates) else null) {
            Column {
                ListItem(
                    supportingContent = { Text(stringResource(R.string.update_auto_detail)) },
                    trailingContent = {
                        Switch(
                            checked = auto, onCheckedChange = updater::setAutoCheck,
                            thumbContent = if (auto) {
                                { Icon(Icons.Rounded.Check, null, Modifier.size(SwitchDefaults.IconSize)) }
                            } else null,
                        )
                    },
                    colors = transparentItem(),
                ) { Text(stringResource(R.string.update_auto)) }
                ListItem(
                    onClick = updater::check,
                    enabled = state !is State.Checking && state !is State.Downloading && state !is State.Installing,
                    leadingContent = { Icon(Icons.Rounded.Update, null) },
                    supportingContent = {
                        Text(when (state) {
                            State.Checking -> stringResource(R.string.update_checking)
                            State.UpToDate -> stringResource(R.string.update_up_to_date, BuildConfig.VERSION_NAME)
                            is State.Failed -> if ((state as State.Failed).release == null) stringResource(R.string.update_failed_network)
                                else stringResource(R.string.update_current, BuildConfig.VERSION_NAME)
                            else -> stringResource(R.string.update_current, BuildConfig.VERSION_NAME)
                        })
                    },
                    colors = transparentItem(),
                ) { Text(stringResource(R.string.update_check_now)) }
            }
        }
        if (showsUpdate(state, null, includeDismissed = true)) UpdateCard(updater, allowDismiss = false)
    }
}
