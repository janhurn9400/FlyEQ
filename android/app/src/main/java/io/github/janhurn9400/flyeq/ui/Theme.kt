package io.github.janhurn9400.flyeq.ui

import android.os.Build
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.MaterialExpressiveTheme
import androidx.compose.material3.MotionScheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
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

// Fallback without dynamic colour: the blue → violet of the app icon.
private val Light = lightColorScheme(
    primary = Color(0xFF3F5BD8), onPrimary = Color.White,
    primaryContainer = Color(0xFFDDE1FF), onPrimaryContainer = Color(0xFF001257),
    secondary = Color(0xFF7A4FC9), secondaryContainer = Color(0xFFEBDDFF),
    tertiary = Color(0xFF0B7FB3), tertiaryContainer = Color(0xFFC9E6FF),
)
private val Dark = darkColorScheme(
    primary = Color(0xFFB9C3FF), onPrimary = Color(0xFF00218B),
    primaryContainer = Color(0xFF2441C0), onPrimaryContainer = Color(0xFFDDE1FF),
    secondary = Color(0xFFD3BBFF), secondaryContainer = Color(0xFF5F35AD),
    tertiary = Color(0xFF8BCEFF), tertiaryContainer = Color(0xFF004C6E),
)

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun FlyEQTheme(content: @Composable () -> Unit) {
    val dark = isSystemInDarkTheme()
    val context = LocalContext.current
    val colors = when {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> if (dark) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
        dark -> Dark
        else -> Light
    }
    MaterialExpressiveTheme(colorScheme = colors, motionScheme = MotionScheme.expressive(), content = content)
}
