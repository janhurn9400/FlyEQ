package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.VolumeDown
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.Speaker
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.CustomEQ
import io.github.janhurn9400.flyeq.race.EQPreset
import io.github.janhurn9400.flyeq.race.PEQBand
import kotlin.math.roundToInt

/** Clean Bass is offered now (observes what [AppModel.canUseCleanBass] depends on). */
@Composable
fun offersCleanBass(model: AppModel): Boolean {
    val limit by model.musicLimit.collectAsStateWithLifecycle()
    return hasBassLimiter(model) && limit != null
}

/** The Max V3 TB: the only model with something under Experimental Settings (observes [AppModel.hasBassLimiter]). */
@Composable
fun hasBassLimiter(model: AppModel): Boolean {
    val picked by model.cloneModels.collectAsStateWithLifecycle()
    val buds by model.buds.collectAsStateWithLifecycle()
    val profile by model.currentProfileID.collectAsStateWithLifecycle()
    return remember(picked, buds.chip, buds.deviceInfo, buds.isReady, profile) { model.hasBassLimiter() }
}

/**
 * Max V3 TB: EQs play as much quieter as they need to stay below the headphones' music limiter
 * ([AppModel.cleanBass]). Nothing on the headphones changes.
 */
@Composable
fun CleanBassSection(model: AppModel) {
    if (!offersCleanBass(model)) return
    val on by model.cleanBass.collectAsStateWithLifecycle()
    val limit by model.musicLimit.collectAsStateWithLifecycle()
    val custom by model.customEQs.collectAsStateWithLifecycle()
    val buds by model.buds.collectAsStateWithLifecycle()
    val hearing by model.hearing.collectAsStateWithLifecycle()
    val stock by model.stockCurves.collectAsStateWithLifecycle()
    val pendingSlot by model.pendingSlot.collectAsStateWithLifecycle()
    // Saved on the headphones at the level Clean Bass gave them before.
    val old = remember(custom, buds, hearing, stock, pendingSlot, on, limit) {
        model.slotsWithOldTuning(buds).filter { model.slotLevelChanged(it.first) }
    }
    var louder by remember { mutableStateOf<Int?>(null) }
    fun set(value: Boolean) {
        // How much louder what plays now gets when the switch goes off.
        val eq = (model.choice(model.buds.value) as? AppModel.Choice.Custom)?.let { model.customEQ(it.id) }
        val db = if (value || eq == null) 0 else -model.headroom(eq.bands, eq.base).roundToInt()
        if (db >= 3) louder = db else model.setCleanBass(value)
    }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Section(null) {
            ListItem(
                leadingContent = { Icon(Icons.Rounded.Speaker, null) },
                trailingContent = { Switch(checked = on, onCheckedChange = null) },
                colors = transparentItem(),
                modifier = Modifier.toggleable(on, role = Role.Switch) { set(it) },
            ) { Text(stringResource(R.string.clean_bass)) }
            OldSlotsNote(model, old, R.plurals.slots_old_level)
        }
        // Still the factory limit: that costs a lot of loudness.
        val quiet = if ((limit ?: 0.0) < -1) " " + stringResource(R.string.clean_bass_without_fix) else ""
        Text(stringResource(R.string.clean_bass_footer) + quiet, style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(horizontal = 4.dp))
    }
    louder?.let { db ->
        AlertDialog(
            onDismissRequest = { louder = null },
            title = { Text(stringResource(R.string.clean_bass_off_title)) },
            text = { Text(stringResource(R.string.clean_bass_off_msg, db)) },
            confirmButton = { TextButton(onClick = { louder = null; model.setCleanBass(false) }) { Text(stringResource(R.string.turn_off)) } },
            dismissButton = { TextButton(onClick = { louder = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

/**
 * "Plays 4 dB quieter for clean bass", where an EQ is edited or imported. An EQ that needs no headroom says so, or it
 * looks as if Clean Bass did nothing. Nothing while Clean Bass is off or the EQ's base is not known.
 */
@Composable
fun CleanBassNote(model: AppModel, bands: List<PEQBand>, base: EQPreset?, color: Color = MaterialTheme.colorScheme.onSurfaceVariant) {
    val on by model.cleanBass.collectAsStateWithLifecycle()
    val stock by model.stockCurves.collectAsStateWithLifecycle()
    val hearing by model.hearing.collectAsStateWithLifecycle()
    val limit by model.musicLimit.collectAsStateWithLifecycle()
    val fix by model.bassFix.state.collectAsStateWithLifecycle()
    if (!on || !offersCleanBass(model) || (base != null && stock[base] == null)) return
    val db = remember(bands, base, stock, hearing, limit) { -model.headroom(bands, base).roundToInt() }
    // The bass fix was written, but the headphones use it only after a restart: what will play then.
    val later = remember(bands, base, stock, hearing, limit, fix.needsRestart, fix.reading) {
        model.limitAfterRestart()?.let { -model.headroom(bands, base, it).roundToInt() }?.takeIf { it != db }
    }
    Row(Modifier.padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(if (db >= 1) Icons.AutoMirrored.Rounded.VolumeDown else Icons.AutoMirrored.Rounded.VolumeUp, null, Modifier.size(16.dp), tint = color)
        SwapText(when {
            later != null -> stringResource(R.string.clean_bass_restart, db, later)
            db >= 1 -> stringResource(R.string.clean_bass_quieter, db)
            else -> stringResource(R.string.clean_bass_fits)
        }, db to later,
            style = MaterialTheme.typography.bodySmall, color = color)
    }
}

/** "2 EQs on the earbuds still …" with the button that writes them again ([AppModel.updateSlotsForTuning]). */
@Composable
fun OldSlotsNote(model: AppModel, old: List<Pair<CustomEQ, Int>>, text: Int) {
    val pendingSlot by model.pendingSlot.collectAsStateWithLifecycle()
    AnimatedVisibility(old.isNotEmpty(), enter = expandIn(), exit = collapseOut()) {
        Column(Modifier.padding(16.dp, 12.dp, 16.dp, 4.dp)) {
            // Kept while it folds away, so it does not count down to 0 on the way.
            var count by remember { mutableIntStateOf(old.size) }
            if (old.isNotEmpty()) count = old.size
            Text(pluralStringResource(text, count, count), style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            TextButton(onClick = model::updateSlotsForTuning, enabled = pendingSlot == null, contentPadding = PaddingValues(0.dp)) {
                Text(stringResource(R.string.slots_update_tuning))
            }
        }
    }
}
