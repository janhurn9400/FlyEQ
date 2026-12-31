package io.github.janhurn9400.flyeq.ui

import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.BluetoothSearching
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.rounded.Undo
import androidx.compose.material.icons.rounded.BatteryChargingFull
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Dashboard
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Layers
import androidx.compose.material.icons.rounded.Sensors
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.popup.BatteryPopups
import io.github.janhurn9400.flyeq.popup.ConnectedBuds
import io.github.janhurn9400.flyeq.popup.POPUP_FRAME
import io.github.janhurn9400.flyeq.popup.NearbyEarbuds
import io.github.janhurn9400.flyeq.popup.POPUP_ROW
import io.github.janhurn9400.flyeq.popup.PopupCard
import io.github.janhurn9400.flyeq.popup.PopupContent
import io.github.janhurn9400.flyeq.popup.PopupEQ
import io.github.janhurn9400.flyeq.popup.PopupEditing
import io.github.janhurn9400.flyeq.popup.PopupTheme
import io.github.janhurn9400.flyeq.popup.PopupWindow
import io.github.janhurn9400.flyeq.popup.WidthBar
import io.github.janhurn9400.flyeq.popup.icon
import io.github.janhurn9400.flyeq.popup.popupScale
import io.github.janhurn9400.flyeq.popup.popupWidth
import io.github.janhurn9400.flyeq.popup.title
import io.github.janhurn9400.flyeq.race.EarbudShape
import io.github.janhurn9400.flyeq.race.CloneModels
import io.github.janhurn9400.flyeq.race.NoiseControl
import io.github.janhurn9400.flyeq.race.PopupEntrance
import io.github.janhurn9400.flyeq.race.PopupLayout
import io.github.janhurn9400.flyeq.race.PopupLayout.Widget
import io.github.janhurn9400.flyeq.race.ProximitySignal
import io.github.janhurn9400.flyeq.race.SignalCheck
import io.github.janhurn9400.flyeq.race.ProximitySignal.Level
import kotlin.math.exp
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

