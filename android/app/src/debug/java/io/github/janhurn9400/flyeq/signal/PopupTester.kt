package io.github.janhurn9400.flyeq.signal

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.graphics.PixelFormat
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import android.view.Gravity
import android.view.MotionEvent
import android.view.ViewConfiguration
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.BatteryChargingFull
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.setViewTreeLifecycleOwner
import androidx.savedstate.SavedStateRegistryController
import androidx.savedstate.SavedStateRegistryOwner
import androidx.savedstate.setViewTreeSavedStateRegistryOwner
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.popup.BatteryPopups
import io.github.janhurn9400.flyeq.popup.NearbyEarbuds
import io.github.janhurn9400.flyeq.popup.PopupBuds
import io.github.janhurn9400.flyeq.popup.PopupEQ
import io.github.janhurn9400.flyeq.popup.PopupReading
import io.github.janhurn9400.flyeq.popup.PopupWindow
import io.github.janhurn9400.flyeq.race.DeviceProfile
import io.github.janhurn9400.flyeq.race.HeadsetColor
import io.github.janhurn9400.flyeq.race.NoiseControl
import io.github.janhurn9400.flyeq.ui.ActionGroup
import io.github.janhurn9400.flyeq.ui.ButtonLabel
import io.github.janhurn9400.flyeq.ui.ConnectedChoice
import io.github.janhurn9400.flyeq.ui.FilledTonalButton
import io.github.janhurn9400.flyeq.ui.FlyEQTheme
import io.github.janhurn9400.flyeq.ui.IconButton
import java.io.IOException
import java.net.InetSocketAddress
import java.net.Socket
import kotlin.math.exp
import kotlin.math.hypot
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONArray
import org.json.JSONObject

/**
 * Debug builds only: made-up earbuds whose signals come over the emulator's simulated Bluetooth. A phone cannot hear
 * itself, so `tools/popup_beacons.py` on the computer sends them; from there everything is the real thing: the search by
 * the Bluetooth chip, the switch in the settings, the rules and the card. Emulator only.
 */
object PopupSimulator {
    /** [address]: the pair named in the short signal, if there is one ([names]). [status]: the signals with the battery. [again]: as if just seen. */
    class Case(val title: String, val address: String, val status: List<ByteArray>, val again: Boolean = false, val names: Boolean = true, val support: Pair<AppModel.Support, String?>? = null)

    private const val EARBUDS = "02:00:00:00:00:01"
    private const val HEADPHONES = "02:00:00:00:00:02"
    private const val STRANGER = "02:00:00:00:00:03"
    /** Nobody's, in pairing mode. "Connect" only pretends to pair these two; the third one really tries, which fails. */
    private const val NEW = "02:00:00:00:00:04"
    private const val NEW_UNSUPPORTED = "02:00:00:00:00:05"
    private const val NEW_REAL = "02:00:00:00:00:06"
    private const val GONE = 0xFF
    private const val PORT = 8737
    /** The search saves power and may take a few seconds, then it listens for up to 7 for the battery. */
    private const val WAIT_MS = 14_000L

    val profiles = listOf(
        DeviceProfile(id = "tester-earbuds", name = "Test Earbuds", linkIDs = listOf("bt:$EARBUDS")),
        DeviceProfile(id = "tester-headphones", name = "Test Headphones", linkIDs = listOf("bt:$HEADPHONES"),
            reportedColor = HeadsetColor.MIDNIGHT.id),
    )

    private fun charging(percent: Int) = percent or 0x80

    /** The status form, left earbud first; `0x13` long as some clones send it, the longer one does not fit into netsim. */
    private fun status(model: Int, vararg levels: Int) = ByteArray(21).also { b ->
        intArrayOf(0x07, 0x13, 0x01, model shr 8, model and 0xFF, 0x75, 0xAA, 0xB7, 0x31, 0x00, 0x04, 0x00).forEachIndexed { i, v -> b[i] = v.toByte() }
        levels.forEachIndexed { i, v -> b[12 + i] = v.toByte() }
    }

    private fun earbuds(left: Int, right: Int, case: Int) = status(0x1420, left, right, case)
    private fun headphones(level: Int) = status(0x1F20, level)

