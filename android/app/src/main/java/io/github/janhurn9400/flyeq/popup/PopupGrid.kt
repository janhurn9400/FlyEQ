package io.github.janhurn9400.flyeq.popup

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.VectorConverter
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import kotlinx.coroutines.delay
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.BatteryFull
import androidx.compose.material.icons.rounded.Earbuds
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.NoiseAware
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material.icons.rounded.Schedule
import androidx.compose.material.icons.rounded.TextFields
import androidx.compose.material3.CircularWavyProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.WavyProgressIndicatorDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.HeadsetColor
import io.github.janhurn9400.flyeq.race.Level
import io.github.janhurn9400.flyeq.race.NoiseControl
import io.github.janhurn9400.flyeq.race.PopupLayout
import io.github.janhurn9400.flyeq.race.PopupLayout.Widget
import io.github.janhurn9400.flyeq.race.ProximitySignal
import io.github.janhurn9400.flyeq.ui.AppColor
import io.github.janhurn9400.flyeq.ui.BatteryGauge
import io.github.janhurn9400.flyeq.ui.HeadphonesPicture
import io.github.janhurn9400.flyeq.ui.MiniCurve
import io.github.janhurn9400.flyeq.ui.animationsOff
import io.github.janhurn9400.flyeq.ui.model.BudsModel
import io.github.janhurn9400.flyeq.ui.model.ModelPicture
import io.github.janhurn9400.flyeq.ui.model.ModelPose
import io.github.janhurn9400.flyeq.ui.batteryDuration
import io.github.janhurn9400.flyeq.ui.icon
import io.github.janhurn9400.flyeq.ui.title
import kotlin.math.roundToInt
import kotlinx.coroutines.launch

/** One row of the card's grid. */
val POPUP_ROW = 64.dp

/**
 * What the editor hears from the grid. [onBegin] and [onEnd] frame one drag, which is one step to undo. [carried]: a new
 * widget on its way in, held at this place of its upper left corner. Places under a finger are measured on the card as
 * it was when the drag began: the card's lower edge stays where it is when it grows. [onText]: the name was tapped.
 * Without [on] it is only a preview: the same card with nothing to hold on to, which turns into the editor in place.
 */
class PopupEditing(
    val onBegin: () -> Unit, val onChange: (PopupLayout) -> Unit, val onEnd: () -> Unit,
    val onText: (() -> Unit)? = null, val carried: Pair<Widget, Offset>? = null, val onPlaced: (LayoutCoordinates) -> Unit = {},
    val on: Boolean = true,
)

fun Widget.title(): Int = when (this) {
    Widget.NAME -> R.string.popup_widget_name
    Widget.PICTURE -> R.string.popup_widget_picture
    Widget.BATTERY -> R.string.popup_widget_battery
    Widget.NOISE -> R.string.popup_widget_noise
    Widget.EQ -> R.string.popup_widget_eq
    Widget.TIME -> R.string.popup_widget_time
    Widget.LEVEL -> R.string.transparency_level
}

fun Widget.icon(): ImageVector = when (this) {
    Widget.NAME -> Icons.Rounded.TextFields
    Widget.PICTURE -> Icons.Rounded.Earbuds
    Widget.BATTERY -> Icons.Rounded.BatteryFull
    Widget.NOISE -> Icons.Rounded.NoiseAware
    Widget.EQ -> Icons.Rounded.GraphicEq
    Widget.TIME -> Icons.Rounded.Schedule
    Widget.LEVEL -> NoiseControl.TRANSPARENCY.icon()
}

/**
 * The widgets of the card on their grid. With [editing] the cells show and every widget has a minus to take it away and
 * a handle to pull it to another size; holding one picks it up. The others make room while something moves.
 */
@Composable
fun PopupGrid(layout: PopupLayout, content: PopupContent, shown: Boolean, editing: PopupEditing? = null, controls: PopupControls? = null) =
    CompositionLocalProvider(LocalFilled provides shown) {
        if (editing != null) EditGrid(layout, content, shown, editing) else Grid(layout, content, shown, controls)
    }

