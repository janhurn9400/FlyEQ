package io.github.janhurn9400.flyeq.widget

import android.content.ComponentName
import android.content.Context
import android.service.quicksettings.TileService
import androidx.glance.appwidget.updateAll
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.race.AirohaPEQ
import io.github.janhurn9400.flyeq.race.Level
import io.github.janhurn9400.flyeq.race.NoiseControl
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.pow

/**
 * What the widget and the tile show, saved by the app whenever it changes (SharedPreferences "widget"), so both
 * have something to show while the app is not running. Mirror of `LiveEQState` on iOS.
 */
data class WidgetSnapshot(
    /** The user's own EQs (id, name), in list order. */
    val items: List<Pair<String, String>> = emptyList(),
    /** The playing own EQ, null when a factory preset or a foreign slot plays. */
    val activeID: String? = null,
    /** Name of what plays now (own EQ or preset). */
    val activeName: String? = null,
    /** Response of the playing curve in dB, [CURVE_POINTS] values from 20 Hz to 20 kHz (log spaced). */
    val curve: List<Float> = emptyList(),
    val connected: Boolean = false,
    val left: Level? = null,
    val right: Level? = null,
    val case: Level? = null,
    val noise: NoiseControl? = null,
    val savedAt: Long = 0,
) {
    fun json(): String = JSONObject().apply {
        put("items", JSONArray(items.map { JSONObject().put("id", it.first).put("name", it.second) }))
        activeID?.let { put("activeID", it) }
        activeName?.let { put("activeName", it) }
        put("curve", JSONArray(curve.map { it.toDouble() }))
        put("connected", connected)
        left?.let { put("left", it.percent).put("leftCharging", it.charging) }
        right?.let { put("right", it.percent).put("rightCharging", it.charging) }
        case?.let { put("case", it.percent).put("caseCharging", it.charging) }
        noise?.let { put("noise", it.raw) }
        put("savedAt", savedAt)
    }.toString()

    companion object {
        const val CURVE_POINTS = 48

        val frequencies = DoubleArray(CURVE_POINTS) { i -> 20.0 * 10.0.pow(3.0 * i / (CURVE_POINTS - 1)) }

        fun parse(text: String?): WidgetSnapshot? = runCatching {
            val o = JSONObject(text ?: return null)
            fun level(key: String) = if (o.has(key)) Level(o.getInt(key), o.optBoolean("${key}Charging")) else null
            val items = o.getJSONArray("items")
            val curve = o.getJSONArray("curve")
            WidgetSnapshot(
                items = (0 until items.length()).map { items.getJSONObject(it).let { e -> e.getString("id") to e.getString("name") } },
                activeID = o.optString("activeID").ifEmpty { null },
                activeName = o.optString("activeName").ifEmpty { null },
                curve = (0 until curve.length()).map { curve.getDouble(it).toFloat() },
                connected = o.optBoolean("connected"),
                left = level("left"), right = level("right"), case = level("case"),
                noise = if (o.has("noise")) NoiseControl.of(o.getInt("noise")) else null,
                savedAt = o.optLong("savedAt"),
            )
        }.getOrNull()
    }
}

object WidgetState {
    private const val PREFS = "widget"
    private const val KEY = "state"

    fun load(context: Context): WidgetSnapshot = flow(context).value

    private fun read(context: Context): WidgetSnapshot =
        WidgetSnapshot.parse(context.getSharedPreferences(PREFS, 0).getString(KEY, null)) ?: WidgetSnapshot()

    @Volatile private var state: MutableStateFlow<WidgetSnapshot>? = null

    /** The latest state of this process, first read from the preferences. */
    fun flow(context: Context): StateFlow<WidgetSnapshot> =
        state ?: synchronized(this) { state ?: MutableStateFlow(read(context.applicationContext)).also { state = it } }

    /** Builds the snapshot from the model. */
    fun of(model: AppModel): WidgetSnapshot {
        val s = model.buds.value
        val list = model.customEQs.value
        val choice = model.choice(s)
        val active = (choice as? AppModel.Choice.Custom)?.let { c -> list.firstOrNull { it.id == c.id } }
        val (name, bands) = when {
            active != null -> active.name to active.bands
            choice is AppModel.Choice.Preset -> model.presetName(choice.preset, s) to null
            else -> null to null
        }
        val preset = (choice as? AppModel.Choice.Preset)?.preset
        val db = when {
            bands != null -> AirohaPEQ.responseDB(bands, WidgetSnapshot.frequencies)
            preset != null -> model.stockCurves.value[preset]?.responseDB(WidgetSnapshot.frequencies)
            else -> null
        }
        // A factory curve is shown around its mean, like the list does.
        val centered = db?.let { d -> if (preset != null) d.average().let { m -> d.map { it - m } } else d.toList() }
        return WidgetSnapshot(
            items = list.map { it.id to it.name },
            activeID = active?.id,
            activeName = name,
            curve = centered?.map { it.toFloat() } ?: emptyList(),
            connected = s.isReady,
            left = s.battery?.left, right = s.battery?.right, case = s.battery?.case,
            noise = s.noiseControl,
            savedAt = System.currentTimeMillis(),
        )
    }

    /** Saves the current state and redraws the widgets and the tile. */
    suspend fun update(context: Context) {
        val model = context.applicationContext.let { (it as io.github.janhurn9400.flyeq.FlyEQApp).model }
        val now = of(model)
        // Without a connection keep the last known battery and noise mode (shown as not connected).
        val shown = if (now.connected || model.connectedProfileID.value != null) now else load(context).let { old ->
            now.copy(left = old.left, right = old.right, case = old.case, noise = old.noise)
        }
        context.getSharedPreferences(PREFS, 0).edit().putString(KEY, shown.json()).apply()
        (flow(context) as MutableStateFlow).value = shown
        runCatching { FlyEQWidget().updateAll(context) }
        TileService.requestListeningState(context, ComponentName(context, NoiseTileService::class.java))
    }

    /** Called once by the model: keeps widget and tile in step with the app. */
    @OptIn(FlowPreview::class)
    fun observe(model: AppModel, context: Context, scope: CoroutineScope) {
        scope.launch {
            combine(model.buds, model.customEQs, model.activeCustomID, model.stockCurves) { _, _, _, _ -> of(model).copy(savedAt = 0) }
                .distinctUntilChanged()
                .debounce(400)
                .collect { update(context) }
        }
    }
}

/** Battery text like "82 %" or "–". */
internal fun Level?.text(): String = this?.takeIf { it.percent in 0..100 }?.let { "${it.percent} %" } ?: "–"

/** Half the dB range the curve is drawn in (at least ±6 dB). */
internal fun List<Float>.span(): Float = maxOf(6f, (maxOrNull() ?: 0f), -(minOrNull() ?: 0f))
