package io.github.janhurn9400.flyeq.popup

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.content.IntentCompat
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.MainActivity
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.flyEQ
import io.github.janhurn9400.flyeq.race.BatteryPopup
import io.github.janhurn9400.flyeq.race.EarbudShape
import io.github.janhurn9400.flyeq.race.Introduction
import io.github.janhurn9400.flyeq.widget.BudsActionService
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * New earbuds nearby: in pairing mode, next to the phone, and it does not know them yet. The open app listens for them while
 * nothing is connected ([search]) and shows them on its pages, never as a card over them; outside the app a card comes
 * while the battery pop-up is on ([heard]). After "Connect" Android itself asks whether to pair; then FlyEQ reads what they are, writes nothing, and says whether it supports them. The rules are in [Introduction].
 */
@SuppressLint("MissingPermission") // Every way in checks [BatteryPopups.allowed] or [canSearch] first.
object NearbyEarbuds {
    private const val TAG = "NearbyEarbuds"
    private const val KEY_OFFERED = "nearbyOffered"
    private const val CHANNEL = "nearby"
    private const val NOTIFICATION_ID = 9
    /** Long enough for a dozen signals; Android ends a receiver after about 10 s. */
    private const val LISTEN_MS = 4_000L
    /** Android allows five searches in 30 s, and the battery pop-up needs some of them. */
    private const val PAUSE_MS = 10_000L
    private const val VISIBLE_MS = 30_000L
    /** On a page of the app: how far back signals count together, and how long earbuds may be silent before the offer goes. */
    private const val WINDOW_MS = 5_000L
    private const val GONE_MS = 20_000L

