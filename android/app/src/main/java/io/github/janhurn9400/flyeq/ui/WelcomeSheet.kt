package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.adaptive.ExperimentalMaterial3AdaptiveApi
import androidx.compose.material3.adaptive.currentWindowDpSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.popup.BatteryPopups
import io.github.janhurn9400.flyeq.popup.LocalEntrance
import io.github.janhurn9400.flyeq.popup.LocalFilled
import io.github.janhurn9400.flyeq.popup.rememberArrival
import io.github.janhurn9400.flyeq.race.HeadsetColor
import io.github.janhurn9400.flyeq.race.PopupEntrance
import io.github.janhurn9400.flyeq.ui.model.BudsModel
import io.github.janhurn9400.flyeq.ui.model.CaseScene
import io.github.janhurn9400.flyeq.ui.model.ModelPicture
import io.github.janhurn9400.flyeq.ui.model.ScenePicture
import io.github.janhurn9400.flyeq.ui.model.fadesAtEdges
import kotlinx.coroutines.delay

/**
 * Earbuds FlyEQ sees for the first time, once: headphones come out of their case, earbuds turn in, with the name above
 * them. "Not Now" leaves the card on the overview. A pair that may be a known one gets only that card, it asks first.
 */
@Composable
fun WelcomeSheet(model: AppModel) {
    val new by model.newEarbuds.collectAsStateWithLifecycle()
    var shown by remember { mutableStateOf<AppModel.NewEarbuds?>(null) }
    LaunchedEffect(new) { new?.let { if (it.suggestion == null && !model.wasWelcomed(it)) shown = it } }
    val n = shown ?: return
    key(n.linkID) {
        var name by rememberSaveable { mutableStateOf(model.suggestedName(n)) }
        var add by remember { mutableStateOf(false) }
        TaskSheet({
            model.setWelcomed(n)
            shown = null
            // Only the ones on the sheet: others may have connected while it closed.
            if (add && model.newEarbuds.value?.linkID == n.linkID) model.addNewEarbuds(name)
        }) { _, close ->
            // Gone again, or added elsewhere.
            LaunchedEffect(new?.linkID) { if (new?.linkID != n.linkID) close() }
            Welcome(model, n, name, { name = it }, { add = true; close() }, close)
        }
    }
}

@OptIn(ExperimentalMaterial3AdaptiveApi::class)
@Composable
private fun Welcome(model: AppModel, n: AppModel.NewEarbuds, name: String, onName: (String) -> Unit, onAdd: () -> Unit, onLater: () -> Unit) {
    val headphones = n.model?.headphones == true
    val still = animationsOff()
    val way = remember { Animatable(if (still) 1f else 0f) }
    val text = remember { Animatable(if (still) 1f else 0f) }
    if (!still) {
        LaunchedEffect(Unit) { delay(if (headphones) 900 else 400); way.animateTo(1f, tween(6500, easing = CubicBezierEasing(0.3f, 0.25f, 0.65f, 1f))) }
        // The name comes once there is something to see.
        LaunchedEffect(Unit) { delay(if (headphones) 3000 else 900); text.animateTo(1f, tween(700)) }
    }
    val low = currentWindowDpSize().height < 640.dp
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).navigationBarsPadding().imePadding().padding(horizontal = 24.dp).padding(bottom = 16.dp),
        Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        Column(Modifier.graphicsLayer { alpha = text.value; translationY = (1 - text.value) * 16.dp.toPx() }, horizontalAlignment = Alignment.CenterHorizontally) {
            Name(name, onName)
            Text(stringResource(R.string.profile_new_title), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        val place = Modifier.widthIn(max = if (low) 220.dp else 320.dp).fillMaxWidth()
        if (headphones) {
            // Read a moment after connecting, while the case still stands closed.
            val buds by model.session.state.collectAsStateWithLifecycle()
            val color = model.reportedColor(buds) ?: HeadsetColor.SILVER
            // Backwards: out of the case. Lit while it moves, a drawing again in the end.
            fun scene() = CaseScene(color, 1 - way.value, 1f, ((1 - way.value) / 0.12f).coerceIn(0f, 1f).let { it * it * (3 - 2 * it) }, 1f, 0.2f)
            ScenePicture(place.aspectRatio(1f).fadesAtEdges { scene().fade }) { scene() }
        } else {
            var here by remember { mutableStateOf(false) }
            LaunchedEffect(Unit) { delay(400); here = true }
            CompositionLocalProvider(LocalFilled provides here, LocalEntrance provides PopupEntrance.STANDARD) { Earbuds(n, place) }
        }
        Text(stringResource(R.string.profile_new_detail), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center, modifier = Modifier.widthIn(max = 420.dp).padding(bottom = 8.dp))
        ActionGroup({ m -> FilledTonalButton(onClick = onLater, modifier = m) { ButtonLabel(stringResource(R.string.not_now)) } },
            { m -> Button(onClick = onAdd, modifier = m) { ButtonLabel(stringResource(R.string.profile_add)) } })
    }
}

/** Both earbuds above their case. */
@Composable
private fun Earbuds(n: AppModel.NewEarbuds, modifier: Modifier) = Column(modifier.padding(vertical = 16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
    val open = with(BatteryPopups) { n.model.isOpen }
    @Composable
    fun Part(shape: BudsModel.Shape, modifier: Modifier) {
        val part = BudsModel(shape, open)
        val arrival = rememberArrival(part.rest, shape)
        ModelPicture(part, modifier.then(arrival.modifier), arrival.pose, arrival.scale)
    }
    Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
        Part(BudsModel.Shape.LEFT, Modifier.size(102.dp, 140.dp))
        Part(BudsModel.Shape.RIGHT, Modifier.size(102.dp, 140.dp))
    }
    Part(BudsModel.Shape.CASE, Modifier.size(146.dp, 110.dp))
}

/** The name as a headline; its pencil turns it into a field. */
@Composable
private fun Name(name: String, onName: (String) -> Unit) {
    var writing by rememberSaveable { mutableStateOf(false) }
    AnimatedContent(writing, label = "name", contentAlignment = Alignment.Center) { on ->
        if (on) {
            val focus = remember { FocusRequester() }
            LaunchedEffect(Unit) { focus.requestFocus() }
            // All of it selected: typing replaces it.
            var text by remember { mutableStateOf(TextFieldValue(name, TextRange(0, name.length))) }
            OutlinedTextField(text, { if (it.text.length <= 40) { text = it; onName(it.text) } }, Modifier.widthIn(max = 360.dp).focusRequester(focus), singleLine = true, label = { Text(stringResource(R.string.profile_name)) })
        } else Row(verticalAlignment = Alignment.CenterVertically) {
            // As wide as the button on the other side, so the name stands in the middle.
            Box(Modifier.size(48.dp))
            Text(name, Modifier.weight(1f, fill = false), textAlign = TextAlign.Center, style = MaterialTheme.typography.headlineMedium.copy(fontWeight = FontWeight.SemiBold))
            IconButton(onClick = { writing = true }) { Icon(Icons.Rounded.Edit, stringResource(R.string.profile_name), Modifier.size(20.dp)) }
        }
    }
}
