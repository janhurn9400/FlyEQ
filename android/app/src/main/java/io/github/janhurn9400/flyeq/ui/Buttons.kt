@file:OptIn(ExperimentalMaterial3ExpressiveApi::class)

package io.github.janhurn9400.flyeq.ui

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material3.Icon
import androidx.compose.material3.SwitchDefaults
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.ButtonColors
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ButtonGroupDefaults
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilledTonalToggleButton
import androidx.compose.material3.IconButtonColors
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.material3.ButtonGroup
import androidx.compose.material3.ToggleButton
import androidx.compose.material3.ToggleButtonDefaults
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp

// The app's buttons: Material's own, with the expressive shapes that morph while pressed. Material only does that when
// the shapes are passed in, so screens use these instead of the ones in androidx.compose.material3.

@Composable
fun Button(
    onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
    colors: ButtonColors = ButtonDefaults.buttonColors(), contentPadding: PaddingValues = ButtonDefaults.ContentPadding,
    content: @Composable RowScope.() -> Unit,
) = androidx.compose.material3.Button(onClick, ButtonDefaults.shapes(), modifier, enabled, colors = colors,
    contentPadding = contentPadding, interactionSource = LocalGroupItem.current?.presses, content = { Steady(contentPadding, content) })

@Composable
fun FilledTonalButton(
    onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
    colors: ButtonColors = ButtonDefaults.filledTonalButtonColors(), contentPadding: PaddingValues = ButtonDefaults.ContentPadding,
    content: @Composable RowScope.() -> Unit,
) = androidx.compose.material3.FilledTonalButton(onClick, ButtonDefaults.shapes(), modifier, enabled, colors = colors,
    contentPadding = contentPadding, interactionSource = LocalGroupItem.current?.presses, content = { Steady(contentPadding, content) })

@Composable
fun OutlinedButton(
    onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
    colors: ButtonColors = ButtonDefaults.outlinedButtonColors(), contentPadding: PaddingValues = ButtonDefaults.ContentPadding,
    content: @Composable RowScope.() -> Unit,
) = androidx.compose.material3.OutlinedButton(onClick, ButtonDefaults.shapes(), modifier, enabled, colors = colors,
    contentPadding = contentPadding, interactionSource = LocalGroupItem.current?.presses, content = { Steady(contentPadding, content) })

@Composable
fun TextButton(
    onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
    colors: ButtonColors = ButtonDefaults.textButtonColors(), contentPadding: PaddingValues = ButtonDefaults.TextButtonContentPadding,
    content: @Composable RowScope.() -> Unit,
) = androidx.compose.material3.TextButton(onClick, ButtonDefaults.shapes(), modifier, enabled, colors = colors,
    contentPadding = contentPadding, interactionSource = LocalGroupItem.current?.presses, content = { Steady(contentPadding, content) })

@Composable
fun IconButton(
    onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
    colors: IconButtonColors = IconButtonDefaults.iconButtonColors(), content: @Composable () -> Unit,
) = androidx.compose.material3.IconButton(onClick, IconButtonDefaults.shapes(), modifier, enabled, colors = colors,
    interactionSource = LocalGroupItem.current?.presses, content = content)

@Composable
fun FilledTonalIconButton(
    onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
    colors: IconButtonColors = IconButtonDefaults.filledTonalIconButtonColors(), content: @Composable () -> Unit,
) = androidx.compose.material3.FilledTonalIconButton(onClick, IconButtonDefaults.shapes(), modifier, enabled, colors = colors,
    interactionSource = LocalGroupItem.current?.presses, content = content)

/** Material's switch with the check in its thumb while on, the same everywhere. */
@Composable
fun Switch(checked: Boolean, onCheckedChange: ((Boolean) -> Unit)?, modifier: Modifier = Modifier, enabled: Boolean = true) =
    androidx.compose.material3.Switch(checked, onCheckedChange, modifier, enabled = enabled,
        thumbContent = if (checked) { { Icon(Icons.Rounded.Check, null, Modifier.size(SwitchDefaults.IconSize)) } } else null)

// Groups of buttons. Everywhere in the app the pressed button gets wider and its neighbours give way (Material's
// ButtonGroup), also where they sit close together as one choice out of a few.

/** The place a button has in its group: what it reports its presses to, and its width while nothing is pressed. */
private class GroupItem(val presses: MutableInteractionSource, val width: Dp)
private val LocalGroupItem = compositionLocalOf<GroupItem?> { null }

/** Lays the label out for the width at rest: it stays still and keeps its size while the button around it moves. */
@Composable
private fun RowScope.Steady(padding: PaddingValues, content: @Composable RowScope.() -> Unit) {
    val item = LocalGroupItem.current ?: return content()
    val direction = LocalLayoutDirection.current
    val width = item.width - padding.calculateStartPadding(direction) - padding.calculateEndPadding(direction)
    CompositionLocalProvider(LocalGroupItem provides null) {
        Row(Modifier.requiredWidth(width.coerceAtLeast(0.dp)), Arrangement.Center, Alignment.CenterVertically, content = content)
    }
}

