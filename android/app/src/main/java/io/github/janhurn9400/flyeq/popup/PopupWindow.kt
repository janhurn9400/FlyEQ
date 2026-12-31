package io.github.janhurn9400.flyeq.popup

import android.annotation.SuppressLint
import android.app.KeyguardManager
import android.app.LocaleManager
import android.content.Context
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.WindowManager
import android.view.accessibility.AccessibilityManager
import android.widget.FrameLayout
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.tappableElement
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.setViewTreeLifecycleOwner
import androidx.savedstate.SavedStateRegistryController
import androidx.savedstate.SavedStateRegistryOwner
import androidx.savedstate.setViewTreeSavedStateRegistryOwner
import io.github.janhurn9400.flyeq.race.PopupLayout
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay

/**
 * [PopupCard] over whatever app is open. Needs "Display over other apps". The window is only as tall as the card and
 * never takes the keyboard. A touch next to it only closes the card: Android drops that one for the app below because of
 * the dimmed background. Main thread only.
 */
class PopupWindow private constructor(private val context: Context) : LifecycleOwner, SavedStateRegistryOwner {
    private val registry = LifecycleRegistry(this)
    private val saved = SavedStateRegistryController.create(this)
    override val lifecycle: Lifecycle get() = registry
    override val savedStateRegistry get() = saved.savedStateRegistry

    private val windows = context.getSystemService(WindowManager::class.java)
    private var shown by mutableStateOf(false)
    private var touched by mutableStateOf(false)
    /** Where the card is in the window. */
    private var card = Rect.Zero
    private val scope = MainScope()
    private var root: FrameLayout? = null

    private fun open(content: PopupContent, layout: PopupLayout, visibleMs: Long, buds: PopupBuds?): Boolean {
        val controls = buds?.let { PopupControls(content.noise, content.level, content.eq, it, scope) }
        // At least until the picture has arrived and could be looked at.
        val stays = if (layout.item(PopupLayout.Widget.PICTURE) == null) visibleMs else maxOf(visibleMs, layout.entrance.millis + 1500)
        return open(stays, { controls?.busy == true }, {
            if (layout.items.any { it.widget in LIVE }) {
                delay(600) // Android lets the app connect only once the card is on screen
                controls?.read()
            }
        }, { width, height -> popupScale(layout, width, height) }) { shown, close, gone, modifier ->
            PopupCard(content, layout, shown, onClose = close, modifier, controls = controls, onGone = gone)
        }
    }