    /** Goes with [BatteryPopups]. */
    internal fun cancel(context: Context) = NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)

    // ---- On the open app's own pages: needs no switch, only the "Nearby devices" permission

    enum class Stage { FOUND, CONNECTING, RESULT }
    data class InApp(val found: Introduction.Found, val stage: Stage = Stage.FOUND, val support: AppModel.Support? = null, val name: String? = null)

    private val _inApp = MutableStateFlow<InApp?>(null)
    val inApp: StateFlow<InApp?> = _inApp.asStateFlow()
    /** The open app listens by itself. */
    @Volatile private var searches = false
    private val declined = mutableSetOf<String>()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    fun canSearch(context: Context) = listOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
        .all { ContextCompat.checkSelfPermission(context, it) == PackageManager.PERMISSION_GRANTED }

    /** Listens until it is cancelled; what it finds is in [inApp]. */
    suspend fun search(context: Context) {
        val scanner = if (canSearch(context)) BatteryPopups.scanner(context) ?: return else return
        val heard = CopyOnWriteArrayList<Pair<Long, BatteryPopup.Heard>>()
        val callback = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, result: ScanResult) { heard(result)?.let { heard += SystemClock.elapsedRealtime() to it } }
        }
        try {
            searches = true
            scanner.startScan(listOf(BatteryPopups.scanFilter(Introduction.filter)),
                ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_BALANCED).build(), callback)
            var last = SystemClock.elapsedRealtime()
            while (true) {
                delay(300)
                val now = SystemClock.elapsedRealtime()
                heard.removeIf { now - it.first > WINDOW_MS }
                val shown = _inApp.value
                if (shown != null && shown.stage != Stage.FOUND) continue
                val found = Introduction.find(heard.map { it.second }) { it in declined || isPaired(context, it) }
                if (found != null) last = now
                if (found != null && found.address != shown?.found?.address) {
                    _inApp.value = InApp(found)
                    BatteryPopups.onOutcome?.invoke(BatteryPopups.Outcome.SHOWN)
                } else if (found == null && shown != null && now - last > GONE_MS) _inApp.value = null
            }
        } catch (e: RuntimeException) { // Bluetooth switched off, permission taken away
            if (e is CancellationException) throw e
            Log.w(TAG, "The search did not start", e)
        } finally {
            searches = false
            runCatching { scanner.stopScan(callback) }
            // A pairing under way goes on without the page.
            if (_inApp.value?.stage != Stage.CONNECTING) _inApp.value = null
        }
    }

    /** Heard by the background search while the app is open (other earbuds are connected, or its first page is showing). */
    private fun present(found: Introduction.Found) {
        if (_inApp.value.let { it != null && it.stage != Stage.FOUND }) return
        val shown = InApp(found)
        _inApp.value = shown
        scope.launch { delay(VISIBLE_MS); if (_inApp.value === shown) _inApp.value = null }
    }

    fun connect(context: Context) {
        val shown = _inApp.value ?: return
        if (shown.stage == Stage.CONNECTING) return
        remember(context, shown.found.address)
        _inApp.value = shown.copy(stage = Stage.CONNECTING)
        scope.launch {
            val (support, name) = check(context.applicationContext, shown.found.address)
            // The app itself goes on with new earbuds it can work with.
            val goesOn = testSupport?.invoke(shown.found.address) == null && (support == AppModel.Support.YES || support == AppModel.Support.READS_ONLY)
            _inApp.value = if (goesOn) null else shown.copy(stage = Stage.RESULT, support = support, name = name)
        }
    }

    fun dismiss(context: Context) {
        _inApp.value?.let { declined += it.found.address; remember(context, it.found.address) }
        _inApp.value = null
    }

    /** Title, explanation, and whether the Bluetooth settings help on (else FlyEQ itself). */
    fun words(context: Context, support: AppModel.Support?, name: String?): Triple<String, String, Boolean> = when (support) {
        AppModel.Support.YES -> Triple(context.getString(R.string.ne_yes, name), context.getString(R.string.ne_yes_detail), false)
        AppModel.Support.READS_ONLY -> Triple(context.getString(R.string.ne_reads, name), context.getString(R.string.ne_reads_detail), false)
        AppModel.Support.NO -> Triple(context.getString(R.string.ne_no), context.getString(R.string.ne_no_detail), false)
        AppModel.Support.OTHERS_CONNECTED -> Triple(context.getString(R.string.ne_others), context.getString(R.string.ne_others_detail), false)
        AppModel.Support.NOT_CONNECTED -> Triple(context.getString(R.string.ne_paired), context.getString(R.string.ne_paired_detail), true)
        null -> Triple(context.getString(R.string.ne_failed), context.getString(R.string.ne_failed_detail), true)
    }

    // ---- In the background, together with the battery pop-up

    private val busy = Mutex()
    @Volatile private var listenedAt = 0L

    /** Debug build: stands in for pairing and reading made-up earbuds; null for all others. */
    @Volatile internal var testSupport: ((String) -> Pair<AppModel.Support, String?>?)? = null

    /** The Bluetooth chip heard short signals of earbuds that no profile knows. */
    suspend fun heard(context: Context, first: List<ScanResult>) {
        if (searches || !BatteryPopups.enabled(context).value || !BatteryPopups.allowed(context)) return
        val early = first.mapNotNull(::heard)
        // Not even one near enough: not worth a closer look.
        if (early.none { it.rssi >= Introduction.MIN_RSSI && !isKnown(context, it.signal.address!!) }) return
        if (!busy.tryLock()) return
        try {
            if (SystemClock.elapsedRealtime() - listenedAt < PAUSE_MS && listenedAt != 0L) return
            listenedAt = SystemClock.elapsedRealtime()
            val found = listen(context, early)
            BatteryPopups.onOutcome?.invoke(when {
                found == null -> BatteryPopups.Outcome.NOT_CLEAR
                BatteryPopups.appVisible -> { present(found); BatteryPopups.Outcome.SHOWN }
                offer(context, found) -> BatteryPopups.Outcome.SHOWN
                else -> BatteryPopups.Outcome.REFUSED
            })
        } finally {
            busy.unlock()
        }
    }

    private fun heard(r: ScanResult) = BatteryPopups.signal(r)?.takeIf { it.address != null }?.let { BatteryPopup.Heard(r.device.address, r.rssi, it) }

    private fun isKnown(context: Context, address: String): Boolean =
        isPaired(context, address) || Introduction.wasOffered(BatteryPopups.prefs(context).getString(KEY_OFFERED, null), address, System.currentTimeMillis())

    private fun remember(context: Context, address: String) = BatteryPopups.prefs(context).let {
        it.edit().putString(KEY_OFFERED, Introduction.offered(it.getString(KEY_OFFERED, null), address, System.currentTimeMillis())).apply()
    }

    private fun isPaired(context: Context, address: String): Boolean =
        BatteryPopups.isOwn(context, address) || adapter(context)?.bondedDevices.orEmpty().any { it.address.equals(address, ignoreCase = true) }

    private fun adapter(context: Context) = context.getSystemService(BluetoothManager::class.java)?.adapter

    /** The debug build's tester sends the same earbuds again and again. */
    internal fun forget(context: Context) { BatteryPopups.prefs(context).edit().remove(KEY_OFFERED).apply(); listenedAt = 0; declined.clear() }

    private suspend fun listen(context: Context, early: List<BatteryPopup.Heard>): Introduction.Found? {
        val scanner = BatteryPopups.scanner(context) ?: return null
        val heard = CopyOnWriteArrayList(early)
        val callback = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, result: ScanResult) { heard(result)?.let { heard += it } }
        }
        fun found() = Introduction.find(heard) { isKnown(context, it) }
        try {
            scanner.startScan(listOf(BatteryPopups.scanFilter(Introduction.filter)),
                ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(), callback)
            val end = SystemClock.elapsedRealtime() + LISTEN_MS
            while (SystemClock.elapsedRealtime() < end && found() == null) delay(200)
        } catch (e: RuntimeException) { // Bluetooth switched off, permission taken away
            Log.w(TAG, "Listening failed", e)
        } finally {
            runCatching { scanner.stopScan(callback) }
        }
        return found()
    }

    private suspend fun offer(outer: Context, found: Introduction.Found): Boolean {
        val context = outer.inAppLanguage()
        remember(context, found.address)
        val title = context.getString(if (found.headphones) R.string.ne_title_max else R.string.ne_title)
        val detail = found.model?.let { context.getString(R.string.ne_detail, it) } ?: context.getString(R.string.ne_detail_unknown)
        val pair = BudsActionService.intent(context, BudsActionService.ACTION_PAIR).putExtra(BudsActionService.EXTRA_ADDRESS, found.address)
        if (card(outer, title, detail, found.shape.takeIf { !found.headphones }, true, context.getString(R.string.ne_connect)) { BudsActionService.start(outer.applicationContext, pair) }) return true
        if (!BatteryPopups.notifies(context)) return false
        notify(context, title, detail, null, VISIBLE_MS * 2, NotificationCompat.Action.Builder(0, context.getString(R.string.ne_connect),
            PendingIntent.getForegroundService(context, 1, pair, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)).build())
        return true
    }

    /** After "Connect": pairs, looks what they are, and says so. */
    suspend fun pair(outer: Context, address: String) {
        val context = outer.inAppLanguage()
        NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
        val test = testSupport?.invoke(address)
        val (support, name) = check(context, address)
        // The open app shows the new earbuds by itself.
        if (support == AppModel.Support.YES && BatteryPopups.appVisible && test == null) return
        val (title, detail, bluetooth) = words(context, support, name)
        val opens = if (bluetooth) Intent(Settings.ACTION_BLUETOOTH_SETTINGS) else Intent(context, MainActivity::class.java)
        opens.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (BatteryPopups.notifies(context)) notify(context, title, detail, opens, null)
        else card(outer, title, detail, null, false, context.getString(if (bluetooth) R.string.ne_bluetooth else R.string.ne_open)) { runCatching { outer.startActivity(opens) } }
    }

    /** Null: not paired. */
    private suspend fun check(context: Context, address: String): Pair<AppModel.Support?, String?> {
        val test = testSupport?.invoke(address)
        return when {
            test != null -> { delay(3_000); test }
            !bond(context, address) -> null to null
            else -> context.flyEQ.checkSupport(address, 45_000)
        }.also { Log.i(TAG, "New earbuds: ${it.first ?: "not paired"}") }
    }

    /** Android's own pairing, with its own question. True once they are paired. */
    private suspend fun bond(context: Context, address: String): Boolean {
        val adapter = adapter(context)?.takeIf { it.isEnabled && canSearch(context) } ?: return false
        val device = adapter.getRemoteDevice(address)
        if (device.bondState == BluetoothDevice.BOND_BONDED) return true
        val result = CompletableDeferred<Boolean>()
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context, intent: Intent) {
                if (IntentCompat.getParcelableExtra(intent, BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)?.address != device.address) return
                when (intent.getIntExtra(BluetoothDevice.EXTRA_BOND_STATE, BluetoothDevice.ERROR)) {
                    BluetoothDevice.BOND_BONDED -> result.complete(true)
                    BluetoothDevice.BOND_NONE -> result.complete(false)
                }
            }
        }
        val app = context.applicationContext
        ContextCompat.registerReceiver(app, receiver, IntentFilter(BluetoothDevice.ACTION_BOND_STATE_CHANGED), ContextCompat.RECEIVER_EXPORTED)
        return try {
            device.createBond() && withTimeoutOrNull(60_000) { result.await() } ?: false
        } catch (e: RuntimeException) {
            Log.w(TAG, "Pairing failed", e)
            false
        } finally {
            app.unregisterReceiver(receiver)
        }
    }

    private suspend fun card(context: Context, title: String, detail: String, shape: EarbudShape?, picture: Boolean, confirm: String, onConfirm: () -> Unit): Boolean =
        PopupWindow.possible(context) && withContext(Dispatchers.Main) {
            PopupWindow.show(context, VISIBLE_MS, NearbyCardSize::scale) { shown, close, gone, modifier ->
                NearbyCard(title, detail, shape, picture, confirm, shown, onConfirm, close, gone, modifier)
            }
        }

    private fun notify(context: Context, title: String, text: String, opens: Intent?, visibleMs: Long?, action: NotificationCompat.Action? = null) {
        val manager = NotificationManagerCompat.from(context)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, context.getString(R.string.ne_title_max), NotificationManager.IMPORTANCE_HIGH).apply {
            setSound(null, null)
            enableVibration(false)
            setShowBadge(false)
        })
        manager.notify(NOTIFICATION_ID, NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_flyeq_glyph)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .apply {
                opens?.let { setContentIntent(PendingIntent.getActivity(context, 2, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)) }
                visibleMs?.let(::setTimeoutAfter)
                action?.let(::addAction)
            }
            .build())
    }
}
