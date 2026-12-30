package io.github.janhurn9400.flyeq.popup

import android.content.Context
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import io.github.janhurn9400.flyeq.flyEQ
import io.github.janhurn9400.flyeq.race.NoiseControl
import io.github.janhurn9400.flyeq.widget.BudsActionService
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/** What the earbuds report when the card comes up and after a change made on it. */
data class PopupReading(val noise: NoiseControl?, val level: Int?, val eq: PopupEQ? = null)

/** The earbuds behind the card. Null: they could not be reached. */
interface PopupBuds {
    /** Changes nothing. */
    suspend fun read(): PopupReading?
    suspend fun transparencyOn(): PopupReading?
    suspend fun setLevel(centi: Int): PopupReading?
}

/**
 * The real ones, the way of the home screen widget: connect (only to earbuds that already are the phone's headphones),
 * do the one thing, let go of the channel. [read] writes nothing at all; the changes go through the app's own checks.
 */
class ConnectedBuds(private val context: Context, private val profile: String) : PopupBuds {
    override suspend fun read() = run(BudsActionService.ACTION_READ, 0)
    override suspend fun transparencyOn() = run(BudsActionService.ACTION_TRANSPARENCY, 0)
    override suspend fun setLevel(centi: Int) = run(BudsActionService.ACTION_LEVEL, centi)

    private suspend fun run(action: String, level: Int): PopupReading? {
        val done = BudsActionService.await(context, BudsActionService.intent(context, action)
            .putExtra(BudsActionService.EXTRA_PROFILE, profile).putExtra(BudsActionService.EXTRA_LEVEL, level))
        val model = context.flyEQ
        return if (done) model.popupStatus(model.buds.value).let { PopupReading(it.noise, it.level, it.eq) } else null
    }
}

/** What can be changed on one card while it is up. Starts with the state of the last connection. */
@Stable
class PopupControls(noise: NoiseControl?, level: Int?, eq: PopupEQ?, private val buds: PopupBuds, private val scope: CoroutineScope) {
    var noise by mutableStateOf(noise)
        private set
    var level by mutableStateOf(level)
        private set
    var eq by mutableStateOf(eq)
        private set
    /** The EQ is the one playing, not the one of the last connection. */
    var eqLive by mutableStateOf(false)
        private set
    /** Read from the earbuds just now, no longer from the last connection. */
    var live by mutableStateOf(false)
        private set
    var busy by mutableStateOf(false)
        private set
    var failed by mutableStateOf(false)
        private set
    /** Picked while another change was under way: only the latest follows. */
    private var next: Int? = null

    /** Quiet: when the earbuds are not reached, the card goes on showing the last connection, and says so. */
    fun read() {
        scope.launch {
            val reading = buds.read() ?: return@launch
            show(reading)
        }
    }

    private fun show(reading: PopupReading) {
        reading.eq?.let { eq = it; eqLive = true }
        // Something is being changed right now: that one reports by itself.
        if (busy) return
        noise = reading.noise
        if (next == null) level = reading.level ?: level
        live = true
    }

    fun transparencyOn() { if (!busy) scope.launch { work { buds.transparencyOn() } } }

    fun setLevel(centi: Int) {
        val before = level
        level = centi
        if (busy) { next = centi; return }
        scope.launch {
            var ok = work { buds.setLevel(centi) }
            while (ok) { val n = next ?: break; next = null; level = n; ok = work { buds.setLevel(n) } }
            next = null
            if (!ok) level = before
        }
    }

    private suspend fun work(block: suspend () -> PopupReading?): Boolean {
        busy = true
        failed = false
        val reading = try { block() } finally { busy = false }
        failed = reading == null
        reading?.let(::show)
        return reading != null
    }
}