@Composable
private fun Grid(layout: PopupLayout, content: PopupContent, shown: Boolean, controls: PopupControls?) {
    BoxWithConstraints(Modifier.fillMaxWidth().height(POPUP_ROW * layout.rows)) {
        val cell = maxWidth / layout.columns
        for (item in layout.items) key(item.widget) {
            val pop = rememberPop(shown, item.x + item.y)
            Box(Modifier.offset(cell * item.x, POPUP_ROW * item.y).size(cell * item.size.w, POPUP_ROW * item.size.h).padding(3.dp)
                .graphicsLayer { scaleX = pop(); scaleY = pop() }) { WidgetView(item, content, shown, controls) }
        }
    }
}

@Composable
private fun EditGrid(layout: PopupLayout, content: PopupContent, shown: Boolean, editing: PopupEditing) {
    val motion = MaterialTheme.motionScheme
    val still = animationsOff()
    val height by animateDpAsState(POPUP_ROW * layout.rows, if (still) snap() else motion.fastSpatialSpec(), label = "rows")
    BoxWithConstraints(Modifier.fillMaxWidth().height(height).onGloballyPositioned(editing.onPlaced)) {
        val cell = maxWidth / layout.columns
        val line = MaterialTheme.colorScheme.outlineVariant
        // The handles and empty cells, coming and going.
        val tools by animateFloatAsState(if (editing.on) 1f else 0f, if (still) snap() else motion.defaultSpatialSpec(), label = "tools")
        Canvas(Modifier.fillMaxSize()) {
            val w = cell.toPx(); val h = POPUP_ROW.toPx(); val gap = 3.dp.toPx()
            for (y in 0 until layout.rows) for (x in 0 until layout.columns)
                if (layout.items.none { x in it.x until it.right && y in it.y until it.bottom })
                    drawRoundRect(line.copy(alpha = line.alpha * tools.coerceIn(0f, 1f)), Offset(x * w + gap, y * h + gap), Size(w - 2 * gap, h - 2 * gap), CornerRadius(14.dp.toPx()), Stroke(1.dp.toPx()))
        }
        val step = with(LocalDensity.current) { Offset(cell.toPx(), POPUP_ROW.toPx()) }
        for (item in layout.items) key(item.widget) { EditItem(layout, item, content, shown, editing, { tools }, step, height, still) }
    }
}

private enum class Hold { WIDGET, RIGHT, LEFT }

/** A drag of a widget by itself or by one of its handles: the card when it began, and how far the finger is. */
private data class Grab(val base: PopupLayout, val by: Offset, val hold: Hold) {
    val resizing get() = hold != Hold.WIDGET
}

