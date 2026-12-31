package io.github.janhurn9400.flyeq.popup

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.gestures.verticalDrag
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.EarbudShape
import io.github.janhurn9400.flyeq.race.HeadsetColor
import io.github.janhurn9400.flyeq.race.NoiseControl
import io.github.janhurn9400.flyeq.race.PopupLayout
import io.github.janhurn9400.flyeq.race.ProximitySignal
import io.github.janhurn9400.flyeq.ui.ButtonLabel
import io.github.janhurn9400.flyeq.ui.FilledTonalButton
import io.github.janhurn9400.flyeq.ui.LocalPageColor
import io.github.janhurn9400.flyeq.ui.animationsOff
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The EQ as last seen: its name and its curve in dB from 20 Hz to 20 kHz. [centered]: a factory curve, drawn around its mean. */
data class PopupEQ(val name: String, val curve: List<Double>?, val centered: Boolean)

/**
 * What the card shows. [color]: headphones only. [noise] and [eq] are from the last connection, the signal does not
 * carry them, nor the transparency [level] (0.01 dB). [remaining]: seconds; [modeSpecific] false: across all noise modes.
 */
data class PopupContent(
    val name: String, val battery: ProximitySignal.Batteries, val color: HeadsetColor? = null,
    val noise: NoiseControl? = null, val eq: PopupEQ? = null, val remaining: Double? = null, val modeSpecific: Boolean = true,
    val level: Int? = null,
    /** Which earbuds the card draws. */
    val shape: EarbudShape = EarbudShape.PRO_2,
) {
    val headphones get() = battery.headphones != null
}

/**
 * The battery card with the widgets of its [layout]. It comes up from below while [shown] and goes
 * back down when it is not, or when the user pulls it down or taps Done ([onClose]); [onGone] runs once it is out of
 * sight. [pulls] false inside a page that scrolls. The same card stands in the editor ([editing]; there the bar on top
 * changes its height) and over other apps ([PopupWindow]).
 *
 * Not Material's bottom sheet: that one brings a window of its own and cannot live in an overlay window.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun PopupCard(
    content: PopupContent, layout: PopupLayout, shown: Boolean, onClose: () -> Unit, modifier: Modifier = Modifier, pulls: Boolean = true,
    editing: PopupEditing? = null, controls: PopupControls? = null, onGone: () -> Unit = {},
) = PopupSheet(shown, popupWidth(layout), onClose, modifier, pulls, onGone, bar = if (editing == null) null else ({ HeightBar(layout, editing) })) {
    PopupGrid(layout, content, shown, editing, controls)
    Spacer(Modifier.height(16.dp))
    FilledTonalButton(onClick = onClose, modifier = Modifier.fillMaxWidth().padding(horizontal = 4.dp)) { ButtonLabel(stringResource(R.string.done)) }
}

/** The card itself: how it comes, goes and is pulled down, whatever it shows. [bar] stands in for the one on top. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
internal fun PopupSheet(
    shown: Boolean, width: Dp, onClose: () -> Unit, modifier: Modifier = Modifier, pulls: Boolean = true, onGone: () -> Unit = {},
    bar: (@Composable () -> Unit)? = null, title: String = stringResource(R.string.popup_title), content: @Composable ColumnScope.() -> Unit,
) {
    val motion = MaterialTheme.motionScheme
    val still = animationsOff()
    val scope = rememberCoroutineScope()
    // How far below its place, in parts of its own height (1 = out of sight). Pulling up gives way only a little.
    val below = remember { Animatable(HIDDEN) }
    var height by remember { mutableIntStateOf(1) }
    LaunchedEffect(shown) {
        if (!shown && below.value == HIDDEN) return@LaunchedEffect // not come up yet
        below.animateTo(if (shown) 0f else HIDDEN, if (still) snap() else if (shown) BOUNCE else motion.fastEffectsSpec())
        if (!shown) onGone()
    }
    val pull = rememberDraggableState { dy -> scope.launch { below.snapTo((below.value + dy / height).coerceAtLeast(-0.04f)) } }
    Surface(
        color = LocalPageColor.current,
        contentColor = MaterialTheme.colorScheme.onSurface,
        shape = RoundedCornerShape(32.dp),
        modifier = modifier
            .widthIn(max = width).fillMaxWidth()
            .onSizeChanged { height = it.height.coerceAtLeast(1) }
            .graphicsLayer { translationY = below.value * size.height }
            .draggable(pull, Orientation.Vertical, enabled = pulls, onDragStopped = { velocity ->
                if (below.value > 0.25f || velocity > 1200f) onClose() else below.animateTo(0f, if (still) snap() else BOUNCE)
            })
            .semantics { paneTitle = title },
    ) {
        Column(Modifier.padding(start = 16.dp, end = 16.dp, bottom = 20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            if (bar != null) bar()
            else Box(Modifier.padding(top = 12.dp, bottom = 12.dp).size(32.dp, 4.dp).background(MaterialTheme.colorScheme.outlineVariant, CircleShape))
            content()
        }
    }
}

/** How tall the card is without its rows: bar, button and the space around them. */
val POPUP_FRAME = 116.dp
private val SIDES = 32.dp

