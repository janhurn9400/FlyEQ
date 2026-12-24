package io.github.janhurn9400.flyeq

import android.content.Context
import io.github.janhurn9400.flyeq.race.CustomEQ
import io.github.janhurn9400.flyeq.race.FoundSound
import io.github.janhurn9400.flyeq.race.EQMode
import io.github.janhurn9400.flyeq.race.EQPreset
import io.github.janhurn9400.flyeq.race.PEQBand
import org.json.JSONArray
import org.json.JSONObject

/**
 * The user's curves and the active choice, as JSON in SharedPreferences (same fields as the iOS `customEQs.v2`).
 * Demo mode keeps its own list, so trying things out never touches the real one.
 *
 * [profile]: the device profile the data belongs to (keys end in `@<id>`, like iOS); null = the keys of app versions
 * without profiles, which stay as they were.
 */
class CustomEQStore(context: Context, demo: Boolean, val profile: String? = null) {
    private val prefs = context.getSharedPreferences(if (demo) "customEQs.demo" else "customEQs", 0)

    fun key(base: String) = if (profile == null) base else "$base@$profile"

    /** True when anything is stored under this store's keys. */
    fun hasData(): Boolean = KEYS.any { prefs.contains(key(it)) }

    /** Copies this store's values to [to] (older data into a profile). */
    fun copy(to: CustomEQStore) {
        val all = prefs.all
        prefs.edit().apply {
            for (k in KEYS) when (val v = all[key(k)]) {
                is String -> putString(to.key(k), v)
                is Int -> putInt(to.key(k), v)
            }
        }.apply()
    }

    fun clear() {
        prefs.edit().apply { KEYS.forEach { remove(key(it)) } }.apply()
    }

    fun load(): List<CustomEQ> = runCatching {
        val a = JSONArray(prefs.getString(key("list.v2"), "[]"))
        (0 until a.length()).mapNotNull { runCatching { decode(a.getJSONObject(it)).sanitized }.getOrNull() }
    }.getOrDefault(emptyList())

    fun save(list: List<CustomEQ>) {
        prefs.edit().putString(key("list.v2"), JSONArray(list.map(::encode)).toString()).apply()
    }

    var activeID: String?
        get() = prefs.getString(key("active.v2"), null)
        set(v) = prefs.edit().putString(key("active.v2"), v).apply()

    /** The preset or slot the buds reported when the active custom EQ was chosen ([AppModel.keepActiveCustom]). */
    var activeOverSelection: Int?
        get() = prefs.getInt(key("activeOverSelection"), -1).takeIf { it >= 0 }
        set(v) = prefs.edit().putInt(key("activeOverSelection"), v ?: -1).apply()

    var hearing: HearingCompensation?
        get() = prefs.getString(key("hearing.v1"), null)?.let(HearingCompensation::parse)
        set(v) = prefs.edit().putString(key("hearing.v1"), v?.json()).apply()

    /** Like RaceKit: `kind` and `enabled` only when they differ from a plain peaking band. */
    private fun bandsJSON(b: List<PEQBand>) = JSONArray(b.map {
        JSONObject().put("frequency", it.frequency).put("gain", it.gain).put("q", it.q).apply {
            if (it.kind != PEQBand.Kind.PEAKING) put("kind", it.kind.id)
            if (!it.enabled) put("enabled", false)
        }
    })

    private fun bands(a: JSONArray?): List<PEQBand>? = a?.let {
        (0 until it.length()).map { i ->
            val o = it.getJSONObject(i)
            PEQBand(o.getDouble("frequency"), o.getDouble("gain"), o.getDouble("q"),
                PEQBand.Kind.of(o.optString("kind", "")) ?: PEQBand.Kind.PEAKING, o.optBoolean("enabled", true))
        }
    }

    private fun encode(e: CustomEQ) = JSONObject()
        .put("id", e.id).put("name", e.name).put("bands", bandsJSON(e.bands)).put("mode", e.mode.raw)
        .put("tone", JSONArray(e.tone)).put("baseIndex", e.base?.raw ?: -1)
        .apply {
            e.theme?.let { put("theme", it) }
            e.slotBands?.let { put("slotBands", bandsJSON(it)) }
            e.slotSource?.let { put("slotSource", bandsJSON(it)) }
            e.slotBase?.let { put("slotBase", it.raw) }
            e.slotHearing?.let { put("slotHearing", bandsJSON(it)) }
            e.found?.let { f ->
                put("found", JSONObject().put("tone", JSONArray(f.tone)).put("baseIndex", f.base.raw).put("date", f.date).put("axes", f.axes)
                    .apply { f.tuning?.let { put("tuning", bandsJSON(it)) }; f.chosen?.let { put("chosen", JSONArray(it)) } })
            }
            if (e.described) put("described", true)
        }

    private fun decode(o: JSONObject): CustomEQ {
        val tone = o.optJSONArray("tone")?.let { a -> (0 until a.length()).map { a.getDouble(it) } } ?: listOf(0.0, 0.0, 0.0)
        val baseIndex = o.optInt("baseIndex", 0)
        return CustomEQ(
            id = o.getString("id"),
            name = o.getString("name"),
            bands = bands(o.getJSONArray("bands"))!!,
            mode = EQMode.of(o.optInt("mode", 1)) ?: EQMode.GRAPHIC,
            tone = tone,
            base = if (baseIndex < 0) null else EQPreset.of(baseIndex) ?: EQPreset.SL_EQ,
            theme = if (o.has("theme")) o.getInt("theme") else null,
            slotBands = bands(o.optJSONArray("slotBands")),
            slotSource = bands(o.optJSONArray("slotSource")),
            slotBase = if (o.has("slotBase")) EQPreset.of(o.getInt("slotBase")) else null,
            slotHearing = bands(o.optJSONArray("slotHearing")),
            found = o.optJSONObject("found")?.let { f ->
                val t = f.optJSONArray("tone") ?: return@let null
                FoundSound((0 until t.length()).map { t.getDouble(it) }, EQPreset.of(f.optInt("baseIndex", 0)) ?: EQPreset.SL_EQ,
                    f.optLong("date"), bands(f.optJSONArray("tuning")), f.optInt("axes", 1),
                    f.optJSONArray("chosen")?.let { c -> (0 until c.length()).map { c.getDouble(it) } }?.takeIf { it.size == 3 })
            },
            described = o.optBoolean("described", false),
        )
    }

    companion object {
        /** Everything a profile keeps here (the factory tunings sit in their own preferences, `stock@<id>`). */
        val KEYS = listOf("list.v2", "active.v2", "activeOverSelection", "hearing.v1")
    }
}
