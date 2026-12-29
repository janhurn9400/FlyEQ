package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.CustomEQ
import io.github.janhurn9400.flyeq.race.EQChange
import io.github.janhurn9400.flyeq.race.EQChangeLog
import kotlin.math.roundToInt

/** Opens "Describe your sound" (still flat) or "Describe a change" from the editor. */
@Composable
internal fun DescribeButton(eq: CustomEQ, onClick: () -> Unit) {
    val flat = eq.bands.all { it.gain == 0.0 }
    Card(onClick = onClick, colors = CardDefaults.cardColors(containerColor = paneColor()), modifier = Modifier.fillMaxWidth()) {
        CardHeader(
            Icons.Rounded.AutoAwesome,
            stringResource(if (flat) R.string.describe_sound_title else R.string.describe_change_title),
            { SwapText(stringResource(if (flat) R.string.describe_sound_row else R.string.describe_change_row), flat) },
        ) { Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant) }
    }
}

@Composable
private fun CardHeader(
    icon: androidx.compose.ui.graphics.vector.ImageVector, title: String, detail: @Composable () -> Unit,
    modifier: Modifier = Modifier, trailing: @Composable () -> Unit,
) {
    Row(modifier.fillMaxWidth().padding(16.dp, 12.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        Icon(icon, null, tint = MaterialTheme.colorScheme.primary)
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.titleSmall)
            detail()
        }
        trailing()
    }
}

/**
 * What "Describe a change" did to this EQ, newest first (iOS: DescribedChangesCard). Every change can be switched off
 * and on, made gentler or stronger, reworded or removed (also with a swipe), on its own and at any time later.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
internal fun DescribedChangesCard(model: AppModel, eq: CustomEQ, log: EQChangeLog, closing: Boolean, onReword: (EQChange) -> Unit) {
    var open by rememberSaveable(eq.id) { mutableStateOf(false) }
    val motion = MaterialTheme.motionScheme
    val turn by animateFloatAsState(if (open) 180f else 0f, motion.defaultSpatialSpec(), label = "chevron")
    val on = log.changes.count { it.isOn }
    val all = log.changes.size
    val expanded = stringResource(if (open) R.string.expanded else R.string.collapsed)
    Card(colors = CardDefaults.cardColors(containerColor = paneColor()), modifier = Modifier.fillMaxWidth()) {
        CardHeader(
            Icons.Rounded.History, stringResource(R.string.changes_title),
            { SwapText(if (on == all) stringResource(R.string.changes_count, all) else stringResource(R.string.changes_count_on, on, all), on to all) },
            Modifier.clickable(role = Role.Button) { open = !open }.semantics { stateDescription = expanded },
        ) { Icon(Icons.Rounded.KeyboardArrowDown, null, Modifier.rotate(turn), tint = MaterialTheme.colorScheme.onSurfaceVariant) }
        AnimatedVisibility(open, enter = expandIn(), exit = collapseOut()) {
            Column(Modifier.animateContentSize(motion.defaultSpatialSpec())) {
                log.changes.asReversed().forEach { change ->
                    key(change.id) {
                        HorizontalDivider(Modifier.padding(horizontal = 16.dp), color = MaterialTheme.colorScheme.outlineVariant)
                        ChangeRow(change, closing, onEdit = { edited ->
                            model.editDescribed(eq.id) { list -> list.map { if (it.id == change.id) edited else it } }
                        }, onReword = { onReword(change) }, onRemove = { model.removeDescribed(change.id, eq.id) })
                    }
                }
                AnimatedVisibility(log.isEditedByHand(eq.bands), enter = expandIn(), exit = collapseOut()) {
                    Text(stringResource(R.string.changes_by_hand), style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(16.dp, 4.dp, 16.dp, 14.dp))
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun ChangeRow(change: EQChange, closing: Boolean, onEdit: (EQChange) -> Unit, onReword: () -> Unit, onRemove: () -> Unit) {
    val dismiss = rememberSwipeToDismissBoxState()
    // Undo can bring the change back while its row still closes: the row then slides back in instead of staying away.
    LaunchedEffect(closing) { if (!closing) dismiss.reset() }
    // The same lambda every time: a new one makes the box report the last swipe again.
    val remove by rememberUpdatedState(onRemove)
    val onDismiss = remember { { value: SwipeToDismissBoxValue -> if (value == SwipeToDismissBoxValue.EndToStart) remove() } }
    val haptics = LocalHapticFeedback.current
    var menu by remember { mutableStateOf(false) }
    val scheme = MaterialTheme.colorScheme
    val shade by animateFloatAsState(if (change.isOn) 1f else 0.5f, MaterialTheme.motionScheme.defaultEffectsSpec(), label = "on")
    fun nudge(factor: Double) {
        haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
        onEdit(change.copy(strength = (change.strength * factor).coerceIn(EQChange.STRENGTH_MIN, EQChange.STRENGTH_MAX)))
    }
    SwipeToDismissBox(
        state = dismiss, enableDismissFromStartToEnd = false,
        onDismiss = onDismiss,
        backgroundContent = {
            if (dismiss.dismissDirection == SwipeToDismissBoxValue.Settled) return@SwipeToDismissBox
            Box(Modifier.fillMaxSize().background(scheme.errorContainer).padding(horizontal = 24.dp), contentAlignment = Alignment.CenterEnd) {
                Icon(Icons.Rounded.Delete, stringResource(R.string.remove), tint = scheme.onErrorContainer)
            }
        },
    ) {
        // See-through in the Aura look, like the rows of the EQ list.
        Column(Modifier.background(if (LocalAppLook.current.aura != null) Color.Transparent else scheme.surfaceContainer)
            .padding(16.dp, 12.dp, 16.dp, 4.dp)) {
            Row(
                Modifier.fillMaxWidth().toggleable(change.isOn, role = Role.Switch) { onEdit(change.copy(isOn = it)) },
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Column(Modifier.weight(1f).alpha(shade)) {
                    Text(stringResource(R.string.quoted, change.text), style = MaterialTheme.typography.bodyLarge)
                    Text(change.edits.joinToString(" · ") { describePhrase(it, change.german) },
                        style = MaterialTheme.typography.bodySmall, color = scheme.onSurfaceVariant)
                }
                Switch(checked = change.isOn, onCheckedChange = null)
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Row(Modifier.weight(1f).alpha(shade), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(stringResource(R.string.change_strength), style = MaterialTheme.typography.bodyMedium, color = scheme.onSurfaceVariant)
                    RollingText("${(change.strength * 100).roundToInt()} %", change.strength,
                        style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold))
                }
                IconButton(onClick = { nudge(0.8) }, enabled = change.isOn && change.strength > EQChange.STRENGTH_MIN + 0.01) {
                    Icon(Icons.Rounded.Remove, stringResource(R.string.change_gentler))
                }
                IconButton(onClick = { nudge(1.25) }, enabled = change.isOn && change.strength < EQChange.STRENGTH_MAX - 0.01) {
                    Icon(Icons.Rounded.Add, stringResource(R.string.change_stronger))
                }
                Box {
                    IconButton(onClick = { menu = true }) { Icon(Icons.Rounded.MoreVert, stringResource(R.string.more)) }
                    ExpressiveMenu(menu, { menu = false }, listOf(
                        listOf(MenuAction(stringResource(R.string.change_reword), Icons.Rounded.Edit, onClick = onReword)),
                        listOf(MenuAction(stringResource(R.string.remove), Icons.Rounded.Delete, onClick = onRemove)),
                    ))
                }
            }
        }
    }
}
