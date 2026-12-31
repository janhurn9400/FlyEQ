package io.github.janhurn9400.flyeq.popup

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
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * "New earbuds nearby" (Settings › Battery Pop-up, off by default): earbuds in pairing mode next to the phone that it does
 * not know yet. A card offers to connect them. After "Connect" Android itself asks whether to pair; then FlyEQ
 * reads what they are, writes nothing, and says whether it supports them. The rules are in [Introduction].
 */
@SuppressLint("MissingPermission") // Every way in checks [BatteryPopups.allowed] first.
object NearbyEarbuds {
    private const val TAG = "NearbyEarbuds"
    private const val KEY_ON = "nearby"
    private const val KEY_OFFERED = "nearbyOffered"
    private const val CHANNEL = "nearby"
    private const val NOTIFICATION_ID = 9
    /** Long enough for a dozen signals; Android ends a receiver after about 10 s. */
    private const val LISTEN_MS = 4_000L
    /** Android allows five searches in 30 s, and the battery pop-up needs some of them. */
    private const val PAUSE_MS = 10_000L
    private const val VISIBLE_MS = 30_000L

    private var state: MutableStateFlow<Boolean>? = null

    @Synchronized
    fun enabled(context: Context): MutableStateFlow<Boolean> =
        state ?: MutableStateFlow(BatteryPopups.prefs(context).getBoolean(KEY_ON, false)).also { state = it }

    fun setEnabled(context: Context, on: Boolean) {
        BatteryPopups.prefs(context).edit().putBoolean(KEY_ON, on).apply()
        enabled(context).value = on
        BatteryPopups.switched(context)
        if (!on) NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
    }

    private val busy = Mutex()
    @Volatile private var listenedAt = 0L

    /** Debug build: stands in for pairing and reading made-up earbuds; null for all others. */
    @Volatile internal var testSupport: ((String) -> Pair<AppModel.Support, String?>?)? = null

    /** The Bluetooth chip heard short signals of earbuds that no profile knows. */
    suspend fun heard(context: Context, first: List<ScanResult>) {
        if (!enabled(context).value || !BatteryPopups.allowed(context)) return
        val early = first.mapNotNull(::heard)
        // Not even one near enough: not worth a closer look.
        if (early.none { it.rssi >= Introduction.MIN_RSSI && !isKnown(context, it.signal.address!!) }) return
        if (!busy.tryLock()) return
        try {
            if (SystemClock.elapsedRealtime() - listenedAt < PAUSE_MS && listenedAt != 0L) return
            listenedAt = SystemClock.elapsedRealtime()
            val found = listen(context, early)
            BatteryPopups.onOutcome?.invoke(if (found == null) BatteryPopups.Outcome.NOT_CLEAR else if (offer(context, found)) BatteryPopups.Outcome.SHOWN else BatteryPopups.Outcome.REFUSED)
        } finally {
            busy.unlock()
        }
    }

    private fun heard(r: ScanResult) = BatteryPopups.signal(r)?.takeIf { it.address != null }?.let { BatteryPopup.Heard(r.device.address, r.rssi, it) }

    private fun isKnown(context: Context, address: String): Boolean =
        BatteryPopups.isOwn(context, address) || Introduction.wasOffered(BatteryPopups.prefs(context).getString(KEY_OFFERED, null), address, System.currentTimeMillis()) ||
            adapter(context)?.bondedDevices.orEmpty().any { it.address.equals(address, ignoreCase = true) }

    private fun adapter(context: Context) = context.getSystemService(BluetoothManager::class.java)?.adapter

    /** The debug build's tester sends the same earbuds again and again. */
    internal fun forget(context: Context) { BatteryPopups.prefs(context).edit().remove(KEY_OFFERED).apply(); listenedAt = 0 }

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
        BatteryPopups.prefs(context).edit().putString(KEY_OFFERED, Introduction.offered(BatteryPopups.prefs(context).getString(KEY_OFFERED, null), found.address, System.currentTimeMillis())).apply()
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
        val (support, name) = when {
            test != null -> { delay(3_000); test }
            !bond(context, address) -> null to null
            else -> context.flyEQ.checkSupport(address, 45_000)
        }
        Log.i(TAG, "New earbuds: ${support ?: "not paired"}")
        // The open app shows the new earbuds by itself.
        if (support == AppModel.Support.YES && BatteryPopups.appVisible && test == null) return
        val app = Intent(context, MainActivity::class.java)
        val bluetooth = Intent(Settings.ACTION_BLUETOOTH_SETTINGS)
        val (title, detail, opens) = when (support) {
            AppModel.Support.YES -> Triple(context.getString(R.string.ne_yes, name), context.getString(R.string.ne_yes_detail), app)
            AppModel.Support.READS_ONLY -> Triple(context.getString(R.string.ne_reads, name), context.getString(R.string.ne_reads_detail), app)
            AppModel.Support.NO -> Triple(context.getString(R.string.ne_no), context.getString(R.string.ne_no_detail), app)
            AppModel.Support.OTHERS_CONNECTED -> Triple(context.getString(R.string.ne_others), context.getString(R.string.ne_others_detail), app)
            AppModel.Support.NOT_CONNECTED -> Triple(context.getString(R.string.ne_paired), context.getString(R.string.ne_paired_detail), bluetooth)
            null -> Triple(context.getString(R.string.ne_failed), context.getString(R.string.ne_failed_detail), bluetooth)
        }
        opens.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (BatteryPopups.notifies(context)) notify(context, title, detail, opens, null)
        else card(outer, title, detail, null, false, context.getString(if (opens === app) R.string.ne_open else R.string.ne_bluetooth)) { runCatching { outer.startActivity(opens) } }
    }

    /** Android's own pairing, with its own question. True once they are paired. */
    private suspend fun bond(context: Context, address: String): Boolean {
        val adapter = adapter(context)?.takeIf { it.isEnabled && BatteryPopups.allowed(context) } ?: return false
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
        manager.createNotificationChannel(NotificationChannel(CHANNEL, context.getString(R.string.ne_switch), NotificationManager.IMPORTANCE_HIGH).apply {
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
