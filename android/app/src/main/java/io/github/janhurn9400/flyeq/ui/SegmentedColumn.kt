@file:OptIn(ExperimentalMaterial3ExpressiveApi::class)

package io.github.janhurn9400.flyeq.ui

import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.unit.constrainHeight
import androidx.compose.ui.unit.constrainWidth
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.ParentDataModifier
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp

/**
 * Material's segmented list (as in the Android settings): every row stands on its own surface, small gaps instead of
 * dividers, round outside and nearly square inside. Material's `SegmentedListItem` needs to know its place and the
 * number of rows beforehand; here rows come and go animated and hold sliders and button groups too, so the group
 * finds the places while laying out. Sizes and gap are Material's.
 */
@Composable
fun SegmentedColumn(modifier: Modifier = Modifier, color: Color = paneColor(), content: @Composable () -> Unit) {
    var segments by remember { mutableStateOf(emptyList<Segment>()) }
    val path = remember { Path() }
    Layout(
        { CompositionLocalProvider(LocalContentColor provides MaterialTheme.colorScheme.onSurface, content) },
        modifier.drawWithContent {
            val outer = OUTER.toPx()
            val inner = INNER.toPx()
            path.reset()
            val shapes = segments.mapIndexed { i, s ->
                fun corner(outside: Boolean) = CornerRadius((if (outside) outer else inner + (outer - inner) * s.roundness)
                    .coerceAtMost((s.bottom - s.top) / 2))
                val top = corner(i == 0)
                val bottom = corner(i == segments.lastIndex)
                RoundRect(0f, s.top, size.width, s.bottom, top, top, bottom, bottom)
            }
            shapes.forEach(path::addRoundRect)
            clipPath(path) {
                segments.forEach { s ->
                    drawRect(if (s.color == Color.Unspecified) color else s.color,
                        androidx.compose.ui.geometry.Offset(0f, s.top), androidx.compose.ui.geometry.Size(size.width, s.bottom - s.top))
                }
                this@drawWithContent.drawContent()
            }
        },
    ) { measurables, constraints ->
        val gap = ListItemDefaults.SegmentedGap.roundToPx()
        val rows = measurables.map { it.measure(constraints.copy(minHeight = 0)) to (it.parentData as? SegmentData) }
        var y = 0
        val placed = ArrayList<Int>(rows.size)
        val found = ArrayList<Segment>(rows.size)
        for ((row, data) in rows) {
            // A row that opens or closes brings its gap along bit by bit.
            if (row.height > 0 && found.isNotEmpty()) y += minOf(gap, row.height)
            placed += y
            if (row.height > 0) {
                found += Segment(y.toFloat(), (y + row.height).toFloat(), data?.color ?: Color.Unspecified, data?.roundness ?: 0f)
            }
            y += row.height
        }
        layout(constraints.constrainWidth(rows.maxOfOrNull { it.first.width } ?: 0), constraints.constrainHeight(y)) {
            if (segments != found) segments = found
            rows.forEachIndexed { i, (row, _) -> row.placeRelative(0, placed[i]) }
        }
    }
}

private val OUTER = 20.dp
private val INNER = 4.dp

private data class Segment(val top: Float, val bottom: Float, val color: Color, val roundness: Float)

private data class SegmentData(val color: Color, val roundness: Float) : ParentDataModifier {
    override fun Density.modifyParentData(parentData: Any?) = this@SegmentData
}

/** Cards next to the row groups have the same corners. */
val cardShape = RoundedCornerShape(OUTER)

/** The chosen row of a [SegmentedColumn]: tinted, and round on all sides. Must sit on the row itself, not deeper. */
@Composable
fun Modifier.segment(selected: Boolean): Modifier {
    val color = segmentColor(selected)
    val roundness by animateFloatAsState(if (selected) 1f else 0f, MaterialTheme.motionScheme.defaultEffectsSpec(), label = "roundness")
    return then(SegmentData(color, roundness))
}

/** The surface of a row, chosen or not. In the Aura look the glow keeps shining through. */
@Composable
fun segmentColor(selected: Boolean): Color {
    val pane = paneColor()
    val scheme = MaterialTheme.colorScheme
    val chosen = if (LocalAppLook.current.aura != null) scheme.primary.copy(alpha = 0.16f).compositeOver(pane) else scheme.secondaryContainer
    val color by animateColorAsState(if (selected) chosen else pane, MaterialTheme.motionScheme.defaultEffectsSpec(), label = "segment")
    return color
}
