package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.adaptive.ExperimentalMaterial3AdaptiveApi
import androidx.compose.material3.adaptive.currentWindowDpSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.popup.BatteryPopups
import io.github.janhurn9400.flyeq.popup.PopupContent
import io.github.janhurn9400.flyeq.popup.PopupGrid
import io.github.janhurn9400.flyeq.popup.PopupTheme
import io.github.janhurn9400.flyeq.race.PopupEntrance
import io.github.janhurn9400.flyeq.race.PopupEntrance.From
import io.github.janhurn9400.flyeq.race.PopupEntrance.Preset
import io.github.janhurn9400.flyeq.race.PopupLayout
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

/** How the picture on the pop-up comes in: a ready-made way, or its values by hand. It plays again after every change. */
@Composable
internal fun EntranceSheet(now: PopupEntrance, content: PopupContent, look: BatteryPopups.Look, onDone: (PopupEntrance) -> Unit) {
    var entrance by remember { mutableStateOf(now) }
    TaskSheet({ onDone(entrance) }) { _, close -> Editor(entrance, { entrance = it }, content, look, close) }
}

@OptIn(ExperimentalLayoutApi::class, ExperimentalMaterial3ExpressiveApi::class, ExperimentalMaterial3AdaptiveApi::class)
@Composable
private fun Editor(e: PopupEntrance, onChange: (PopupEntrance) -> Unit, content: PopupContent, look: BatteryPopups.Look, close: () -> Unit) {
    val motion = MaterialTheme.motionScheme
    var own by remember { mutableStateOf(e.preset == null) }
    var round by remember { mutableIntStateOf(0) }
    var shown by remember { mutableStateOf(false) }
    LaunchedEffect(round) { shown = false; delay(if (round == 0) 400 else 200); shown = true }
    fun play() { round++ }
    fun set(next: PopupEntrance) { onChange(next); play() }

    val preview = @Composable {
        PopupTheme(look) {
            PopupGrid(PopupLayout(3, listOf(PopupLayout.Item(PopupLayout.Widget.PICTURE, 0, 0, PopupLayout.Size(4, 3))), entrance = e), content, shown)
        }
    }
    val buttons = @Composable {
        ActionGroup({ m -> FilledTonalButton(onClick = ::play, modifier = m) { ButtonLabel(stringResource(R.string.entrance_play)) } },
            { m -> Button(onClick = close, modifier = m) { ButtonLabel(stringResource(R.string.done)) } })
    }
    // Only the values scroll: the picture and the buttons stay in sight.
    val values = @Composable { modifier: Modifier ->
        Column(modifier.verticalScroll(rememberScrollState())) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                for (p in Preset.entries) Choice(!own && e == p.entrance, stringResource(p.title())) { own = false; set(p.entrance) }
                Choice(own, stringResource(R.string.entrance_own), tune = true) { own = !own || e.preset == null }
            }
            AnimatedVisibility(own, enter = expandVertically(motion.defaultSpatialSpec()) + fadeIn(motion.defaultEffectsSpec()),
                exit = shrinkVertically(motion.defaultSpatialSpec()) + fadeOut(motion.fastEffectsSpec())) {
                Column(Modifier.padding(top = 8.dp), Arrangement.spacedBy(12.dp)) {
                    Text(stringResource(R.string.entrance_from), style = MaterialTheme.typography.titleSmall)
                    ConnectedChoice(listOf(R.string.entrance_top, R.string.entrance_bottom, R.string.entrance_side, R.string.entrance_middle).map { stringResource(it) },
                        e.from.ordinal, Modifier.fillMaxWidth()) { set(e.copy(from = From.entries[it])) }
                    Value(R.string.entrance_turn, stringResource(R.string.entrance_degrees, e.turn), e.turn, PopupEntrance.TURNS, 15, ::play) { onChange(e.copy(turn = it)) }
                    Value(R.string.entrance_tilt, stringResource(R.string.entrance_degrees, e.tilt), e.tilt, PopupEntrance.TILTS, 5, ::play) { onChange(e.copy(tilt = it)) }
                    Value(R.string.entrance_size, stringResource(R.string.popup_level, e.size), e.size, PopupEntrance.SIZES, 5, ::play) { onChange(e.copy(size = it)) }
                    Value(R.string.entrance_swing, stringResource(R.string.popup_level, e.swing), e.swing, PopupEntrance.SWINGS, 5, ::play) { onChange(e.copy(swing = it)) }
                    Value(R.string.entrance_time, stringResource(R.string.entrance_seconds, e.tenths / 10f), e.tenths, PopupEntrance.TENTHS, 2, ::play) { onChange(e.copy(tenths = it)) }
                    if (content.headphones) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        val name = stringResource(R.string.entrance_folded)
                        Text(name, Modifier.weight(1f), style = MaterialTheme.typography.titleSmall)
                        Switch(e.folded, { set(e.copy(folded = it)) }, Modifier.semantics { contentDescription = name })
                    }
                }
            }
        }
    }

    val window = currentWindowDpSize()
    Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = 24.dp).padding(bottom = 16.dp), Arrangement.spacedBy(12.dp)) {
        Text(stringResource(R.string.popup_entrance), style = MaterialTheme.typography.headlineSmall)
        // On a wide and low window (unfolded, on its side) there is no room for everything on top of each other.
        if (window.width >= 600.dp && window.height < 800.dp) Row(Modifier.weight(1f, fill = false), Arrangement.spacedBy(20.dp)) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(12.dp)) { preview(); buttons() }
            values(Modifier.weight(1f))
        } else {
            preview()
            values(Modifier.weight(1f, fill = false))
            buttons()
        }
    }
}

@Composable
private fun Choice(on: Boolean, name: String, tune: Boolean = false, onClick: () -> Unit) = FilterChip(on, onClick, { Text(name) },
    leadingIcon = if (tune || on) ({ Icon(if (tune) Icons.Rounded.Tune else Icons.Rounded.Check, null, Modifier.size(18.dp)) }) else null)

@Composable
private fun Value(title: Int, value: String, now: Int, range: IntRange, step: Int, done: () -> Unit, change: (Int) -> Unit) = Column {
    val name = stringResource(title)
    Row {
        Text(name, Modifier.weight(1f), style = MaterialTheme.typography.titleSmall)
        Text(value, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    ValueSlider(now.toFloat(), { v -> ((v / step).roundToInt() * step).coerceIn(range).let { if (it != now) change(it) } },
        Modifier.semantics { contentDescription = name; stateDescription = value }, valueRange = range.first.toFloat()..range.last.toFloat(), onValueChangeFinished = done)
}

private fun Preset.title() = when (this) {
    Preset.UNFOLD -> R.string.entrance_unfold
    Preset.TURN -> R.string.entrance_full_turn
    Preset.LAND -> R.string.entrance_land
    Preset.RISE -> R.string.entrance_rise
    Preset.SWING -> R.string.entrance_glide
    Preset.CALM -> R.string.entrance_calm
    Preset.NONE -> R.string.entrance_none
}
