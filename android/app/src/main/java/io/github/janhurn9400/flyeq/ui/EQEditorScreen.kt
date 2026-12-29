package io.github.janhurn9400.flyeq.ui

import androidx.compose.foundation.layout.Spacer
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material.icons.rounded.RestartAlt
import androidx.compose.material.icons.rounded.Sensors
import androidx.compose.material.icons.rounded.UnfoldMore
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonGroupDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.ToggleButton
import androidx.compose.material3.ToggleButtonDefaults
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.edit
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.AirohaPEQ
import io.github.janhurn9400.flyeq.race.BandText
import io.github.janhurn9400.flyeq.race.CustomEQ
import io.github.janhurn9400.flyeq.race.EQChange
import io.github.janhurn9400.flyeq.race.EQMode
import io.github.janhurn9400.flyeq.race.EQPreset
import io.github.janhurn9400.flyeq.race.GraphicEQ
import io.github.janhurn9400.flyeq.race.PEQBand
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.roundToInt

internal val toneNames = listOf(R.string.tone_bass, R.string.tone_mid, R.string.tone_treble)
/** The controls of "Find my sound" ([io.github.janhurn9400.flyeq.race.SoundAxes]). */
internal val soundNames = listOf(R.string.tone_bass, R.string.tone_vocals, R.string.tone_treble)
private val toneRanges = listOf("20–250 Hz", "250 Hz–4 kHz", "4–16 kHz")
private val toneDetails = listOf(R.string.tone_bass_detail, R.string.tone_mid_detail, R.string.tone_treble_detail)
private val regions = listOf(R.string.region_sub, R.string.region_sub, R.string.region_bass, R.string.region_low_mid,
    R.string.region_low_mid, R.string.region_mid, R.string.region_presence, R.string.region_presence,
    R.string.region_brilliance, R.string.region_brilliance)
private val regionDetails = mapOf(
    R.string.region_sub to R.string.region_sub_detail, R.string.region_bass to R.string.region_bass_detail,
    R.string.region_low_mid to R.string.region_low_mid_detail, R.string.region_mid to R.string.region_mid_detail,
    R.string.region_presence to R.string.region_presence_detail, R.string.region_brilliance to R.string.region_brilliance_detail,
)

private fun EQMode.title() = when (this) {
    EQMode.BASIC -> R.string.mode_basic
    EQMode.GRAPHIC -> R.string.mode_graphic
    EQMode.PARAMETRIC -> R.string.mode_parametric
}

private fun EQMode.summary() = when (this) {
    EQMode.BASIC -> R.string.mode_basic_summary
    EQMode.GRAPHIC -> R.string.mode_graphic_summary
    EQMode.PARAMETRIC -> R.string.mode_parametric_summary
}

