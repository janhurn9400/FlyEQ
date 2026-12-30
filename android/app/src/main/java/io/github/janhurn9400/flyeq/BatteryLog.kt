package io.github.janhurn9400.flyeq

import android.content.Context
import io.github.janhurn9400.flyeq.race.Battery
import io.github.janhurn9400.flyeq.race.BatteryHistory
import io.github.janhurn9400.flyeq.race.BatterySample
import io.github.janhurn9400.flyeq.race.NoiseControl
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import java.io.File

/**
 * The battery log of the connected earbuds: every reading the app sees while connected, kept on this device only
 * (one file per pair, by Bluetooth name). [BatteryHistory] turns it into remaining time, the length of a full
 * charge, battery health and charge cycles. Mirror of BatteryLog on iOS and the Mac.
 */
class BatteryLog(context: Context, private val demo: Boolean, private val scope: CoroutineScope) {
    private val dir = File(context.filesDir, if (demo) "BatteryLog-Demo" else "BatteryLog")

    /** The log; a new instance on every change, so Compose sees it. */
    private val _history = MutableStateFlow(BatteryHistory())
    val history: StateFlow<BatteryHistory> = _history.asStateFlow()
    private var device: String? = null
    private var lastSave = 0L
    private var dirty = false

    /**
     * Switches to the log of [name] (a different pair keeps its own history). [legacyName]: the Bluetooth name the log
     * was kept under before profiles; that file moves over once, to the first profile that asks for it.
     */
    fun use(name: String, legacyName: String? = null) {
        if (name == device) return
        save()
        device = name
        if (legacyName != null && !file(name).exists()) file(legacyName).takeIf { it.exists() }?.renameTo(file(name))
        var h = file(name).takeIf { it.exists() }?.let { runCatching { BatteryHistory.decode(it.readText()) }.getOrNull() }
        if (demo && (h == null || h.samples.isEmpty())) h = DemoBatteryHistory.make(System.currentTimeMillis() / 1000.0)
        _history.value = h ?: BatteryHistory()
    }

    fun record(battery: Battery, noise: NoiseControl?, now: Long = System.currentTimeMillis()) {
        if (device == null) return
        val sample = BatterySample.of(battery, noise, now)
        // The model reports every state change, most of them with the same battery: check before copying the log.
        if (!_history.value.accepts(sample)) return
        val next = BatteryHistory(_history.value.samples)
        next.record(sample)
        _history.value = next
        dirty = true
        // Rewriting the whole file on every push (about once a minute) is wasteful: at most every 5 minutes, and
        // when the app goes to the background.
        if (now - lastSave >= SAVE_INTERVAL) save()
    }

    fun save() {
        val name = device ?: return
        if (!dirty) return
        dirty = false
        lastSave = System.currentTimeMillis()
        val text = _history.value.encode()
        scope.launch(Dispatchers.IO) {
            runCatching {
                dir.mkdirs()
                val tmp = File(dir, file(name).name + ".tmp")
                tmp.writeText(text)
                tmp.renameTo(file(name))
            }
        }
    }

    /** Deletes the log of a device profile that was deleted. */
    fun remove(name: String) {
        if (name == device) {
            device = null
            _history.value = BatteryHistory()
            dirty = false
        }
        file(name).delete()
    }

    /** Deletes the log of the current earbuds. */
    fun clear() {
        val name = device ?: return
        _history.value = BatteryHistory()
        dirty = false
        file(name).delete()
    }

    private fun file(name: String): File = file(dir, name)

    companion object {
        private const val SAVE_INTERVAL = 5 * 60 * 1000L

        /** What is stored for a profile, for the battery pop-up while the app is closed. */
        fun stored(context: Context, name: String): BatteryHistory? = file(File(context.filesDir, "BatteryLog"), name).takeIf { it.exists() }
            ?.let { runCatching { BatteryHistory.decode(it.readText()) }.getOrNull() }

        private fun file(dir: File, name: String): File {
            // The name may contain anything; a stable hash (FNV-1a, as on iOS) keeps the file name safe.
            var hash = -0x340d631b7bdddcdbL
            for (b in name.toByteArray()) hash = (hash xor (b.toLong() and 0xFF)) * 0x100000001b3L
            return File(dir, "%016x.json".format(hash))
        }
    }
}

/** Demo mode: five weeks of plausible listening, so the battery page has something to show. */
object DemoBatteryHistory {
    fun make(now: Double): BatteryHistory {
        val h = BatteryHistory()
        val day = 24 * 3600.0
        val begin = now - 35 * day
        var t = begin
        var left = 100
        var right = 100
        var case = 90
        var session = 0
        while (t < now - 3600) {
            // A listening session of 1–3 hours, ANC most of the time, a bit faster drain as the weeks go by.
            val age = (t - begin) / (35 * day)
            val anc = session % 4 != 3
            val pace = (if (anc) 4.6 else 5.6) * (1 - 0.08 * age)
            val minutes = 60 + (session * 37) % 120
            val noise = if (anc) NoiseControl.ANC else NoiseControl.TRANSPARENCY
            var elapsed = 0.0
            var nextLeft = pace * 60
            var nextRight = pace * 0.93 * 60
            while (elapsed < minutes * 60.0 && left > 8 && right > 8) {
                h.record(BatterySample(t + elapsed, left, right, case, noise = noise.raw))
                elapsed += 60
                if (elapsed >= nextLeft) { left -= 1; nextLeft += pace * 60 }
                if (elapsed >= nextRight) { right -= 1; nextRight += pace * 0.93 * 60 }
            }
            t += elapsed + 600
            // Back in the case: charge to 100, the case pays for it.
            while (left < 100 || right < 100) {
                left = minOf(100, left + 2)
                right = minOf(100, right + 2)
                case = maxOf(5, case - 1)
                h.record(BatterySample(t, left, right, case, left < 100, right < 100, noise = noise.raw))
                t += 120
            }
            if (case < 30) case = 100
            session += 1
            t += (4 + (session * 7) % 18) * 3600.0
        }
        return h
    }
}
