package io.github.janhurn9400.flyeq.ui

import android.content.Context
import android.graphics.RuntimeShader
import android.os.Build
import android.provider.Settings
import android.view.HapticFeedbackConstants
import androidx.annotation.RequiresApi
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.BlurredEdgeTreatment
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import io.github.janhurn9400.flyeq.R
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin

/*
 * The first thing a new user sees, as on the iPhone (WaveIntro.swift): a sheet of liquid glass across the bottom that
 * moves to music on its own (three bands and a beat) and is pulled up with a finger. Pulled high enough, or flicked,
 * it floods the screen and the setup rises in with the water. The water is a spring-chain simulation in dp; from
 * Android 13 an AGSL lens bends what lies under it, over the tone blob's rainbow glow. Skipped when animations are
 * off in the system settings.
 */

/** Opens the first-launch setup again (Settings › About); provided by the activity. */
val LocalShowSetup = androidx.compose.runtime.staticCompositionLocalOf<() -> Unit> { {} }

/** Whether the intro plays: not when the system's animations are switched off. */
fun waveIntroPlays(context: Context): Boolean =
    Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) != 0f

/** The intro's state, shared by its layers, the gesture on the setup screen and the reveal of the setup. */
class WaveIntroState(active: Boolean) {
    internal val sim = WaveSim()
    internal val energy = IntroEnergy()
    /** Bumped every frame so drawing and layout that read the simulation run again. */
    internal var frame by mutableLongStateOf(0L)
    var active by mutableStateOf(active)
        internal set
    internal var flooded by mutableStateOf(false)
    internal var touching by mutableStateOf(false)
    /** Screen size in dp, known after the first layout. */
    internal var width by mutableFloatStateOf(0f)
    internal var height by mutableFloatStateOf(0f)
    internal var lastTick = 0f
    internal var floodedAt = 0L
}

@Composable
fun rememberWaveIntro(): WaveIntroState {
    val context = LocalContext.current
    return remember { WaveIntroState(waveIntroPlays(context)) }
}

/**
 * The drag on the whole setup screen while the intro waits: taken in the initial pass, so nothing under it (the
 * hidden setup) sees it. A tap splashes, a pull lifts the water, a long or fast pull floods.
 */
fun Modifier.waveIntroGesture(state: WaveIntroState, onHaptic: (Int) -> Unit): Modifier =
    if (!state.active || state.flooded) this else pointerInput(state) {
        val density = density
        awaitEachGesture {
            val down = awaitFirstDown(pass = PointerEventPass.Initial)
            down.consume()
            val tracker = VelocityTracker()
            tracker.addPosition(down.uptimeMillis, down.position)
            var moved = 0f
            var last = down.position
            state.touching = true
            state.sim.finger = Offset(down.position.x / density, state.height - down.position.y / density)
            while (true) {
                val event = awaitPointerEvent(PointerEventPass.Initial)
                val change = event.changes.firstOrNull { it.id == down.id } ?: break
                change.consume()
                tracker.addPosition(change.uptimeMillis, change.position)
                moved = max(moved, (change.position - down.position).getDistance())
                last = change.position
                if (!change.pressed) break
                val v = tracker.calculateVelocity()
                val vy = v.y / density
                state.energy.kick(hypot(v.x, v.y) / density)
                val h = state.height
                state.sim.finger = Offset(change.position.x / density, h - change.position.y / density)
                state.sim.fingerSpeed = vy
                val lift = rubberBand(max(-(change.position.y - down.position.y) / density, 0f), h * 0.5f)
                state.sim.lift = lift
                if (abs(lift - state.lastTick) > 50f) {
                    state.lastTick = lift
                    onHaptic(HapticFeedbackConstants.CLOCK_TICK)
                }
            }
            state.touching = false
            state.sim.finger = null
            state.sim.fingerSpeed = 0f
            val v = tracker.calculateVelocity()
            val translation = -(last.y - down.position.y) / density
            // Where a flick would carry the water (about a quarter second of its speed), as iOS predicts a drag's end.
            val projected = translation - v.y / density * 0.25f
            when {
                moved < 8f * density -> {
                    state.sim.splash(); state.energy.burst(0.5f); onHaptic(HapticFeedbackConstants.CLOCK_TICK)
                }
                projected > state.height * 0.55f || translation > state.height * 0.33f -> flood(state, onHaptic)
                else -> { state.sim.lift = 0f; onHaptic(HapticFeedbackConstants.CLOCK_TICK) }
            }
        }
    }

private fun flood(state: WaveIntroState, onHaptic: (Int) -> Unit) {
    if (state.flooded) return
    state.flooded = true
    state.floodedAt = System.nanoTime()
    state.sim.finger = null
    state.sim.flood()
    state.energy.burst(1f)
    onHaptic(if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.LONG_PRESS)
}

