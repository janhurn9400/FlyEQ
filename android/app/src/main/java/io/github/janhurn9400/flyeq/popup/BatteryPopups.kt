package io.github.janhurn9400.flyeq.popup

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.bluetooth.BluetoothManager
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.SystemClock
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.github.janhurn9400.flyeq.BatteryLog
import io.github.janhurn9400.flyeq.BuildConfig
import io.github.janhurn9400.flyeq.DemoMode
import io.github.janhurn9400.flyeq.MainActivity
import io.github.janhurn9400.flyeq.ProfileStore
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.EarbudShape
import io.github.janhurn9400.flyeq.race.Battery
import io.github.janhurn9400.flyeq.race.BatteryPopup
import io.github.janhurn9400.flyeq.race.CloneModel
import io.github.janhurn9400.flyeq.race.CloneModels
import io.github.janhurn9400.flyeq.race.DeviceProfile
import io.github.janhurn9400.flyeq.race.HeadsetColor
import io.github.janhurn9400.flyeq.race.Introduction
import io.github.janhurn9400.flyeq.race.Level
import io.github.janhurn9400.flyeq.race.NoiseControl
import io.github.janhurn9400.flyeq.race.PopupLayout
import io.github.janhurn9400.flyeq.race.ProximitySignal
import io.github.janhurn9400.flyeq.race.SignalCheck
import io.github.janhurn9400.flyeq.ui.BatterySummary
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

/**
 * The battery pop-up when the user's own earbuds leave their case (Settings, off by default). The phone's Bluetooth
 * chip listens for the signal that names one of the profiles' addresses and wakes the app only then; a profile's
 * earbuds connecting does the same ([PopupConnectionReceiver]). Receives only: nothing is sent to the earbuds and no
 * control connection is opened, unless the user changes something on the card ([PopupControls]). The rules are in [BatteryPopup].
 *
 * Shown as a card from below ([PopupWindow]) once the user allowed "Display over other apps", else, and on the lock
 * screen, as a notification.
 */
@SuppressLint("MissingPermission") // Every way in checks [allowed] first.
object BatteryPopups {
    private const val TAG = "BatteryPopup"
    private const val PREFS = "popup"
    private const val KEY_ON = "on"
    private const val KEY_SEARCH = "search"
    private const val KEY_WATCHED = "watched"
    private const val KEY_TESTER = "tester"
    private const val KEY_LAYOUT = "layout"
    private const val CHANNEL = "battery"
    private const val NOTIFICATION_ID = 8
    /** The status signal was heard within a second of the short one; Android ends a receiver after about 10 s. */
    private const val LISTEN_MS = 7_000L
    /** After the first reading, for a second pair of the same kind to show up. */
    private const val SETTLE_MS = 1_000L
    private const val KEY_CARD = "card"
    private const val KEY_SECONDS = "seconds"
    private const val KEY_TEXT = "text"
    private const val KEY_TILES = "tiles"
    private const val KEY_DARK = "dark"
    private const val KEY_OFFERED = "offered"
    /** How long the pop-up stays, to choose from, or anything in [OWN_SECONDS]. */
    val SECONDS = listOf(5, 10, 20)
    val OWN_SECONDS = 3..60

    /** The open app shows the battery anyway. */
    @Volatile var appVisible = false

    private var state: MutableStateFlow<Boolean>? = null
    private var looks: MutableStateFlow<Look>? = null

    /** [card]: a card from below, else a notification. [tiles]: every widget on a surface of its own. [dark]: null follows the app. */
    data class Look(val card: Boolean = true, val seconds: Int = 10, val tiles: Boolean = true, val dark: Boolean? = null)

    @Synchronized
    fun look(context: Context): MutableStateFlow<Look> = looks ?: prefs(context).let { p ->
        MutableStateFlow(Look(p.getBoolean(KEY_CARD, true), p.getInt(KEY_SECONDS, 10).coerceIn(OWN_SECONDS),
            p.getBoolean(KEY_TILES, true), if (p.contains(KEY_DARK)) p.getBoolean(KEY_DARK, false) else null))
    }.also { looks = it }

