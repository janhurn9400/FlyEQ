package io.github.janhurn9400.flyeq.ui

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import android.content.Context
import android.provider.Settings
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Circle
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.platform.LocalContext
import io.github.janhurn9400.flyeq.ui.share.PresetTheme
import io.github.janhurn9400.flyeq.ui.share.blobTime
import io.github.janhurn9400.flyeq.ui.share.drawBlobs
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** App look: native Material (follows the wallpaper colours) or "Aura" (drifting colour blobs behind the pages). Same as iOS. */
enum class AppStyle { STANDARD, AURA }

/** Light or dark: follow the system, or fixed (iOS: AppearanceMode). */
enum class AppearanceMode { SYSTEM, DARK, LIGHT }

/**
 * The user's own aura colours: two or three vivid colours, each hue + saturation (brightness stays high, so the
 * blobs glow). Stored as "h,s;h,s;h,s", the same as iOS.
 */
data class AuraColors(val entries: List<Entry>) {
    data class Entry(val hue: Float, val saturation: Float) {
        val color: Color get() = Color.hsv(hue * 360f, saturation, 0.95f)
    }

    val stored: String get() = entries.joinToString(";") { "%.3f,%.3f".format(java.util.Locale.ROOT, it.hue, it.saturation) }

    companion object {
        const val DEFAULT = "0.62,0.80;0.83,0.70;0.50,0.75"
        val RANGE = 2..3

        fun parse(stored: String): AuraColors {
            val parsed = stored.split(";").mapNotNull { part ->
                val v = part.split(",").mapNotNull { it.toFloatOrNull() }
                if (v.size == 2 && v.all { it in 0f..1f }) Entry(v[0], v[1]) else null
            }
            return if (parsed.size in RANGE) AuraColors(parsed) else parse(DEFAULT)
        }
    }
}

/** Appearance settings, stored in the app's "ui" preferences (keys as on iOS). */
object Appearance {
    const val CUSTOM_INDEX = -1
    const val DEFAULT_GLOW = 0.6f

    private lateinit var prefs: android.content.SharedPreferences
    private val _style = MutableStateFlow(AppStyle.STANDARD)
    private val _mode = MutableStateFlow(AppearanceMode.SYSTEM)
    private val _theme = MutableStateFlow(0)
    private val _custom = MutableStateFlow(AuraColors.DEFAULT)
    private val _glow = MutableStateFlow(DEFAULT_GLOW)
    val style: StateFlow<AppStyle> = _style.asStateFlow()
    val mode: StateFlow<AppearanceMode> = _mode.asStateFlow()
    val theme: StateFlow<Int> = _theme.asStateFlow()
    val custom: StateFlow<String> = _custom.asStateFlow()
    /** How much of the aura shows through cards and bars, 0 (calm) to 1 (vivid, clear). */
    val glow: StateFlow<Float> = _glow.asStateFlow()

    fun init(context: Context) {
        if (::prefs.isInitialized) return
        prefs = context.getSharedPreferences("ui", 0)
        _style.value = runCatching { AppStyle.valueOf(prefs.getString("appearance.style", null)!!) }.getOrDefault(AppStyle.STANDARD)
        _mode.value = runCatching { AppearanceMode.valueOf(prefs.getString("appearance.mode", null)!!) }.getOrDefault(AppearanceMode.SYSTEM)
        _theme.value = prefs.getInt("appearance.auraTheme", 0)
        _custom.value = prefs.getString("appearance.auraCustom", null) ?: AuraColors.DEFAULT
        _glow.value = prefs.getFloat("appearance.auraGlow", DEFAULT_GLOW)
    }

    fun setStyle(v: AppStyle) { _style.value = v; prefs.edit().putString("appearance.style", v.name).apply() }
    fun setMode(v: AppearanceMode) { _mode.value = v; prefs.edit().putString("appearance.mode", v.name).apply() }
    fun setTheme(v: Int) { _theme.value = v; prefs.edit().putInt("appearance.auraTheme", v).apply() }
    fun setCustom(v: String) { _custom.value = v; prefs.edit().putString("appearance.auraCustom", v).apply() }
    fun setGlow(v: Float) { _glow.value = v; prefs.edit().putFloat("appearance.auraGlow", v).apply() }