/**
 * The setup itself: hidden while the intro waits, then shown only below the water as it floods, so it rises in with
 * the wave and covers whatever the water passes.
 */
fun Modifier.waveReveal(state: WaveIntroState): Modifier = if (!state.active) this else drawWithContent {
    state.frame  // redraw every frame
    if (!state.flooded) return@drawWithContent
    val path = wavePath(state.sim.surface(), state.width * density, state.height * density, density)
    clipPath(path) { this@drawWithContent.drawContent() }
}

/**
 * The intro's own layers: the page, [title], the rainbow glow under the water and the lens; a highlight along the
 * surface; the hint. [onDone] runs once the setup has filled the screen.
 */
@Composable
fun WaveIntroLayers(state: WaveIntroState, dark: Boolean, onHaptic: (Int) -> Unit, title: @Composable () -> Unit) {
    if (!state.active) return
    val density = LocalDensity.current.density
    val page = MaterialTheme.colorScheme.surface
    // A shader the device can't compile leaves the water without the lens instead of crashing the setup.
    val lens = remember { if (Build.VERSION.SDK_INT >= 33) runCatching { WaveLens() }.getOrNull() else null }

    LaunchedEffect(state) {
        while (state.active) {
            withFrameNanos { now ->
                if (state.height > 0f) {
                    state.sim.step(now, state.width, state.height, state.energy.step(now))
                    state.frame = now
                }
                if (state.flooded && now - state.floodedAt > 1_300_000_000L) state.active = false
            }
        }
    }

    Box(Modifier.fillMaxSize().onSizeChanged { state.width = it.width / density; state.height = it.height / density }) {
        // What lies under the water, bent by the lens.
        Box(Modifier.fillMaxSize().graphicsLayer {
            state.frame
            renderEffect = lens?.effect(state.sim, state.width, state.height, density)
        }) {
            Canvas(Modifier.fillMaxSize()) { drawRect(page) }
            var titleHeight by remember { mutableIntStateOf(0) }
            Box(Modifier.align(Alignment.TopCenter)
                .onSizeChanged { titleHeight = it.height }
                .offset {
                    state.frame
                    val rise = (state.sim.level / max(state.height, 1f)).coerceIn(0f, 1.2f)
                    IntOffset(0, ((state.height * 0.36f - rise * 120f) * density - titleHeight / 2f).roundToInt())
                }
                .graphicsLayer {
                    state.frame
                    val rise = (state.sim.level / max(state.height, 1f)).coerceIn(0f, 1.2f)
                    // Fades late, high up, so it is seen bending through the water for most of the pull.
                    alpha = 1f - ((rise - 0.62f) * 3.5f).coerceIn(0f, 1f)
                }) { title() }
            // The tone blob's still rainbow glow under the water.
            Canvas(Modifier.fillMaxSize().blur(22.dp, BlurredEdgeTreatment.Unbounded)) {
                state.frame
                val path = wavePath(state.sim.surface(), size.width, size.height, density)
                drawPath(path, Brush.sweepGradient(GLOW, Offset(size.width / 2, size.height * 1.1f)),
                    alpha = if (dark) 0.3f else 0.4f)
            }
            // Blue light where the finger holds the water.
            Canvas(Modifier.fillMaxSize()) {
                state.frame
                // Eased, so it starts gently too.
                val glow = state.sim.glow.let { it * it * (3f - 2f * it) }
                if (glow < 0.004f) return@Canvas
                val at = Offset(state.sim.glowAt.x * density, size.height - state.sim.glowAt.y * density)
                // Spreads out from the finger while it brightens, and draws back in when it lets go.
                val radius = size.width * (0.2f + 0.25f * glow)
                val path = wavePath(state.sim.surface(), size.width, size.height, density)
                clipPath(path) {
                    drawCircle(Brush.radialGradient(listOf(INTRO_ACCENT.copy(alpha = 0.4f * glow), INTRO_ACCENT.copy(alpha = 0f)), at, radius),
                        radius, at)
                }
            }
        }
        // The glass's surface: a thin light along the waterline and a soft sheen just under it.
        Canvas(Modifier.fillMaxSize()) {
            state.frame
            val rise = (state.sim.level / max(state.height, 1f)).coerceIn(0f, 1.2f)
            val fade = 1f - (rise - 0.8f).coerceIn(0f, 1f)
            val surface = state.sim.surface()
            val body = wavePath(surface, size.width, size.height, density)
            clipPath(body) {
                drawPath(wavePath(surface, size.width, size.height, density, edgeOnly = true),
                    Color.White.copy(alpha = (if (dark) 0.18f else 0.6f) * fade), style = Stroke(18.dp.toPx()))
            }
            drawPath(wavePath(surface, size.width, size.height, density, edgeOnly = true),
                Color.White.copy(alpha = (if (dark) 0.35f else 0.9f) * fade), style = Stroke(1.2.dp.toPx()))
        }
        val hint by animateFloatAsState(if (state.touching || state.flooded) 0f else 1f,
            MaterialTheme.motionScheme.defaultEffectsSpec(), label = "hint")
        Text(stringResource(R.string.intro_pull), style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.align(Alignment.TopCenter)
                .offset {
                    state.frame
                    IntOffset(0, ((state.height - state.sim.level - 54f) * density).roundToInt())
                }
                .graphicsLayer { alpha = hint })
    }
}

