package io.github.janhurn9400.flyeq.popup

import android.annotation.SuppressLint
import android.app.Application
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import androidx.lifecycle.AndroidViewModel
import io.github.janhurn9400.flyeq.BuildConfig
import io.github.janhurn9400.flyeq.DemoMode
import io.github.janhurn9400.flyeq.race.BatteryPopup
import io.github.janhurn9400.flyeq.race.ProximitySignal
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** One line of the capture: a signal (repeats counted), a mark set by hand, or a connection coming and going. */
data class Entry(
    val id: Int, val first: Long, val last: Long = first, val mark: String? = null,
    val signal: ProximitySignal? = null, val sender: String = "", val paired: Boolean = false,
    val count: Int = 1, val strongest: Int = 0,
)

/**
 * Listens for pop-up signals and writes down what came when. Receives only: no connection, nothing sent to earbuds. Behind the
 * signal check of the battery pop-up (its log is for people who want to look closer) and the debug build's "FlyEQ Signals".
 */
@SuppressLint("MissingPermission") // The page asks before it starts.
class SignalScan(private val app: Application) : AndroidViewModel(app) {
    /** Oldest first. */
    val entries = mutableStateListOf<Entry>()
    var running by mutableStateOf(false)
        private set
    var error by mutableStateOf<String?>(null)
    /** Every close signal since the last mark, for [io.github.janhurn9400.flyeq.race.SignalCheck]. */
    val sinceMark = ArrayList<BatteryPopup.Heard>()
    private var demo: Job? = null
    /** Somebody else's earbuds in the next room stay out of the capture. */
    var closeOnly by mutableStateOf(true)
    /** The background search of the later pop-up depends on it, so it is on; off shows whether it hides signals. */
    var hardwareFilter by mutableStateOf(true)
        private set

    private val adapter = app.getSystemService(BluetoothManager::class.java)?.adapter
    private val index = HashMap<String, Int>()
    private var paired = emptySet<String>()