@Composable
private fun EditItem(
    layout: PopupLayout, item: PopupLayout.Item, content: PopupContent, shown: Boolean, editing: PopupEditing, tools: () -> Float, step: Offset, height: Dp, still: Boolean,
) {
    val motion = MaterialTheme.motionScheme
    val density = LocalDensity.current
    val haptics = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val scheme = MaterialTheme.colorScheme
    val widget = item.widget
    val now by rememberUpdatedState(layout)
    val calls by rememberUpdatedState(editing)
    val cell by rememberUpdatedState(step)
    var grab by remember { mutableStateOf<Grab?>(null) }

    // Under the finger. The card's lower edge stays, so a card that has grown since moves everything down in it.
    val moving = grab?.takeIf { !it.resizing }
    val from = moving?.base?.item(widget)
    val carried = editing.carried?.takeIf { it.first == widget }?.second
    val held = when {
        moving != null && from != null -> Offset(from.x * step.x, from.y * step.y) + moving.by +
            Offset(0f, with(density) { height.toPx() } - moving.base.rows * step.y)
        carried != null -> carried + Offset(0f, with(density) { height.toPx() })
        else -> null
    }
    val target = Offset(item.x * step.x, item.y * step.y)
    val place = remember { Animatable(held ?: target, Offset.VectorConverter) }
    // Where the finger let go, until the spring has taken over from there.
    var last by remember { mutableStateOf<Offset?>(null) }

    // The size follows the finger on the handle, the layout jumps to the closest one allowed.
    val sizing = grab?.takeIf { it.resizing }
    val sizedFrom = sizing?.base?.item(widget)
    val spec = if (still || sizing != null) snap<Dp>() else motion.fastSpatialSpec()
    val full = with(density) { DpSize((step.x * item.size.w).toDp(), (step.y * item.size.h).toDp()) }
    val free = if (sizing == null || sizedFrom == null) full else with(density) {
        val room = if (sizing.hold == Hold.LEFT) sizedFrom.right else layout.columns - sizedFrom.x
        val wide = sizedFrom.size.w * step.x + if (sizing.hold == Hold.LEFT) -sizing.by.x else sizing.by.x
        DpSize(wide.coerceIn(step.x * widget.narrowest, room * step.x).toDp(),
            (sizedFrom.size.h * step.y + sizing.by.y).coerceIn(step.y, widget.tallest * step.y).toDp())
    }
    // Pulled by its left handle the right edge stays.
    val leftwards = if (sizing?.hold == Hold.LEFT && sizedFrom != null) Offset(sizedFrom.right * step.x - with(density) { free.width.toPx() }, target.y) else null
    val finger = held ?: leftwards
    SideEffect { if (finger != null) last = finger }
    LaunchedEffect(target, finger == null) {
        if (finger != null) return@LaunchedEffect
        last?.let { place.snapTo(it); last = null }
        place.animateTo(target, if (still) snap() else motion.fastSpatialSpec())
    }
    val width by animateDpAsState(free.width, spec, label = "width")
    val tall by animateDpAsState(free.height, spec, label = "height")
    val lift by animateFloatAsState(if (held != null) 1f else 0f, motion.fastSpatialSpec(), label = "lift")
    // One that was on the card from the start arrives with it, a new one by itself.
    val first = remember { !shown }
    val pop = rememberPop(shown || !first, item.x + item.y)
    val there = remember { Animatable(if (still || first || held != null) 1f else 0f) }
    LaunchedEffect(Unit) { there.animateTo(1f, motion.fastSpatialSpec()) }

    fun begin(hold: Hold) {
        grab = Grab(now, Offset.Zero, hold)
        calls.onBegin()
        haptics.performHapticFeedback(if (hold != Hold.WIDGET) HapticFeedbackType.GestureThresholdActivate else HapticFeedbackType.LongPress)
    }
    fun drag(by: Offset) {
        val g = grab?.let { it.copy(by = it.by + by) } ?: return
        grab = g
        val start = g.base.item(widget) ?: return
        // Always from the layout at the start: what made room goes back once the widget has passed.
        val next = if (g.resizing) g.base.resizeTo(widget, start.size.w + (if (g.hold == Hold.LEFT) -g.by.x else g.by.x) / cell.x, start.size.h + g.by.y / cell.y, g.hold == Hold.LEFT)
            else g.base.move(widget, (start.x + g.by.x / cell.x).roundToInt(), (start.y + g.by.y / cell.y).roundToInt())
        if (next != null && next != now) {
            haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
            calls.onChange(next)
        }
    }
    fun drop() {
        if (grab == null) return
        grab = null
        calls.onEnd()
        haptics.performHapticFeedback(HapticFeedbackType.GestureEnd)
    }
    fun edit(next: PopupLayout?): Boolean {
        if (next == null || next == now) return false
        calls.onBegin(); calls.onChange(next); calls.onEnd()
        return true
    }
    fun remove() {
        haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
        scope.launch {
            if (!still) there.animateTo(0f, motion.fastEffectsSpec())
            edit(now.remove(widget))
        }
    }

    val name = stringResource(widget.title())
    val removes = stringResource(R.string.popup_remove, name)
    // Everything a finger can do here, for TalkBack and switches.
    val ways = listOf(Triple(R.string.popup_move_left, -1, 0), Triple(R.string.popup_move_right, 1, 0),
        Triple(R.string.popup_move_up, 0, -1), Triple(R.string.popup_move_down, 0, 1)).map { (text, dx, dy) ->
        CustomAccessibilityAction(stringResource(text)) { now.item(widget)?.let { edit(now.move(widget, it.x + dx, it.y + dy)) } ?: false }
    } + widget.sizes.filter { it != item.size }.map { size ->
        CustomAccessibilityAction(stringResource(R.string.popup_size, size.w, size.h)) { edit(now.resize(widget, size)) }
    }
    val active = held != null || sizing != null
    val shape = RoundedCornerShape(16.dp)
    // Without tiles a thin line shows how far a widget reaches, only here in the editor.
    val edge = fading(scheme.outlineVariant.let { if (LocalTiles.current || !editing.on) it.copy(alpha = 0f) else it })
    Box(
        Modifier.zIndex(if (active) 1f else 0f)
            .offset { (finger ?: last ?: place.value).let { IntOffset(it.x.roundToInt(), it.y.roundToInt()) } }
            .size(width, tall)
            .graphicsLayer {
                val s = (1 + 0.05f * lift) * there.value * (if (first) pop() else 1f)
                scaleX = s; scaleY = s; alpha = there.value.coerceIn(0f, 1f)
            },
    ) {
        Box(Modifier.fillMaxSize().padding(3.dp).clip(shape)
            .border(if (active) 2.dp else 1.dp, if (active) scheme.primary else edge, shape)
            .then(if (!editing.on) Modifier else Modifier.semantics(mergeDescendants = true) { contentDescription = name; customActions = ways }
                .pointerInput(widget) {
                    detectDragGesturesAfterLongPress({ begin(Hold.WIDGET) }, ::drop, ::drop) { change, by -> change.consume(); drag(by) }
                })
                // The whole name, not only its small pencil.
                .then(if (widget != Widget.NAME || editing.onText == null) Modifier else Modifier.clickable(
                    onClickLabel = stringResource(R.string.popup_text_title), role = Role.Button, onClick = editing.onText))) { WidgetView(item, content, shown) }
        val there by remember { derivedStateOf { tools() > 0f } }
        if (!there && !editing.on) return@Box
        val growing = Modifier.graphicsLayer { val t = tools(); scaleX = t; scaleY = t; alpha = t.coerceIn(0f, 1f) }
        // The touch areas are bigger than what is drawn.
        Box(Modifier.align(Alignment.TopStart).size(36.dp).offset((-3).dp, (-3).dp).then(growing)
            .clickable(remember { MutableInteractionSource() }, indication = null, enabled = editing.on, onClickLabel = removes, role = Role.Button, onClick = ::remove)
            .semantics { contentDescription = removes }) {
            Icon(Icons.Rounded.Remove, null, Modifier.size(22.dp).background(scheme.surface, CircleShape).padding(2.dp)
                .background(scheme.onSurfaceVariant, CircleShape).padding(1.dp), tint = scheme.surface)
        }
        val write = editing.onText
        if (widget == Widget.NAME && write != null) {
            val edits = stringResource(R.string.popup_text_title)
            Box(Modifier.align(Alignment.TopEnd).size(36.dp).offset(3.dp, (-3).dp).then(growing)
                .clickable(remember { MutableInteractionSource() }, indication = null, enabled = editing.on, onClickLabel = edits, role = Role.Button, onClick = write)
                .semantics { contentDescription = edits }, contentAlignment = Alignment.TopEnd) {
                Icon(Icons.Rounded.Edit, null, Modifier.size(22.dp).background(scheme.surface, CircleShape).padding(2.dp)
                    .background(scheme.primary, CircleShape).padding(3.dp), tint = scheme.onPrimary)
            }
        }
        // On the left only with room there: a widget at the right edge could not get wider otherwise.
        if (item.x > 0 || sizing?.hold == Hold.LEFT) Handle(Hold.LEFT, sizing?.hold == Hold.LEFT, growing, editing.on, ::begin, ::drag, ::drop)
        Handle(Hold.RIGHT, sizing?.hold == Hold.RIGHT, growing, editing.on, ::begin, ::drag, ::drop)
    }
}

