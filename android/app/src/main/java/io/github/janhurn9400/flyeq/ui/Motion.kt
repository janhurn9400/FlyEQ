package io.github.janhurn9400.flyeq.ui

import android.provider.Settings
import androidx.compose.animation.AnimatedContentTransitionScope
import androidx.compose.animation.BoundsTransform
import androidx.compose.animation.ContentTransform
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionScope
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.keyframes
import androidx.compose.animation.core.FastOutLinearInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateDp
import androidx.compose.animation.EnterExitState
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.expandVertically
import androidx.compose.animation.shrinkVertically
import androidx.compose.material3.MaterialTheme
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MotionScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import kotlinx.coroutines.launch
import androidx.compose.ui.Modifier
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.navigationevent.NavigationEvent
import androidx.compose.animation.AnimatedVisibilityScope

/*
 * Material motion for the app's pages, built from Compose's own animation APIs and the theme's Material 3 Expressive
 * motion scheme (springs). Compose scales every animation with the system's animator duration scale, so "Remove
 * animations" in the accessibility settings turns these off too; [animationsOff] covers the endless ones.
 */

/** Shared axis X (Material): the new page slides in by a short distance from the side it lies on and fades through. */
fun <S> AnimatedContentTransitionScope<S>.sharedAxisX(scheme: MotionScheme, distancePx: Int, forward: Boolean): ContentTransform {
    val slide: FiniteAnimationSpec<IntOffset> = scheme.defaultSpatialSpec()
    val fade: FiniteAnimationSpec<Float> = scheme.defaultEffectsSpec()
    val sign = if (forward) 1 else -1
    return (slideInHorizontally(slide) { sign * distancePx } + fadeIn(fade)) togetherWith
        (slideOutHorizontally(slide) { -sign * distancePx } + fadeOut(fade))
}

/**
 * Fade through (Material): for content that is not in a spatial order (tabs, the camera, a container that morphs):
 * the old content fades out, the new one fades in while it grows from 92 %.
 */
fun <S> AnimatedContentTransitionScope<S>.fadeThrough(scheme: MotionScheme): ContentTransform =
    (fadeIn(scheme.defaultEffectsSpec()) + scaleIn(scheme.defaultSpatialSpec(), initialScale = 0.92f)) togetherWith
        fadeOut(scheme.fastEffectsSpec())

/** A small element swapped in place (a check mark, an icon): pops with the fast spatial spring. */
fun <S> AnimatedContentTransitionScope<S>.popThrough(scheme: MotionScheme): ContentTransform =
    (scaleIn(scheme.fastSpatialSpec()) + fadeIn(scheme.fastEffectsSpec())) togetherWith
        (scaleOut(scheme.fastSpatialSpec()) + fadeOut(scheme.fastEffectsSpec()))

/** A small element that appears in place (a badge, a loading indicator), with the fast spatial spring. */
@Composable
fun popIn(): EnterTransition = MaterialTheme.motionScheme.let { scaleIn(it.fastSpatialSpec()) + fadeIn(it.fastEffectsSpec()) }

@Composable
fun popOut(): ExitTransition = MaterialTheme.motionScheme.let { scaleOut(it.fastSpatialSpec()) + fadeOut(it.fastEffectsSpec()) }

/** A block that opens in the layout (more options below a choice), with the default spatial spring. */
@Composable
fun expandIn(): EnterTransition = MaterialTheme.motionScheme.let { expandVertically(it.defaultSpatialSpec()) + fadeIn(it.defaultEffectsSpec()) }

@Composable
fun collapseOut(): ExitTransition = MaterialTheme.motionScheme.let { shrinkVertically(it.defaultSpatialSpec()) + fadeOut(it.fastEffectsSpec()) }

/**
 * Predictive back for a full page, after the system's own back animation between screens (Material "full screen
 * surfaces"): while the gesture runs the page shrinks to 90 % and shifts a little with the finger, its corners
 * round ([pageCorners]) and the page below grows back from 95 %. Letting go plays the rest: the page slides off
 * towards the side the finger moves to and fades out, so it leaves the screen instead of disappearing.
 * [NavDisplay] seeks through these keyframes with the gesture's progress: the gesture covers the first
 * [BACK_GESTURE] of the timeline, the exit after letting go the rest. Cancelling plays back to the start.
 */
fun <S> AnimatedContentTransitionScope<S>.predictiveBackPop(scheme: MotionScheme, distancePx: Int, swipeEdge: Int): ContentTransform {
    val sign = if (swipeEdge == NavigationEvent.EDGE_LEFT) 1 else -1
    val held = (BACK_MS * BACK_GESTURE).toInt()
    return ContentTransform(
        scaleIn(tween(BACK_MS, easing = FastOutSlowInEasing), initialScale = 0.95f),
        scaleOut(keyframes { durationMillis = BACK_MS; 0.9f at held }, targetScale = 0.9f) +
            slideOutHorizontally(keyframes {
                durationMillis = BACK_MS
                IntOffset(sign * distancePx, 0) at held using FastOutLinearInEasing
            }) { sign * it } +
            fadeOut(keyframes { durationMillis = BACK_MS; 1f at held using LinearEasing }),
        targetContentZIndex = -1f,
    )
}

