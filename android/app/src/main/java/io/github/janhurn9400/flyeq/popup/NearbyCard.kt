package io.github.janhurn9400.flyeq.popup

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.EarbudShape
import io.github.janhurn9400.flyeq.race.HeadsetColor
import io.github.janhurn9400.flyeq.ui.ActionGroup
import io.github.janhurn9400.flyeq.ui.Button
import io.github.janhurn9400.flyeq.ui.ButtonLabel
import io.github.janhurn9400.flyeq.ui.FilledTonalButton
import io.github.janhurn9400.flyeq.ui.animationsOff
import io.github.janhurn9400.flyeq.ui.model.BudsCaseScene
import io.github.janhurn9400.flyeq.ui.model.CaseScene
import io.github.janhurn9400.flyeq.ui.model.ScenePicture
import io.github.janhurn9400.flyeq.ui.model.fadesAtEdges
import kotlinx.coroutines.delay

internal object NearbyCardSize {
    val width = 400.dp
    private val height = 480.dp
    /** Smaller as a whole on a phone lying on its side. */
    fun scale(width: Dp, height: Dp): Float = minOf(width / 300.dp, height / this.height).coerceIn(0.4f, 1f)
}

/** Says something about new earbuds and offers one thing to do. With [picture] their case comes up and opens ([shape] null: over-ear headphones come out of theirs). */
@Composable
internal fun NearbyCard(title: String, detail: String, shape: EarbudShape?, picture: Boolean, confirm: String, shown: Boolean,
                        onConfirm: () -> Unit, close: () -> Unit, gone: () -> Unit, modifier: Modifier) {
    PopupSheet(shown, NearbyCardSize.width, close, modifier, onGone = gone, title = title) {
        Text(title, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center)
        if (picture) NearbyPicture(shape, Modifier.widthIn(max = 250.dp).fillMaxWidth())
        Text(detail, Modifier.widthIn(max = 320.dp).padding(top = if (picture) 0.dp else 12.dp), style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
        Spacer(Modifier.height(20.dp))
        ActionGroup({ m -> FilledTonalButton(onClick = close, modifier = m) { ButtonLabel(stringResource(R.string.not_now)) } },
            { m -> Button(onClick = { close(); onConfirm() }, modifier = m) { ButtonLabel(confirm) } })
    }
}

/** [shape] null: over-ear headphones. */
@Composable
internal fun NearbyPicture(shape: EarbudShape?, modifier: Modifier) {
    // The earbuds stay in the case, as in front of the user: in pairing mode they lie in it, the lid open.
    val end = if (shape == null) 1f else BudsCaseScene.LID_OPEN
    val still = animationsOff()
    val way = remember { Animatable(if (still) end else 0f) }
    if (!still) LaunchedEffect(Unit) {
        delay(250)
        way.animateTo(end, if (shape == null) tween(6500, easing = CubicBezierEasing(0.3f, 0.25f, 0.65f, 1f)) else tween((BudsCaseScene.SECONDS * 1000 * end).toInt(), easing = LinearEasing))
    }
    val place = modifier.aspectRatio(1f)
    if (shape == null) {
        fun scene() = CaseScene(HeadsetColor.SILVER, 1 - way.value, 1f, 1f, 1f, 0.2f)
        ScenePicture(place.fadesAtEdges { scene().fade }) { scene() }
    } else ScenePicture(place.fadesAtEdges { 0.08f }) { BudsCaseScene(shape, way.value, stays = true) }
}