// MARK: Simulation

/** How stirred up things are: kicked by fast drags, decays on its own. The water's music grows with it. */
internal class IntroEnergy {
    var value = 0f
        private set
    private var last = 0L

    fun step(now: Long): Float {
        val dt = if (last == 0L) 0f else min((now - last) / 1e9f, 0.1f)
        last = now
        value *= exp(-dt * 1.1f)
        return value
    }

    fun kick(speed: Float) { value = min(1.6f, max(value, speed / 2200f)) }
    fun burst(amount: Float) { value = min(1.6f, value + amount) }
}

/** Spring chain for the wave surface plus a springy water level, in dp (as the iPhone's in points). */
internal class WaveSim {
    private val y = FloatArray(COUNT)
    private val v = FloatArray(COUNT)
    var level = 0f
        private set
    private var levelV = 0f
    private var rest = 0f
    private var width = 400f
    private var last = 0L
    private var time = 0.0
    private var nextBeat = 0.0
    private var beatX = 0.5f
    private var flooding = false
    private var smoothSpeed = 0f

    var finger: Offset? = null
    /** The light under the finger, 0 to 1: comes up under a touch, follows it and fades after it. */
    var glow = 0f
        private set
    var glowAt = Offset.Zero
        private set
    var fingerSpeed = 0f
    var lift = 0f

    /** How fast the water moves, smoothed (the lens bends more while it moves). */
    val motion get() = min(smoothSpeed / 900f, 1f)

    /** Surface heights above the bottom edge in dp, left to right. */
    fun surface() = FloatArray(COUNT) { y[it] + level }

    fun step(now: Long, w: Float, h: Float, energy: Float) {
        if (rest == 0f) { rest = h * 0.26f; level = -40f }
        width = w
        val frame = if (last == 0L) 0f else ((now - last) / 1e9f).coerceIn(0f, 1f / 20)
        last = now
        val target = if (flooding) h + 180f else rest + lift
        finger?.let { f ->
            // A new touch starts where it lands; while the last light is still there, it glides over.
            glowAt = if (glow < 0.02f) f else glowAt + (f - glowAt) * (1f - exp(-frame / 0.07f))
        }
        glow += ((if (finger != null) 1f else 0f) - glow) * (1f - exp(-frame / (if (finger != null) 0.22f else 0.35f)))
        val sub = 4
        val dt = frame / sub
        val e = min(energy, 1.5f)
        repeat(sub) {
            time += dt
            // The beat: a soft kick every 0.48 s lifts the water in a wide bump, now in the middle, now to a side.
            if (time >= nextBeat) {
                nextBeat = time + 0.48
                beatX = if (beatX == 0.5f) 0.25f + Math.random().toFloat() * 0.5f else 0.5f
                for (i in 0 until COUNT) {
                    val d = (i.toFloat() / (COUNT - 1) - beatX) / 0.16f
                    v[i] += 150f * exp(-d * d)
                }
            }
            val k = if (flooding) 30f else 60f
            val damping = if (flooding) 9f else 11f
            levelV += (k * (target - level) - damping * levelV) * dt
            level += levelV * dt
            val t = time
            // Three bands, each swelling and fading on its own slow envelope, like a mix moving through a song.
            val env1 = 0.7f + 0.3f * sin(2 * PI * 0.11 * t).toFloat()
            val env2 = 0.6f + 0.4f * sin(2 * PI * 0.17 * t + 1.3).toFloat()
            val env3 = 0.5f + 0.5f * sin(2 * PI * 0.23 * t + 2.6).toFloat()
            for (i in 0 until COUNT) {
                val xn = i.toFloat() / (COUNT - 1)
                val left = y[max(i - 1, 0)]; val right = y[min(i + 1, COUNT - 1)]
                var f = 2600f * (left + right - 2 * y[i]) - 16f * y[i] - 5.5f * v[i]
                val music = (14f + 6f * e) * env1 * sin(2 * PI * 0.3 * t + xn * 3.0).toFloat() +
                    (8f + 4f * e) * env2 * sin(2 * PI * 0.75 * t - xn * 7.0).toFloat() +
                    (3.5f + 2f * e) * env3 * sin(2 * PI * 1.7 * t + xn * 15.0).toFloat()
                f += 14f * (music - y[i])
                finger?.let { p ->
                    val dx = (xn * width - p.x) / (width * 0.2f)
                    val wgt = exp(-dx * dx)
                    f += 120f * wgt * ((p.y - level).coerceIn(-120f, 200f) - y[i])
                    v[i] *= 1f - 0.12f * wgt
                }
                // The level's own movement sloshes the surface: the edges lag behind the middle.
                f -= levelV * 0.35f * (abs(xn - 0.5f) * 2 - 0.5f)
                v[i] += f * dt
            }
            var sum = 0f
            for (i in 0 until COUNT) { y[i] += v[i] * dt; sum += abs(v[i]) }
            val raw = sum / COUNT + abs(levelV) * 0.5f + abs(fingerSpeed) * 0.3f
            smoothSpeed += (raw - smoothSpeed) * min(dt * 4, 1f)
        }
    }

