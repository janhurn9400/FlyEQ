package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.LinearEasing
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
import androidx.compose.ui.platform.LocalContext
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
import io.github.janhurn9400.flyeq.race.EarbudShape
import io.github.janhurn9400.flyeq.race.HeadsetColor
import io.github.janhurn9400.flyeq.ui.model.BudsCaseScene
import io.github.janhurn9400.flyeq.ui.model.CaseScene
import io.github.janhurn9400.flyeq.ui.model.ScenePicture
import io.github.janhurn9400.flyeq.ui.model.fadesAtEdges
import kotlinx.coroutines.delay

/**
 * Earbuds FlyEQ sees for the first time, once: they come out of their case, with the name above
 * them. "Not Now" leaves the card on the overview. A pair that may be a known one gets only that card, it asks first.
 * Once added, the same sheet goes on to the battery pop-up ([PopupOffer]), unless that is in use or was declined before;
 * [onOpen] leads from there to a page of the settings.
 */
@Composable
fun WelcomeSheet(model: AppModel, onOpen: (String) -> Unit) {
    val new by model.newEarbuds.collectAsStateWithLifecycle()
    var shown by remember { mutableStateOf<AppModel.NewEarbuds?>(null) }
    LaunchedEffect(new) { new?.let { if (it.suggestion == null && !model.wasWelcomed(it)) shown = it } }
    val n = shown ?: return
    key(n.linkID) {
        var name by rememberSaveable { mutableStateOf(model.suggestedName(n)) }
        var add by remember { mutableStateOf(false) }
        var offers by remember { mutableStateOf(false) }
        var page by remember { mutableStateOf<String?>(null) }
        val context = LocalContext.current
        // Only the ones on the sheet: others may have connected in the meantime.
        fun added() { if (model.newEarbuds.value?.linkID == n.linkID) model.addNewEarbuds(name) }
        TaskSheet({
            model.setWelcomed(n)
            shown = null
            if (add) added()
            page?.let(onOpen)
        }) { _, close ->
            // Gone again, or added elsewhere.
            LaunchedEffect(new?.linkID) { if (!offers && new?.linkID != n.linkID) close() }
            val motion = MaterialTheme.motionScheme
            AnimatedContent(offers, transitionSpec = { fadeThrough(motion) }, label = "offer", contentAlignment = Alignment.BottomCenter) { on ->
                if (on) PopupOffer(model, onCustomize = { page = "settings:POPUP"; close() }, close)
                else Welcome(model, n, name, { name = it }, {
                    if (BatteryPopups.wantsOffer(context)) { offers = true; added() } else { add = true; close() }
                }, close)
            }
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
        LaunchedEffect(Unit) { delay(if (headphones) 900 else 300); way.animateTo(1f, if (headphones) tween(6500, easing = CubicBezierEasing(0.3f, 0.25f, 0.65f, 1f)) else tween((BudsCaseScene.SECONDS * 1000).toInt(), easing = LinearEasing)) }
        // The name comes once there is something to see.
        LaunchedEffect(Unit) { delay(if (headphones) 3000 else 3800); text.animateTo(1f, tween(700)) }
    }
    val low = currentWindowDpSize().height < 640.dp
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).navigationBarsPadding().imePadding().padding(horizontal = 24.dp).padding(bottom = 16.dp),
        Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        Column(Modifier.graphicsLayer { alpha = text.value; translationY = (1 - text.value) * 16.dp.toPx() }, horizontalAlignment = Alignment.CenterHorizontally) {
            Name(name, onName)
            Text(stringResource(R.string.profile_new_title), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        val place = Modifier.widthIn(max = if (low) 220.dp else 320.dp).fillMaxWidth()
        // Lit while it moves, a drawing again in the end.
        fun light() = ((1 - way.value) / 0.12f).coerceIn(0f, 1f).let { it * it * (3 - 2 * it) }
        if (headphones) {
            // Read a moment after connecting, while the case still stands closed.
            val buds by model.session.state.collectAsStateWithLifecycle()
            val color = model.reportedColor(buds) ?: HeadsetColor.SILVER
            // Backwards: out of the case.
            fun scene() = CaseScene(color, 1 - way.value, 1f, light(), 1f, 0.2f)
            ScenePicture(place.aspectRatio(1f).fadesAtEdges { scene().fade }) { scene() }
        } else {
            val shape = EarbudShape.of(n.model)
            fun scene() = BudsCaseScene(shape, way.value, light())
            ScenePicture(place.aspectRatio(1f).fadesAtEdges { 0.12f }) { scene() }
        }
        Text(stringResource(R.string.profile_new_detail), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center, modifier = Modifier.widthIn(max = 420.dp).padding(bottom = 8.dp))
        ActionGroup({ m -> FilledTonalButton(onClick = onLater, modifier = m) { ButtonLabel(stringResource(R.string.not_now)) } },
            { m -> Button(onClick = onAdd, modifier = m) { ButtonLabel(stringResource(R.string.profile_add)) } })
    }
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
