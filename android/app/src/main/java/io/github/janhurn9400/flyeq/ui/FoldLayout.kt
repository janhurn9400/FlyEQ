package io.github.janhurn9400.flyeq.ui

import androidx.compose.material3.adaptive.ExperimentalMaterial3AdaptiveApi
import androidx.compose.material3.adaptive.WindowAdaptiveInfo
import androidx.compose.material3.adaptive.layout.HingePolicy
import androidx.compose.material3.adaptive.layout.ListDetailPaneScaffoldRole
import androidx.compose.material3.adaptive.layout.PaneAdaptedValue
import androidx.compose.material3.adaptive.layout.PaneScaffoldDirective
import androidx.compose.material3.adaptive.layout.ThreePaneScaffoldValue
import androidx.compose.material3.adaptive.layout.calculatePaneScaffoldDirectiveWithTwoPanesOnMediumWidth
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * How the window is divided, from its size and the hinge the system reports:
 * - [Kind.SINGLE]: phones, one page at a time.
 * - [Kind.COLUMNS]: tablets, unfolded foldables and foldables half open like a book: two columns, split at the fold.
 * - [Kind.TABLETOP]: half open on the table like a small laptop: look at the upper half, touch the lower one.
 *
 * [first] is the width of the left column or the height of the upper half, [second] that of the other part; what is
 * missing between them is the hinge itself.
 */
@Immutable
data class FoldLayout(val kind: Kind, val first: Dp, val second: Dp, val hinge: Dp = 0.dp) {
    enum class Kind { SINGLE, COLUMNS, TABLETOP }

    val twoPanes get() = kind != Kind.SINGLE
    val tabletop get() = kind == Kind.TABLETOP
}

/** The division of the window around the page, for pages that arrange themselves by it. */
val LocalFoldLayout = compositionLocalOf { FoldLayout(FoldLayout.Kind.SINGLE, 0.dp, 0.dp) }

fun foldLayout(info: WindowAdaptiveInfo, width: Dp, height: Dp, density: Density): FoldLayout = with(density) {
    val hinges = info.windowPosture.hingeList
    val flat = hinges.firstOrNull { !it.isVertical }?.bounds
    val upright = hinges.firstOrNull { it.isVertical }?.bounds
    when {
        info.windowPosture.isTabletop && flat != null && height >= 480.dp ->
            FoldLayout(FoldLayout.Kind.TABLETOP, flat.top.toDp(), height - flat.bottom.toDp(), flat.height.toDp())
        isWide(width, height) ->
            if (upright != null) FoldLayout(FoldLayout.Kind.COLUMNS, upright.left.toDp(), width - upright.right.toDp(), upright.width.toDp())
            else FoldLayout(FoldLayout.Kind.COLUMNS, width / 2, width / 2)
        else -> FoldLayout(FoldLayout.Kind.SINGLE, width, width)
    }
}

/**
 * Google's directive for the window. No gaps between the panes: each has its own margins, and the aura runs through.
 * AlwaysAvoid: the split follows the fold also while the device lies flat, not only half open.
 */
@OptIn(ExperimentalMaterial3AdaptiveApi::class)
fun FoldLayout.directive(info: WindowAdaptiveInfo): PaneScaffoldDirective {
    val google = calculatePaneScaffoldDirectiveWithTwoPanesOnMediumWidth(info, HingePolicy.AlwaysAvoid)
    return google.copy(
        maxHorizontalPartitions = if (kind == FoldLayout.Kind.COLUMNS) 2 else 1,
        horizontalPartitionSpacerSize = 0.dp,
        maxVerticalPartitions = if (tabletop) 2 else 1,
        verticalPartitionSpacerSize = if (tabletop) hinge else 0.dp,
        // With a single pane the scaffold would leave the part beyond the fold empty.
        excludedBounds = if (kind == FoldLayout.Kind.COLUMNS) google.excludedBounds else emptyList(),
    )
}

/** List = the overview, detail = the tabs and their pages. */
@OptIn(ExperimentalMaterial3AdaptiveApi::class)
val FoldLayout.panes: ThreePaneScaffoldValue
    get() = ThreePaneScaffoldValue(
        primary = if (tabletop) PaneAdaptedValue.Reflowed(ListDetailPaneScaffoldRole.List) else PaneAdaptedValue.Expanded,
        secondary = if (twoPanes) PaneAdaptedValue.Expanded else PaneAdaptedValue.Hidden,
        tertiary = PaneAdaptedValue.Hidden,
    )