    val looks = listOf(
        listOf(Case("In the Case", EARBUDS, listOf(earbuds(charging(100), charging(95), 62))),
            Case("Taken Out", EARBUDS, listOf(earbuds(78, 74, 60)))),
        listOf(Case("Low Battery", EARBUDS, listOf(earbuds(12, 8, 5))),
            Case("Only Left", EARBUDS, listOf(earbuds(64, GONE, 40)))),
        listOf(Case("Without Case", EARBUDS, listOf(earbuds(55, 57, 0))),
            Case("Case Charging", EARBUDS, listOf(earbuds(charging(30), charging(35), charging(48))))),
        listOf(Case("Headphones", HEADPHONES, listOf(headphones(81))),
            Case("… Charging", HEADPHONES, listOf(headphones(charging(23))))),
    )
    /** In pairing mode, nobody's yet. On the overview or in the setup they appear on the page itself. */
    val new = listOf(
        listOf(Case("New, Works", NEW, listOf(earbuds(90, 90, 90)), support = AppModel.Support.YES to "Pro 2 V5.3 TB"),
            Case("New, Does Not", NEW_UNSUPPORTED, listOf(status(0x2720, 80, 80, 80)), support = AppModel.Support.NO to null)),
        listOf(Case("New Headphones", NEW, listOf(headphones(70)), support = AppModel.Support.YES to "Max V3 TB"),
            Case("New, Gone Again", NEW_REAL, listOf(status(0x1920, 80, 80, 80)))),
    )
    /** Nothing may come up for these. */
    val quiet = listOf(
        listOf(Case("Someone Else's", STRANGER, listOf(earbuds(90, 90, 90)), names = false),
            Case("Two Pairs", EARBUDS, listOf(earbuds(70, 70, 70), earbuds(20, 25, 30)))),
        listOf(Case("Same Pair Again", EARBUDS, listOf(earbuds(77, 73, 60)), again = true)),
    )

    /** Stands in for the control connection, so the card's own controls can be tried as well. */
    private class MadeUpBuds : PopupBuds {
        override suspend fun read(): PopupReading {
            delay(1_500)
            return PopupReading(NoiseControl.ADAPTIVE, 0, PopupEQ("Clear Voices", List(48) { 5 * exp(-(it - 28) * (it - 28) / 60.0) - 2 }, false))
        }
        override suspend fun transparencyOn(): PopupReading { delay(1_500); return PopupReading(NoiseControl.TRANSPARENCY, 0) }
        override suspend fun setLevel(centi: Int): PopupReading { delay(400); return PopupReading(NoiseControl.TRANSPARENCY, centi) }
    }

    fun buds(id: String): PopupBuds? = if (profiles.any { it.id == id }) MadeUpBuds() else null

    class Result(val text: String, val shown: Boolean)

    /** Sends the signals and waits for what the app makes of them. */
    suspend fun send(context: Context, case: Case): Result {
        val address = case.address.split(':').map { it.toInt(16).toByte() }.toByteArray()
        // The battery bytes hold the placeholder, so the battery has to come from the status signal.
        val short = byteArrayOf(0x07, 0x0F, 0x00) + case.status.first().copyOfRange(3, 5) + address +
            byteArrayOf(0x35, 0x35, 0x35, 0x64, 0x39, 0x00)
        // Otherwise the same pair would be ignored for a minute.
        val isNew = new.any { case in it }
        NearbyEarbuds.forget(context)
        NearbyEarbuds.testSupport = { a -> case.support.takeIf { a == case.address } }
        if (!case.again) profiles.forEach { BatteryPopups.forget(context, it.id) }
        val outcome = CompletableDeferred<BatteryPopups.Outcome>()
        BatteryPopups.onOutcome = { outcome.complete(it) }
        try {
            transmit(if (isNew) listOf(short) else (if (case.names) listOf(short) else emptyList()) + case.status)?.let { return Result(it, false) }
            val on = BatteryPopups.enabled(context).value
            return when (withTimeoutOrNull(WAIT_MS) { outcome.await() }) {
                BatteryPopups.Outcome.SHOWN -> Result("Shown: ${case.title}", true)
                BatteryPopups.Outcome.APP_OPEN -> Result("Heard, but FlyEQ itself is open, so no card. Leave the app first.", false)
                BatteryPopups.Outcome.SEEN_BEFORE -> Result("Heard, but this pair was there less than a minute ago.", false)
                BatteryPopups.Outcome.NO_BATTERY -> Result(if (case.status.size > 1) "Heard, but it is unclear whose battery it is."
                    else "Heard, but no battery. Android allows about 5 searches in 30 s: wait a little.", false)
                BatteryPopups.Outcome.NOT_CLEAR -> Result("Heard, but too weak or too rarely for new earbuds.", false)
                BatteryPopups.Outcome.REFUSED -> Result("Heard, but Android does not let FlyEQ show it.", false)
                null -> Result(if (!on) "Signal sent, nothing happened: Battery Pop-up is off."
                    else if (!BatteryPopups.allowed(context)) "Signal sent, nothing happened: a permission is missing."
                    else "Signal sent, FlyEQ did not react.", false)
            }
        } finally {
            BatteryPopups.onOutcome = null
            withContext(NonCancellable) { transmit(emptyList()) }
        }
    }