    fun setLook(context: Context, look: Look) {
        prefs(context).edit().putBoolean(KEY_CARD, look.card).putInt(KEY_SECONDS, look.seconds).putBoolean(KEY_TILES, look.tiles)
            .apply { if (look.dark == null) remove(KEY_DARK) else putBoolean(KEY_DARK, look.dark) }.apply()
        look(context).value = look
    }

    internal fun prefs(context: Context) = context.getSharedPreferences(PREFS, 0)

    @Synchronized
    fun enabled(context: Context): MutableStateFlow<Boolean> =
        state ?: MutableStateFlow(prefs(context).getBoolean(KEY_ON, false)).also { state = it }

    /** Shown once after adding earbuds, to people who neither use the pop-up nor said no to it. */
    fun wantsOffer(context: Context) = (BuildConfig.DEBUG && DemoMode.signals != null) || !enabled(context).value && !prefs(context).getBoolean(KEY_OFFERED, false)
    fun setOffered(context: Context) = prefs(context).edit().putBoolean(KEY_OFFERED, true).apply()

    /** The page opens with the card's editor on: "Customize" after adding earbuds. Used up by the page. */
    @Volatile var editFirst = false

    /** What listening once found out about a profile's signals, null before that. */
    fun checked(context: Context, id: String): SignalCheck.Result? =
        prefs(context).getString("check@$id", null)?.let { s -> SignalCheck.Result.entries.firstOrNull { it.name == s } }

    fun setChecked(context: Context, id: String, finding: SignalCheck.Finding) = prefs(context).edit().putString("check@$id", finding.result.name).apply {
        // Both fields agreeing says nothing new, so an earlier answer stays.
        finding.field?.let { putString("field@$id", it.name) }
    }.apply()

    private fun field(context: Context, id: String): SignalCheck.Field? =
        prefs(context).getString("field@$id", null)?.let { s -> SignalCheck.Field.entries.firstOrNull { it.name == s } }

    /** What the switch asks for. Location is never used. */
    val permissions: Array<String> = listOfNotNull(
        Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_SCAN,
        Manifest.permission.POST_NOTIFICATIONS.takeIf { Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU },
    ).toTypedArray()

    /** Bluetooth, and one way to show it. */
    fun allowed(context: Context) = permissions.all {
        it == Manifest.permission.POST_NOTIFICATIONS || ContextCompat.checkSelfPermission(context, it) == PackageManager.PERMISSION_GRANTED
    } && (notifies(context) || (look(context).value.card && PopupWindow.allowed(context)))

    internal fun notifies(context: Context) = NotificationManagerCompat.from(context).areNotificationsEnabled()

    fun setEnabled(context: Context, on: Boolean) {
        prefs(context).edit().putBoolean(KEY_ON, on).apply()
        enabled(context).value = on
        switched(context)
        if (!on) NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
    }

    /** After either switch, this one or that of [NearbyEarbuds]: both share the receivers and the search. */
    internal fun switched(context: Context) {
        val any = enabled(context).value || NearbyEarbuds.enabled(context).value
        setReceivers(context, any)
        if (any) watch(context, force = true) else unwatch(context)
    }

    private fun setReceivers(context: Context, on: Boolean) {
        // While both are off nothing of FlyEQ is woken up, not even by a connection or a restart of the phone.
        for (receiver in listOf(PopupSignalReceiver::class.java, PopupConnectionReceiver::class.java)) {
            context.packageManager.setComponentEnabledSetting(ComponentName(context, receiver),
                if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DEFAULT,
                PackageManager.DONT_KILL_APP)
        }
    }

    internal fun scanner(context: Context): BluetoothLeScanner? =
        context.getSystemService(BluetoothManager::class.java)?.adapter?.takeIf { it.isEnabled }?.bluetoothLeScanner

    // Mutable: the system adds the results. [search]: Android tells searches apart by this number.
    private fun signalIntent(context: Context, search: Int) = PendingIntent.getBroadcast(context, search,
        Intent(context, PopupSignalReceiver::class.java).setAction(PopupSignalReceiver.ACTION),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE)

    internal fun profiles(context: Context) = ProfileStore(context, demo = false).load() +
        if (BuildConfig.DEBUG) DeviceProfile.listFromJson(prefs(context).getString(KEY_TESTER, null)) else emptyList()

    /** Debug build: the floating tester's made-up earbuds, which count as the user's own while it is open. */
    internal fun setTesterProfiles(context: Context, list: List<DeviceProfile>) {
        prefs(context).edit().putString(KEY_TESTER, DeviceProfile.listToJson(list)).commit()
        watch(context)
    }