/** Settings › "Battery Pop-up": the switch, the card as it will look, and how it is shown. */
internal fun LazyListScope.popupPage(model: AppModel) {
    item(key = "popup") { PopupPage(model) }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun PopupPage(model: AppModel) {
    val context = LocalContext.current
    val on by BatteryPopups.enabled(context).collectAsStateWithLifecycle()
    val look by BatteryPopups.look(context).collectAsStateWithLifecycle()
    var allowed by remember { mutableStateOf(BatteryPopups.allowed(context)) }
    var overlay by remember { mutableStateOf(PopupWindow.allowed(context)) }
    var refused by remember { mutableStateOf(false) }
    val nearby by NearbyEarbuds.enabled(context).collectAsStateWithLifecycle()
    // Which of the two switches asked.
    var asksNearby by rememberSaveable { mutableStateOf(false) }
    // Both may have changed in the system settings.
    LifecycleResumeEffect(Unit) {
        allowed = BatteryPopups.allowed(context)
        overlay = PopupWindow.allowed(context)
        if (allowed) refused = false
        onPauseOrDispose {}
    }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        allowed = BatteryPopups.allowed(context)
        refused = !allowed
        if (allowed) { if (asksNearby) NearbyEarbuds.setEnabled(context, true) else BatteryPopups.setEnabled(context, true) }
    }
    val current by model.currentProfileID.collectAsStateWithLifecycle()
    val inApp = sampleContent(model)
    var text by remember(current) { mutableStateOf(BatteryPopups.text(context, current)) }
    var writing by remember { mutableStateOf<TextFieldValue?>(null) }
    val sample = text?.let { inApp.copy(name = it) } ?: inApp
    val buds by model.buds.collectAsStateWithLifecycle()
    val hasLevel = remember(current, buds) { (if (buds.isReady) model.popupStatus(buds) else current?.let { BatteryPopups.status(context, it) })?.hasLevel }

    writing?.let { now ->
        AlertDialog(
            onDismissRequest = { writing = null },
            title = { Text(stringResource(R.string.popup_text_title)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(stringResource(R.string.popup_text_msg, inApp.name))
                    val focus = remember { FocusRequester() }
                    LaunchedEffect(Unit) { focus.requestFocus() }
                    OutlinedTextField(now, { if (it.text.length <= AppModel.MAX_NAME_LENGTH) writing = it }, Modifier.focusRequester(focus), placeholder = { Text(inApp.name) }, singleLine = true)
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    // The same as in the app is no text of its own: it goes on following the name there.
                    val own = now.text.trim().takeIf { it.isNotEmpty() && it != inApp.name }
                    BatteryPopups.setText(context, current, own)
                    text = own
                    writing = null
                }) { Text(stringResource(R.string.ok)) }
            },
            dismissButton = { TextButton(onClick = { writing = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }

    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Section(null) {
            ListItem(
                leadingContent = { Icon(Icons.Rounded.BatteryChargingFull, null) },
                supportingContent = {
                    Column(Modifier.animateContentSize(MaterialTheme.motionScheme.defaultSpatialSpec())) {
                        Text(stringResource(if (refused) R.string.popup_refused else R.string.popup_detail))
                        if (refused) TextButton(onClick = {
                            context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)))
                        }) { Text(stringResource(R.string.open_settings)) }
                    }
                },
                trailingContent = {
                    Switch(on && allowed, { wanted ->
                        if (!wanted) { refused = false; BatteryPopups.setEnabled(context, false) }
                        else if (allowed) BatteryPopups.setEnabled(context, true)
                        else { asksNearby = false; ask.launch(BatteryPopups.permissions) }
                    })
                },
                colors = transparentItem(),
            ) { Text(stringResource(R.string.popup_title)) }
        }
        if (look.card) key(current) {
            CardEditor(sample, current, look, hasLevel = hasLevel != false, // All of it selected: typing replaces it.
                onText = { writing = (text ?: inApp.name).let { TextFieldValue(it, TextRange(0, it.length)) } },
                onTry = if (overlay) ({ PopupWindow.show(context, sample, it, look.seconds * 1000L, current?.let { id -> ConnectedBuds(context.applicationContext, id) }) }) else null)
        }
        if (look.card) Section(stringResource(R.string.appearance)) {
            ListItem(
                leadingContent = { Icon(Icons.Rounded.Dashboard, null) },
                supportingContent = { Text(stringResource(R.string.popup_tiles_detail)) },
                trailingContent = { Switch(look.tiles, { BatteryPopups.setLook(context, look.copy(tiles = it)) }) },
                colors = transparentItem(),
            ) { Text(stringResource(R.string.popup_tiles)) }
            Box(Modifier.padding(16.dp)) {
                val modes = listOf(null, false, true)
                ConnectedChoice(listOf(R.string.popup_like_app, R.string.mode_light, R.string.mode_dark).map { stringResource(it) },
                    modes.indexOf(look.dark), Modifier.fillMaxWidth()) { BatteryPopups.setLook(context, look.copy(dark = modes[it])) }
            }
        }
        Section(stringResource(R.string.popup_style), animated = true) {
            Box(Modifier.padding(16.dp)) {
                ConnectedChoice(listOf(stringResource(R.string.popup_style_card), stringResource(R.string.popup_style_notification)),
                    if (look.card) 0 else 1, Modifier.fillMaxWidth()) {
                    BatteryPopups.setLook(context, look.copy(card = it == 0))
                    allowed = BatteryPopups.allowed(context)
                }
            }
            if (look.card && !overlay) ListItem(
                leadingContent = { Icon(Icons.Rounded.Layers, null) },
                supportingContent = { Text(stringResource(R.string.popup_overlay_detail)) },
                trailingContent = {
                    FilledTonalButton(onClick = {
                        context.startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.fromParts("package", context.packageName, null)))
                    }) { ButtonLabel(stringResource(R.string.allow)) }
                },
                colors = transparentItem(),
            ) { Text(stringResource(R.string.popup_overlay)) }
        }
        val profile = current
        if (on && allowed && profile != null) {
            var checks by rememberSaveable { mutableStateOf(false) }
            var result by remember(profile) { mutableStateOf(BatteryPopups.checked(context, profile)) }
            Section(null) {
                ListItem(
                    onClick = { checks = true },
                    leadingContent = { Icon(Icons.Rounded.Sensors, null) },
                    supportingContent = {
                        SwapText(stringResource(when (result) {
                            SignalCheck.Result.OPENS -> R.string.pc_opens
                            SignalCheck.Result.CONNECTS -> R.string.pc_connects
                            SignalCheck.Result.NOTHING -> R.string.pc_nothing
                            null -> R.string.pc_row_detail
                        }), result, style = MaterialTheme.typography.bodyMedium)
                    },
                    trailingContent = { Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null) },
                    colors = transparentItem(),
                ) { Text(stringResource(R.string.pc_row)) }
            }
            if (checks) TaskSheet({ checks = false; result = BatteryPopups.checked(context, profile) }) { _, close -> PopupCheck(model, close) }
        }
        Section(stringResource(R.string.popup_seconds)) {
            var own by rememberSaveable { mutableStateOf(look.seconds !in BatteryPopups.SECONDS) }
            Column(Modifier.padding(16.dp)) {
                val given = BatteryPopups.SECONDS
                ConnectedChoice(given.map { stringResource(R.string.popup_seconds_value, it) } + stringResource(R.string.popup_seconds_own),
                    if (own) given.size else given.indexOf(look.seconds), Modifier.fillMaxWidth()) {
                    own = it == given.size
                    if (!own) BatteryPopups.setLook(context, look.copy(seconds = given[it]))
                }
                val motion = MaterialTheme.motionScheme
                AnimatedVisibility(own, enter = expandVertically(motion.defaultSpatialSpec()) + fadeIn(motion.defaultEffectsSpec()),
                    exit = shrinkVertically(motion.defaultSpatialSpec()) + fadeOut(motion.fastEffectsSpec())) {
                    val haptics = LocalHapticFeedback.current
                    val name = stringResource(R.string.popup_seconds)
                    val range = BatteryPopups.OWN_SECONDS
                    Row(Modifier.padding(top = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                        ValueSlider(look.seconds.toFloat(), {
                            val s = it.roundToInt()
                            if (s != look.seconds) {
                                haptics.performHapticFeedback(HapticFeedbackType.SegmentFrequentTick)
                                BatteryPopups.setLook(context, look.copy(seconds = s))
                            }
                        }, Modifier.weight(1f).semantics { contentDescription = name }, valueRange = range.first.toFloat()..range.last.toFloat(), track = 40.dp)
                        Text(stringResource(R.string.popup_seconds_value, look.seconds), Modifier.widthIn(min = 40.dp), textAlign = TextAlign.End,
                            style = MaterialTheme.typography.titleMedium)
                    }
                }
            }
        }
        Section(null) {
            ListItem(
                leadingContent = { Icon(Icons.AutoMirrored.Rounded.BluetoothSearching, null) },
                supportingContent = { Text(stringResource(R.string.ne_switch_detail)) },
                trailingContent = {
                    Switch(nearby && allowed, { wanted ->
                        if (!wanted || allowed) NearbyEarbuds.setEnabled(context, wanted)
                        else { asksNearby = true; ask.launch(BatteryPopups.permissions) }
                    })
                },
                colors = transparentItem(),
            ) { Text(stringResource(R.string.ne_switch)) }
        }
    }
}

