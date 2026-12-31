package io.github.janhurn9400.flyeq.ui

import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.MaterialExpressiveTheme
import androidx.compose.material3.MotionScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext

/** Battery colours as on iOS: red ≤ 15 %, amber ≤ 30 %, else green. */
object AppColor {
    val good = Color(0xFF29A86B)
    val warn = Color(0xFFED9E21)
    val low = Color(0xFFE0453D)
    fun battery(percent: Int) = if (percent <= 15) low else if (percent <= 30) warn else good
}

/** What every page stands on, so a page moves as a whole in transitions and the window behind never shows through. */
val LocalPageColor = androidx.compose.runtime.staticCompositionLocalOf { Color.Unspecified }

/** Material You colours in the app's light or dark mode. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun FlyEQTheme(dark: Boolean = rememberAppDark(), content: @Composable () -> Unit) {
    val context = LocalContext.current
    // Dynamic colour (Material You) on every supported version (minSdk 31).
    val colors = if (dark) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
    CompositionLocalProvider(LocalAppDark provides dark, LocalPageColor provides colors.surface) {
        MaterialExpressiveTheme(colorScheme = colors, motionScheme = MotionScheme.expressive()) {
            // Pages without a Scaffold have no text colour of their own: without this their text is black, also at night.
            CompositionLocalProvider(LocalContentColor provides colors.onBackground, content)
        }
    }
}
