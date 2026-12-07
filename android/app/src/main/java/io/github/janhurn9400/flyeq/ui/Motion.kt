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
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MotionScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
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

/** Fade through (Material): for pages that are not in a spatial order (the camera, a container that morphs). */
fun <S> AnimatedContentTransitionScope<S>.fadeThrough(scheme: MotionScheme): ContentTransform =
    fadeIn(scheme.defaultEffectsSpec()) togetherWith fadeOut(scheme.fastEffectsSpec())

/**
 * Predictive back for a full page (Material): while the gesture runs the page shrinks towards the middle and moves
 * away from the swiped edge, the page below fades in under it; letting go finishes, cancelling springs back.
 * [NavDisplay] drives the progress from the system gesture.
 */
fun <S> AnimatedContentTransitionScope<S>.predictiveBackPop(scheme: MotionScheme, distancePx: Int, swipeEdge: Int): ContentTransform {
    val fromLeft = swipeEdge == NavigationEvent.EDGE_LEFT
    return ContentTransform(
        fadeIn(scheme.defaultEffectsSpec()),
        scaleOut(scheme.defaultSpatialSpec(), targetScale = 0.9f) +
            slideOutHorizontally(scheme.defaultSpatialSpec()) { if (fromLeft) distancePx else -distancePx } +
            fadeOut(scheme.defaultEffectsSpec()),
        targetContentZIndex = -1f,
    )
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