/** Duration of [predictiveBackPop] and the part of it the gesture itself drives. */
private const val BACK_MS = 500
private const val BACK_GESTURE = 0.6f

/**
 * The page's corners while it leaves (rounded as it shrinks along the back gesture, as the system does for whole
 * screens); square while it is shown or comes in.
 */
@Composable
fun pageCorners(): Shape {
    val scope = LocalPageAnimation.current ?: return RectangleShape
    val radius by scope.transition.animateDp(
        transitionSpec = { tween(BACK_MS / 3) },
        label = "corners",
    ) { if (it == EnterExitState.PostExit) 28.dp else 0.dp }
    return RoundedCornerShape(radius)
}

/** The distance of [sharedAxisX] (Material: 30 dp). */
@Composable
fun sharedAxisDistance(): Int = with(LocalDensity.current) { 30.dp.roundToPx() }

/** The scope of the container transforms between the tabs and the pages they open (null outside). */
@OptIn(ExperimentalSharedTransitionApi::class)
val LocalSharedTransition = compositionLocalOf<SharedTransitionScope?> { null }

/** The page's enter/exit animation in the [NavDisplay] (its `LocalNavAnimatedContentScope`); null outside a page. */
val LocalPageAnimation = compositionLocalOf<AnimatedVisibilityScope?> { null }

/**
 * Container transform (Material): the element with [key] in the page that opens another and the root of that page
 * share their bounds, so the button or row grows into the page and shrinks back into it (also along the back
 * gesture). Both sides must be inside a [NavDisplay] entry.
 */
@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
fun Modifier.containerTransform(key: String, shape: Shape = RoundedCornerShape(16.dp)): Modifier {
    val shared = LocalSharedTransition.current ?: return this
    val scope = LocalPageAnimation.current ?: return this
    return with(shared) {
        this@containerTransform.sharedBounds(
            rememberSharedContentState(key),
            animatedVisibilityScope = scope,
            // Material's container transform: a timed, emphasized curve (not a spring), so the back gesture, which
            // seeks through the transition, moves the bounds in step with the finger.
            enter = fadeIn(tween(CONTAINER_MS / 2, delayMillis = CONTAINER_MS / 4)),
            exit = fadeOut(tween(CONTAINER_MS / 4)),
            boundsTransform = BoundsTransform { _, _ -> tween(CONTAINER_MS, easing = FastOutSlowInEasing) },
            // Both sides scale to the bounds, so a button's label does not wrap while it grows.
            resizeMode = SharedTransitionScope.ResizeMode.scaleToBounds(),
            clipInOverlayDuringTransition = OverlayClip(shape),
        )
    }
}

/** Duration of the container transform (Material: 500 ms on phones, a little quicker here). */
private const val CONTAINER_MS = 450

/** The system's "Remove animations" (animator duration scale 0): endless animations stop then. */
@Composable
fun animationsOff(): Boolean {
    val context = LocalContext.current
    return remember {
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    }
}

/**
 * What a task sheet's content says about closing it: [allowed] lets a swipe down (or back) close the sheet as
 * usual; otherwise the sheet springs back and [onAttempt] runs, to ask what should happen.
 */
class SheetClose {
    var allowed by androidx.compose.runtime.mutableStateOf(true)
    var onAttempt: () -> Unit = {}
}

/**
 * A task over the app (the hearing test, Find my sound) in Material 3's modal bottom sheet at full height: the app
 * stays visible, dimmed, behind it; dragging down or the back gesture (with its predictive preview) closes it.
 * [content] gets a [SheetClose] to hold the sheet while work is in progress, and `close()` to close it animated.
 */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
fun TaskSheet(onDismiss: () -> Unit, content: @Composable (SheetClose, close: () -> Unit) -> Unit) {
    val guard = remember { SheetClose() }
    val state = androidx.compose.material3.rememberModalBottomSheetState(skipPartiallyExpanded = true, confirmValueChange = { value ->
        if (value == androidx.compose.material3.SheetValue.Hidden && !guard.allowed) { guard.onAttempt(); false } else true
    })
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val close: () -> Unit = { scope.launch { state.hide() }.invokeOnCompletion { onDismiss() } }
    androidx.compose.material3.ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = state,
        // Below the status bar, so the dimmed app stays in sight above the sheet (as in Google's own apps).
        modifier = Modifier.statusBarsPadding().padding(top = 8.dp),
        // While the sheet is held, back goes to the content (which asks) instead of closing the sheet.
        properties = androidx.compose.material3.ModalBottomSheetProperties(shouldDismissOnBackPress = guard.allowed),
    ) {
        content(guard, close)
    }
}
