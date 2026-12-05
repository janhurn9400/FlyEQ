package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.HorizontalDivider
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
fun EqualizerScreen(model: AppModel, padding: PaddingValues, onShowLog: () -> Unit, onEdit: (String) -> Unit) {
    val buds by model.buds.collectAsStateWithLifecycle()
    val pending by model.pendingEQ.collectAsStateWithLifecycle()
    val curves by model.stockCurves.collectAsStateWithLifecycle()
    val custom by model.customEQs.collectAsStateWithLifecycle()
    val active by model.activeCustomID.collectAsStateWithLifecycle()
    val sending by model.isSendingCustom.collectAsStateWithLifecycle()
    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    val enabled = AppModel.canWrite(buds) && pending == null
    val list = rememberLazyListState()
    val haptics = LocalHapticFeedback.current

    Column(Modifier.fillMaxSize().padding(bottom = padding.calculateBottomPadding()).nestedScroll(scroll.nestedScrollConnection)) {
        MediumFlexibleTopAppBar(
            title = { Text(stringResource(R.string.tab_equalizer)) },
            actions = { LogAction(onShowLog) },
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
                            EQPreset.entries.forEach { preset ->
                                val selected = pending == preset ||
                                    (pending == null && active == null && buds.eqPreset == preset && buds.customEQ == null)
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
                item {
                    Section(stringResource(R.string.section_custom_eq)) {
                        Column(Modifier.padding(vertical = 4.dp).animateContentSize()) {
                            if (custom.isEmpty()) {
                                Text(stringResource(R.string.custom_empty), style = MaterialTheme.typography.bodyMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(16.dp))
                            }
                            custom.forEach { eq ->
                                key(eq.id) {
                                    CustomRow(
                                        eq = eq,
                                        selected = pending == null && active == eq.id,
                                        pending = sending && active == eq.id,
                                        enabled = enabled,
                                        onClick = { model.applyCustom(eq.id) },
                                        onEdit = { onEdit(eq.id) },
                                        onDuplicate = { model.duplicateCustom(eq.id) },
                                        onDelete = {
                                            haptics.performHapticFeedback(HapticFeedbackType.Confirm)
                                            model.deleteCustom(eq.id)
                                        },
                                    )
                                }
                            }
                        }
                    }
                }
                if (custom.isNotEmpty()) item {
                    Text(stringResource(R.string.custom_footer), style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(horizontal = 4.dp))
                }
            }
            ExtendedFloatingActionButton(
                text = { Text(stringResource(R.string.new_eq)) },
                icon = { Icon(Icons.Rounded.Add, null) },
                onClick = { onEdit(model.newCustom()) },
                expanded = !list.canScrollBackward || !list.isScrollInProgress,
                modifier = Modifier.align(Alignment.BottomEnd).padding(16.dp),
            )
        }
    }
}

private val miniFreqs = DoubleArray(48) { 20.0 * 1000.0.pow(it / 47.0) }