    private val callback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) = heard(
            result.scanRecord?.getManufacturerSpecificData(ProximitySignal.COMPANY), result.device.address, result.rssi)
        override fun onScanFailed(errorCode: Int) {
            error = "The phone refused the scan (error $errorCode). Wait half a minute and start again."
            stop()
        }
    }

    /** Whether the earbuds were already connected matters for the capture, so it is noted by itself. */
    private val connections = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            mark(if (intent.action == BluetoothDevice.ACTION_ACL_CONNECTED) "A Bluetooth device connected" else "A Bluetooth device disconnected")
        }
    }

    fun start() {
        if (BuildConfig.DEBUG && DemoMode.enabled) { running = true; mark("Listening (simulated)"); return }
        val scanner = adapter?.takeIf { it.isEnabled }?.bluetoothLeScanner
        if (scanner == null) { error = "Bluetooth is off."; return }
        if (running) return
        error = null
        paired = adapter.bondedDevices.orEmpty().map { it.address }.toSet()
        val filter = ScanFilter.Builder().apply {
            if (hardwareFilter) setManufacturerData(ProximitySignal.COMPANY, byteArrayOf(ProximitySignal.TYPE.toByte()), byteArrayOf(-1))
        }.build()
        runCatching {
            scanner.startScan(listOf(filter), ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(), callback)
        }.onFailure { error = "The scan did not start: ${it.message}"; return }
        ContextCompat.registerReceiver(app, connections, IntentFilter(BluetoothDevice.ACTION_ACL_CONNECTED).apply {
            addAction(BluetoothDevice.ACTION_ACL_DISCONNECTED)
        }, ContextCompat.RECEIVER_EXPORTED)
        running = true
        mark(if (hardwareFilter) "Listening" else "Listening without the hardware filter")
    }

    fun stop() {
        if (!running) return
        running = false
        demo?.cancel()
        runCatching { adapter?.bluetoothLeScanner?.stopScan(callback) }
        runCatching { app.unregisterReceiver(connections) }
        mark("Stopped")
    }

    fun useHardwareFilter(on: Boolean) {
        val again = running
        stop()
        hardwareFilter = on
        if (again) start()
    }

    fun mark(text: String) {
        entries += Entry(entries.size, System.currentTimeMillis(), mark = text)
        // After a mark the same signal gets a line of its own, so it shows what was sent before and after.
        index.clear()
        sinceMark.clear()
    }

    /** Debug build without Bluetooth: made-up signals, as if the case had just been opened. */
    fun simulate(signals: List<ByteArray>) {
        demo?.cancel()
        demo = MainScope().launch {
            delay(2_500)
            while (running) { signals.forEach { heard(it, "02:00:00:00:10:01", -48) }; delay(700) }
        }
    }

    fun clear() { entries.clear(); index.clear(); sinceMark.clear() }

    fun heard(data: ByteArray?, sender: String, rssi: Int) {
        if (closeOnly && rssi < CLOSE) return
        val signal = ProximitySignal.parse(data) ?: return
        sinceMark += BatteryPopup.Heard(sender, rssi, signal)
        val now = System.currentTimeMillis()
        val key = sender + signal.maskedHex() + signal.address
        val at = index[key]
        if (at != null) {
            val e = entries[at]
            entries[at] = e.copy(last = now, count = e.count + 1, strongest = maxOf(e.strongest, rssi))
            return
        }
        index[key] = entries.size
        entries += Entry(entries.size, now, signal = signal, sender = ProximitySignal.maskAddress(sender),
            paired = signal.address in paired || sender in paired, strongest = rssi)
    }

    /** For sharing. Addresses are masked and no names are written, so it can go into an issue. */
    fun report(): String = buildString {
        appendLine("FlyEQ pop-up signal capture")
        appendLine("App ${BuildConfig.VERSION_NAME}, Android ${Build.VERSION.RELEASE}, ${Build.MANUFACTURER} ${Build.MODEL}")
        appendLine("Only close signals: ${if (closeOnly) "yes" else "no"}")
        for (e in entries) {
            appendLine()
            val s = e.signal
            if (s == null) { appendLine("${clock(e.first)}  == ${e.mark} =="); continue }
            appendLine("${clock(e.first)} to ${clock(e.last)}  ${e.count}x, up to ${e.strongest} dBm, sender ${e.sender}")
            appendLine("  ${s.maskedHex()}")
            describe(e).forEach { appendLine("  $it") }
        }
    }

    override fun onCleared() = stop()

    companion object {
        const val CLOSE = -70
        fun clock(time: Long): String = SimpleDateFormat("HH:mm:ss.SSS", Locale.ROOT).format(Date(time))

        fun title(s: ProximitySignal): String = when {
            s.form == ProximitySignal.Form.OTHER -> "Unknown form"
            else -> s.modelName ?: "Model %04X".format(s.model)
        }

        fun describe(e: Entry): List<String> {
            val s = e.signal ?: return emptyList()
            return listOfNotNull(
                "Model: ${title(s)}${if (s.form == ProximitySignal.Form.SHORT) " (short form)" else ""}",
                s.standard?.let { "Battery, 10 % steps: ${text(it)}" },
                s.open?.let { "Battery, 1 % steps: ${text(it)}" },
                s.lid?.let { if (it == ProximitySignal.Lid.OPEN) "Lid: open" else "Lid: closed" },
                s.address?.let { "Names the address ${ProximitySignal.maskAddress(it)}" },
                if (e.paired) "Paired with this phone" else null,
            )
        }

        private fun text(b: ProximitySignal.Batteries): String =
            listOf("" to b.headphones, "L " to b.left, "R " to b.right, "Case " to b.case).mapNotNull { (name, level) ->
                level?.let { name + (it.percent?.let { p -> "$p %" } ?: "–") + if (it.charging) " charging" else "" }
            }.joinToString(", ")
    }
}