    private var askedAt = 0L

    /**
     * Asks the Bluetooth chip to watch for the profiles' earbuds. It goes on without the app running, but ends when
     * Bluetooth is switched off or the phone restarts, so it is asked for again now and then; Android ignores that
     * while the same search is still running.
     *
     * A search is never stopped and started again under the same number, so a stop that Android carries out late cannot
     * hit the new one. Other earbuds get a new number, then the old search ends.
     */
    @Synchronized
    fun watch(context: Context, force: Boolean = false) {
        val own = enabled(context).value
        val new = NearbyEarbuds.enabled(context).value
        if (!own && !new || !allowed(context)) return
        // Settings that came from a backup do not bring this along.
        if (askedAt == 0L) setReceivers(context, true)
        val prefs = prefs(context)
        val addresses = if (own) BatteryPopup.addresses(profiles(context)).sorted().joinToString(",") else ""
        val wanted = if (new) "$addresses|new" else addresses
        val old = prefs.getInt(KEY_SEARCH, 0)
        val same = wanted == prefs.getString(KEY_WATCHED, null)
        val now = SystemClock.elapsedRealtime()
        if (same && !force && askedAt != 0L && now - askedAt < 60_000) return
        val scanner = scanner(context) ?: return
        val search = if (same) old else old + 1
        // Any short signal takes in those of the user's own earbuds.
        val filters = (if (new) listOf(Introduction.filter) else addresses.split(',').mapNotNull(BatteryPopup::ownFilter)).map(::scanFilter)
        runCatching {
            if (filters.isNotEmpty()) scanner.startScan(filters,
                ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_POWER).build(), signalIntent(context, search))
            if (!same) scanner.stopScan(signalIntent(context, old))
            prefs.edit().putInt(KEY_SEARCH, search).putString(KEY_WATCHED, wanted).apply()
            askedAt = now
        }.onFailure { Log.w(TAG, "The search did not start", it) }
    }

    @Synchronized
    private fun unwatch(context: Context) {
        val prefs = prefs(context)
        runCatching { scanner(context)?.stopScan(signalIntent(context, prefs.getInt(KEY_SEARCH, 0))) }
        // The number stays, so the next search gets a new one.
        prefs.edit().remove(KEY_WATCHED).apply()
        askedAt = 0
    }

    internal fun scanFilter(f: BatteryPopup.Filter) =
        ScanFilter.Builder().setManufacturerData(ProximitySignal.COMPANY, f.data, f.mask).build()

    fun signal(result: ScanResult): ProximitySignal? =
        ProximitySignal.parse(result.scanRecord?.getManufacturerSpecificData(ProximitySignal.COMPANY))

    private val busy = Mutex()

    /** What came of noticed earbuds. */
    enum class Outcome { SHOWN, APP_OPEN, NO_BATTERY, SEEN_BEFORE, REFUSED, NOT_CLEAR }

    /** The debug build's floating tester listens here. */
    @Volatile internal var onOutcome: ((Outcome) -> Unit)? = null

    fun isOwn(context: Context, address: String?) = BatteryPopup.owner(address, profiles(context)) != null

    /** The earbuds with this [address] were noticed, by their short signal ([short]) or because they connected. */
    suspend fun noticed(context: Context, address: String?, short: ProximitySignal? = null) {
        if (!enabled(context).value || !allowed(context)) return
        val profile = BatteryPopup.owner(address, profiles(context)) ?: return
        // While one look is under way the signals keep coming.
        if (!busy.tryLock()) return
        try {
            val outcome = look(context, profile, short)
            onOutcome?.invoke(outcome)
        } finally {
            busy.unlock()
        }
    }

    private suspend fun look(context: Context, profile: DeviceProfile, short: ProximitySignal?): Outcome {
        val (step, memory) = BatteryPopup.noticed(remembered(context, profile.id), System.currentTimeMillis())
        remember(context, profile.id, memory)
        if (step == BatteryPopup.Step.IGNORE) return Outcome.SEEN_BEFORE
        val battery = short?.let { BatteryPopup.batteries(it) } ?: listen(context, isHeadphones(context, profile), field(context, profile.id))
        if (BuildConfig.DEBUG) Log.d(TAG, "noticed by ${if (short == null) "connection" else "signal"}, battery: $battery")
        if (battery == null) return Outcome.NO_BATTERY
        remember(context, profile.id, memory.copy(shown = true))
        if (appVisible) return Outcome.APP_OPEN
        return if (show(context, content(context, profile, battery), usable(context, profile.id, layout(context, profile.id)), buds(context, profile.id))) Outcome.SHOWN else Outcome.REFUSED
    }

    private fun content(context: Context, profile: DeviceProfile, b: ProximitySignal.Batteries): PopupContent {
        val status = status(context, profile.id)
        val headphones = b.headphones != null
        fun level(l: ProximitySignal.Level?) = Level(l?.percent ?: 0, l?.charging == true)
        // Headphones report their one battery on the right (see BatterySummary).
        val reading = Battery(level(b.left), level(b.right ?: b.headphones), level(b.case), false)
        val time = BatteryLog.stored(context, "profile:${profile.id}")?.let { BatterySummary(it, reading, status?.noise, headphones) }
        return PopupContent(text(context, profile.id) ?: profile.name, b, HeadsetColor.of(profile.color ?: profile.reportedColor), status?.noise, status?.eq,
            time?.remaining, time?.modeSpecific ?: true, status?.level, EarbudShape.of(model(context, profile)))
    }

    /** Noise mode, EQ and transparency [level] at the last connection. [hasLevel]: these earbuds can change it; null: not known yet. */
    data class Status(val noise: NoiseControl?, val eq: PopupEQ?, val level: Int? = null, val hasLevel: Boolean? = null)

    fun status(context: Context, id: String): Status? = prefs(context).getString("status@$id", null)?.let { text ->
        runCatching {
            val o = JSONObject(text)
            val curve = o.optJSONArray("curve")?.let { a -> List(a.length()) { a.getDouble(it) } }?.takeIf { it.size > 1 }
            Status(NoiseControl.of(o.optInt("noise")), if (o.has("eq")) PopupEQ(o.getString("eq"), curve, o.optBoolean("centered")) else null,
                if (o.has("level")) o.getInt("level") else null, if (o.has("hasLevel")) o.getBoolean("hasLevel") else null)
        }.getOrNull()
    }

    fun setStatus(context: Context, id: String, status: Status) {
        val o = JSONObject()
        status.noise?.let { o.put("noise", it.raw) }
        status.level?.let { o.put("level", it) }
        status.hasLevel?.let { o.put("hasLevel", it) }
        status.eq?.let { eq ->
            o.put("eq", eq.name).put("centered", eq.centered)
            eq.curve?.let { c -> o.put("curve", JSONArray(c.map { Math.round(it * 10) / 10.0 })) }
        }
        prefs(context).edit().putString("status@$id", o.toString()).apply()
    }

    /** The user's own words on the card instead of the profile's name. */
    fun text(context: Context, id: String?): String? =
        (id?.let { prefs(context).getString("text@$it", null) } ?: prefs(context).getString(KEY_TEXT, null))?.ifEmpty { null }

    /** Without a profile ([id] null) for every pair that has none of its own. Null: the profile's name again. */
    fun setText(context: Context, id: String?, text: String?) =
        prefs(context).edit().putString(if (id == null) KEY_TEXT else "text@$id", text.orEmpty().trim()).apply()

    /** The card of a profile. New earbuds start with the card designed last. */
    fun layout(context: Context, id: String?): PopupLayout =
        PopupLayout.decode(prefs(context).getString("layout@$id", null)) ?: PopupLayout.decode(prefs(context).getString(KEY_LAYOUT, null)) ?: PopupLayout.STANDARD

    /** Without the widgets the profile's earbuds are known to have no use for. */
    fun usable(context: Context, id: String?, layout: PopupLayout): PopupLayout =
        if (id != null && status(context, id)?.hasLevel == false) layout.without(PopupLayout.Widget.LEVEL) else layout

    /** Debug build: the floating tester's made-up earbuds. */
    @Volatile internal var testBuds: ((String) -> PopupBuds?)? = null

    private fun buds(context: Context, id: String): PopupBuds = testBuds?.invoke(id) ?: ConnectedBuds(context.applicationContext, id)

    fun setLayout(context: Context, id: String?, layout: PopupLayout) {
        val text = layout.encode()
        prefs(context).edit().putString(KEY_LAYOUT, text).apply { if (id != null) putString("layout@$id", text) }.apply()
    }

    private fun remembered(context: Context, id: String) = prefs(context).let {
        BatteryPopup.Memory(it.getLong("seen@$id", 0), it.getLong("tried@$id", 0), it.getBoolean("shown@$id", false))
    }

    /** As if the earbuds had been silent for long. Only the debug build's tester needs it. */
    internal fun forget(context: Context, id: String) = remember(context, id, BatteryPopup.Memory())

    private fun remember(context: Context, id: String, m: BatteryPopup.Memory) =
        prefs(context).edit().putLong("seen@$id", m.seen).putLong("tried@$id", m.tried).putBoolean("shown@$id", m.shown).apply()

    /** Over-ear or not, as far as the profile knows. */
    private fun isHeadphones(context: Context, p: DeviceProfile): Boolean? {
        if (p.reportedColor != null) return true
        return model(context, p)?.headphones
    }

    /** The model picked for the profile, else the one its earbuds reported. */
    private fun model(context: Context, p: DeviceProfile): CloneModel? {
        val picked = context.getSharedPreferences("ui", 0).all.entries
            .firstOrNull { it.key.startsWith("cloneModel.") && it.key.endsWith("@${p.id}") }?.value as? String
        return CloneModels.model(picked) ?: CloneModels.model(p.detectedModel)
    }

    /** Listens a few seconds for the signal with the battery. */
    private suspend fun listen(context: Context, headphones: Boolean?, field: SignalCheck.Field?): ProximitySignal.Batteries? {
        val scanner = scanner(context) ?: return null
        val heard = CopyOnWriteArrayList<BatteryPopup.Heard>()
        val callback = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, result: ScanResult) {
                signal(result)?.let { heard += BatteryPopup.Heard(result.device.address, result.rssi, it) }
            }
        }
        try {
            scanner.startScan(listOf(scanFilter(BatteryPopup.statusFilter)),
                ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(), callback)
            val end = SystemClock.elapsedRealtime() + LISTEN_MS
            while (SystemClock.elapsedRealtime() < end) {
                delay(200)
                if (BatteryPopup.reading(heard, headphones, field) != null) { delay(SETTLE_MS); break }
            }
        } catch (e: RuntimeException) { // Bluetooth switched off, permission taken away
            Log.w(TAG, "Listening failed", e)
        } finally {
            runCatching { scanner.stopScan(callback) }
        }
        return BatteryPopup.reading(heard, headphones, field)
    }

    /** False when there was no way to show it. */
    private suspend fun show(context: Context, content: PopupContent, layout: PopupLayout, buds: PopupBuds): Boolean {
        val look = look(context).value
        if (look.card && PopupWindow.possible(context) &&
            withContext(Dispatchers.Main) { PopupWindow.show(context, content, layout, look.seconds * 1000L, buds) }) return true
        if (!notifies(context)) return false
        notify(context, content.name, content.battery, look.seconds * 1000L)
        return true
    }

    private fun notify(outer: Context, name: String, b: ProximitySignal.Batteries, visibleMs: Long) {
        val context = outer.inAppLanguage()
        val manager = NotificationManagerCompat.from(context)
        // High importance makes it pop up at the top of the screen; it is silent, the earbuds are about to be put in.
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, context.getString(R.string.popup_title), NotificationManager.IMPORTANCE_HIGH).apply {
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
            },
        )
        val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val text = text(context, b)
        manager.notify(NOTIFICATION_ID, NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_flyeq_glyph)
            .setContentTitle(name)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setContentIntent(open)
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setTimeoutAfter(visibleMs)
            .build())
    }

    private fun text(context: Context, b: ProximitySignal.Batteries): String =
        listOf(null to b.headphones, R.string.battery_left to b.left, R.string.battery_right to b.right, R.string.battery_case to b.case)
            .mapNotNull { (name, level) ->
                val percent = level?.percent ?: return@mapNotNull null
                val value = context.getString(if (level.charging) R.string.popup_level_charging else R.string.popup_level, percent)
                if (name == null) value else "${context.getString(name)} $value"
            }.joinToString("  ·  ")
}
