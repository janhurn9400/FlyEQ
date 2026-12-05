package io.github.janhurn9400.flyeq.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.MaterialExpressiveTheme
import androidx.compose.material3.MotionScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext

/** Battery colours as on iOS: red ≤ 15 %, amber ≤ 30 %, else green. */
object AppColor {
    val good = Color(0xFF29A86B)
    val warn = Color(0xFFED9E21)
    val low = Color(0xFFE0453D)
    fun battery(percent: Int) = if (percent <= 15) low else if (percent <= 30) warn else good
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun FlyEQTheme(content: @Composable () -> Unit) {
    val dark = isSystemInDarkTheme()
    val context = LocalContext.current
    // Dynamic colour (Material You) on every supported version (minSdk 31).
    val colors = if (dark) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
    MaterialExpressiveTheme(colorScheme = colors, motionScheme = MotionScheme.expressive(), content = content)
}