    fun splash() {
        val c = 10 + (Math.random() * (COUNT - 20)).toInt()
        for (i in 0 until COUNT) v[i] += 520f * exp(-((i - c) / 4f).pow(2))
    }

    fun flood() { flooding = true; lift = 0f }

    companion object { const val COUNT = 64 }
}

/** The water body in px: a smooth curve through the surface points, closed along the bottom (or only the edge). */
internal fun wavePath(heights: FloatArray, w: Float, h: Float, density: Float, edgeOnly: Boolean = false): Path {
    val p = Path()
    val n = heights.size
    val over = 8f * density
    fun pt(i: Int) = Offset(-over + (w + 2 * over) * i / (n - 1), h - heights[i] * density)
    p.moveTo(pt(0).x, pt(0).y)
    for (i in 1 until n) {
        val a = pt(i - 1); val b = pt(i)
        p.quadraticTo(a.x, a.y, (a.x + b.x) / 2, (a.y + b.y) / 2)
        if (i == n - 1) p.lineTo(b.x, b.y)
    }
    if (!edgeOnly) {
        p.lineTo(w + over, h + 60f * density)
        p.lineTo(-over, h + 60f * density)
        p.close()
    }
    return p
}

private fun rubberBand(x: Float, limit: Float, c: Float = 0.55f): Float {
    if (x <= limit) return x
    val over = x - limit
    return limit + (1 - 1 / (over * c / limit + 1)) * limit
}

private val INTRO_ACCENT = Color(0.20f, 0.45f, 0.95f)

// MARK: Lens

/** The liquid lens (Android 13+), as `waveLens` in WaveLens.metal on the iPhone. */
@RequiresApi(33)
private class WaveLens {
    private val shader = RuntimeShader(SOURCE)

    fun effect(sim: WaveSim, w: Float, h: Float, density: Float): androidx.compose.ui.graphics.RenderEffect? {
        if (w <= 0f || h <= 0f) return null
        val surface = sim.surface()
        shader.setFloatUniform("size", w * density, h * density)
        shader.setFloatUniform("h", FloatArray(surface.size) { surface[it] * density })
        shader.setFloatUniform("dp", density)
        shader.setFloatUniform("strength", 0.8f + 0.5f * sim.motion)
        shader.setFloatUniform("aberration", 0.12f + 0.2f * sim.motion)
        return android.graphics.RenderEffect.createRuntimeShaderEffect(shader, "content").asComposeRenderEffect()
    }

    companion object {
        const val SOURCE = """
uniform shader content;
uniform float2 size;
uniform float h[64];
uniform float dp;
uniform float strength;
uniform float aberration;

half4 main(float2 pos) {
    float over = 8.0 * dp;
    float fx = clamp((pos.x + over) / (size.x + 2.0 * over), 0.0, 1.0) * 63.0;
    int i = int(min(fx, 62.0));
    float h0 = 0.0;
    float h1 = 0.0;
    for (int j = 0; j < 63; j++) {
        if (j == i) { h0 = h[j]; h1 = h[j + 1]; }
    }
    float hh = mix(h0, h1, fx - float(i));
    float depth = pos.y - (size.y - hh);
    if (depth < 0.0) return content.eval(pos);
    float slope = (h1 - h0) / max((size.x + 2.0 * over) / 63.0, 1.0);
    // Zero right at the surface, strongest a little below it, fading with depth: no jump at the waterline.
    float u = depth / (26.0 * dp);
    float rim = u * exp(1.0 - u);
    float2 off = float2(slope * 30.0 * dp * rim, -rim * 8.0 * dp * strength - depth * 0.02);
    float2 n = normalize(float2(-slope, -1.0));
    float2 disp = n * aberration * 10.0 * dp * rim;
    half4 r = content.eval(pos + off + disp);
    half4 g = content.eval(pos + off);
    half4 b = content.eval(pos + off - disp);
    return half4(r.r, g.g, b.b, max(max(r.a, g.a), b.a));
}
"""
    }
}
