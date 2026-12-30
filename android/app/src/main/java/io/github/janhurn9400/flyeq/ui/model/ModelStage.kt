package io.github.janhurn9400.flyeq.ui.model

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.VectorConverter
import androidx.compose.animation.core.exponentialDecay
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.input.pointer.util.addPointerInputChange
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.ui.LocalFoldLayout
import io.github.janhurn9400.flyeq.ui.animationsOff
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/**
 * A long press on a model takes it from its place to the middle of the screen, where it can be turned. At rest it is drawn like
 * an icon, on its way up the light goes on and it looks like the real thing; the page behind
 * is blurred. One finger pulls it away and the page gets clear again, let go it returns to its place; two fingers turn it.
 * A tap or back sends it home as well.
 */
@Stable
class ModelStage(private val scope: CoroutineScope, private val still: Boolean) {
    internal var model by mutableStateOf<BudsModel?>(null)
        private set
    /** Its place on the page, in the window. */
    internal var home by mutableStateOf(Rect.Zero)
    /** 0 at home, 1 in the middle. It overshoots a little. */
    internal val way = Animatable(0f)
    /** Pulled away from the middle by a finger, in pixels. */
    internal val pulled = Animatable(Offset.Zero, Offset.VectorConverter)
    /** A finger that took the model from the page is still down. */
    internal var held by mutableStateOf(false)
    internal var turning by mutableStateOf(false)
    /** How clear the page was when the model was let go: on its way home it must not blur again. */
    private var left = 1f
    private val yaw = Animatable(0f)
    private val pitch = Animatable(0f)
    internal var closing by mutableStateOf(false)
        private set
    internal var standing by mutableStateOf(false)
        private set
    internal val pose get() = model?.let { ModelPose(it.rest + yaw.value, pitch.value, way.value.coerceIn(0f, 1f)) }
    val isOpen get() = model != null

    /** How much of the blur and the hint shows, 0 to 1. [reach]: pixels after which the page is clear. */
    internal fun veil(reach: Float) = way.value.coerceIn(0f, 1f) * if (closing) left else veilAt(reach)
    private fun veilAt(reach: Float) = (1 - pulled.value.getDistance() / reach).coerceIn(0f, 1f)

    internal fun open(model: BudsModel, home: Rect) {
        if (this.model != null) return
        this.model = model
        this.home = home
        closing = false
        standing = false
        scope.launch { way.snapTo(0f); pulled.snapTo(Offset.Zero); yaw.snapTo(0f); pitch.snapTo(0f) }
    }

    /** The turning model was drawn for the first time, still at home: only now the resting one goes and the way begins. */
    internal fun arrived() {
        if (model == null || standing) return
        standing = true
        if (closing) return
        scope.launch { if (still) way.snapTo(1f) else { launch { yaw.animateTo(LIFTED, LIFT) }; way.animateTo(1f, LIFT) } }
    }

    /** [drag] in dp. */
    internal fun turn(drag: Offset) {
        if (closing) return
        scope.launch { yaw.snapTo(yaw.value + drag.x * DEGREES) }
        // Upwards and downwards it only tips, ever harder towards the end.
        scope.launch { pitch.snapTo((pitch.value - drag.y * DEGREES * (1 - abs(pitch.value) / TIP).coerceAtLeast(0f)).coerceIn(-TIP, TIP)) }
    }

    /** It turns on for a while, [speed] in dp per second. */
    internal fun spin(speed: Offset) {
        if (closing || still) return
        scope.launch { yaw.animateDecay(speed.x * DEGREES, exponentialDecay(1.1f)) }
    }

    /** One finger moves it, in pixels. */
    internal fun pull(by: Offset) {
        if (!closing) scope.launch { pulled.snapTo(pulled.value + by) }
    }

    /** Back into the middle. */
    internal fun recentre() {
        if (!closing) scope.launch { pulled.animateTo(Offset.Zero, if (still) snap() else spring(0.75f, 300f)) }
    }

    /** The finger let go, [speed] in pixels per second: home, or back into the middle after a touch that hardly moved it. True: home. */
    internal fun letGo(speed: Offset, density: Float): Boolean {
        val goes = pulled.value.getDistance() > 48 * density || speed.getDistance() > 700 * density
        if (goes) close(REACH.value * density, speed) else recentre()
        return goes
    }

    /** Home, turning the short way to its resting position. */
    internal fun close(reach: Float, speed: Offset = Offset.Zero) {
        if (model == null || closing) return
        left = veilAt(reach)
        closing = true
        val end = (yaw.value / 360).roundToInt() * 360f
        scope.launch { yaw.animateTo(end, if (still) snap() else spring(0.86f, 95f)) }
        scope.launch { pitch.animateTo(0f, if (still) snap() else spring(0.86f, 95f)) }
        scope.launch { pulled.animateTo(Offset.Zero, if (still) snap() else spring(0.86f, 95f), if (still) Offset.Zero else speed) }
        scope.launch {
            way.animateTo(0f, if (still) snap() else spring(0.86f, 95f, 0.002f))
            // The last hair, so that the still picture takes over without a jump.
            yaw.snapTo(end)
            pulled.snapTo(Offset.Zero)
            model = null
        }
    }

    private companion object {
        const val DEGREES = 0.55f
        const val TIP = 65f
        /** On its way up it turns a little, so that one sees it is not a drawing. */
        const val LIFTED = 25f
        val LIFT = spring<Float>(0.8f, 80f)
    }
}

@Composable
fun rememberModelStage(): ModelStage {
    val scope = rememberCoroutineScope()
    val still = animationsOff()
    return remember { ModelStage(scope, still) }
}

val LocalModelStage = compositionLocalOf<ModelStage?> { null }