/** The profile's own name, kind, colour, noise mode and EQ with made-up battery levels. */
@Composable
internal fun sampleContent(model: AppModel): PopupContent {
    val context = LocalContext.current
    val profiles by model.profiles.collectAsStateWithLifecycle()
    val current by model.currentProfileID.collectAsStateWithLifecycle()
    val buds by model.buds.collectAsStateWithLifecycle()
    val color = rememberBudsColor(model)
    val name = profiles.firstOrNull { it.id == current }?.name ?: stringResource(R.string.popup_sample_name)
    val status = remember(current, buds) { if (buds.isReady) model.popupStatus(buds) else current?.let { BatteryPopups.status(context, it) } }
    // Something to look at while nothing is known yet.
    val eq = PopupEQ(stringResource(R.string.popup_sample_eq), remember { List(48) { 6 * exp(-it / 9.0) - 1.5 * exp(-(it - 22) * (it - 22) / 40.0) + 3 * exp(-(it - 40) * (it - 40) / 50.0) } }, false)
    return PopupContent(name, if (model.isHeadphones()) ProximitySignal.Batteries(headphones = Level(78, false))
        else ProximitySignal.Batteries(left = Level(82, false), right = Level(78, false), case = Level(62, false)), color,
        status?.noise ?: NoiseControl.ANC, status?.eq ?: eq, 4.25 * 3600, level = status?.level,
        shape = EarbudShape.of(CloneModels.model(model.myModel())))
}

