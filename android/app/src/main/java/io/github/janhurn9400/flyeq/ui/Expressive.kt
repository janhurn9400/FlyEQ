package io.github.janhurn9400.flyeq.ui

import androidx.compose.foundation.layout.size
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.foundation.Image
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.Icons
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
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
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp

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
    onValueChangeFinished: (() -> Unit)? = null,
) {
    val state = remember(steps, valueRange) { SliderState(value, steps, valueRange) }
    state.value = value
    Slider(state, onValueChange = onValueChange, modifier = modifier, enabled = enabled, onValueChangeFinished = onValueChangeFinished)
}
