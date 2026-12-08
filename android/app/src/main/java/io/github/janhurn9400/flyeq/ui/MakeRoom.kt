package io.github.janhurn9400.flyeq.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.RadioButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.AirohaPEQ

/**
 * Runs an action that adds an EQ. With the list full ([AppModel.MAX_EQS]) it first asks which EQ to delete, instead
 * of a greyed-out button: whatever was about to be saved (a found sound, an imported preset) stays until then.
 */
@Composable
fun rememberMakeRoom(model: AppModel): (() -> Unit) -> Unit {
    var pending by remember { mutableStateOf<(() -> Unit)?>(null) }
    pending?.let { action ->
        MakeRoomDialog(model, onDismiss = { pending = null }) { id ->
            model.deleteCustom(id, undoable = false)
            // A list from before the limit can hold more: the dialog stays until there is room.
            if (model.canAddEQ()) {
                pending = null
                action()
            }
        }
    }
    return { action -> if (model.canAddEQ()) action() else pending = action }
}

@Composable
private fun MakeRoomDialog(model: AppModel, onDismiss: () -> Unit, onDelete: (String) -> Unit) {
    val eqs by model.customEQs.collectAsStateWithLifecycle()
    val buds by model.buds.collectAsStateWithLifecycle()
    var pick by rememberSaveable { mutableStateOf<String?>(null) }
    // EQs only in the app first: deleting those does not touch the earbuds.
    val candidates = remember(eqs, buds) { eqs.sortedBy { model.isOnBuds(it, buds) } }
    val playing = model.choice(buds)
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.make_room_title)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                // More than one only with a list from before the limit.
                val need = eqs.size - AppModel.MAX_EQS + 1
                Text(if (need > 1) stringResource(R.string.make_room_text_more, AppModel.MAX_EQS, need)
                     else stringResource(R.string.make_room_text, AppModel.MAX_EQS))
                LazyColumn(Modifier.heightIn(max = 340.dp)) {
                    items(candidates, key = { it.id }) { eq ->
                        val selected = pick == eq.id
                        val note = when {
                            playing == AppModel.Choice.Custom(eq.id) -> stringResource(R.string.make_room_playing)
                            model.isOnBuds(eq, buds) -> stringResource(R.string.make_room_on_buds)
                            else -> null
                        }
                        val db = remember(eq.bands) { AirohaPEQ.responseDB(eq.bands, miniFreqs).toList() }
                        Row(
                            Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
                                .background(if (selected) MaterialTheme.colorScheme.errorContainer else MaterialTheme.colorScheme.surface.copy(alpha = 0f))
                                .selectable(selected, role = Role.RadioButton) { pick = eq.id }
                                .padding(vertical = 4.dp, horizontal = 4.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            RadioButton(selected, onClick = null, colors = RadioButtonDefaults.colors(selectedColor = MaterialTheme.colorScheme.error),
                                modifier = Modifier.padding(end = 10.dp))
                            Column(Modifier.weight(1f)) {
                                Text(eq.name, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                if (note != null) Text(note, style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
                            }
                            MiniCurve(db, MaterialTheme.colorScheme.onSurfaceVariant, centered = false, width = 48.dp, height = 22.dp)
                        }
                    }
                }
            }
        },
        confirmButton = {
            Button(onClick = { pick?.let(onDelete); pick = null }, enabled = pick != null,
                colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.error,
                    contentColor = MaterialTheme.colorScheme.onError)) {
                Text(stringResource(R.string.make_room_confirm))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) } },
    )
}
