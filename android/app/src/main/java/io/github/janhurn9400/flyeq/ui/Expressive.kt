package io.github.janhurn9400.flyeq.ui

import androidx.activity.BackEventCompat
import androidx.activity.compose.PredictiveBackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenuGroup
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.DropdownMenuPopup
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.MenuAnchorPosition
import androidx.compose.material3.MenuDefaults
import androidx.compose.material3.SelectableDropdownMenuItem
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.util.lerp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

// MARK: Menus

/** One entry of an [ExpressiveMenu]. In a picker, [selected] is true or false and marks the current choice; null is a plain action. */
class MenuAction(
    val label: String,
    val icon: ImageVector? = null,
    val enabled: Boolean = true,
    val selected: Boolean? = null,
    val onClick: () -> Unit,
)

/**
 * Material 3 Expressive dropdown menu: each list in [groups] is a rounded group (gaps between groups instead of
 * dividers), items get the segmented shapes and morph when pressed or selected. Choosing an entry closes the menu.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun ExpressiveMenu(
    expanded: Boolean,
    onDismissRequest: () -> Unit,
    groups: List<List<MenuAction>>,
    modifier: Modifier = Modifier,
    offset: DpOffset = DpOffset(0.dp, 0.dp),
) {
    val shown = groups.filter { it.isNotEmpty() }
    DropdownMenuPopup(
        expanded = expanded,
        onDismissRequest = onDismissRequest,
        modifier = modifier,
        popupPositionProvider = MenuDefaults.rememberDropdownMenuPopupPositionProvider(MenuAnchorPosition.Below, offset),
    ) {
        shown.forEachIndexed { g, group ->
            if (g > 0) Spacer(Modifier.height(MenuDefaults.GroupSpacing))
            DropdownMenuGroup(shapes = MenuDefaults.groupShape(g, shown.size)) {
                group.forEachIndexed { i, action ->
                    val shapes = MenuDefaults.itemShape(i, group.size)
                    val onClick = { onDismissRequest(); action.onClick() }
                    val text: @Composable () -> Unit = { Text(action.label) }
                    val icon: (@Composable () -> Unit)? = action.icon?.let { icon -> { Icon(icon, null) } }
                    if (action.selected != null) SelectableDropdownMenuItem(
                        selected = action.selected, onClick = onClick, text = text, shapes = shapes,
                        leadingIcon = icon, enabled = action.enabled,
                    ) else DropdownMenuItem(
                        onClick = onClick, text = text, shape = shapes.shape, leadingIcon = icon, enabled = action.enabled,
                    )
                }
            }
        }
    }
}

// MARK: Predictive back

/**
 * In-app predictive back. While the back gesture runs, the screen it would close shrinks and moves away from the
 * swiped edge with rounded corners (Material's predictive back pattern); letting go closes it with [onBack],
 * cancelling springs it back. Apply [predictiveBack] to the screen identified by the key passed here.
 */
class PredictiveBackState internal constructor() {
    internal val progress = Animatable(0f)
    internal var fromLeft by mutableStateOf(true)
    internal var key by mutableStateOf<Any?>(null)
}

@Composable
fun rememberPredictiveBack(key: Any?, enabled: Boolean, onBack: () -> Unit): PredictiveBackState {
    val state = remember { PredictiveBackState() }
    val scope = rememberCoroutineScope()
    val currentKey by rememberUpdatedState(key)
    val currentOnBack by rememberUpdatedState(onBack)
    PredictiveBackHandler(enabled) { events ->
        state.key = currentKey
        try {
            events.collect { e ->
                state.fromLeft = e.swipeEdge == BackEventCompat.EDGE_LEFT
                state.progress.snapTo(e.progress)
            }
            currentOnBack()
            // The closing screen keeps its shrunk look while it animates out; reset once it is gone.
            scope.launch { delay(600); state.progress.snapTo(0f); state.key = null }
        } catch (e: CancellationException) {
            scope.launch { state.progress.animateTo(0f); state.key = null }
            throw e
        }
    }
    return state
}

/** Shrinks this screen with the back gesture of [state] while it is the screen being closed ([key]). */
fun Modifier.predictiveBack(state: PredictiveBackState, key: Any?): Modifier = graphicsLayer {
    val p = if (state.key == key && key != null) state.progress.value else 0f
    if (p == 0f) return@graphicsLayer
    val scale = lerp(1f, 0.9f, p)
    scaleX = scale
    scaleY = scale
    transformOrigin = TransformOrigin(if (state.fromLeft) 1f else 0f, 0.5f)
    translationX = (if (state.fromLeft) 1f else -1f) * 8.dp.toPx() * p
    shape = RoundedCornerShape(lerp(0f, 28f, p).dp)
    clip = true
}

// MARK: Slider

/**
 * Slider on the [SliderState] API with the value owned by the caller (as the app's sliders are): the state follows
 * [value] on every composition, and the user's drags arrive in [onValueChange].
 */
@Composable
fun ValueSlider(
    value: Float,
    onValueChange: (Float) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    valueRange: ClosedFloatingPointRange<Float> = 0f..1f,
    steps: Int = 0,
    onValueChangeFinished: (() -> Unit)? = null,
) {
    val state = remember(steps, valueRange) { SliderState(value, steps, valueRange) }
    state.value = value
    Slider(state, onValueChange = onValueChange, modifier = modifier, enabled = enabled, onValueChangeFinished = onValueChangeFinished)
}