/** One of the user's EQs: tap plays it, the pencil opens the editor, swipe left deletes, long press for more. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class, ExperimentalFoundationApi::class)
@Composable
private fun CustomRow(
    eq: CustomEQ, selected: Boolean, pending: Boolean, enabled: Boolean,
    onClick: () -> Unit, onEdit: () -> Unit, onDuplicate: () -> Unit, onDelete: () -> Unit,
) {
    var menu by remember { mutableStateOf(false) }
    val dismiss = rememberSwipeToDismissBoxState()
    val db = remember(eq.bands) { AirohaPEQ.responseDB(eq.bands, miniFreqs).toList() }
    SwipeToDismissBox(
        state = dismiss,
        enableDismissFromStartToEnd = false,
        onDismiss = { if (it == SwipeToDismissBoxValue.EndToStart) onDelete() },
        backgroundContent = {
            Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.errorContainer).padding(horizontal = 24.dp),
                contentAlignment = Alignment.CenterEnd) {
                Icon(Icons.Rounded.Delete, stringResource(R.string.delete), tint = MaterialTheme.colorScheme.onErrorContainer)
            }
        },
    ) {
        Box(Modifier.background(MaterialTheme.colorScheme.surfaceContainer)) {
            PresetRow(
                title = eq.name, icon = Icons.Rounded.GraphicEq, curve = db, selected = selected, pending = pending,
                enabled = enabled, onClick = onClick, onLongClick = { menu = true },
                extra = {
                    IconButton(onClick = onEdit) { Icon(Icons.Rounded.Edit, stringResource(R.string.edit)) }
                },
                absolute = true,
            )
            DropdownMenu(menu, { menu = false }, Modifier.align(Alignment.TopEnd)) {
                DropdownMenuItem({ Text(stringResource(R.string.edit)) }, { menu = false; onEdit() },
                    leadingIcon = { Icon(Icons.Rounded.Edit, null) })
                DropdownMenuItem({ Text(stringResource(R.string.duplicate)) }, { menu = false; onDuplicate() },
                    leadingIcon = { Icon(Icons.Rounded.ContentCopy, null) })
                HorizontalDivider()
                DropdownMenuItem({ Text(stringResource(R.string.delete)) }, { menu = false; onDelete() },
                    leadingIcon = { Icon(Icons.Rounded.Delete, null) })
            }
        }
    }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun PresetRow(
    title: String, icon: ImageVector, curve: List<Double>?, selected: Boolean, pending: Boolean, enabled: Boolean, onClick: () -> Unit,
    onLongClick: (() -> Unit)? = null, extra: @Composable () -> Unit = {}, absolute: Boolean = false,
) {
    val scheme = MaterialTheme.colorScheme
    val badge by animateColorAsState(if (selected) scheme.primary else scheme.surfaceContainerHighest, label = "badge")
    val badgeContent by animateColorAsState(if (selected) scheme.onPrimary else scheme.onSurfaceVariant, label = "badgeContent")
    ListItem(
        headlineContent = {
            Text(title, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal, maxLines = 1)
        },
        leadingContent = {
            // Selected preset: a filled cookie, like the status badge on the overview.
            val shape = if (selected) MaterialShapes.Cookie9Sided.toShape() else MaterialShapes.Circle.toShape()
            Box(Modifier.size(40.dp).clip(shape).background(badge), contentAlignment = Alignment.Center) {
                Icon(icon, null, Modifier.size(22.dp), tint = badgeContent)
            }
        },
        trailingContent = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (curve != null) MiniCurve(curve, if (selected) scheme.primary else scheme.outline, centered = !absolute)
                Spacer(Modifier.width(12.dp))
                AnimatedContent(
                    targetState = when { pending && !selected -> 1; selected -> 2; else -> 0 },
                    transitionSpec = { (scaleIn() + fadeIn()) togetherWith (scaleOut() + fadeOut()) },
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
            .combinedClickable(enabled = enabled || onLongClick != null, onLongClick = onLongClick) { if (enabled) onClick() },
    )
}

/** A curve, 20 Hz–20 kHz on a log axis. Factory curves are centred on their mean; custom curves sit on 0 dB. ±10 dB. */
@Composable
private fun MiniCurve(response: List<Double>, color: Color, centered: Boolean) {
    val db = remember(response, centered) {
        val mean = if (centered) response.average() else 0.0
        response.map { (it - mean).coerceIn(-10.0, 10.0) }
    }
    Canvas(Modifier.width(64.dp).height(28.dp)) {
        val path = Path()
        db.forEachIndexed { i, v ->
            val p = Offset(size.width * i / db.lastIndex, (size.height / 2 - v / 10 * size.height / 2).toFloat())
            if (i == 0) path.moveTo(p.x, p.y) else path.lineTo(p.x, p.y)
        }
        drawLine(color.copy(alpha = 0.25f), Offset(0f, size.height / 2), Offset(size.width, size.height / 2), 1.dp.toPx())
        drawPath(path, color, style = Stroke(2.dp.toPx(), cap = StrokeCap.Round))
    }
}