/** Editor for one custom EQ. Every change is stored and, while the curve is active, sent live. */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun EQEditorScreen(model: AppModel, id: String, onBack: () -> Unit, onShare: (String) -> Unit, onFindSound: () -> Unit = {}, onDescribe: (String, EQChange?) -> Unit = { _, _ -> }) {
    val list by model.customEQs.collectAsStateWithLifecycle()
    val active by model.activeCustomID.collectAsStateWithLifecycle()
    val buds by model.buds.collectAsStateWithLifecycle()
    val stored = list.firstOrNull { it.id == id }
    // A new EQ nobody touched is dropped as its editor closes: the page still shows it while it slides away.
    var last by remember { mutableStateOf(stored) }
    if (stored != null && stored != last) last = stored
    val eq = stored ?: last.takeIf { model.discardedDraft == id }
    var renaming by remember { mutableStateOf(false) }
    var pendingMode by remember { mutableStateOf<EQMode?>(null) }
    /** An EQ from "Find my sound" opens on its result; this switches to the normal controls. */
    var adjusting by remember { mutableStateOf(false) }

    LaunchedEffect(id) { if (model.activeCustomID.value != id) model.applyCustom(id) }

    // The bar lifts (takes the pane colour) once the editor scrolls under it.
    val scroll = TopAppBarDefaults.pinnedScrollBehavior()
    // Half open on the table: the curve stands in the upper half, everything to touch lies in the lower one.
    val fold = LocalFoldLayout.current
    var band by rememberSaveable { mutableIntStateOf(0) }
    Scaffold(
        // On the table nothing scrolls under the bar.
        modifier = if (fold.tabletop) Modifier else Modifier.nestedScroll(scroll.nestedScrollConnection),
        topBar = {
            TopAppBar(
                colors = barColors(),
                scrollBehavior = scroll,
                title = {
                    Row(Modifier.clickable(enabled = eq != null) { renaming = true }, verticalAlignment = Alignment.CenterVertically) {
                        Text(eq?.name ?: "", maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                        Icon(Icons.Rounded.Edit, stringResource(R.string.rename), Modifier.padding(start = 8.dp).size(18.dp),
                            tint = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                },
                navigationIcon = { BackButton(onBack) },
                actions = {
                    if (active == id && AppModel.canWrite(buds)) {
                        Row(Modifier.padding(end = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Rounded.Sensors, null, Modifier.size(18.dp), tint = AppColor.good)
                            Text(stringResource(R.string.live), style = MaterialTheme.typography.labelLarge, color = AppColor.good,
                                modifier = Modifier.padding(start = 4.dp))
                        }
                    }
                    if (eq != null) IconButton(onClick = { onShare(id) }) { Icon(Icons.Rounded.Share, stringResource(R.string.share)) }
                },
            )
        },
    ) { padding ->
        if (eq == null) {
            Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.Center) {
                Text(stringResource(R.string.eq_not_found), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            return@Scaffold
        }
        Column(Modifier.fillMaxSize().padding(padding)) {
        if (fold.tabletop) {
            val parametric = eq.mode == EQMode.PARAMETRIC && (eq.found == null || adjusting)
            Box(Modifier.fillMaxWidth().height((fold.first - padding.calculateTopPadding()).coerceAtLeast(120.dp)).padding(16.dp, 4.dp, 16.dp, 16.dp)) {
                EditorCard {
                    EQGraph(eq.bands, Modifier.fillMaxSize().padding(8.dp), editable = parametric, selected = if (parametric) band.coerceIn(0, eq.bands.lastIndex.coerceAtLeast(0)) else -1,
                        onSelect = { band = it }, onChange = { i, b -> model.updateBand(eq, i, b) })
                }
            }
            Spacer(Modifier.height(fold.hinge))
        }
        Column(
            Modifier.fillMaxSize().fadesUnderBar(scroll).verticalScroll(rememberScrollState()).padding(16.dp, if (fold.tabletop) 16.dp else 4.dp, 16.dp, 32.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            val found = eq.found
            if (found != null) FoundTabs(adjusting) { adjusting = it }
            val motion = MaterialTheme.motionScheme
            // Result and controls are siblings: they fade through while the height follows with a spring.
            AnimatedContent(targetState = found != null && !adjusting, label = "found", transitionSpec = {
                fadeThrough(motion) using androidx.compose.animation.SizeTransform(clip = false) { _, _ -> motion.defaultSpatialSpec() }
            }) { showResult ->
                if (showResult && found != null) FoundSoundPage(model, eq, found, onFindSound)
                else Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                val about = @Composable {
                    // The list stays composed while it closes, with the changes it had.
                    val log = eq.changes
                    var lastLog by remember { mutableStateOf(log) }
                    if (log != null && log != lastLog) lastLog = log
                    // One item for both: the gap closes together with the list, without a jump at the end.
                    Column {
                        DescribeButton(eq) { onDescribe(id, null) }
                        AnimatedVisibility(log != null, enter = expandIn(), exit = collapseOut()) {
                            Box(Modifier.padding(top = 16.dp)) {
                                (log ?: lastLog)?.let { DescribedChangesCard(model, eq, it, closing = log == null) { change -> onDescribe(id, change) } }
                            }
                        }
                    }
                    BasePicker(model, eq, buds)
                }
                val controls = @Composable {
                    ModePicker(eq.mode) { target ->
                        if (target == eq.mode) return@ModePicker
                        if (eq.switchIsLossless(target)) model.updateCustom(eq.withMode(target)) else pendingMode = target
                    }
                    CleanBassNote(model, eq.bands, eq.base)
                    BesShareNote(model, eq.id)
                    // Simple, 10 bands and parametric are siblings: they fade through while the height follows with a spring.
                    val scheme = MaterialTheme.motionScheme
                    AnimatedContent(targetState = eq.mode, label = "mode", transitionSpec = {
                        fadeThrough(scheme) using androidx.compose.animation.SizeTransform(clip = false) { _, _ -> scheme.defaultSpatialSpec() }
                    }) { mode ->
                        when (mode) {
                            EQMode.BASIC -> BasicEditor(model, eq)
                            EQMode.GRAPHIC -> GraphicEditor(model, eq)
                            EQMode.PARAMETRIC -> ParametricEditor(model, eq, band) { band = it }
                        }
                    }
                    // Parametric has its own button beside + and −, as on iOS.
                    AnimatedVisibility(eq.mode != EQMode.PARAMETRIC, enter = expandIn(), exit = collapseOut()) { ResetRow(model, eq, buds) }
                }
                // On the table the controls come first, right below the fold.
                if (fold.tabletop) { controls(); about() } else { about(); controls() }
                }
            }
        }
        }
    }

    if (renaming && eq != null) {
        var text by remember { mutableStateOf(eq.name) }
        AlertDialog(
            onDismissRequest = { renaming = false },
            title = { Text(stringResource(R.string.rename)) },
            text = {
                OutlinedTextField(text, { text = it.take(AppModel.MAX_NAME_LENGTH) }, label = { Text(stringResource(R.string.name)) }, singleLine = true)
            },
            confirmButton = {
                TextButton(onClick = {
                    if (text.isNotBlank()) model.renameCustom(id, text.trim())
                    renaming = false
                }) { Text(stringResource(R.string.ok)) }
            },
            dismissButton = { TextButton(onClick = { renaming = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
    pendingMode?.let { target ->
        AlertDialog(
            onDismissRequest = { pendingMode = null },
            title = { Text(stringResource(R.string.switch_mode_title, stringResource(target.title()))) },
            text = { Text(stringResource(if (target == EQMode.BASIC) R.string.switch_basic_msg else R.string.switch_graphic_msg)) },
            confirmButton = {
                TextButton(onClick = {
                    eq?.let { model.updateCustom(it.withMode(target)) }
                    pendingMode = null
                }) { Text(stringResource(R.string.switch_mode)) }
            },
            dismissButton = { TextButton(onClick = { pendingMode = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

@Composable
fun BackButton(onBack: () -> Unit) {
    IconButton(onClick = onBack) {
        Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.back))
    }
}

@Composable
private fun EditorCard(content: @Composable () -> Unit) {
    Card(shape = cardShape, colors = CardDefaults.cardColors(containerColor = paneColor()), modifier = Modifier.fillMaxWidth()) {
        content()
    }
}

/** The factory tuning the curve builds on. The controls change the sound relative to it. */
@Composable
private fun BasePicker(model: AppModel, eq: CustomEQ, buds: io.github.janhurn9400.flyeq.race.BudsState) {
    var open by remember { mutableStateOf(false) }
    EditorCard {
        Row(Modifier.fillMaxWidth().clickable { open = true }.padding(16.dp, 12.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(stringResource(R.string.base), style = MaterialTheme.typography.titleSmall)
                Text(stringResource(if (eq.base == null) R.string.base_flat_detail else R.string.base_detail),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Box {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    eq.base?.let { Icon(it.icon(), null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.primary) }
                    Text(eq.base?.let { model.presetName(it, buds) } ?: stringResource(R.string.base_flat).substringBefore(" ("),
                        style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.padding(start = 6.dp))
                    Icon(Icons.Rounded.UnfoldMore, null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.primary)
                }
                ExpressiveMenu(open, { open = false }, listOf(
                    AppModel.availablePresets(buds).map { p ->
                        MenuAction(model.presetName(p, buds), p.icon(), selected = eq.base == p) { model.updateCustom(eq.copy(base = p)) }
                    },
                    listOf(MenuAction(stringResource(R.string.base_flat), Icons.Rounded.Remove, selected = eq.base == null) {
                        model.updateCustom(eq.copy(base = null))
                    }),
                ))
            }
        }
    }
}

/** Result or controls, for an EQ from "Find my sound". */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun FoundTabs(adjusting: Boolean, onPick: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(ButtonGroupDefaults.ConnectedSpaceBetween)) {
        listOf(false to R.string.found_tab_result, true to R.string.found_tab_adjust).forEachIndexed { i, (adjust, label) ->
            ToggleButton(
                checked = adjusting == adjust,
                onCheckedChange = { onPick(adjust) },
                shapes = if (i == 0) ButtonGroupDefaults.connectedLeadingButtonShapes() else ButtonGroupDefaults.connectedTrailingButtonShapes(),
                colors = ToggleButtonDefaults.colors(
                    containerColor = MaterialTheme.colorScheme.surfaceContainerHighest,
                    contentColor = MaterialTheme.colorScheme.onSurfaceVariant,
                ),
                modifier = Modifier.weight(1f),
            ) {
                Icon(if (adjust) Icons.Rounded.Tune else Icons.Rounded.LibraryMusic, null, Modifier.size(18.dp))
                Text(stringResource(label), Modifier.padding(start = 8.dp), maxLines = 1)
            }
        }
    }
}

/** Simple, 10-band or parametric as a connected button group. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun ModePicker(mode: EQMode, onPick: (EQMode) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(ButtonGroupDefaults.ConnectedSpaceBetween)) {
            EQMode.entries.forEachIndexed { i, m ->
                ToggleButton(
                    checked = mode == m,
                    onCheckedChange = { onPick(m) },
                    shapes = when (i) {
                        0 -> ButtonGroupDefaults.connectedLeadingButtonShapes()
                        EQMode.entries.lastIndex -> ButtonGroupDefaults.connectedTrailingButtonShapes()
                        else -> ButtonGroupDefaults.connectedMiddleButtonShapes()
                    },
                    colors = ToggleButtonDefaults.colors(
                        containerColor = MaterialTheme.colorScheme.surfaceContainerHighest,
                        contentColor = MaterialTheme.colorScheme.onSurfaceVariant,
                    ),
                    modifier = Modifier.weight(1f),
                ) { Text(stringResource(m.title()), maxLines = 1) }
            }
        }
        SwapText(stringResource(mode.summary()), mode, Modifier.padding(horizontal = 4.dp))
    }
}

@Composable
private fun Explanation(text: String?) {
    Row(Modifier.padding(horizontal = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(if (text == null) Icons.Rounded.Info else Icons.Rounded.GraphicEq, null, Modifier.size(16.dp),
            tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(text ?: stringResource(R.string.hint_move), style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** Bass, mids, treble: as the morphing shape (default) or as three sliders. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun BasicEditor(model: AppModel, eq: CustomEQ) {
    val context = LocalContext.current
    val prefs = remember { context.getSharedPreferences("ui", 0) }
    var shape by remember { mutableStateOf(prefs.getBoolean("simpleShape", true)) }
    var focused by rememberSaveable { mutableStateOf<Int?>(null) }
    val names = toneNames.map { stringResource(it) }

    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        if (!LocalFoldLayout.current.tabletop) EditorCard { EQGraph(eq.bands, Modifier.fillMaxWidth().height(if (shape) 72.dp else 130.dp).padding(8.dp)) }
        if (shape) {
            ToneBlob(eq.tone, names, onChange = { gains ->
                var c = eq
                gains.forEachIndexed { i, g -> c = c.withTone(i, g) }
                model.updateCustom(c)
            }, onFocus = { focused = it }, modifier = Modifier.padding(vertical = 4.dp))
            if (io.github.janhurn9400.flyeq.BuildConfig.DEBUG && !io.github.janhurn9400.flyeq.DemoMode.screenshots) GlassTuningPanel()
        } else {
            EditorCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    (0 until 3).forEach { i -> ToneSlider(eq, i, names[i], model) { focused = i } }
                }
            }
        }
        Explanation(focused?.let { "${names[it]} · ${toneRanges[it]}: ${stringResource(toneDetails[it])}" }
            ?: if (shape) stringResource(R.string.shape_hint) else null)
        Row(horizontalArrangement = Arrangement.spacedBy(ButtonGroupDefaults.ConnectedSpaceBetween)) {
            listOf(true to R.string.view_shape, false to R.string.view_sliders).forEachIndexed { i, (value, label) ->
                ToggleButton(
                    checked = shape == value,
                    onCheckedChange = { shape = value; prefs.edit { putBoolean("simpleShape", value) } },
                    shapes = if (i == 0) ButtonGroupDefaults.connectedLeadingButtonShapes() else ButtonGroupDefaults.connectedTrailingButtonShapes(),
                    colors = ToggleButtonDefaults.colors(
                        containerColor = MaterialTheme.colorScheme.surfaceContainerHighest,
                        contentColor = MaterialTheme.colorScheme.onSurfaceVariant,
                    ),
                ) { Text(stringResource(label)) }
            }
        }
    }
}

@Composable
private fun ToneSlider(eq: CustomEQ, i: Int, name: String, model: AppModel, onFocus: () -> Unit) {
    val gain = eq.tone.getOrNull(i) ?: 0.0
    Column {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(name, style = MaterialTheme.typography.titleSmall)
            Text(toneRanges[i], style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(start = 8.dp).weight(1f))
            Text(dbText(gain), style = MaterialTheme.typography.labelLarge)
        }
        ValueSlider(
            value = gain.toFloat(),
            onValueChange = { v ->
                onFocus()
                val g = v.roundToInt().toDouble()
                if (g != gain) model.updateCustom(eq.withTone(i, g))
            },
            valueRange = -6f..6f,
            steps = 11,
        )
    }
}

private fun dbText(g: Double): String {
    val n = g.roundToInt()
    return if (n == 0) "0 dB" else "${if (n > 0) "+" else "−"}${kotlin.math.abs(n)} dB"
}

@Composable
private fun GraphicEditor(model: AppModel, eq: CustomEQ) {
    var focused by rememberSaveable { mutableStateOf<Int?>(null) }
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        if (!LocalFoldLayout.current.tabletop) EditorCard { EQGraph(eq.bands, Modifier.fillMaxWidth().height(130.dp).padding(8.dp)) }
        EditorCard {
            Box(Modifier.padding(vertical = 14.dp, horizontal = 4.dp)) {
                GraphicSliders(eq.bands.map { it.gain }, onChange = { i, g ->
                    model.updateCustom(eq.copy(bands = eq.bands.toMutableList().also { it[i] = it[i].copy(gain = g) }))
                }, onFocus = { focused = it })
            }
        }
        val region = focused?.let { regions[it] }
        Explanation(focused?.let { "${GraphicEQ.labels[it]} Hz · ${stringResource(region!!)}: ${stringResource(regionDetails.getValue(region))}" })
    }
}

private fun AppModel.updateBand(eq: CustomEQ, i: Int, b: PEQBand) {
    if (i !in eq.bands.indices) return // removed while it was still being dragged
    updateCustom(eq.copy(bands = eq.bands.toMutableList().also { it[i] = b.clamped }))
}

@Composable
private fun ParametricEditor(model: AppModel, eq: CustomEQ, band: Int, onSelect: (Int) -> Unit) {
    val selected = band.coerceIn(0, eq.bands.lastIndex.coerceAtLeast(0))
    fun update(i: Int, b: PEQBand) = model.updateBand(eq, i, b)

    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        if (!LocalFoldLayout.current.tabletop) EditorCard {
            EQGraph(eq.bands, Modifier.fillMaxWidth().height(240.dp).padding(8.dp), editable = true, selected = selected,
                onSelect = onSelect, onChange = ::update)
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            LazyRow(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                itemsIndexed(eq.bands) { i, _ ->
                    ToggleButton(
                        checked = i == selected,
                        onCheckedChange = { onSelect(i) },
                        colors = ToggleButtonDefaults.colors(
                            containerColor = MaterialTheme.colorScheme.surfaceContainerHighest,
                            contentColor = MaterialTheme.colorScheme.onSurfaceVariant,
                        ),
                        contentPadding = PaddingValues(horizontal = 14.dp),
                    ) { Text("${i + 1}") }
                }
            }
            FilledTonalIconButton(
                onClick = {
                    model.updateCustom(eq.copy(bands = eq.bands + CustomEQ.nextBand(eq.bands)))
                    onSelect(eq.bands.size)
                },
                enabled = eq.bands.size < AirohaPEQ.MAX_BANDS,
            ) { Icon(Icons.Rounded.Add, stringResource(R.string.add_band)) }
            FilledTonalIconButton(
                onClick = {
                    model.updateCustom(eq.copy(bands = eq.bands.filterIndexed { i, _ -> i != selected }))
                    onSelect((selected - 1).coerceAtLeast(0))
                },
                enabled = eq.bands.size > 1,
            ) { Icon(Icons.Rounded.Remove, stringResource(R.string.remove_band)) }
            FilledTonalIconButton(
                onClick = { model.updateCustom(eq.copy(bands = eq.bands.map { it.copy(gain = 0.0) })) },
                enabled = eq.bands.any { it.gain != 0.0 },
            ) { Icon(Icons.Rounded.RestartAlt, stringResource(R.string.all_0db)) }
        }
        val bandOn = stringResource(R.string.band_on)
        eq.bands.getOrNull(selected)?.let { band ->
            EditorCard {
                Column(Modifier.padding(16.dp).animateContentSize(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(stringResource(R.string.band_n, selected + 1), style = MaterialTheme.typography.titleSmall,
                            color = MaterialTheme.colorScheme.primary, modifier = Modifier.weight(1f))
                        // A switched-off band stays in the list and adds nothing to the curve.
                        Switch(checked = band.enabled, onCheckedChange = { update(selected, band.copy(enabled = it)) },
                            modifier = Modifier.semantics { contentDescription = bandOn })
                    }
                    // Shelves are drawn and fitted into peaking bands before sending: the buds only play peaking bands.
                    val kinds = listOf(PEQBand.Kind.PEAKING to R.string.band_filter_peak, PEQBand.Kind.LOW_SHELF to R.string.band_filter_low_shelf,
                        PEQBand.Kind.HIGH_SHELF to R.string.band_filter_high_shelf)
                    ConnectedChoice(kinds.map { stringResource(it.second) }, kinds.indexOfFirst { it.first == band.kind },
                        Modifier.padding(vertical = 4.dp)) { update(selected, band.copy(kind = kinds[it].first)) }
                    LabeledSlider(stringResource(R.string.frequency), BandText.frequency(band.frequency),
                        log10(band.frequency).toFloat(), log10(AirohaPEQ.FREQUENCY_MIN).toFloat()..log10(AirohaPEQ.FREQUENCY_MAX).toFloat()) { v ->
                        val f = 10.0.pow(v.toDouble())
                        update(selected, band.copy(frequency = if (f >= 1000) (f / 10).roundToInt() * 10.0 else f.roundToInt().toDouble()))
                    }
                    LabeledSlider(stringResource(R.string.gain), BandText.gain(band.gain), band.gain.toFloat(),
                        AirohaPEQ.GAIN_MIN.toFloat()..AirohaPEQ.GAIN_MAX.toFloat()) { v ->
                        update(selected, band.copy(gain = (v * 10).roundToInt() / 10.0))
                    }
                    LabeledSlider(stringResource(R.string.q_width), "Q %.2f".format(band.q), log10(band.q).toFloat(),
                        log10(AirohaPEQ.Q_MIN).toFloat()..log10(AirohaPEQ.Q_MAX).toFloat()) { v ->
                        update(selected, band.copy(q = (10.0.pow(v.toDouble()) * 100).roundToInt() / 100.0))
                    }
                }
            }
        }
        Text(stringResource(R.string.parametric_footer), style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(horizontal = 4.dp))
    }
}

@Composable
private fun LabeledSlider(title: String, value: String, position: Float, range: ClosedFloatingPointRange<Float>, onChange: (Float) -> Unit) {
    Column {
        Row {
            Text(title, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
            Text(value, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        ValueSlider(value = position.coerceIn(range), onValueChange = onChange, valueRange = range)
    }
}

/** What the changes refer to, and the way back to 0 dB. */
@Composable
private fun ResetRow(model: AppModel, eq: CustomEQ, buds: io.github.janhurn9400.flyeq.race.BudsState) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(eq.base?.let { stringResource(R.string.changes_vs, model.presetName(it, buds)) } ?: stringResource(R.string.no_base),
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.weight(1f).padding(start = 4.dp))
        OutlinedButton(onClick = { model.updateCustom(eq.reset()) }, enabled = eq.bands.any { it.gain != 0.0 }) {
            Icon(Icons.Rounded.RestartAlt, null, Modifier.size(18.dp))
            Text(stringResource(R.string.reset_0db), Modifier.padding(start = 6.dp))
        }
    }
}