@Composable
private fun BoxScope.Handle(side: Hold, held: Boolean, modifier: Modifier, on: Boolean, onBegin: (Hold) -> Unit, onDrag: (Offset) -> Unit, onDrop: () -> Unit) {
    val color = if (held) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant
    val begin by rememberUpdatedState(onBegin)
    val pull by rememberUpdatedState(onDrag)
    val drop by rememberUpdatedState(onDrop)
    val left = side == Hold.LEFT
    Canvas(Modifier.align(if (left) Alignment.BottomStart else Alignment.BottomEnd).size(40.dp).then(modifier).pointerInput(side, on) {
        if (!on) return@pointerInput
        // At once, not after a long press: the handle is there for nothing else.
        awaitEachGesture {
            val down = awaitFirstDown()
            down.consume()
            begin(side)
            drag(down.id) { pull(it.positionChange()); it.consume() }
            drop()
        }
    }) {
        // Along the widget's rounded corner.
        val r = 16.dp.toPx(); val edge = 3.dp.toPx()
        drawArc(color, if (left) 98f else 8f, 74f, false, Offset(if (left) edge else size.width - edge - 2 * r, size.height - edge - 2 * r),
            Size(2 * r, 2 * r), style = Stroke(4.dp.toPx(), cap = StrokeCap.Round))
    }
}

