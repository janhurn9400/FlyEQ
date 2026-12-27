package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.Share
import io.github.janhurn9400.flyeq.ui.share.ImportButton
import androidx.compose.material.icons.rounded.DeleteSweep
import androidx.compose.material.icons.rounded.LibraryAdd
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.foundation.border
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.SwapVert
import androidx.compose.material.icons.rounded.Sync
import androidx.compose.material3.AlertDialog
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.PlainTooltip
import androidx.compose.material3.TextButton
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.TooltipAnchorPosition
import androidx.compose.material3.TooltipBox
import androidx.compose.material3.TooltipDefaults
import androidx.compose.material3.rememberTooltipState
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.foundation.layout.fillMaxWidth
import io.github.janhurn9400.flyeq.race.BudsState
import kotlinx.coroutines.launch
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.IconButton
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import io.github.janhurn9400.flyeq.race.AirohaPEQ
import io.github.janhurn9400.flyeq.race.CustomEQ
import io.github.janhurn9400.flyeq.race.CustomSlotContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Bolt
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.RecordVoiceOver
import androidx.compose.material.icons.rounded.Speaker
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.MaterialShapes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MediumFlexibleTopAppBar
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.toShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.EQPreset
import kotlin.math.pow

fun EQPreset.icon(): ImageVector = when (this) {
    EQPreset.SL_EQ -> Icons.Rounded.Tune
    EQPreset.PURE_VOICE -> Icons.Rounded.RecordVoiceOver
    EQPreset.ELECTRIC_SOUND -> Icons.Rounded.Bolt
    EQPreset.HIFI -> Icons.Rounded.MusicNote
    EQPreset.ULTRA_BASS -> Icons.Rounded.Speaker
}

