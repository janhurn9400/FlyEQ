package io.github.janhurn9400.flyeq.ui

import android.text.format.DateUtils
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.UnfoldMore
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialShapes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.toShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.DeviceProfile

/** Status line for a profile that is not the connected one (mirror of `offlineStatus` on iOS and the Mac). */
@Composable
fun offlineStatus(model: AppModel): String {
    val new by model.newEarbuds.collectAsStateWithLifecycle()
    val connectedID by model.connectedProfileID.collectAsStateWithLifecycle()
    val profiles by model.profiles.collectAsStateWithLifecycle()
    if (new != null) return stringResource(R.string.status_offline_new)
    profiles.firstOrNull { it.id == connectedID }?.let { return stringResource(R.string.status_offline_other, it.name) }
    model.currentProfile()?.lastSeen?.let {
        return stringResource(R.string.status_offline_seen, DateUtils.getRelativeTimeSpanString(it).toString())
    }
    return stringResource(R.string.status_offline)
}

/**
 * The profile switcher on the earbuds' name: every profile (connected / last connected), Rename, Delete and Add
 * Earbuds. [content] is the name the menu opens from.
 */
@Composable
fun ProfileMenu(model: AppModel, content: @Composable (open: () -> Unit) -> Unit) {
    val profiles by model.profiles.collectAsStateWithLifecycle()
    val current by model.currentProfileID.collectAsStateWithLifecycle()
    val connectedID by model.connectedProfileID.collectAsStateWithLifecycle()
    var open by remember { mutableStateOf(false) }
    var renaming by remember { mutableStateOf<DeviceProfile?>(null) }
    var deleting by remember { mutableStateOf<DeviceProfile?>(null) }
    var adding by remember { mutableStateOf(false) }
    var coloring by remember { mutableStateOf(false) }
    Box {
        content { open = true }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            profiles.forEach { p ->
                DropdownMenuItem(
                    text = {
                        Column {
                            Text(p.name, fontWeight = if (p.id == current) FontWeight.SemiBold else FontWeight.Normal)
                            Text(
                                if (p.id == connectedID) stringResource(R.string.profile_connected)
                                else p.lastSeen?.let { stringResource(R.string.profile_last_seen, DateUtils.getRelativeTimeSpanString(it).toString()) } ?: stringResource(R.string.profile_never),
                                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    },
                    leadingIcon = { if (p.id == current) Icon(Icons.Rounded.Check, null) else Box(Modifier.size(24.dp)) },
                    enabled = !model.isBusyWithEarbuds() || p.id == current,
                    onClick = { open = false; model.switchProfile(p.id) },
                )
            }
            if (profiles.isNotEmpty()) HorizontalDivider()
            model.currentProfile()?.let { p ->
                DropdownMenuItem(text = { Text(stringResource(R.string.profile_rename)) }, leadingIcon = { Icon(Icons.Rounded.Edit, null) },
                    onClick = { open = false; renaming = p })
                if (model.isHeadphones()) {
                    DropdownMenuItem(text = { Text(stringResource(R.string.color_menu)) }, leadingIcon = { Icon(Icons.Rounded.Palette, null) },
                        onClick = { open = false; coloring = true })
                }
                DropdownMenuItem(text = { Text(stringResource(R.string.profile_delete)) }, leadingIcon = { Icon(Icons.Rounded.Delete, null) },
                    enabled = model.canDeleteProfile(p.id), onClick = { open = false; deleting = p })
            }
            HorizontalDivider()
            DropdownMenuItem(text = { Text(stringResource(R.string.profile_add_earbuds)) }, leadingIcon = { Icon(Icons.Rounded.Add, null) },
                onClick = { open = false; adding = true })
        }
    }
    if (coloring) profiles.firstOrNull { it.id == current }?.let { p ->
        HeadphonesColorDialog(p, onPick = { model.pickColor(p.id, it) }, onDismiss = { coloring = false })
    }
    renaming?.let { p ->
        var name by rememberSaveable(p.id) { mutableStateOf(p.name) }
        AlertDialog(
            onDismissRequest = { renaming = null },
            title = { Text(stringResource(R.string.profile_rename_title)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(stringResource(R.string.profile_rename_msg))
                    OutlinedTextField(name, { name = it.take(40) }, singleLine = true, label = { Text(stringResource(R.string.profile_name)) })
                }
            },
            confirmButton = { TextButton(onClick = { model.renameProfile(p.id, name); renaming = null }, enabled = name.isNotBlank()) { Text(stringResource(R.string.profile_ok)) } },
            dismissButton = { TextButton(onClick = { renaming = null }) { Text(stringResource(R.string.cancel_profile)) } },
        )
    }
    deleting?.let { p ->
        AlertDialog(
            onDismissRequest = { deleting = null },
            title = { Text(stringResource(R.string.profile_delete_confirm, p.name)) },
            text = { Text(stringResource(R.string.profile_delete_detail)) },
            confirmButton = {
                TextButton(onClick = { model.deleteProfile(p.id); deleting = null }) {
                    Text(stringResource(R.string.profile_delete_action), color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = { deleting = null }) { Text(stringResource(R.string.cancel_profile)) } },
        )
    }
    if (adding) {
        AlertDialog(
            onDismissRequest = { adding = false },
            title = { Text(stringResource(R.string.profile_add_earbuds).removeSuffix(" …")) },
            text = { Text(stringResource(R.string.profile_add_earbuds_detail)) },
            confirmButton = { TextButton(onClick = { adding = false }) { Text(stringResource(R.string.profile_ok)) } },
        )
    }
}

/** New earbuds: "Are these your …?" when a fitting profile exists, else a name and "Add" (or "Already Added"). */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun NewEarbudsCard(model: AppModel) {
    val new by model.newEarbuds.collectAsStateWithLifecycle()
    val profiles by model.profiles.collectAsStateWithLifecycle()
    val n = new ?: return
    var name by rememberSaveable(n.linkID) { mutableStateOf(model.suggestedName(n)) }
    var askedNo by rememberSaveable(n.linkID) { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    val suggested = n.suggestion?.takeIf { !askedNo }?.let { id -> profiles.firstOrNull { it.id == id } }
    LaunchedEffect(n.linkID) { name = model.suggestedName(n) }
    Card(colors = CardDefaults.cardColors(containerColor = paneColor())) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                Box(Modifier.size(52.dp).clip(MaterialShapes.Cookie9Sided.toShape()).background(MaterialTheme.colorScheme.primaryContainer),
                    contentAlignment = Alignment.Center) {
                    Icon(budsIcon(n.model), null, Modifier.size(26.dp), tint = MaterialTheme.colorScheme.onPrimaryContainer)
                }
                Column(Modifier.weight(1f)) {
                    AnimatedContent(suggested, label = "title") { s ->
                        Text(
                            when {
                                s != null -> stringResource(R.string.profile_ask_title, s.name)
                                n.model != null -> stringResource(R.string.profile_model_recognised, n.model!!.name)
                                else -> stringResource(R.string.profile_new_title)
                            },
                            style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold,
                        )
                    }
                    Text(listOfNotNull(n.bluetoothName, n.chipShort).joinToString(" · "),
                        style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            AnimatedContent(suggested, label = "actions") { s ->
                if (s != null) {
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Button(onClick = { model.assignNewEarbuds(s.id) }) { Text(stringResource(R.string.profile_yes)) }
                        OutlinedButton(onClick = { askedNo = true }) { Text(stringResource(R.string.profile_no_new)) }
                    }
                } else {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        OutlinedTextField(name, { name = it.take(40) }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                            label = { Text(stringResource(R.string.profile_name)) })
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Button(onClick = { model.addNewEarbuds(name) }) {
                                Icon(Icons.Rounded.Add, null, Modifier.size(18.dp))
                                Text(stringResource(R.string.profile_add), Modifier.padding(start = 6.dp))
                            }
                            val fitting = model.profilesFor(n)
                            if (fitting.isNotEmpty()) {
                                Box {
                                    OutlinedButton(onClick = { menu = true }) {
                                        Text(stringResource(R.string.profile_already_added))
                                        Icon(Icons.Rounded.UnfoldMore, null, Modifier.size(18.dp))
                                    }
                                    DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                                        fitting.forEach { p ->
                                            DropdownMenuItem(text = { Text(p.name) }, onClick = { menu = false; model.assignNewEarbuds(p.id) })
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Text(stringResource(if (suggested != null) R.string.profile_ask_detail else R.string.profile_new_detail),
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

/** Another profile is shown while other earbuds are connected: their settings would be the wrong ones. */
@Composable
fun OtherProfileCard(model: AppModel) {
    val connectedID by model.connectedProfileID.collectAsStateWithLifecycle()
    val current by model.currentProfileID.collectAsStateWithLifecycle()
    val profiles by model.profiles.collectAsStateWithLifecycle()
    val other = profiles.firstOrNull { it.id == connectedID }?.takeIf { it.id != current } ?: return
    Card(colors = CardDefaults.cardColors(containerColor = paneColor())) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(stringResource(R.string.profile_other_note, model.currentProfile()?.name ?: ""),
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            FilledTonalButton(onClick = { model.switchProfile(other.id) }) {
                Text(stringResource(R.string.profile_connected_switch, other.name) + " · " + stringResource(R.string.profile_switch))
            }
        }
    }
}