    fun auraTheme(index: Int, custom: String): PresetTheme =
        if (index == CUSTOM_INDEX) PresetTheme.custom(AuraColors.parse(custom)) else PresetTheme.at(index.coerceIn(0, PresetTheme.all.lastIndex))
}

/** What the pages need to know about the look: dark or light, and the aura (null in the standard look). */
data class AppLook(val dark: Boolean, val aura: PresetTheme?, val glow: Float)

val LocalAppLook = staticCompositionLocalOf { AppLook(dark = false, aura = null, glow = Appearance.DEFAULT_GLOW) }

/** Dark or light as chosen in the app (system, dark or light). */
@Composable
fun isAppDark(): Boolean = LocalAppLook.current.dark

@Composable
fun rememberAppLook(): AppLook {
    val context = LocalContext.current
    Appearance.init(context.applicationContext) // once per process; later calls return at once
    val style by Appearance.style.collectAsState()
    val mode by Appearance.mode.collectAsState()
    val theme by Appearance.theme.collectAsState()
    val custom by Appearance.custom.collectAsState()
    val glow by Appearance.glow.collectAsState()
    val dark = when (mode) {
        AppearanceMode.SYSTEM -> isSystemInDarkTheme()
        AppearanceMode.DARK -> true
        AppearanceMode.LIGHT -> false
    }
    val aura = if (style == AppStyle.AURA) remember(theme, custom) { Appearance.auraTheme(theme, custom) } else null
    return AppLook(dark, aura, glow)
}

/**
 * Card and bar fill in the Aura look (iOS: AuraRows.pane): low glow gives nearly solid panes, high glow a faint
 * one the aura shines through. Dark: a darkening veil with a hint of white; light: milky frosted glass.
 */
fun auraPane(dark: Boolean, glow: Float): Color =
    // Even at full glow some darkening stays, so white and grey text keeps its contrast on bright aura colours.
    if (dark) Color.White.copy(alpha = 0.06f + 0.04f * glow).compositeOver(Color.Black.copy(alpha = 0.6f - 0.3f * glow))
    else Color.White.copy(alpha = 0.78f - 0.4f * glow)

/** Fill for cards and bars: the theme's container colour, or the translucent pane in the Aura look. */
@Composable
fun paneColor(standard: Color = androidx.compose.material3.MaterialTheme.colorScheme.surfaceContainer): Color {
    val look = LocalAppLook.current
    return if (look.aura != null) auraPane(look.dark, look.glow) else standard
}

/** True when the system asks for no animations (animator duration scale 0): the aura then stands still. */
@Composable
fun reduceMotion(): Boolean {
    val context = LocalContext.current
    return remember { Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }
}

/**
 * Full-screen aura behind the pages (iOS: AppAuraBackground): the blobs on a dark or light base with a veil for
 * legible text (dark: darkening, light: milky white). More glow, less veil.
 */
@Composable
fun AppAuraBackground(theme: PresetTheme, dark: Boolean, glow: Float, modifier: Modifier = Modifier.fillMaxSize()) {
    val t = if (reduceMotion()) 0.0 else blobTime()
    Canvas(modifier) {
        drawBlobs(theme, t, dark)
        drawRect(if (dark) Color.Black.copy(alpha = 0.5f - 0.2f * glow) else Color.White.copy(alpha = 0.62f - 0.3f * glow))
    }
}