/** Buttons that share the width by [weights]; [item] passes the modifier on to its button. */
@Composable
private fun SharedWidthGroup(weights: List<Float>, spacing: Dp, modifier: Modifier, item: @Composable (Int, Modifier, GroupItem) -> Unit) {
    BoxWithConstraints(modifier.fillMaxWidth()) {
        val whole = maxWidth - spacing * (weights.size - 1)
        // Shares of the width always fit, so there is nothing to put into an overflow menu.
        ButtonGroup(overflowIndicator = {}, modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(spacing)) {
            weights.forEachIndexed { i, weight ->
                customItem(buttonGroupContent = {
                    val presses = remember { MutableInteractionSource() }
                    item(i, Modifier.weight(weight).animateWidth(presses), GroupItem(presses, whole * (weight / weights.sum())))
                }, menuContent = {})
            }
        }
    }
}

/** Actions side by side, equally wide unless there are [weights]. Each gets the modifier for its button (one of this file's, or it stays rigid). */
@Composable
fun ActionGroup(vararg actions: @Composable (Modifier) -> Unit, modifier: Modifier = Modifier, weights: List<Float> = List(actions.size) { 1f }) =
    SharedWidthGroup(weights, 10.dp, modifier) { i, item, place ->
        CompositionLocalProvider(LocalGroupItem provides place) { actions[i](item) }
    }

/** Icon buttons right next to each other, at their own width. */
@Composable
fun IconGroup(vararg buttons: @Composable (Modifier) -> Unit) =
    ButtonGroup(overflowIndicator = {}, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        buttons.forEach { button ->
            customItem(buttonGroupContent = {
                val presses = remember { MutableInteractionSource() }
                CompositionLocalProvider(LocalGroupItem provides GroupItem(presses, Dp.Unspecified)) { button(Modifier.animateWidth(presses)) }
            }, menuContent = {})
        }
    }

/**
 * One choice out of a few, side by side: the shapes of Material's connected button group. [quiet]: on a surface of its
 * own, outside a section. [haptic] false where the change itself is felt.
 */
@Composable
fun ConnectedGroup(
    count: Int, selected: Int, modifier: Modifier = Modifier, enabled: Boolean = true, quiet: Boolean = false, haptic: Boolean = true,
    height: Dp = Dp.Unspecified, padding: Dp = 8.dp, onSelect: (Int) -> Unit, content: @Composable RowScope.(Int) -> Unit,
) {
    val haptics = LocalHapticFeedback.current
    SharedWidthGroup(List(count) { 1f }, ButtonGroupDefaults.ConnectedSpaceBetween, modifier) { i, item, place ->
        val shapes = when (i) {
            0 -> ButtonGroupDefaults.connectedLeadingButtonShapes()
            count - 1 -> ButtonGroupDefaults.connectedTrailingButtonShapes()
            else -> ButtonGroupDefaults.connectedMiddleButtonShapes()
        }
        val paddings = PaddingValues(horizontal = padding)
        CompositionLocalProvider(LocalGroupItem provides place) {
            val button = item.height(height).semantics { role = Role.RadioButton }
            val label: @Composable RowScope.() -> Unit = { Steady(paddings) { content(i) } }
            val pick: (Boolean) -> Unit = {
                if (haptic) haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
                onSelect(i)
            }
            if (quiet) ToggleButton(i == selected, pick, button, enabled = enabled, shapes = shapes, contentPadding = paddings,
                interactionSource = place.presses, colors = ToggleButtonDefaults.colors(
                    containerColor = MaterialTheme.colorScheme.surfaceContainerHighest,
                    contentColor = MaterialTheme.colorScheme.onSurfaceVariant,
                ), content = label)
            else FilledTonalToggleButton(i == selected, pick, button, enabled = enabled, shapes = shapes, contentPadding = paddings,
                interactionSource = place.presses, content = label)
        }
    }
}

/** [ConnectedGroup] with a word per choice, set smaller where it would not fit. */
@Composable
fun ConnectedChoice(
    labels: List<String>, selected: Int, modifier: Modifier = Modifier, enabled: Boolean = true, quiet: Boolean = false,
    icons: List<ImageVector>? = null, onSelect: (Int) -> Unit,
) = ConnectedGroup(labels.size, selected, modifier, enabled, quiet, onSelect = onSelect) { i ->
    icons?.let { Icon(it[i], null, Modifier.padding(end = 8.dp).size(18.dp)) }
    ButtonLabel(labels[i])
}

/** A button's word on one line, set smaller where it would be cut off (large system font, narrow button). */
@Composable
fun ButtonLabel(text: String, modifier: Modifier = Modifier) = Text(text, modifier, maxLines = 1, softWrap = false,
    autoSize = TextAutoSize.StepBased(minFontSize = 10.sp, maxFontSize = MaterialTheme.typography.labelLarge.fontSize))
