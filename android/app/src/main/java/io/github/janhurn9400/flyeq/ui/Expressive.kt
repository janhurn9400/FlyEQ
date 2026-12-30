package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.Image
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsDraggedAsState
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material3.DropdownMenuGroup
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.DropdownMenuPopup
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MenuAnchorPosition
import androidx.compose.material3.MenuDefaults
import androidx.compose.material3.SelectableDropdownMenuItem
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.SliderState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import kotlin.math.abs

// MARK: Menus

/** One entry of an [ExpressiveMenu]. In a picker, [selected] is true or false and marks the current choice; null is a plain action. */
class MenuAction(
    val label: String,
    val icon: ImageVector? = null,
    val enabled: Boolean = true,
    val selected: Boolean? = null,
    /** Opens another menu in its place. */
    val opens: Boolean = false,
    /** A second, smaller line under the label. */
    val detail: String? = null,
    /** A picture in its own colours in place of [icon] (an app's icon). */
    val image: ImageBitmap? = null,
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
                        ?: action.image?.let { image -> { Image(image, null, Modifier.size(24.dp)) } }
                    val detail: (@Composable () -> Unit)? = action.detail?.let { { Text(it) } }
                    if (action.selected != null) SelectableDropdownMenuItem(
                        selected = action.selected, onClick = onClick, text = text, shapes = shapes,
                        leadingIcon = icon, enabled = action.enabled, supportingText = detail,
                    ) else DropdownMenuItem(
                        onClick = onClick, text = text, shape = shapes.shape, leadingIcon = icon, enabled = action.enabled,
                        trailingContent = if (action.opens) { { Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null) } } else null,
                    )
                }
            }
        }
    }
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
    /** A tick for every step; false where the caller has haptics of its own. */
    ticks: Boolean = steps > 0,
    /** How thick the bar is: 24 dp in lists, 40 dp where it stands alone. */
    track: Dp = 24.dp,
    onValueChangeFinished: (() -> Unit)? = null,
) {
    val state = remember(steps, valueRange) { SliderState(value, steps, valueRange) }
    state.value = value
    val haptics = LocalHapticFeedback.current
    var felt by remember { mutableFloatStateOf(value) }
    val change: (Float) -> Unit = { v ->
        // Half a step apart: the caller may round the value it gets.
        if (abs(v - felt) > (valueRange.endInclusive - valueRange.start) / (steps + 1) / 2) {
            felt = v
            haptics.performHapticFeedback(HapticFeedbackType.SegmentFrequentTick)
        }
        onValueChange(v)
    }
    val interactions = remember { MutableInteractionSource() }
    val pressed by interactions.collectIsPressedAsState()
    val dragged by interactions.collectIsDraggedAsState()
    val small = track < 24.dp
    // The handle gets narrower under the finger (Material) and stretches a little.
    val handle by animateDpAsState(track + if (pressed || dragged) (if (small) 14.dp else 20.dp) else if (small) 8.dp else 14.dp,
        MaterialTheme.motionScheme.fastSpatialSpec(), label = "handle")
    val corner = when { small -> 8.dp; track < 40.dp -> 8.dp; else -> 12.dp }
    Slider(state, onValueChange = if (ticks) change else onValueChange, modifier = modifier.height(track + if (small) 14.dp else 20.dp), enabled = enabled,
        onValueChangeFinished = onValueChangeFinished, interactionSource = interactions,
        thumb = { SliderDefaults.Thumb(interactions, enabled = enabled, thumbSize = DpSize(4.dp, handle)) },
        track = {
            // Around zero the bar fills from the middle: more to the right, less to the left.
            if (valueRange.start == -valueRange.endInclusive) SliderDefaults.CenteredTrack(it, Modifier.height(track), enabled = enabled, trackCornerSize = corner)
            else SliderDefaults.Track(it, trackCornerSize = corner, modifier = Modifier.height(track), enabled = enabled)
        })
}