/** From this many columns on there is room for a line of pictures or rings with their names. */
private const val WIDE = 4

@Composable
private fun WidgetView(item: PopupLayout.Item, content: PopupContent, shown: Boolean, controls: PopupControls? = null) {
    val scheme = MaterialTheme.colorScheme
    val (w, h) = item.size
    val tile = fading(scheme.surfaceContainerHigh.let { if (LocalTiles.current) it else it.copy(alpha = 0f) })
    Box(Modifier.fillMaxSize().clip(RoundedCornerShape(16.dp)).background(tile),
        contentAlignment = Alignment.Center) {
        when (item.widget) {
            Widget.NAME -> Text(content.name, Modifier.padding(horizontal = 8.dp, vertical = 4.dp), textAlign = TextAlign.Center, overflow = TextOverflow.Ellipsis,
                maxLines = if (h > 1) 3 else if (w >= WIDE) 1 else 2, style = MaterialTheme.typography.titleLarge.copy(lineHeight = TextUnit.Unspecified),
                autoSize = TextAutoSize.StepBased(10.sp, if (w == 1) 16.sp else if (h > 1) 36.sp else if (w >= WIDE) 22.sp else 18.sp, 1.sp))
            Widget.PICTURE -> Pictures(content, item.size)
            Widget.BATTERY -> Batteries(content, item.size)
            Widget.NOISE -> (controls?.noise ?: content.noise).let { noise ->
                Fact(item.size, noise?.icon() ?: Icons.Rounded.NoiseAware, stringResource(if (controls?.live == true) R.string.popup_widget_noise else R.string.popup_last_mode),
                    noise?.let { stringResource(it.title()) })
            }
            Widget.LEVEL -> LevelWidget(content, controls, item.size)
            Widget.TIME -> Fact(item.size, Icons.Rounded.Schedule,
                stringResource(if (content.remaining != null && !content.modeSpecific) R.string.popup_time_all else R.string.popup_time),
                content.remaining?.let { batteryDuration(it) })
            Widget.EQ -> {
                val eq = controls?.eq ?: content.eq
                val curve = eq?.curve
                val name = stringResource(if (controls?.eqLive == true) R.string.popup_current_eq else R.string.popup_last_eq)
                if (h == 1 && w > 1) Fact(item.size, Icons.Rounded.GraphicEq, name, eq?.name) {
                    if (w > 2 && curve != null) MiniCurve(curve, scheme.primary, eq.centered, width = if (w > 4) 160.dp else if (w > 3) 96.dp else 64.dp, height = 32.dp)
                } else if (h == 1 && curve == null) Fact(item.size, Icons.Rounded.GraphicEq, name, eq?.name)
                else Column(Modifier.fillMaxSize().padding(if (w == 1) 8.dp else 12.dp, if (h == 1) 6.dp else 10.dp), Arrangement.spacedBy(4.dp)) {
                    // The smallest one has no room for "Last EQ" above the name.
                    if (h == 1) Value(eq?.name, MaterialTheme.typography.labelSmall) else Caption(name, eq?.name)
                    if (curve != null) BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
                        MiniCurve(curve, scheme.primary, eq.centered, height = maxHeight, modifier = Modifier.fillMaxWidth())
                    }
                }
            }
        }
    }
}