private const val SCALE = 0.8f

/** The card as it will come up, on the lower part of a screen, and after "Edit" its editor. Every change is saved at once. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun CardEditor(content: PopupContent, profile: String?, look: BatteryPopups.Look, hasLevel: Boolean, onText: (() -> Unit)?, onTry: ((PopupLayout) -> Unit)?) {
    val context = LocalContext.current
    val haptics = LocalHapticFeedback.current
    var layout by remember { mutableStateOf(BatteryPopups.layout(context, profile).let { if (hasLevel) it else it.without(Widget.LEVEL) }) }
    val steps = remember { mutableStateListOf<PopupLayout>() }
    var before by remember { mutableStateOf<PopupLayout?>(null) }
    fun begin() { before = layout }
    // First the finished card; "Edit" turns it into the editor where it is.
    var edit by rememberSaveable { mutableStateOf(BatteryPopups.editFirst.also { BatteryPopups.editFirst = false }) }
    // Comes up like the real one, once the page itself has arrived.
    var shown by remember { mutableStateOf(false) }
    // Comes up again with the new way in once that was changed.
    var arrives by remember { mutableIntStateOf(0) }
    LaunchedEffect(arrives) { shown = false; delay(350); shown = true }
    var entrance by rememberSaveable { mutableStateOf(false) }
    val motion = MaterialTheme.motionScheme
    BackHandler(edit) { edit = false }
    fun end() {
        before?.takeIf { it != layout }?.let { steps += it; BatteryPopups.setLayout(context, profile, layout) }
        before = null
    }
    /** One change by a button. Null: there is no room for it. */
    fun change(next: PopupLayout?) {
        if (next == null) return haptics.performHapticFeedback(HapticFeedbackType.Reject)
        begin(); layout = next; end()
        haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
    }
    if (entrance) EntranceSheet(layout.entrance, content, look) { new ->
        entrance = false
        if (new != layout.entrance) { change(layout.copy(entrance = new)); arrives++ }
    }
    // A tile on its way to the card: where the finger is, in this page and, once over it, on the card's grid.
    var page by remember { mutableStateOf<LayoutCoordinates?>(null) }
    var grid by remember { mutableStateOf<LayoutCoordinates?>(null) }
    var pulled by remember { mutableStateOf<Pulled?>(null) }
    val density = LocalDensity.current
    var scale by remember { mutableFloatStateOf(SCALE) }
    fun pull(widget: Widget, at: Offset, tile: LayoutCoordinates) {
        val g = grid?.takeIf { it.isAttached } ?: return
        val base = before ?: return
        val cell = g.size.width / base.columns.toFloat()
        val row = with(density) { POPUP_ROW.toPx() } * scale
        // Measured from the card's lower edge, which stays when the card grows to make room.
        val inGrid = g.localPositionOf(tile, at).let { Offset(it.x, it.y - g.size.height) }
        val x = inGrid.x / cell
        val y = inGrid.y / row + base.rows
        val next = if (x in -0.3f..base.columns + 0.3f && y in -0.5f..base.rows + 1f) base.insert(widget, x, y) else null
        val size = next?.item(widget)?.size
        pulled = Pulled(widget, page?.localPositionOf(tile, at) ?: at, size?.let { inGrid - Offset(it.w * cell / 2, it.h * row / 2) })
        if ((next ?: base) != layout) {
            haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
            layout = next ?: base
        }
    }

    Box(Modifier.onGloballyPositioned { page = it }) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(R.string.popup_card), style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.primary,
                modifier = Modifier.padding(start = 4.dp).weight(1f))
            if (edit) IconButton(onClick = {
                steps.removeLastOrNull()?.let { layout = it; BatteryPopups.setLayout(context, profile, it) }
                haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
            }, enabled = steps.isNotEmpty()) { Icon(Icons.AutoMirrored.Rounded.Undo, stringResource(R.string.undo)) }
            FilledTonalButton(onClick = { edit = !edit }) {
                AnimatedContent(edit, label = "edit") { on ->
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(if (on) Icons.Rounded.Check else Icons.Rounded.Edit, null, Modifier.size(18.dp))
                        ButtonLabel(stringResource(if (on) R.string.done else R.string.edit))
                    }
                }
            }
        }
        // While editing as tall as the tallest card, so the bar stays under the finger while the card grows; else as tall as this one.
        val full = (POPUP_FRAME + POPUP_ROW * PopupLayout.MAX_ROWS) * SCALE + 20.dp
        val stage by animateDpAsState(if (edit) full else (POPUP_FRAME + POPUP_ROW * layout.rows) * scale + 56.dp, motion.defaultSpatialSpec(), label = "stage")
        Column {
        BoxWithConstraints(Modifier.fillMaxWidth().height(stage).clip(RoundedCornerShape(36.dp)).background(MaterialTheme.colorScheme.primaryContainer)
            .padding(vertical = 10.dp), contentAlignment = Alignment.BottomCenter) {
            // Everything a little smaller, like a phone seen from further away; room for the handle on the side.
            val room = maxWidth - 32.dp
            val fits by animateFloatAsState(minOf(SCALE, popupScale(layout, room, full)), MaterialTheme.motionScheme.fastSpatialSpec(), label = "scale")
            SideEffect { scale = fits }
            val editing = PopupEditing(::begin, { layout = it }, ::end, onText, { entrance = true }, pulled?.let { p -> p.onGrid?.let { p.widget to it } }, { grid = it }, edit)
            PopupTheme(look) {
                Box(Modifier.width(room), contentAlignment = Alignment.BottomCenter) {
                    CompositionLocalProvider(LocalDensity provides Density(density.density * fits, density.fontScale)) {
                        PopupCard(content, layout, shown, onClose = {}, pulls = false, editing = editing)
                    }
                }
                val width = minOf(room, popupWidth(layout) * fits)
                val side = Modifier.offset(x = width / 2 + 2.dp)
                    .padding(bottom = ((POPUP_FRAME + POPUP_ROW * layout.rows) * fits - 120.dp).coerceAtLeast(0.dp) / 2)
                androidx.compose.animation.AnimatedVisibility(edit, side, enter = fadeIn(motion.defaultEffectsSpec()) + scaleIn(motion.defaultSpatialSpec()),
                    exit = fadeOut(motion.fastEffectsSpec()) + scaleOut(motion.fastSpatialSpec())) {
                    WidthBar(layout, editing, width / layout.columns, Modifier.size(28.dp, 120.dp))
                }
            }
        }
        AnimatedVisibility(edit, enter = expandVertically(motion.defaultSpatialSpec()) + fadeIn(motion.defaultEffectsSpec()),
            exit = shrinkVertically(motion.defaultSpatialSpec()) + fadeOut(motion.fastEffectsSpec())) {
            Column(Modifier.padding(top = 8.dp), Arrangement.spacedBy(8.dp)) {
                Text(stringResource(R.string.popup_hint), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 4.dp))
                for (three in Widget.entries.filter { it != Widget.LEVEL || hasLevel }.chunked(3)) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    for (w in three) {
                        val used = layout.item(w) != null && pulled?.widget != w
                        WidgetTile(w, used, Modifier.weight(1f).alpha(if (pulled?.widget == w) 0.4f else 1f), onAdd = { change(layout.add(w)) },
                            onGrab = { at, tile ->
                                begin()
                                haptics.performHapticFeedback(HapticFeedbackType.GestureThresholdActivate)
                                pull(w, at, tile)
                            }, onPull = { at, tile -> pull(w, at, tile) },
                            onDrop = {
                                if (pulled?.onGrid == null) haptics.performHapticFeedback(HapticFeedbackType.Reject) else haptics.performHapticFeedback(HapticFeedbackType.GestureEnd)
                                pulled = null
                                end()
                            })
                    }
                }
                ConnectedChoice(listOf(R.string.popup_template_standard, R.string.popup_template_compact, R.string.popup_template_everything).map { stringResource(it) },
                    PopupLayout.TEMPLATES.indexOf(layout.copy(entrance = PopupEntrance.STANDARD)), Modifier.fillMaxWidth()) { change(PopupLayout.TEMPLATES[it].copy(entrance = layout.entrance)) }
            }
        }
        }
        if (onTry != null) ActionGroup({ m -> Button(onClick = { onTry(layout) }, modifier = m) { ButtonLabel(stringResource(R.string.popup_try)) } })
    }
    // Under the finger until it is over the card; from there the widget itself is.
    pulled?.takeIf { it.onGrid == null }?.let { p ->
        TileFace(p.widget, used = false, Modifier.offset { IntOffset(p.onPage.x.roundToInt(), p.onPage.y.roundToInt()) }
            .graphicsLayer { translationX = -size.width / 2; translationY = -size.height / 2; scaleX = 1.05f; scaleY = 1.05f }.width(120.dp), lifted = true)
    }
    }
}