/** Settings section "Appearance" (iOS: AppearanceSection): Standard or Aura, light/dark mode, aura colour and see-through. */
@OptIn(androidx.compose.material3.ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun AppearanceSection(title: Boolean = true) {
    val style by Appearance.style.collectAsState()
    val mode by Appearance.mode.collectAsState()
    val theme by Appearance.theme.collectAsState()
    val custom by Appearance.custom.collectAsState()
    val glow by Appearance.glow.collectAsState()
    var editing by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(false) }

    androidx.compose.foundation.layout.Column(verticalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(8.dp)) {
        Section(if (title) androidx.compose.ui.res.stringResource(io.github.janhurn9400.flyeq.R.string.appearance) else null) {
            androidx.compose.foundation.layout.Column(Modifier.padding(16.dp), verticalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(14.dp)) {
                Choice(listOf(AppStyle.STANDARD to io.github.janhurn9400.flyeq.R.string.style_standard, AppStyle.AURA to io.github.janhurn9400.flyeq.R.string.style_aura),
                    style, Appearance::setStyle)
                Choice(listOf(AppearanceMode.SYSTEM to io.github.janhurn9400.flyeq.R.string.mode_system, AppearanceMode.DARK to io.github.janhurn9400.flyeq.R.string.mode_dark,
                    AppearanceMode.LIGHT to io.github.janhurn9400.flyeq.R.string.mode_light), mode, Appearance::setMode)
                androidx.compose.animation.AnimatedVisibility(style == AppStyle.AURA, enter = expandIn(), exit = collapseOut()) {
                    androidx.compose.foundation.layout.Column(verticalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(10.dp)) {
                        androidx.compose.material3.Text(androidx.compose.ui.res.stringResource(io.github.janhurn9400.flyeq.R.string.aura_colour),
                            style = androidx.compose.material3.MaterialTheme.typography.titleSmall)
                        AuraThemePicker(theme, custom) { editing = true }
                        androidx.compose.material3.Text(androidx.compose.ui.res.stringResource(io.github.janhurn9400.flyeq.R.string.aura_glow),
                            style = androidx.compose.material3.MaterialTheme.typography.titleSmall)
                        androidx.compose.foundation.layout.Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                            androidx.compose.material3.Icon(androidx.compose.material.icons.Icons.Rounded.Circle, null, Modifier.size(10.dp),
                                tint = androidx.compose.material3.MaterialTheme.colorScheme.onSurfaceVariant)
                            ValueSlider(glow, Appearance::setGlow, Modifier.weight(1f).padding(horizontal = 10.dp))
                            androidx.compose.material3.Icon(androidx.compose.material.icons.Icons.Rounded.AutoAwesome, null, Modifier.size(18.dp),
                                tint = androidx.compose.material3.MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }
        }
        androidx.compose.material3.Text(
            androidx.compose.ui.res.stringResource(if (style == AppStyle.AURA) io.github.janhurn9400.flyeq.R.string.aura_footer else io.github.janhurn9400.flyeq.R.string.standard_footer),
            style = androidx.compose.material3.MaterialTheme.typography.bodySmall, color = androidx.compose.material3.MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(horizontal = 4.dp))
    }
    if (editing) AuraColorEditor(custom, Appearance::setCustom) { editing = false }
}

/** The aura colour dots plus the custom-colour dot (opens the editor via [onEdit]). Settings and setup. */
@Composable
fun AuraThemePicker(theme: Int, custom: String, onEdit: () -> Unit) {
    val haptics = androidx.compose.ui.platform.LocalHapticFeedback.current
    androidx.compose.foundation.layout.FlowRow(horizontalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(2.dp)) {
        PresetTheme.all.forEachIndexed { i, t ->
            ThemeDot(androidx.compose.ui.graphics.Brush.sweepGradient(listOf(t.colors[0], t.colors[2], t.colors[4], t.colors[8], t.colors[0])),
                androidx.compose.ui.res.stringResource(t.name), i == theme) {
                haptics.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.SegmentTick); Appearance.setTheme(i)
            }
        }
        val colors = AuraColors.parse(custom).entries.map { it.color }
        ThemeDot(androidx.compose.ui.graphics.Brush.sweepGradient(colors + colors[0]),
            androidx.compose.ui.res.stringResource(io.github.janhurn9400.flyeq.R.string.aura_custom_colours), theme == Appearance.CUSTOM_INDEX,
            icon = androidx.compose.material.icons.Icons.Rounded.Palette) {
            Appearance.setTheme(Appearance.CUSTOM_INDEX); onEdit()
        }
    }
}

/** A connected button group with one choice selected. */
@OptIn(androidx.compose.material3.ExperimentalMaterial3ExpressiveApi::class)
@Composable
internal fun <T> Choice(options: List<Pair<T, Int>>, selected: T, onPick: (T) -> Unit) {
    val haptics = androidx.compose.ui.platform.LocalHapticFeedback.current
    androidx.compose.foundation.layout.Row(Modifier.fillMaxWidth(),
        horizontalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(androidx.compose.material3.ButtonGroupDefaults.ConnectedSpaceBetween)) {
        options.forEachIndexed { i, (value, name) ->
            androidx.compose.material3.FilledTonalToggleButton(
                checked = value == selected, onCheckedChange = { haptics.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.SegmentTick); onPick(value) },
                shapes = when (i) {
                    0 -> androidx.compose.material3.ButtonGroupDefaults.connectedLeadingButtonShapes()
                    options.lastIndex -> androidx.compose.material3.ButtonGroupDefaults.connectedTrailingButtonShapes()
                    else -> androidx.compose.material3.ButtonGroupDefaults.connectedMiddleButtonShapes()
                },
                modifier = Modifier.weight(1f).semantics { role = androidx.compose.ui.semantics.Role.RadioButton },
            ) { androidx.compose.material3.Text(androidx.compose.ui.res.stringResource(name), maxLines = 1) }
        }
    }
}

@Composable
private fun ThemeDot(fill: androidx.compose.ui.graphics.Brush, label: String, selected: Boolean,
                     icon: androidx.compose.ui.graphics.vector.ImageVector? = null, onClick: () -> Unit) {
    val ring = androidx.compose.material3.MaterialTheme.colorScheme.onSurface
    androidx.compose.foundation.layout.Box(
        Modifier.size(36.dp).clip(androidx.compose.foundation.shape.CircleShape)
            .border(if (selected) 2.dp else 0.dp, if (selected) ring else Color.Transparent, androidx.compose.foundation.shape.CircleShape)
            .clickable(onClick = onClick)
            .semantics { this.selected = selected; contentDescription = label }
            .padding(5.dp).clip(androidx.compose.foundation.shape.CircleShape).background(fill),
        contentAlignment = androidx.compose.ui.Alignment.Center,
    ) {
        if (icon != null) androidx.compose.material3.Icon(icon, null, Modifier.size(14.dp), tint = Color.White)
    }
}

/** Dialog for the custom aura (iOS: AuraColorEditor): live preview, two or three colours, hue and saturation. */
@Composable
fun AuraColorEditor(stored: String, onChange: (String) -> Unit, onDismiss: () -> Unit) {
    val colors = AuraColors.parse(stored)
    var active by androidx.compose.runtime.remember { androidx.compose.runtime.mutableIntStateOf(0) }
    val i = active.coerceAtMost(colors.entries.lastIndex)
    fun update(e: AuraColors.Entry) = onChange(colors.copy(entries = colors.entries.toMutableList().also { it[i] = e }).stored)
    androidx.compose.material3.AlertDialog(
        onDismissRequest = onDismiss,
        title = { androidx.compose.material3.Text(androidx.compose.ui.res.stringResource(io.github.janhurn9400.flyeq.R.string.aura_custom_title)) },
        text = {
            androidx.compose.foundation.layout.Column(verticalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(12.dp)) {
                AppAuraBackground(PresetTheme.custom(colors), dark = true, glow = 1f,
                    modifier = Modifier.fillMaxWidth().height(110.dp).clip(androidx.compose.foundation.shape.RoundedCornerShape(18.dp)))
                androidx.compose.foundation.layout.Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                    colors.entries.forEachIndexed { n, e ->
                        ThemeDot(androidx.compose.ui.graphics.SolidColor(e.color),
                            androidx.compose.ui.res.stringResource(io.github.janhurn9400.flyeq.R.string.aura_colour_n, n + 1), n == i) { active = n }
                    }
                    androidx.compose.foundation.layout.Spacer(Modifier.weight(1f))
                    if (colors.entries.size < AuraColors.RANGE.last) {
                        FilledTonalIconButton(onClick = {
                            // A new colour opposite the first one, so it adds contrast right away.
                            val first = colors.entries[0]
                            onChange(colors.copy(entries = colors.entries + AuraColors.Entry((first.hue + 0.5f) % 1f, first.saturation)).stored)
                            active = colors.entries.size
                        }) { androidx.compose.material3.Icon(androidx.compose.material.icons.Icons.Rounded.Add,
                            androidx.compose.ui.res.stringResource(io.github.janhurn9400.flyeq.R.string.aura_add_colour)) }
                    } else {
                        FilledTonalIconButton(onClick = {
                            onChange(colors.copy(entries = colors.entries.dropLast(1)).stored)
                            active = active.coerceAtMost(colors.entries.size - 2)
                        }) { androidx.compose.material3.Icon(androidx.compose.material.icons.Icons.Rounded.Remove,
                            androidx.compose.ui.res.stringResource(io.github.janhurn9400.flyeq.R.string.aura_remove_colour)) }
                    }
                }
                val e = colors.entries[i]
                androidx.compose.material3.Text(androidx.compose.ui.res.stringResource(io.github.janhurn9400.flyeq.R.string.aura_hue),
                    style = androidx.compose.material3.MaterialTheme.typography.labelMedium)
                // The hue track shows the rainbow, so the slider reads as a colour picker.
                androidx.compose.foundation.layout.Box(contentAlignment = androidx.compose.ui.Alignment.Center) {
                    androidx.compose.foundation.layout.Box(Modifier.fillMaxWidth().padding(horizontal = 10.dp).height(8.dp)
                        .clip(androidx.compose.foundation.shape.RoundedCornerShape(4.dp))
                        .background(androidx.compose.ui.graphics.Brush.horizontalGradient((0..6).map { Color.hsv(it * 60f % 360f, 0.85f, 0.95f) })))
                    androidx.compose.material3.Slider(e.hue, { update(e.copy(hue = it)) },
                        colors = androidx.compose.material3.SliderDefaults.colors(thumbColor = e.color,
                            activeTrackColor = Color.Transparent, inactiveTrackColor = Color.Transparent))
                }
                androidx.compose.material3.Text(androidx.compose.ui.res.stringResource(io.github.janhurn9400.flyeq.R.string.aura_saturation),
                    style = androidx.compose.material3.MaterialTheme.typography.labelMedium)
                androidx.compose.material3.Slider(e.saturation, { update(e.copy(saturation = it)) }, valueRange = 0.25f..1f,
                    colors = androidx.compose.material3.SliderDefaults.colors(thumbColor = e.color, activeTrackColor = e.color))
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) {
            androidx.compose.material3.Text(androidx.compose.ui.res.stringResource(io.github.janhurn9400.flyeq.R.string.done)) } },
        dismissButton = { TextButton(onClick = { onChange(AuraColors.DEFAULT); active = 0 }) {
            androidx.compose.material3.Text(androidx.compose.ui.res.stringResource(io.github.janhurn9400.flyeq.R.string.reset)) } },
    )
}

