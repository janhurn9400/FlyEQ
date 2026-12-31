package io.github.janhurn9400.flyeq.ui

import android.content.Context
import android.provider.Settings
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import io.github.janhurn9400.flyeq.R
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** Light or dark: follow the system, or fixed (iOS: AppearanceMode). */
enum class AppearanceMode { SYSTEM, DARK, LIGHT }

/** The chosen mode, stored in the app's "ui" preferences (key as on iOS). */
object Appearance {
    private lateinit var prefs: android.content.SharedPreferences
    private val _mode = MutableStateFlow(AppearanceMode.SYSTEM)
    val mode: StateFlow<AppearanceMode> = _mode.asStateFlow()

    fun init(context: Context) {
        if (::prefs.isInitialized) return
        prefs = context.getSharedPreferences("ui", 0)
        _mode.value = runCatching { AppearanceMode.valueOf(prefs.getString("appearance.mode", null)!!) }.getOrDefault(AppearanceMode.SYSTEM)
        // Up to 0.9.25 there was a second look ("Aura") with colours of its own.
        val old = listOf("appearance.style", "appearance.auraTheme", "appearance.auraCustom", "appearance.auraGlow").filter(prefs::contains)
        if (old.isNotEmpty()) prefs.edit().apply { old.forEach(::remove) }.apply()
    }

    fun setMode(v: AppearanceMode) { _mode.value = v; prefs.edit().putString("appearance.mode", v.name).apply() }
}

/** Whether the app is dark, as chosen in the app (system, dark or light). Set by [FlyEQTheme]. */
val LocalAppDark = staticCompositionLocalOf { false }

@Composable
fun isAppDark(): Boolean = LocalAppDark.current

@Composable
fun rememberAppDark(): Boolean {
    Appearance.init(LocalContext.current.applicationContext) // once per process; later calls return at once
    val mode by Appearance.mode.collectAsState()
    return when (mode) {
        AppearanceMode.SYSTEM -> isSystemInDarkTheme()
        AppearanceMode.DARK -> true
        AppearanceMode.LIGHT -> false
    }
}

/** Fill for cards. */
@Composable
fun paneColor(): Color = MaterialTheme.colorScheme.surfaceContainer

/** True when the system asks for no animations (animator duration scale 0): moving colours then stand still. */
@Composable
fun reduceMotion(): Boolean {
    val context = LocalContext.current
    return remember { Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }
}

/** The settings' row for light or dark, with the choice right in it. */
@Composable
fun AppearanceRow() {
    val mode by Appearance.mode.collectAsState()
    Column(Modifier.padding(16.dp, 14.dp, 16.dp, 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Icon(Icons.Rounded.Palette, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(stringResource(R.string.appearance), style = MaterialTheme.typography.bodyLarge)
        }
        Choice(listOf(AppearanceMode.SYSTEM to R.string.mode_system, AppearanceMode.DARK to R.string.mode_dark,
            AppearanceMode.LIGHT to R.string.mode_light), mode, Appearance::setMode)
    }
}

/** A connected button group with one choice selected. */
@Composable
internal fun <T> Choice(options: List<Pair<T, Int>>, selected: T, onPick: (T) -> Unit) =
    ConnectedChoice(options.map { stringResource(it.second) }, options.indexOfFirst { it.first == selected }) { onPick(options[it].first) }