private data class Pulled(val widget: Widget, val onPage: Offset, val onGrid: Offset?)

/** A widget to pull onto the card, or to tap for the first free place. Those on the card already are greyed out. */
@Composable
private fun WidgetTile(
    widget: Widget, used: Boolean, modifier: Modifier, onAdd: () -> Unit,
    onGrab: (Offset, LayoutCoordinates) -> Unit, onPull: (Offset, LayoutCoordinates) -> Unit, onDrop: () -> Unit,
) {
    var place by remember { mutableStateOf<LayoutCoordinates?>(null) }
    val grab by rememberUpdatedState(onGrab)
    val pull by rememberUpdatedState(onPull)
    val drop by rememberUpdatedState(onDrop)
    val adds = stringResource(R.string.popup_add)
    TileFace(widget, used, modifier.onGloballyPositioned { place = it }
        .clip(RoundedCornerShape(16.dp))
        .clickable(enabled = !used, onClickLabel = adds, role = Role.Button, onClick = onAdd)
        // Not on a greyed out one: there a swipe scrolls the page.
        .then(if (used) Modifier else Modifier.pointerInput(widget) {
            var pulling = false
            fun done() { if (pulling) { pulling = false; drop() } }
            detectDragGestures(
                onDragStart = { at -> place?.let { pulling = true; grab(at, it) } },
                onDragEnd = ::done, onDragCancel = ::done,
            ) { change, _ -> if (pulling) { change.consume(); place?.let { pull(change.position, it) } } }
        }))
}

@Composable
private fun TileFace(widget: Widget, used: Boolean, modifier: Modifier, lifted: Boolean = false) {
    val scheme = MaterialTheme.colorScheme
    Surface(modifier, RoundedCornerShape(16.dp), color = if (used) scheme.surfaceContainerLow else scheme.secondaryContainer,
        contentColor = if (used) scheme.onSurface.copy(alpha = 0.38f) else scheme.onSecondaryContainer, shadowElevation = if (lifted) 6.dp else 0.dp) {
        Row(Modifier.height(48.dp).padding(horizontal = 10.dp), Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
            Icon(if (used) Icons.Rounded.Check else widget.icon(), null, Modifier.size(18.dp))
            ButtonLabel(stringResource(widget.title()), Modifier.weight(1f, fill = false))
        }
    }
}