/**
 * Aura look: what scrolls under the top bar fades out instead of disappearing behind a block with a hard edge (in the
 * standard look the bar takes Material's scrolled colour). [top] = where the bar ends inside this list.
 */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
fun Modifier.fadesUnderBar(scroll: androidx.compose.material3.TopAppBarScrollBehavior, top: androidx.compose.ui.unit.Dp = 0.dp): Modifier {
    if (LocalAppLook.current.aura == null) return this
    val under by remember(scroll) { androidx.compose.runtime.derivedStateOf { scroll.state.overlappedFraction > 0.01f } }
    val fade by androidx.compose.animation.core.animateFloatAsState(if (under) 1f else 0f,
        androidx.compose.material3.MaterialTheme.motionScheme.defaultEffectsSpec(), label = "bar fade")
    // Offscreen only while something fades: the mask must not cut into the aura behind the list.
    return graphicsLayer { compositingStrategy = if (fade > 0f) CompositingStrategy.Offscreen else CompositingStrategy.Auto }
        .drawWithContent {
            drawContent()
            if (fade > 0f) {
                val start = top.toPx()
                val hidden = Color.Black.copy(alpha = 1f - fade)
                if (start > 0f) drawRect(hidden, size = size.copy(height = start), blendMode = BlendMode.DstIn)
                val end = start + 28.dp.toPx()
                drawRect(Brush.verticalGradient(listOf(hidden, Color.Black), start, end), Offset(0f, start),
                    size.copy(height = end - start), blendMode = BlendMode.DstIn)
            }
        }
}

/** Top bar colours: default, or see-through in the Aura look, where the content fades out below it ([fadesUnderBar]). */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
fun barColors(): androidx.compose.material3.TopAppBarColors {
    val look = LocalAppLook.current
    return if (look.aura == null) androidx.compose.material3.TopAppBarDefaults.topAppBarColors()
    else androidx.compose.material3.TopAppBarDefaults.topAppBarColors(containerColor = Color.Transparent,
        scrolledContainerColor = Color.Transparent)
}