/** An icon with one value: side by side on one row, else stacked. In a single cell without its caption. */
@Composable
private fun Fact(size: PopupLayout.Size, icon: ImageVector, caption: String, value: String?, end: @Composable RowScope.() -> Unit = {}) {
    val tint = MaterialTheme.colorScheme.primary
    when {
        size.h > 1 -> Column(Modifier.fillMaxSize().padding(if (size.w == 1) 8.dp else 14.dp, 12.dp), Arrangement.SpaceBetween) {
            Icon(icon, null, Modifier.size(if (size.w == 1) 26.dp else 36.dp), tint = tint)
            Caption(caption, value, big = size.w > 1)
        }
        size.w == 1 -> Column(Modifier.fillMaxSize().padding(6.dp).semantics(mergeDescendants = true) { contentDescription = caption },
            Arrangement.spacedBy(4.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
            Icon(icon, null, Modifier.size(22.dp), tint = tint)
            Value(value, MaterialTheme.typography.labelSmall)
        }
        else -> Row(Modifier.fillMaxSize().padding(horizontal = 12.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Icon(icon, null, Modifier.size(22.dp), tint = tint)
            Box(Modifier.weight(1f)) { Caption(caption, value) }
            end()
        }
    }
}

@Composable
private fun Caption(caption: String, value: String?, big: Boolean = false) = Column {
    // "Last EQ" turns into "Current EQ" once the earbuds have answered.
    AnimatedContent(caption, label = "caption") { Text(it, style = if (big) MaterialTheme.typography.labelMedium else MaterialTheme.typography.labelSmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis) }
    Value(value, if (big) MaterialTheme.typography.titleLarge else MaterialTheme.typography.titleSmall)
}

/** One line that gets a little smaller before it is cut off. */
@Composable
private fun Value(value: String?, style: TextStyle) = AnimatedContent(value ?: stringResource(R.string.popup_unknown), label = "value") {
    Text(it, style = style, maxLines = 1, overflow = TextOverflow.Ellipsis, autoSize = TextAutoSize.StepBased(9.sp, style.fontSize, 0.5.sp))
}

/** The parts with a reading; a part without one is left out. */
private fun PopupContent.parts(): List<Triple<Int, ProximitySignal.Level, Boolean>> =
    if (headphones) listOf(Triple(R.string.battery_headphones, battery.headphones!!, false))
    else listOf(R.string.battery_left to battery.left, R.string.battery_right to battery.right, R.string.battery_case to battery.case)
        .mapNotNull { (name, level) -> level?.takeIf { it.percent != null }?.let { Triple(name, it, name == R.string.battery_case) } }

/** As big as the widget allows: in a row, or the earbuds next to each other above their case where that suits the shape better. */
@Composable
private fun Pictures(content: PopupContent, size: PopupLayout.Size) = BoxWithConstraints(Modifier.fillMaxSize().padding(8.dp), contentAlignment = Alignment.Center) {
    if (content.headphones) {
        val scale = minOf(maxWidth / 108.dp, maxHeight / 120.dp)
        val color = content.color ?: HeadsetColor.SILVER
        return@BoxWithConstraints ModelPicture(BudsModel(BudsModel.Shape.HEADPHONES, color = color), Modifier.size(108.dp * scale, 120.dp * scale), rememberTurn(0f)) {
            HeadphonesPicture(color, Modifier.fillMaxSize())
        }
    }
    val (cases, buds) = content.parts().partition { it.third }
    val all = buds.size + cases.size
    if (all == 0) return@BoxWithConstraints
    val gap = 8.dp
    // On the full width each picture stands over its own ring.
    val shared = size.w >= WIDE
    // An earbud is up to 70 x 96, the case 100 x 75.
    val row = minOf(if (shared) maxWidth / all / 116.dp else (maxWidth - gap * (all - 1)) / (70 * buds.size + 100 * cases.size).dp, maxHeight / 96.dp, MOST)
    val group = if (shared || buds.isEmpty() || cases.isEmpty()) 0f
        else minOf((maxWidth - gap * (buds.size - 1)) / maxOf(70 * buds.size, 100).dp, (maxHeight - gap) / 171.dp, MOST)

    @Composable
    fun Picture(name: Int, case: Boolean, scale: Float, modifier: Modifier = Modifier) = Box(modifier, contentAlignment = Alignment.Center) {
        val model = BudsModel(if (case) BudsModel.Shape.CASE else if (name == R.string.battery_right) BudsModel.Shape.RIGHT else BudsModel.Shape.LEFT, content.open)
        ModelPicture(model, if (case) Modifier.requiredSize(100.dp * scale, 75.dp * scale) else Modifier.requiredSize(70.dp * scale, 96.dp * scale), rememberTurn(model.rest)) {
            Image(painterResource(when {
                case -> if (content.open) R.drawable.earbuds_case_open else R.drawable.earbuds_case_tips
                else -> if (content.open) R.drawable.earbud_open else R.drawable.earbud_tips
            }), null, Modifier.fillMaxSize().graphicsLayer { if (name == R.string.battery_right) scaleX = -1f })
        }
    }
    // Together they look better than in a row, so they may be a little smaller for it.
    if (group >= row * 0.8f) Column(verticalArrangement = Arrangement.spacedBy(gap), horizontalAlignment = Alignment.CenterHorizontally) {
        Row(horizontalArrangement = Arrangement.spacedBy(gap)) { for ((name) in buds) Picture(name, false, group) }
        for ((name) in cases) Picture(name, true, group)
    } else Row(Modifier.fillMaxWidth(), if (shared) Arrangement.Start else Arrangement.spacedBy(gap, Alignment.CenterHorizontally), Alignment.CenterVertically) {
        for ((name, _, case) in buds + cases) Picture(name, case, row, if (shared) Modifier.weight(1f) else Modifier)
    }
}

/** One turn to [rest] as the card arrives, null while standing still. */
@Composable
private fun rememberTurn(rest: Float): () -> ModelPose? {
    val arrived = LocalFilled.current
    val still = animationsOff()
    val left = remember { Animatable(if (arrived) 0f else 360f) }
    LaunchedEffect(arrived) {
        if (!arrived) left.snapTo(360f)
        else if (still) left.snapTo(0f)
        else { delay(260); left.animateTo(0f, tween(1900, easing = CubicBezierEasing(0.3f, 0f, 0.1f, 1f))) }
    }
    return { left.value.takeIf { it != 0f && it != 360f }?.let { ModelPose(rest - it) } }
}

/** The pictures' largest scale: on a big widget they keep some air around them. */
private const val MOST = 1.6f

/** Whether the rings are filled: they fill up as the card arrives. */
private val LocalFilled = compositionLocalOf { true }

@Composable
private fun Batteries(content: PopupContent, size: PopupLayout.Size) = BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
    fun level(l: ProximitySignal.Level) = Level(l.percent ?: 0, l.charging)
    val parts = content.parts()
    val (w, h) = size
    // Side by side every part gets the same share, and a ring never more than its share: it would be squeezed to an oval.
    val share = maxWidth / parts.size.coerceAtLeast(1)
    fun ring(most: Dp) = minOf(most, share - 8.dp)
    when {
        h == 2 && (w > 2 || parts.size == 1 && w > 1) -> Row(Modifier.fillMaxWidth()) {
            for ((name, l) in parts) BatteryGauge(stringResource(name), level(l), null, Modifier.weight(1f), ring(68.dp), LocalFilled.current)
        }
        parts.size == 1 && w == 1 -> Stacked(parts[0].first, level(parts[0].second), ring(if (h == 1) 34.dp else 56.dp))
        // Next to its ring the name needs some room.
        w >= WIDE && share >= 100.dp || parts.size == 1 -> Row(Modifier.fillMaxWidth(), Arrangement.SpaceEvenly, Alignment.CenterVertically) {
            for ((name, l) in parts) Small(name, level(l))
        }
        h == 1 && w > 1 -> Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            for ((name, l) in parts) Stacked(name, level(l), ring(34.dp), Modifier.weight(1f))
        }
        h == 3 -> Column(verticalArrangement = Arrangement.spacedBy(6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            for ((name, l) in parts) Stacked(name, level(l), 42.dp)
        }
        // One cell: the first letter has to do.
        h == 1 -> Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
            for ((name, l) in parts) {
                val full = stringResource(name)
                Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) { contentDescription = full }, Arrangement.SpaceBetween, Alignment.CenterVertically) {
                    Text(full.take(1), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text("${l.percent}", style = MaterialTheme.typography.labelMedium, color = AppColor.battery(l.percent ?: 0), fontWeight = FontWeight.SemiBold)
                }
            }
        }
        else -> Column(Modifier.fillMaxWidth().padding(horizontal = if (w == 1) 10.dp else 14.dp), Arrangement.spacedBy(6.dp)) {
            for ((name, l) in parts) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(if (w == 1) 6.dp else 10.dp)) {
                val full = stringResource(name)
                Ring(level(l), 24.dp)
                Text(if (w == 1) full.take(1) else full, Modifier.weight(1f).semantics { contentDescription = full }, style = MaterialTheme.typography.bodyMedium, maxLines = 1)
                Text("${l.percent}", style = MaterialTheme.typography.titleSmall)
            }
        }
    }
}