    private fun open(stays: Long, busy: () -> Boolean, begin: suspend () -> Unit, scaled: (Dp, Dp) -> Float, body: PopupBody): Boolean {
        val look = BatteryPopups.look(context).value
        saved.performRestore(null)
        registry.currentState = Lifecycle.State.RESUMED
        val view = @SuppressLint("ViewConstructor") object : FrameLayout(context) {
            override fun dispatchTouchEvent(event: MotionEvent): Boolean {
                when (event.actionMasked) {
                    MotionEvent.ACTION_OUTSIDE -> { shown = false; return true }
                    // The window is wider than the card and leaves room above it to bounce into: a touch there is one next to it.
                    MotionEvent.ACTION_DOWN -> if (!card.contains(Offset(event.x, event.y))) { shown = false; return true } else touched = true
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> touched = false
                }
                return super.dispatchTouchEvent(event)
            }
        }
        view.setViewTreeLifecycleOwner(this)
        view.setViewTreeSavedStateRegistryOwner(this)
        view.addView(ComposeView(context).apply {
            setContent {
                PopupTheme(look) {
                    LaunchedEffect(Unit) {
                        shown = true
                        performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK)
                    }
                    LaunchedEffect(Unit) { begin() }
                    // The time starts anew after every touch and does not run while something is being changed.
                    val waits = touched || busy()
                    LaunchedEffect(waits) {
                        if (waits) return@LaunchedEffect
                        delay(stays)
                        shown = false
                    }
                    // The same edge all around. Only navigation buttons keep their place, the gesture bar lies over the card's own margin.
                    BoxWithConstraints(Modifier.fillMaxWidth().windowInsetsPadding(WindowInsets.tappableElement.only(WindowInsetsSides.Bottom)).padding(6.dp).padding(top = POPUP_HEADROOM - 6.dp), contentAlignment = Alignment.BottomCenter) {
                        // A tall card on a low screen (phone on its side) gets smaller as a whole.
                        val full = LocalDensity.current
                        val scale = scaled(maxWidth, maxHeight)
                        CompositionLocalProvider(LocalDensity provides Density(full.density * scale, full.fontScale)) {
                            body(shown, { shown = false }, ::close, Modifier.onGloballyPositioned { card = it.boundsInRoot() })
                        }
                    }
                }
            }
        })
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH or WindowManager.LayoutParams.FLAG_DIM_BEHIND,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.BOTTOM
            dimAmount = 0.32f
            fitInsetsTypes = 0 // down to the edge, so the card comes from the very bottom
            title = "FlyEQ battery card"
        }
        return try {
            windows.addView(view, params)
            root = view
            true
        } catch (e: RuntimeException) { // the permission was taken away a moment ago
            Log.w("BatteryPopup", "The card could not be shown", e)
            registry.currentState = Lifecycle.State.DESTROYED
            false
        }
    }

    private fun close() {
        val view = root ?: return
        root = null
        if (current === this) current = null
        scope.cancel() // a change on its way is finished by the service
        // After the frame that called this: the view must not go while it is drawn.
        view.post {
            runCatching { windows.removeViewImmediate(view) }
            registry.currentState = Lifecycle.State.DESTROYED
        }
    }

    companion object {
        @SuppressLint("StaticFieldLeak") // the application context, and only while the card is up
        private var current: PopupWindow? = null
        /** These show what the earbuds are set to. A card without them connects to nothing. */
        private val LIVE = setOf(PopupLayout.Widget.NOISE, PopupLayout.Widget.EQ, PopupLayout.Widget.LEVEL)

        fun allowed(context: Context) = Settings.canDrawOverlays(context)

        /** Android shows no such window on the lock screen, and nobody sees it while the screen is off. */
        fun possible(context: Context) = allowed(context) &&
            context.getSystemService(PowerManager::class.java).isInteractive &&
            !context.getSystemService(KeyguardManager::class.java).isKeyguardLocked

        /** False when Android refuses the window. */
        fun show(context: Context, content: PopupContent, layout: PopupLayout, visibleMs: Long, buds: PopupBuds? = null): Boolean =
            show(context, visibleMs) { open(content, layout, it, buds) }

        /** Another card than the battery's, such as the one for new earbuds. [scaled]: how much smaller it is drawn where it does not fit. */
        internal fun show(context: Context, visibleMs: Long, scaled: (Dp, Dp) -> Float, body: PopupBody): Boolean =
            show(context, visibleMs) { open(it, { false }, {}, scaled, body) }

        private fun show(context: Context, visibleMs: Long, open: PopupWindow.(Long) -> Boolean): Boolean {
            current?.close()
            val app = context.applicationContext
            // Longer for people who set "Time to take action" in the accessibility settings.
            val ms = app.getSystemService(AccessibilityManager::class.java)
                .getRecommendedTimeoutMillis(visibleMs.toInt(), AccessibilityManager.FLAG_CONTENT_TEXT or AccessibilityManager.FLAG_CONTENT_CONTROLS)
            val window = PopupWindow(app.inAppLanguage())
            return window.open(ms.toLong()).also { if (it) current = window }
        }

        fun dismiss() { current?.shown = false }
    }
}

/** Shown or on its way out; closes it; to be called once it is out of sight; where the card is, for touches next to it. */
internal typealias PopupBody = @Composable (shown: Boolean, close: () -> Unit, gone: () -> Unit, modifier: Modifier) -> Unit

/**
 * With the language chosen for FlyEQ in the system settings. Android applies it to screens only: a process started by a
 * Bluetooth signal still has the system's language.
 */
internal fun Context.inAppLanguage(): Context {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return this
    val chosen = getSystemService(LocaleManager::class.java).applicationLocales
    return if (chosen.isEmpty) this else createConfigurationContext(Configuration().apply { setLocales(chosen) })
}