/** Its width with room, coming and going smoothly while columns are pulled in the editor. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun popupWidth(layout: PopupLayout): Dp =
    animateDpAsState(SIDES + 92.dp * layout.columns, if (animationsOff()) snap() else MaterialTheme.motionScheme.fastSpatialSpec(), label = "width").value

/** How much smaller the whole card is drawn where even narrow columns, or its rows, do not fit. */
fun popupScale(layout: PopupLayout, width: Dp, height: Dp): Float =
    minOf(width / (SIDES + 80.dp * layout.columns), height / (POPUP_FRAME + POPUP_ROW * layout.rows)).coerceIn(0.4f, 1f)

/** The handle on the card's side: pulled out or in it adds or takes away columns. The card is centred, so its edge moves half a column. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun WidthBar(layout: PopupLayout, editing: PopupEditing, column: Dp, modifier: Modifier) {
    val haptics = LocalHapticFeedback.current
    val now by rememberUpdatedState(layout)
    val calls by rememberUpdatedState(editing)
    val size by rememberUpdatedState(column)
    var held by remember { mutableStateOf(false) }
    val length by animateDpAsState(if (held) 52.dp else 36.dp, MaterialTheme.motionScheme.fastSpatialSpec(), label = "bar")
    val name = stringResource(R.string.popup_width)
    val columns = pluralStringResource(R.plurals.popup_columns, layout.columns, layout.columns)
    val wider = stringResource(R.string.popup_wider)
    val narrower = stringResource(R.string.popup_narrower)
    fun set(n: Int, base: PopupLayout = now): Boolean {
        val next = base.withColumns(n)
        if (next == now) return false
        calls.onChange(next)
        return true
    }
    Box(modifier
        .semantics {
            contentDescription = name
            stateDescription = columns
            customActions = listOf(wider to 1, narrower to -1).map { (text, by) ->
                CustomAccessibilityAction(text) { calls.onBegin(); set(now.columns + by).also { calls.onEnd() } }
            }
        }
        .pointerInput(Unit) {
            awaitEachGesture {
                val down = awaitFirstDown()
                down.consume()
                held = true
                haptics.performHapticFeedback(HapticFeedbackType.GestureThresholdActivate)
                calls.onBegin()
                val base = now
                val step = size.toPx() / 2
                var pulled = 0f
                var stopped = false
                drag(down.id) { change ->
                    val before = now.columns
                    pulled += change.positionChange().x
                    change.consume()
                    val wanted = base.columns + (pulled / step).roundToInt()
                    if (set(wanted, base)) { stopped = false; haptics.performHapticFeedback(HapticFeedbackType.SegmentTick) }
                    else if (wanted != before && !stopped) { stopped = true; haptics.performHapticFeedback(HapticFeedbackType.Reject) }
                }
                held = false
                calls.onEnd()
            }
        }, contentAlignment = Alignment.Center) {
        // Drawn inside the card's margin; the touch area reaches out beside the card, away from the widgets' own handles.
        Box(Modifier.offset(x = (-8).dp).size(5.dp, length).background(if (held) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline, CircleShape))
    }
}

/** The bar on top as a handle: pulled up or down it adds or takes away rows, as far as the widgets allow. */
@Composable
private fun HeightBar(layout: PopupLayout, editing: PopupEditing) {
    val haptics = LocalHapticFeedback.current
    val now by rememberUpdatedState(layout)
    val calls by rememberUpdatedState(editing)
    var held by remember { mutableStateOf(false) }
    val motion = MaterialTheme.motionScheme
    val width by animateDpAsState(if (held) 56.dp else if (editing.on) 40.dp else 32.dp, motion.fastSpatialSpec(), label = "bar")
    val name = stringResource(R.string.popup_height)
    val rows = pluralStringResource(R.plurals.popup_rows, layout.rows, layout.rows)
    val taller = stringResource(R.string.popup_taller)
    val smaller = stringResource(R.string.popup_smaller)
    // From the card as it was when the pull began, so pulling back undoes what moved.
    fun set(n: Int, base: PopupLayout = now): Boolean {
        val next = base.withRows(n)
        if (next == now) return false
        calls.onChange(next)
        return true
    }
    val scheme = MaterialTheme.colorScheme
    val color = fading(if (held) scheme.primary else if (editing.on) scheme.outline else scheme.outlineVariant)
    Box(Modifier.fillMaxWidth().height(28.dp)
        .then(if (!editing.on) Modifier else Modifier.semantics {
            contentDescription = name
            stateDescription = rows
            customActions = listOf(taller to 1, smaller to -1).map { (text, by) ->
                CustomAccessibilityAction(text) { calls.onBegin(); set(now.rows + by).also { calls.onEnd() } }
            }
        }
        .pointerInput(Unit) {
            awaitEachGesture {
                val down = awaitFirstDown()
                down.consume()
                held = true
                haptics.performHapticFeedback(HapticFeedbackType.GestureThresholdActivate)
                calls.onBegin()
                val base = now
                var pulled = 0f
                var stopped = false
                verticalDrag(down.id) { change ->
                    val before = now.rows
                    pulled += change.positionChange().y
                    change.consume()
                    val wanted = base.rows - (pulled / POPUP_ROW.toPx()).roundToInt()
                    if (set(wanted, base)) { stopped = false; haptics.performHapticFeedback(HapticFeedbackType.SegmentTick) }
                    else if (wanted != before && !stopped) { stopped = true; haptics.performHapticFeedback(HapticFeedbackType.Reject) }
                }
                held = false
                calls.onEnd()
            }
        }), contentAlignment = Alignment.Center) {
        Box(Modifier.size(width, 5.dp).background(color, CircleShape))
    }
}

private const val HIDDEN = 1.15f

/** Livelier than Material's own springs: the card shoots a little past its place and settles. */
private val BOUNCE = spring<Float>(dampingRatio = 0.68f, stiffness = 320f)
/** Free space the window needs above the card for that. */
val POPUP_HEADROOM = 44.dp

/** The widgets pop up one after the other while the card arrives, over other apps as well as in the editor. 1 = full size. */
@Composable
internal fun rememberPop(shown: Boolean, order: Int): () -> Float {
    val still = animationsOff()
    val size = remember { Animatable(if (still) 1f else 0.7f) }
    LaunchedEffect(shown) {
        if (!shown || size.value == 1f) return@LaunchedEffect
        delay(90L + 45L * order)
        size.animateTo(1f, spring(dampingRatio = 0.55f, stiffness = 420f))
    }
    return { size.value }
}