/** The page behind the model. */
fun Modifier.behind(stage: ModelStage): Modifier = graphicsLayer {
    val blur = 24.dp.toPx() * stage.veil(REACH.toPx())
    // Mirrored edges: the page must not fade out towards the rim of the screen.
    renderEffect = if (stage.isOpen && blur > 0.5f) BlurEffect(blur, blur, TileMode.Mirror) else null
}

/** A resting [model] that a long press takes to the [LocalModelStage]. The finger may go on pulling it right away, a second one turns it. */
@Composable
fun RestingModel(model: BudsModel, name: String, modifier: Modifier = Modifier, instead: @Composable () -> Unit = {}) {
    val stage = LocalModelStage.current
    val haptics = LocalHapticFeedback.current
    var place by remember { mutableStateOf(Rect.Zero) }
    val label = stringResource(R.string.model_look)
    fun open() {
        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
        stage?.open(model, place)
    }
    ModelPicture(model, modifier
        .onGloballyPositioned { place = it.boundsInWindow(clipBounds = false); if (stage?.model == model) stage.home = place }
        .graphicsLayer { alpha = if (stage?.model == model && stage.standing) 0f else 1f }
        .then(if (stage == null) Modifier else Modifier
            .semantics { contentDescription = name; onLongClick(label) { open(); true } }
            .pointerInput(model) {
                val speed = VelocityTracker()
                detectDragGesturesAfterLongPress(
                    onDragStart = { speed.resetTracking(); stage.held = true; open() },
                    onDragEnd = { stage.held = false; if (!stage.turning) speed.calculateVelocity().let { stage.letGo(Offset(it.x, it.y), density) } },
                    onDragCancel = { stage.held = false; stage.recentre() },
                ) { change, drag ->
                    change.consume()
                    speed.addPointerInputChange(change)
                    if (!stage.turning) stage.pull(drag)
                }
            }), instead = instead)
}

/** Over the whole window, on top of everything else. */
@Composable
fun BoxScope.StagedModel(stage: ModelStage) {
    val model = stage.model ?: return
    val haptics = LocalHapticFeedback.current
    val reach = with(LocalDensity.current) { REACH.toPx() }
    fun close() {
        if (stage.closing) return
        haptics.performHapticFeedback(HapticFeedbackType.GestureEnd)
        stage.close(reach)
    }
    BackHandler(enabled = !stage.closing) { close() }
    var corner by remember { mutableStateOf(Offset.Zero) }
    val title = stringResource(R.string.model_look)
    val back = stringResource(R.string.model_close)
    BoxWithConstraints(Modifier.matchParentSize()
        .onGloballyPositioned { corner = it.boundsInWindow().topLeft }
        .semantics { paneTitle = title; onClick(back) { close(); true } }
        .pointerInput(stage) {
            awaitEachGesture {
                val first = awaitFirstDown()
                val speed = VelocityTracker()
                speed.addPointerInputChange(first)
                var way = Offset.Zero
                var pulls = false
                // With the finger that took the model from the page still down, this is already the second one.
                if (stage.held) stage.turning = true
                while (true) {
                    val event = awaitPointerEvent()
                    if (!stage.turning && event.changes.count { it.pressed } > 1) {
                        stage.turning = true
                        speed.resetTracking()
                        stage.recentre()
                        haptics.performHapticFeedback(HapticFeedbackType.GestureThresholdActivate)
                    }
                    // The first finger counts, not the middle between the two: a hand moves both alike.
                    event.changes.firstOrNull { it.id == first.id }?.takeIf { it.pressed }?.let { change ->
                        val by = change.positionChange()
                        speed.addPointerInputChange(change)
                        way += by
                        if (stage.turning) stage.turn(by / density)
                        else if (pulls) stage.pull(by)
                        else if (way.getDistance() > viewConfiguration.touchSlop) pulls = true
                    }
                    event.changes.forEach { it.consume() }
                    if (event.changes.none { it.pressed }) break
                }
                val v = speed.calculateVelocity().let { Offset(it.x, it.y) }
                when {
                    stage.turning -> { stage.turning = false; stage.spin(v / density) }
                    pulls -> if (!stage.closing && stage.letGo(v, density)) haptics.performHapticFeedback(HapticFeedbackType.GestureEnd)
                    else -> close()
                }
            }
        }) {
        val fold = LocalFoldLayout.current
        // Half open on the table: on the upright half.
        val high = if (fold.tabletop) fold.first else maxHeight
        // Only somewhat larger than on the page, and never beyond the screen, whichever way it is turned.
        val side = min(0.85.dp * model.span, min(maxWidth, high - 96.dp) * (model.span / model.frame))
        val place = with(LocalDensity.current) { side.toPx() }
        val middle = with(LocalDensity.current) { Offset(maxWidth.toPx() / 2, high.toPx() / 2) }
        val scale = { ((stage.home.height + (place - stage.home.height) * stage.way.value) / place).coerceAtLeast(0.01f) }
        ModelPicture(model, Modifier.size(side).graphicsLayer {
            val way = stage.way.value
            val from = stage.home.center - corner
            scaleX = scale()
            scaleY = scale()
            translationX = from.x + (middle.x - from.x) * way + stage.pulled.value.x - place / 2
            translationY = from.y + (middle.y - from.y) * way + stage.pulled.value.y - place / 2
        }, pose = { stage.pose }, scale = scale, drawn = stage::arrived)
        Text(stringResource(R.string.model_hint), Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(32.dp)
            .graphicsLayer { alpha = stage.veil(reach) }, color = MaterialTheme.colorScheme.onBackground,
            style = MaterialTheme.typography.bodyMedium, textAlign = TextAlign.Center)
    }
}

/** Pulled this far, the page behind is clear. */
private val REACH = 240.dp