    /** Null when the signals are on the air, else why not. */
    private suspend fun transmit(signals: List<ByteArray>): String? = withContext(Dispatchers.IO) {
        try {
            Socket().use { socket ->
                socket.connect(InetSocketAddress("127.0.0.1", PORT), 1500)
                socket.soTimeout = 15_000
                val hex = signals.map { b -> b.joinToString("") { "%02X".format(it) } }
                socket.getOutputStream().write((JSONObject().put("signals", JSONArray(hex)).put("seconds", 15).toString() + "\n").toByteArray())
                socket.getInputStream().bufferedReader().readLine().takeIf { it != "ok" }?.let { "Not sent, $it" }
            }
        } catch (e: IOException) {
            "Not sent. Emulator only: start tools/popup_beacons.py on the computer."
        }
    }
}

/**
 * Opens the floating tester and leaves again. Asks for what the tester needs on the way. `--es send "Low Battery"` sends
 * that one right away; the result is in the log as `PopupTester`.
 */
class PopupTesterActivity : ComponentActivity() {
    private var asked = false
    private val ask = registerForActivityResult(ActivityResultContracts.RequestPermission()) { open() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        asked = savedInstanceState?.getBoolean("asked") == true
        if (savedInstanceState != null) return
        // Only the lock screen needs it.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) ask.launch(Manifest.permission.POST_NOTIFICATIONS) else open()
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putBoolean("asked", asked)
    }

    override fun onRestart() {
        super.onRestart()
        if (asked) open() // back from the system settings
    }

    private fun open() {
        if (Settings.canDrawOverlays(this)) {
            PopupTester.show(this, intent.getStringExtra("send"))
            finish()
        } else if (!asked) {
            asked = true
            startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.fromParts("package", packageName, null)))
        } else {
            Toast.makeText(this, "The tester needs \"Display over other apps\"", Toast.LENGTH_LONG).show()
            finish()
        }
    }
}

/** The floating button over all apps, which opens into the panel. Main thread only. */
class PopupTester private constructor(private val context: Context) : LifecycleOwner, SavedStateRegistryOwner {
    private val registry = LifecycleRegistry(this)
    private val saved = SavedStateRegistryController.create(this)
    override val lifecycle: Lifecycle get() = registry
    override val savedStateRegistry get() = saved.savedStateRegistry

    private val windows = context.getSystemService(WindowManager::class.java)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var pending: Job? = null
    private var root: FrameLayout? = null
    private var open by mutableStateOf(false)
    private var countdown by mutableIntStateOf(0)
    private var delayed by mutableIntStateOf(0)
    private var result by mutableStateOf("Tap one to send its Bluetooth signal.")

    private val params = WindowManager.LayoutParams(
        WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT,
        WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE, PixelFormat.TRANSLUCENT,
    ).apply {
        gravity = Gravity.TOP or Gravity.START
        x = 24
        y = 160
        title = "FlyEQ pop-up tester"
    }

    private fun attach() {
        saved.performRestore(null)
        registry.currentState = Lifecycle.State.RESUMED
        val view = Movable()
        view.setViewTreeLifecycleOwner(this)
        view.setViewTreeSavedStateRegistryOwner(this)
        view.addView(ComposeView(context).apply { setContent { FlyEQTheme { Tester() } } })
        windows.addView(view, params)
        root = view
        BatteryPopups.setTesterProfiles(context, PopupSimulator.profiles)
        val eq = PopupEQ("Warm Evening", List(48) { 7 * exp(-it / 10.0) - 2 * exp(-(it - 24) * (it - 24) / 50.0) }, centered = false)
        PopupSimulator.profiles.forEach {
            // The earbuds in another mode than the headphones: the level is greyed out for them at first.
            val earbuds = it.reportedColor == null
            BatteryPopups.setStatus(context, it.id, BatteryPopups.Status(if (earbuds) NoiseControl.ANC else NoiseControl.TRANSPARENCY, eq, if (earbuds) 0 else 300, true))
        }
        BatteryPopups.testBuds = PopupSimulator::buds
    }

    /** Above the card's dimmed background, where Android would swallow the first touch. */
    private fun raise() {
        val view = root ?: return
        windows.removeViewImmediate(view)
        windows.addView(view, params)
    }

    private fun close() {
        scope.cancel()
        BatteryPopups.setTesterProfiles(context, emptyList())
        BatteryPopups.testBuds = null
        NearbyEarbuds.testSupport = null
        root?.let { view -> view.post { windows.removeViewImmediate(view); registry.currentState = Lifecycle.State.DESTROYED } }
        root = null
        current = null
    }

