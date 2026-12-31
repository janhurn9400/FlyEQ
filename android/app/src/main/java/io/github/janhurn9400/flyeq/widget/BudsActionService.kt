package io.github.janhurn9400.flyeq.widget

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.MainActivity
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.flyEQ
import io.github.janhurn9400.flyeq.popup.NearbyEarbuds
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Runs one widget or tile action while no screen is open: connects to the buds (they must already be connected for
 * audio), sends through [AppModel] (allowlist, read back) and ends. Foreground only for those few seconds; the
 * channel is let go a little later unless a live curve needs it ([AppModel.releaseWhenIdle]).
 */
class BudsActionService : Service() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val queue = Mutex()
    private var running = 0

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!hasBluetoothPermission(this)) {
            // A connected-device service needs the permission (Android 14+). Leave at once; the widget and the tile
            // open the app instead while it is missing.
            if (android.os.Build.VERSION.SDK_INT >= 34) {
                ServiceCompat.startForeground(this, NOTIFICATION_ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_SHORT_SERVICE)
            }
            answer(intent, false)
            stopSelf()
            return START_NOT_STICKY
        }
        ServiceCompat.startForeground(this, NOTIFICATION_ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        val action = intent?.action
        running++
        scope.launch {
            try {
                // Pairing waits for the user's answer; a widget tap meanwhile must not wait with it.
                val done = if (action == ACTION_PAIR) perform(applicationContext, action, intent) else queue.withLock { perform(applicationContext, action, intent) }
                answer(intent, done)
            } finally {
                answer(intent, false) // cut off
                if (--running == 0) stopSelf()
            }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        scope.cancel()
    }

    private fun notification(): Notification {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL, getString(R.string.channel_actions), NotificationManager.IMPORTANCE_MIN)
                .apply { setShowBadge(false) },
        )
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_flyeq_glyph)
            .setContentTitle(getString(R.string.action_connecting))
            .setContentIntent(open)
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setSilent(true)
            .build()
    }

    companion object {
        const val ACTION_NOISE_NEXT = "io.github.janhurn9400.flyeq.NOISE_NEXT"
        const val ACTION_EQ_STEP = "io.github.janhurn9400.flyeq.EQ_STEP"
        const val ACTION_EQ_SELECT = "io.github.janhurn9400.flyeq.EQ_SELECT"
        const val ACTION_REFRESH = "io.github.janhurn9400.flyeq.REFRESH"
        /** From the battery pop-up: transparency on, and its level ([EXTRA_LEVEL]), for the earbuds of [EXTRA_PROFILE] only. */
        const val ACTION_TRANSPARENCY = "io.github.janhurn9400.flyeq.TRANSPARENCY"
        const val ACTION_LEVEL = "io.github.janhurn9400.flyeq.LEVEL"
        /** From the battery pop-up: reads what the earbuds play, writes nothing. */
        const val ACTION_READ = "io.github.janhurn9400.flyeq.READ"
        /** From the card for new earbuds nearby: pairs [EXTRA_ADDRESS], then looks whether FlyEQ supports them. Writes nothing. */
        const val ACTION_PAIR = "io.github.janhurn9400.flyeq.PAIR"
        const val EXTRA_ADDRESS = "address"
        const val EXTRA_PROFILE = "profile"
        const val EXTRA_LEVEL = "level"
        private const val EXTRA_TICKET = "ticket"
        const val EXTRA_OFFSET = "offset"
        const val EXTRA_ID = "id"
        private const val CHANNEL = "actions"
        private const val NOTIFICATION_ID = 7

        fun hasBluetoothPermission(context: Context) = androidx.core.content.ContextCompat.checkSelfPermission(
            context, android.Manifest.permission.BLUETOOTH_CONNECT) == android.content.pm.PackageManager.PERMISSION_GRANTED

        fun intent(context: Context, action: String) = Intent(context, BudsActionService::class.java).setAction(action)

        /**
         * Starts an action. From a tile tap Android may refuse a foreground start; the action then runs in the
         * process as it is (the tile keeps it alive while the panel is open).
         */
        fun start(context: Context, intent: Intent) {
            try {
                context.startForegroundService(intent)
            } catch (_: IllegalStateException) { // ForegroundServiceStartNotAllowedException
                val app = context.applicationContext
                CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate).launch { answer(intent, perform(app, intent.action, intent)) }
            }
        }

        private val waiting = ConcurrentHashMap<String, CompletableDeferred<Boolean>>()

        private fun answer(intent: Intent?, done: Boolean) {
            intent?.getStringExtra(EXTRA_TICKET)?.let(waiting::remove)?.complete(done)
        }

        /** Starts an action and waits for it. False: the earbuds were not reached, or did not take it. */
        suspend fun await(context: Context, intent: Intent): Boolean {
            val ticket = UUID.randomUUID().toString()
            val result = CompletableDeferred<Boolean>()
            waiting[ticket] = result
            return try {
                start(context, intent.putExtra(EXTRA_TICKET, ticket))
                withTimeoutOrNull(CONNECT_TIMEOUT + 15_000) { result.await() } ?: false
            } finally {
                waiting.remove(ticket)
            }
        }

        /** The action itself, shared by the service and the fallback. False when it could not be done. */
        suspend fun perform(context: Context, action: String?, intent: Intent?): Boolean {
            if (action == ACTION_PAIR) {
                intent?.getStringExtra(EXTRA_ADDRESS)?.let { NearbyEarbuds.pair(context, it) }
                return true
            }
            val model = context.flyEQ
            val reads = action == ACTION_READ
            if (reads) model.startReading() else model.start()
            if (!model.awaitReady(CONNECT_TIMEOUT)) {
                model.releaseWhenIdle(0)
                WidgetState.update(context)
                return false
            }
            var done = true
            when (action) {
                ACTION_READ -> done = intent?.getStringExtra(EXTRA_PROFILE) == model.connectedProfileID.value && model.readForPopup()
                ACTION_TRANSPARENCY, ACTION_LEVEL -> done = intent?.getStringExtra(EXTRA_PROFILE) == model.connectedProfileID.value &&
                    if (action == ACTION_LEVEL) model.changeTransparencyLevel(intent?.getIntExtra(EXTRA_LEVEL, 0) ?: 0) else model.switchToTransparency()
                ACTION_NOISE_NEXT -> model.setNoise(model.nextNoise(model.buds.value.noiseControl))
                ACTION_EQ_STEP -> model.stepCustom(intent?.getIntExtra(EXTRA_OFFSET, 1) ?: 1)
                ACTION_EQ_SELECT -> intent?.getStringExtra(EXTRA_ID)?.let(model::applyCustom)
                else -> Unit // refresh: connecting read battery and settings
            }
            model.awaitIdle()
            WidgetState.update(context)
            if (!model.uiVisible) model.releaseWhenIdle(if (reads) 3_000 else 15_000)
            return done
        }

        private const val CONNECT_TIMEOUT = 15_000L
    }
}