@Composable
private fun Small(name: Int, level: Level) = Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
    Numbered(level, 44.dp)
    Text(stringResource(name), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
}

@Composable
private fun Stacked(name: Int, level: Level, ring: Dp, modifier: Modifier = Modifier) = Column(modifier, horizontalAlignment = Alignment.CenterHorizontally) {
    Numbered(level, ring)
    Text(stringResource(name), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
}

@Composable
private fun Numbered(level: Level, ring: Dp) = Box(contentAlignment = Alignment.Center) {
    Ring(level, ring)
    Text("${level.percent}", style = if (ring < 40.dp) MaterialTheme.typography.labelSmall else MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold)
}

/** The gauge's ring in small: wavy while charging, unless it is so small that the wave turns into a pentagon. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun Ring(level: Level, size: Dp) {
    val progress by animateFloatAsState(if (LocalFilled.current) level.percent / 100f else 0f, MaterialTheme.motionScheme.defaultSpatialSpec(), label = "battery")
    CircularWavyProgressIndicator({ progress }, Modifier.size(size), color = AppColor.battery(level.percent),
        amplitude = { if (level.charging && size >= 40.dp) 1f else 0f }, waveSpeed = if (level.charging) WavyProgressIndicatorDefaults.CircularWavelength else 0.dp)
}