    private fun send(case: PopupSimulator.Case) {
        pending?.cancel()
        pending = scope.launch {
            // Small again, or the panel lies behind the card.
            if (delayed == 1) {
                open = false
                try { for (s in 5 downTo 1) { countdown = s; delay(1000) } } finally { countdown = 0 }
            }
            result = "${case.title}: on the air, waiting for FlyEQ …"
            val r = PopupSimulator.send(context, case)
            result = r.text
            Log.d("PopupTester", "${case.title}: ${r.text}")
            open = !r.shown
            if (r.shown) raise()
        }
    }

    /** Follows the finger by its place on the screen: the window itself moves, so places inside it are no use. */
    @SuppressLint("ViewConstructor")
    private inner class Movable : FrameLayout(context) {
        private val slop = ViewConfiguration.get(context).scaledTouchSlop
        private var downX = 0f; private var downY = 0f
        private var fromX = 0; private var fromY = 0

        override fun onInterceptTouchEvent(e: MotionEvent): Boolean {
            if (e.actionMasked == MotionEvent.ACTION_DOWN) {
                downX = e.rawX; downY = e.rawY
                val place = IntArray(2).also(::getLocationOnScreen)
                // Where Android really put it: an open panel may stand further in than asked for.
                fromX = params.x.coerceAtMost(place[0]); fromY = params.y
            }
            return e.actionMasked == MotionEvent.ACTION_MOVE && hypot(e.rawX - downX, e.rawY - downY) > slop
        }

        @SuppressLint("ClickableViewAccessibility") // only drags end up here
        override fun onTouchEvent(e: MotionEvent): Boolean {
            if (e.actionMasked == MotionEvent.ACTION_MOVE) {
                val area = windows.currentWindowMetrics.bounds
                params.x = (fromX + e.rawX - downX).toInt().coerceIn(0, (area.width() - width).coerceAtLeast(0))
                params.y = (fromY + e.rawY - downY).toInt().coerceIn(0, (area.height() - height).coerceAtLeast(0))
                windows.updateViewLayout(this, params)
            }
            return true
        }
    }

    @OptIn(ExperimentalMaterial3ExpressiveApi::class)
    @Composable
    private fun Tester() {
        if (!open) {
            FloatingActionButton(onClick = { PopupWindow.dismiss(); open = true }, modifier = Modifier.padding(8.dp)) {
                if (countdown > 0) Text("$countdown", Modifier.semantics { contentDescription = "Open the pop-up tester" }, style = MaterialTheme.typography.titleLarge)
                else Icon(Icons.Rounded.BatteryChargingFull, "Open the pop-up tester")
            }
            return
        }
        Surface(Modifier.padding(8.dp).width(312.dp), shape = RoundedCornerShape(28.dp),
            color = MaterialTheme.colorScheme.surfaceContainerHigh, shadowElevation = 6.dp) {
            Column(Modifier.padding(16.dp, 8.dp, 16.dp, 16.dp).animateContentSize(MaterialTheme.motionScheme.defaultSpatialSpec()),
                Arrangement.spacedBy(8.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Pop-up Tester", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                    IconButton(onClick = { open = false }) { Icon(Icons.Rounded.Remove, "Make it small") }
                    IconButton(onClick = ::close) { Icon(Icons.Rounded.Close, "Close the tester") }
                }
                val on by BatteryPopups.enabled(context).collectAsStateWithLifecycle()
                Text(if (on) "Battery Pop-up is on" else "Battery Pop-up is off", style = MaterialTheme.typography.labelLarge,
                    color = if (on) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.error)
                Text(result, maxLines = 4, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                ConnectedChoice(remember { listOf("Right Away", "In 5 s") }, delayed, Modifier.fillMaxWidth()) { delayed = it }
                Cases(PopupSimulator.looks)
                Text("New earbuds nearby", style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.primary)
                Cases(PopupSimulator.new)
                Text("Nothing may come up", style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.primary)
                Cases(PopupSimulator.quiet)
            }
        }
    }

    @Composable
    private fun Cases(rows: List<List<PopupSimulator.Case>>) = rows.forEach { row ->
        ActionGroup(*row.map { case ->
            val button: @Composable (Modifier) -> Unit = { m -> FilledTonalButton({ send(case) }, m) { ButtonLabel(case.title) } }
            button
        }.toTypedArray())
    }

    companion object {
        @SuppressLint("StaticFieldLeak") // the application context, until the user closes it
        private var current: PopupTester? = null

        fun show(context: Context, send: String?) {
            val tester = current ?: PopupTester(context.applicationContext).also { it.attach(); current = it }
            (PopupSimulator.looks + PopupSimulator.new + PopupSimulator.quiet).flatten().firstOrNull { it.title == send }?.let(tester::send)
        }
    }
}