/** Factory presets and the user's own EQs, as the iPhone "Equalizer" tab. */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun EqualizerScreen(model: AppModel, padding: PaddingValues, onShowLog: () -> Unit, onEdit: (String) -> Unit, onNew: (String) -> Unit,
                    onShare: (String) -> Unit, onScan: () -> Unit,
                    onFindSound: () -> Unit, onGallery: () -> Unit) {
    val buds by model.buds.collectAsStateWithLifecycle()
    // "New EQ" with the list full: pick an EQ to delete first.
    val makeRoom = rememberMakeRoom(model)
    val pending by model.pendingEQ.collectAsStateWithLifecycle()
    val curves by model.stockCurves.collectAsStateWithLifecycle()
    val custom by model.customEQs.collectAsStateWithLifecycle()
    val active by model.activeCustomID.collectAsStateWithLifecycle()
    val sending by model.isSendingCustom.collectAsStateWithLifecycle()
    val pendingSlot by model.pendingSlot.collectAsStateWithLifecycle()
    val savingEQ by model.savingEQ.collectAsStateWithLifecycle()
    val slotChoice by model.slotChoice.collectAsStateWithLifecycle()
    val hearing by model.hearing.collectAsStateWithLifecycle()
    // Personal Tuning switched or changed: the slots keep the old one until written again.
    val oldTuning = remember(custom, buds, hearing, pendingSlot) { model.slotsWithOldTuning(buds) }
    // Recomputed whenever one of the collected states above changes.
    val choice = model.choice(buds).also { pending; active; custom; pendingSlot; hearing }
    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    val enabled = AppModel.canWrite(buds) && pending == null && pendingSlot == null
    val list = rememberLazyListState()
    val haptics = LocalHapticFeedback.current
    var clearing by remember { mutableStateOf<Int?>(null) }

    Column(Modifier.fillMaxSize().padding(bottom = padding.calculateBottomPadding()).nestedScroll(scroll.nestedScrollConnection)) {
        MediumFlexibleTopAppBar(
            colors = barColors(),
            title = { Text(stringResource(R.string.tab_equalizer)) },
            actions = { ImportButton(model, onScan, onGallery = onGallery); LogAction(onShowLog) },
            scrollBehavior = scroll,
        )
        Box(Modifier.fillMaxSize()) {
            LazyColumn(
                state = list,
                contentPadding = PaddingValues(16.dp, 4.dp, 16.dp, 96.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxSize(),
            ) {
                item {
                    Section(stringResource(R.string.section_stock_eq)) {
                        Column(Modifier.padding(vertical = 4.dp)) {
                            AppModel.availablePresets(buds).forEach { preset ->
                                val selected = choice == AppModel.Choice.Preset(preset)
                                val db = curves[preset]?.let { c -> remember(c) { c.responseDB(miniFreqs).toList() } }
                                PresetRow(
                                    title = model.presetName(preset, buds),
                                    icon = preset.icon(),
                                    curve = db,
                                    selected = selected,
                                    pending = pending == preset,
                                    enabled = enabled,
                                    onClick = { model.setEQ(preset) },
                                )
                            }
                        }
                    }
                }
                item {
                    Text(stringResource(R.string.stock_eq_footer), style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(horizontal = 4.dp))
                }
                if (oldTuning.isNotEmpty()) item(key = "old-tuning") {
                    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
                        modifier = Modifier.animateItem()) {
                        Column(Modifier.fillMaxWidth().padding(16.dp, 14.dp, 16.dp, 6.dp)) {
                            Text(pluralStringResource(R.plurals.slots_old_tuning, oldTuning.size, oldTuning.size),
                                style = MaterialTheme.typography.bodyMedium)
                            TextButton(onClick = model::updateSlotsForTuning, enabled = pendingSlot == null,
                                modifier = Modifier.align(Alignment.End)) { Text(stringResource(R.string.slots_update_tuning)) }
                        }
                    }
                }
                // Own EQs: those saved on the buds first (at most four), then the ones only in the app.
                val entries = model.slotEntries(buds)
                val onBuds = custom.filter { model.isOnBuds(it, buds) }
                // With the slot list known, everything that is not shown in a slot stays below (also while it is saved).
                val inSlots = entries?.mapNotNull { (it as? AppModel.SlotEntry.Own)?.eq?.id }?.toSet()
                val appOnly = custom.filter { if (inSlots != null) it.id !in inSlots else !model.isOnBuds(it, buds) }
                fun row(eq: CustomEQ): @Composable () -> Unit = {
                    key(eq.id) {
                        CustomRow(
                            eq = eq,
                            selected = choice == AppModel.Choice.Custom(eq.id),
                            pending = (sending && active == eq.id) ||
                                (pendingSlot != null && pendingSlot == model.savedSlot(eq, buds)?.index && savingEQ == null),
                            enabled = enabled,
                            onClick = { model.applyCustom(eq.id) },
                            onEdit = { onEdit(eq.id) },
                            onDuplicate = { model.duplicateCustom(eq.id) },
                            onShare = { onShare(eq.id) },
                            onDelete = {
                                haptics.performHapticFeedback(HapticFeedbackType.Confirm)
                                model.deleteCustom(eq.id)
                            },
                            budsButton = { BudsButton(model, eq, buds) },
                            budsAction = budsMenuAction(model, eq, buds),
                        )
                    }
                }
                if (entries != null) {
                    item(key = "buds") {
                        Section(stringResource(R.string.section_on_buds)) {
                            Column(Modifier.padding(vertical = 4.dp).animateContentSize()) {
                                entries.forEach { entry ->
                                    key("slot${entry.slot.index}") {
                                        if (entry is AppModel.SlotEntry.Own) row(entry.eq)()
                                        else SlotRow(model, entry, buds, choice == AppModel.Choice.Slot(entry.slot.index),
                                            pendingSlot == entry.slot.index && savingEQ == null, enabled) { clearing = entry.slot.index }
                                    }
                                }
                            }
                        }
                    }
                    item {
                        val foreign = entries.any { it is AppModel.SlotEntry.Foreign }
                        Text(stringResource(if (foreign) R.string.on_buds_footer_foreign else R.string.on_buds_footer),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(horizontal = 4.dp))
                    }
                } else if (onBuds.isNotEmpty()) {
                    item(key = "buds") {
                        Section(stringResource(R.string.section_on_buds)) {
                            Column(Modifier.padding(vertical = 4.dp).animateContentSize()) { onBuds.forEach { row(it)() } }
                        }
                    }
                    item {
                        Text(stringResource(R.string.on_buds_footer), style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(horizontal = 4.dp))
                    }
                }
                item(key = "app") {
                    Section(stringResource(if (onBuds.isEmpty() && entries == null) R.string.section_custom_eq else R.string.section_app_only)) {
                        Column(Modifier.padding(vertical = 4.dp).animateContentSize()) {
                            if (appOnly.isEmpty()) {
                                Text(stringResource(if (custom.isEmpty()) R.string.custom_empty else R.string.app_only_empty),
                                    style = MaterialTheme.typography.bodyMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(16.dp))
                            }
                            appOnly.forEach { row(it)() }
                        }
                    }
                }
                item(key = "find") {
                    val usable = model.canUseHearing(buds)
                    androidx.compose.material3.FilledTonalButton(onClick = onFindSound, enabled = usable) {
                        Icon(Icons.Rounded.LibraryMusic, null)
                        Text(stringResource(R.string.sound_finder_title), Modifier.padding(start = 8.dp))
                    }
                }
                item(key = "gallery") {
                    Section(null) { io.github.janhurn9400.flyeq.ui.share.GalleryEntryRow(onGallery) }
                }
                if (appOnly.isNotEmpty()) item {
                    Text(stringResource(R.string.custom_footer), style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(horizontal = 4.dp))
                }
            }
            ExtendedFloatingActionButton(
                text = { Text(stringResource(R.string.new_eq)) },
                icon = { Icon(Icons.Rounded.Add, null) },
                onClick = { makeRoom { model.newCustom()?.let(onNew) } },
                expanded = !list.canScrollBackward || !list.isScrollInProgress,
                modifier = Modifier.align(Alignment.BottomEnd).padding(16.dp).containerTransform("new-eq"),
            )
        }
    }
    slotChoice?.let { id -> SlotChoiceDialog(model, id, buds) }
    clearing?.let { index ->
        val foreign = model.slotEntries(buds)?.firstOrNull { it.slot.index == index } is AppModel.SlotEntry.Foreign
        AlertDialog(
            onDismissRequest = { clearing = null },
            icon = { Icon(Icons.Rounded.DeleteSweep, null) },
            title = { Text(stringResource(R.string.slot_clear_title, index + 1)) },
            text = { Text(stringResource(if (foreign) R.string.slot_clear_msg_foreign else R.string.slot_clear_msg)) },
            confirmButton = { TextButton(onClick = { clearing = null; model.clearSlot(index) }) { Text(stringResource(R.string.slot_clear)) } },
            dismissButton = { TextButton(onClick = { clearing = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

/** A slot no EQ of the app owns: a curve from Flycc or another app, a copy, an unreadable one, or a free one. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun SlotRow(model: AppModel, entry: AppModel.SlotEntry, buds: BudsState, selected: Boolean, pending: Boolean, enabled: Boolean, onClear: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    val n = entry.slot.index + 1
    val bands = (entry.slot.content as? CustomSlotContent.Bands)?.bands
    val db = bands?.let { remember(it) { AirohaPEQ.responseDB(it, miniFreqs).toList() } }
    val canUse = enabled && model.canUseSlots(buds)
    val title = when (entry) {
        is AppModel.SlotEntry.Foreign -> stringResource(R.string.slot_foreign_title, n)
        is AppModel.SlotEntry.Unknown -> stringResource(R.string.slot_unknown_title, n)
        else -> stringResource(R.string.slot_free_title, n)
    }
    if (entry is AppModel.SlotEntry.Free) {
        ListItem(
            leadingContent = {
                Box(Modifier.size(40.dp).clip(MaterialShapes.Circle.toShape())
                    .border(1.dp, MaterialTheme.colorScheme.outlineVariant, MaterialShapes.Circle.toShape()), contentAlignment = Alignment.Center) {
                    Text("$n", style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            },
            colors = transparentItem(),
        ) { Text(title, color = MaterialTheme.colorScheme.onSurfaceVariant) }
        return
    }
    Box {
        PresetRow(
            title = title, icon = budsIcon(model),
            curve = db, selected = selected, pending = pending, enabled = canUse,
            onClick = { model.playSlot(entry.slot.index) }, onLongClick = { menu = true },
            extra = {
                if (entry is AppModel.SlotEntry.Foreign) IconButton(onClick = { model.importSlot(entry.slot.index) }) {
                    Icon(Icons.Rounded.LibraryAdd, stringResource(R.string.slot_import))
                } else IconButton(onClick = { menu = true }) { Icon(Icons.Rounded.MoreVert, null) }
            },
            absolute = true,
        )
        Box(Modifier.align(Alignment.TopEnd)) {
            ExpressiveMenu(menu, { menu = false }, listOf(
                listOfNotNull(
                    if (entry is AppModel.SlotEntry.Foreign) MenuAction(stringResource(R.string.slot_import), Icons.Rounded.LibraryAdd) {
                        model.importSlot(entry.slot.index)
                    } else null,
                    MenuAction(stringResource(R.string.slot_clear), Icons.Rounded.DeleteSweep, enabled = model.canUseSlots(buds), onClick = onClear),
                ),
            ))
        }
    }
}

internal val miniFreqs = DoubleArray(48) { 20.0 * 1000.0.pow(it / 47.0) }

/** One of the user's EQs: tap plays it, the pencil opens the editor, swipe left deletes, long press for more. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class, ExperimentalFoundationApi::class)
@Composable
private fun CustomRow(
    eq: CustomEQ, selected: Boolean, pending: Boolean, enabled: Boolean, modifier: Modifier = Modifier,
    onClick: () -> Unit, onEdit: () -> Unit, onDuplicate: () -> Unit, onShare: () -> Unit, onDelete: () -> Unit,
    budsButton: @Composable () -> Unit = {}, budsAction: MenuAction? = null,
) {
    var menu by remember { mutableStateOf(false) }
    val dismiss = rememberSwipeToDismissBoxState()
    val scope = rememberCoroutineScope()
    val db = remember(eq.bands) { AirohaPEQ.responseDB(eq.bands, miniFreqs).toList() }
    // Like Gmail: one action per direction. Left deletes (undoable), right shares; the row then springs back.
    SwipeToDismissBox(
        modifier = modifier,
        state = dismiss,
        onDismiss = {
            when (it) {
                SwipeToDismissBoxValue.EndToStart -> onDelete()
                SwipeToDismissBoxValue.StartToEnd -> { scope.launch { dismiss.reset() }; onShare() }
                else -> Unit
            }
        },
        backgroundContent = {
            if (dismiss.dismissDirection == SwipeToDismissBoxValue.Settled) return@SwipeToDismissBox
            val share = dismiss.dismissDirection == SwipeToDismissBoxValue.StartToEnd
            Box(
                Modifier.fillMaxSize()
                    .background(if (share) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.errorContainer)
                    .padding(horizontal = 24.dp),
                contentAlignment = if (share) Alignment.CenterStart else Alignment.CenterEnd,
            ) {
                if (share) Icon(Icons.Rounded.Share, stringResource(R.string.share), tint = MaterialTheme.colorScheme.onPrimaryContainer)
                else Icon(Icons.Rounded.Delete, stringResource(R.string.delete), tint = MaterialTheme.colorScheme.onErrorContainer)
            }
        },
    ) {
        // In the Aura look the row is see-through (the card behind is the pane), so the swipe colours only show while swiping.
        Box(Modifier.background(if (LocalAppLook.current.aura != null) Color.Transparent else MaterialTheme.colorScheme.surfaceContainer)) {
            PresetRow(
                title = eq.name,
                icon = if (eq.found != null) Icons.Rounded.LibraryMusic else if (eq.described) Icons.Rounded.AutoAwesome else Icons.Rounded.GraphicEq,
                curve = db, selected = selected, pending = pending, found = eq.found != null, described = eq.described,
                enabled = enabled, onClick = onClick, onLongClick = { menu = true },
                extra = {
                    budsButton()
                    IconButton(onClick = onEdit) { Icon(Icons.Rounded.Edit, stringResource(R.string.edit)) }
                },
                absolute = true,
            )
            Box(Modifier.align(Alignment.TopEnd)) {
                ExpressiveMenu(menu, { menu = false }, listOf(
                    listOfNotNull(
                        MenuAction(stringResource(R.string.edit), Icons.Rounded.Edit, onClick = onEdit),
                        MenuAction(stringResource(R.string.duplicate), Icons.Rounded.ContentCopy, onClick = onDuplicate),
                        MenuAction(stringResource(R.string.share), Icons.Rounded.Share, onClick = onShare),
                        budsAction,
                    ),
                    listOf(MenuAction(stringResource(R.string.delete), Icons.Rounded.Delete, onClick = onDelete)),
                ))
            }
        }
    }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun PresetRow(
    title: String, icon: ImageVector, curve: List<Double>?, selected: Boolean, pending: Boolean, enabled: Boolean, onClick: () -> Unit,
    onLongClick: (() -> Unit)? = null, extra: @Composable () -> Unit = {}, absolute: Boolean = false,
    /** An EQ from "Find my sound": tinted badge and a line under the name. */
    found: Boolean = false,
    /** An EQ built by "Describe your sound": same tinted badge and its own line under the name. */
    described: Boolean = false,
) {
    val scheme = MaterialTheme.colorScheme
    val motion = MaterialTheme.motionScheme
    val haptics = LocalHapticFeedback.current
    val special = found || described
    val badge by animateColorAsState(when { selected -> scheme.primary; special -> scheme.primaryContainer; else -> scheme.surfaceContainerHighest },
        motion.defaultEffectsSpec(), label = "badge")
    val badgeContent by animateColorAsState(when { selected -> scheme.onPrimary; special -> scheme.onPrimaryContainer; else -> scheme.onSurfaceVariant },
        motion.defaultEffectsSpec(), label = "badgeContent")
    ListItem(
        // Own EQs carry more buttons: their curve goes under the name, so the name keeps its room.
        supportingContent = if (absolute && curve != null) {
            {
                Column {
                    if (found) Text(stringResource(R.string.found_subtitle), color = scheme.primary,
                        style = MaterialTheme.typography.labelMedium, maxLines = 1)
                    else if (described) Text(stringResource(R.string.describe_eq_subtitle), color = scheme.primary,
                        style = MaterialTheme.typography.labelMedium, maxLines = 1)
                    MiniCurve(curve, if (selected) scheme.primary else scheme.outline, centered = false, width = 88.dp, height = 20.dp)
                }
            }
        } else null,
        leadingContent = {
            // Selected preset: a filled cookie, like the status badge on the overview.
            val shape = if (selected) MaterialShapes.Cookie9Sided.toShape() else MaterialShapes.Circle.toShape()
            Box(Modifier.size(40.dp).clip(shape).background(badge), contentAlignment = Alignment.Center) {
                Icon(icon, null, Modifier.size(22.dp), tint = badgeContent)
            }
        },
        trailingContent = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (curve != null && !absolute) MiniCurve(curve, if (selected) scheme.primary else scheme.outline, centered = true)
                Spacer(Modifier.width(12.dp))
                AnimatedContent(
                    targetState = when { pending && !selected -> 1; selected -> 2; else -> 0 },
                    transitionSpec = { popThrough(motion) },
                    label = "mark",
                    modifier = Modifier.size(24.dp),
                ) { mark ->
                    when (mark) {
                        1 -> LoadingIndicator(Modifier.size(24.dp))
                        2 -> Icon(Icons.Rounded.Check, null, tint = scheme.primary)
                        else -> Box(Modifier.size(24.dp))
                    }
                }
                extra()
            }
        },
        colors = transparentItem(),
        modifier = Modifier
            .semantics { this.selected = selected; role = Role.RadioButton }
            .combinedClickable(enabled = enabled || onLongClick != null, onLongClick = onLongClick) {
                if (enabled) { if (!selected) haptics.performHapticFeedback(HapticFeedbackType.SegmentTick); onClick() }
            },
    ) {
        Text(title, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal, maxLines = 1)
    }
}

/** A curve, 20 Hz–20 kHz on a log axis. Factory curves are centred on their mean; custom curves sit on 0 dB. ±10 dB. */
@Composable
internal fun MiniCurve(response: List<Double>, color: Color, centered: Boolean, width: androidx.compose.ui.unit.Dp = 64.dp, height: androidx.compose.ui.unit.Dp = 28.dp, modifier: Modifier = Modifier, brush: androidx.compose.ui.graphics.Brush? = null) {
    val db = remember(response, centered) {
        val mean = if (centered) response.average() else 0.0
        response.map { (it - mean).coerceIn(-10.0, 10.0) }
    }
    Canvas(modifier.width(width).height(height)) {
        val path = Path()
        db.forEachIndexed { i, v ->
            val p = Offset(size.width * i / db.lastIndex, (size.height / 2 - v / 10 * size.height / 2).toFloat())
            if (i == 0) path.moveTo(p.x, p.y) else path.lineTo(p.x, p.y)
        }
        drawLine(color.copy(alpha = 0.25f), Offset(0f, size.height / 2), Offset(size.width, size.height / 2), 1.dp.toPx())
        if (brush != null) drawPath(path, brush, style = Stroke(2.5.dp.toPx(), cap = StrokeCap.Round))
        else drawPath(path, color, style = Stroke(2.dp.toPx(), cap = StrokeCap.Round))
    }
}


/** The buds icon next to an own EQ: on the buds, outdated there, or only in the app. Tapping writes or updates it. */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun BudsButton(model: AppModel, eq: CustomEQ, buds: BudsState) {
    // Read here: the row's own values stay the same while it is written, so it would not be drawn again (no spinner).
    val saving by model.savingEQ.collectAsStateWithLifecycle()
    val pendingSlot by model.pendingSlot.collectAsStateWithLifecycle()
    val state = model.budsState(eq, buds).also { saving; pendingSlot }
    val tooltip = rememberTooltipState(isPersistent = true)
    val scope = rememberCoroutineScope()
    val text = when (state) {
        is AppModel.BudsSlotState.Saved -> stringResource(R.string.buds_saved, state.slot + 1)
        is AppModel.BudsSlotState.Outdated -> stringResource(R.string.buds_outdated)
        else -> stringResource(R.string.buds_write_hint)
    }
    when (state) {
        AppModel.BudsSlotState.Unknown -> Unit
        AppModel.BudsSlotState.Saving -> Box(Modifier.size(48.dp), contentAlignment = Alignment.Center) { LoadingIndicator(Modifier.size(28.dp)) }
        else -> TooltipBox(
            positionProvider = TooltipDefaults.rememberTooltipPositionProvider(TooltipAnchorPosition.Above),
            tooltip = { PlainTooltip { Text(text) } },
            state = tooltip,
        ) {
            IconButton(
                onClick = {
                    if (state is AppModel.BudsSlotState.Saved) scope.launch { tooltip.show() } else model.writeToBuds(eq.id)
                },
                enabled = state is AppModel.BudsSlotState.Saved || model.canUseSlots(buds),
            ) {
                Icon(
                    when (state) {
                        is AppModel.BudsSlotState.Saved -> budsIcon(model)
                        is AppModel.BudsSlotState.Outdated -> Icons.Rounded.Sync
                        else -> Icons.Rounded.Download
                    },
                    contentDescription = text,
                    tint = if (state is AppModel.BudsSlotState.AppOnly) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.primary,
                )
            }
        }
    }
}

/** Menu entry matching the buds icon (null when there is nothing to write). */
@Composable
private fun budsMenuAction(model: AppModel, eq: CustomEQ, buds: BudsState): MenuAction? {
    val (label, icon) = when (model.budsState(eq, buds)) {
        AppModel.BudsSlotState.AppOnly -> R.string.buds_write to Icons.Rounded.Download
        is AppModel.BudsSlotState.Outdated -> R.string.buds_update to Icons.Rounded.Sync
        else -> return null
    }
    return MenuAction(stringResource(label), icon, enabled = model.canUseSlots(buds)) { model.writeToBuds(eq.id) }
}

/** All four slots are taken: which one to replace. */
@Composable
private fun SlotChoiceDialog(model: AppModel, id: String, buds: BudsState) {
    AlertDialog(
        onDismissRequest = { model.dismissSlotChoice() },
        icon = { Icon(Icons.Rounded.SwapVert, null) },
        title = { Text(stringResource(R.string.slot_dialog_title)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(stringResource(R.string.slot_dialog_msg))
                buds.customSlots.orEmpty().forEach { slot ->
                    OutlinedButton(onClick = { model.saveToSlot(id, slot.index) }, modifier = Modifier.fillMaxWidth()) {
                        Text(model.slotDescription(slot), modifier = Modifier.weight(1f), maxLines = 2)
                        (slot.content as? CustomSlotContent.Bands)?.let { c ->
                            val db = remember(c) { AirohaPEQ.responseDB(c.bands, miniFreqs).toList() }
                            MiniCurve(db, MaterialTheme.colorScheme.primary, centered = false, width = 48.dp, height = 22.dp)
                        }
                    }
                }
            }
        },
        confirmButton = {},
        dismissButton = { TextButton(onClick = { model.dismissSlotChoice() }) { Text(stringResource(R.string.keep_app_only)) } },
    )
}
