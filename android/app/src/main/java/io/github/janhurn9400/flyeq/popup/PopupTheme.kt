package io.github.janhurn9400.flyeq.popup

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.snap
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import io.github.janhurn9400.flyeq.ui.FlyEQTheme
import io.github.janhurn9400.flyeq.ui.LocalPageColor
import io.github.janhurn9400.flyeq.ui.animationsOff
import io.github.janhurn9400.flyeq.ui.rememberAppLook

/** Whether every widget stands on a surface of its own. */
internal val LocalTiles = staticCompositionLocalOf { true }

/** The card's own look, the same over other apps and in its editor: light, dark or like the app, with tiles or without. */
@Composable
fun PopupTheme(look: BatteryPopups.Look, content: @Composable () -> Unit) {
    val app = rememberAppLook()
    val dark = look.dark ?: app.dark
    FlyEQTheme(app.copy(dark = dark)) {
        // In the dark a little lighter than a page, like Material's sheets: its edge would be lost on a black background.
        val page = fading(if (dark) MaterialTheme.colorScheme.surfaceContainerLow else LocalPageColor.current)
        MaterialTheme(colorScheme = MaterialTheme.colorScheme.fading()) {
            CompositionLocalProvider(LocalPageColor provides page, LocalTiles provides look.tiles, content = content)
        }
    }
}

/** The colours the card uses, going over smoothly when it is switched to light or dark in the editor. */
@Composable
private fun ColorScheme.fading() = copy(
    primary = fading(primary), onPrimary = fading(onPrimary), surface = fading(surface), onSurface = fading(onSurface),
    onSurfaceVariant = fading(onSurfaceVariant), surfaceContainerHigh = fading(surfaceContainerHigh), surfaceContainerHighest = fading(surfaceContainerHighest),
    secondaryContainer = fading(secondaryContainer), onSecondaryContainer = fading(onSecondaryContainer),
    outline = fading(outline), outlineVariant = fading(outlineVariant),
)

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
internal fun fading(color: Color): Color =
    animateColorAsState(color, if (animationsOff()) snap() else MaterialTheme.motionScheme.defaultEffectsSpec(), label = "color").value
