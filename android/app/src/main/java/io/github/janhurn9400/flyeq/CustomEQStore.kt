package io.github.janhurn9400.flyeq

import android.content.Context
import io.github.janhurn9400.flyeq.race.CustomEQ
import io.github.janhurn9400.flyeq.race.FoundSound
import io.github.janhurn9400.flyeq.race.EQChange
import io.github.janhurn9400.flyeq.race.EQChangeLog
import io.github.janhurn9400.flyeq.race.EQMode
import io.github.janhurn9400.flyeq.race.EQPreset
import io.github.janhurn9400.flyeq.race.EQTuner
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
                is Boolean -> putBoolean(to.key(k), v)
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

    /** The transparency level chosen for earbuds that forget it (Max V3 TB), 0.01 dB; null = standard. */
    var transparencyLevel: Int?
        get() = key("transparencyLevel").let { if (prefs.contains(it)) prefs.getInt(it, 0) else null }
        set(v) = prefs.edit().apply { if (v == null) remove(key("transparencyLevel")) else putInt(key("transparencyLevel"), v) }.apply()

    /** Clean Bass: EQs play quiet enough to stay below the headphones' music limiter ([AppModel.cleanBass]). */
    var cleanBass: Boolean
        get() = prefs.getBoolean(key("cleanBass"), false)
        set(v) = prefs.edit().putBoolean(key("cleanBass"), v).apply()

    /** The limit read last, in dB (null: never read, or data we do not know). */
    var musicLimit: Double?
        get() = prefs.getString(key("musicLimit"), null)?.toDoubleOrNull()
        set(v) = prefs.edit().putString(key("musicLimit"), v?.toString()).apply()

    /** The headphones' own limiter values, kept before the bass fix is written ([BassFix]). */
    val limiterBackup: String? get() = prefs.getString(key("limiterBackup"), null)

    /** On disk before this returns: the write that follows relies on it. */
    fun saveLimiterBackup(v: String): Boolean = prefs.edit().putString(key("limiterBackup"), v).commit()

    /** The bass fix warning was read and confirmed for these headphones. */
    var bassFixUnlocked: Boolean
        get() = prefs.getBoolean(key("bassFixUnlocked"), false)
        set(v) = prefs.edit().putBoolean(key("bassFixUnlocked"), v).apply()

    /** The bass fix was suggested for these headphones and the note closed ([AppModel.suggestsBassFix]). */
    var bassFixSuggested: Boolean
        get() = prefs.getBoolean(key("bassFixSuggested"), false)
        set(v) = prefs.edit().putBoolean(key("bassFixSuggested"), v).apply()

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
            e.slotLimit?.let { put("slotLimit", it) }
            e.slotCoef?.let { put("slotCoef", it) }
            e.found?.let { f ->
                put("found", JSONObject().put("tone", JSONArray(f.tone)).put("baseIndex", f.base.raw).put("date", f.date).put("axes", f.axes)
                    .apply { f.tuning?.let { put("tuning", bandsJSON(it)) }; f.chosen?.let { put("chosen", JSONArray(it)) } })
            }
            if (e.described) put("described", true)
            e.changes?.let { put("changes", changesJSON(it)) }
            e.modeBeforeChanges?.let { put("modeBeforeChanges", it.raw) }
        }

    private fun changesJSON(log: EQChangeLog) = JSONObject()
        .put("origin", bandsJSON(log.origin)).put("result", bandsJSON(log.result)).put("editedByHand", log.editedByHand)
        .put("changes", JSONArray(log.changes.map { c ->
            JSONObject().put("id", c.id).put("date", c.date).put("text", c.text).put("german", c.german)
                .put("strength", c.strength).put("isOn", c.isOn)
                .put("edits", JSONArray(c.edits.map {
                    JSONObject().put("target", it.target.id).put("direction", it.direction.id)
                        .put("intensity", it.intensity.id).put("gentle", it.gentle)
                }))
                .apply { c.fill?.let { put("fill", bandsJSON(it)) } }
        }))

    /** Null when anything in it is not understood: the curve stays, only its list of changes is gone. */
    private fun changes(o: JSONObject?): EQChangeLog? = o?.let {
        runCatching {
            val list = it.getJSONArray("changes")
            EQChangeLog(
                origin = bands(it.getJSONArray("origin"))!!,
                result = bands(it.getJSONArray("result"))!!,
                editedByHand = it.optBoolean("editedByHand"),
                changes = (0 until list.length()).map { i ->
                    val c = list.getJSONObject(i)
                    val edits = c.getJSONArray("edits")
                    EQChange(
                        id = c.getString("id"), date = c.optLong("date"), text = c.getString("text"), german = c.optBoolean("german"),
                        edits = (0 until edits.length()).map { n ->
                            val e = edits.getJSONObject(n)
                            EQTuner.Edit(
                                EQTuner.Target.entries.first { t -> t.id == e.getString("target") },
                                EQTuner.Direction.entries.first { d -> d.id == e.getString("direction") },
                                EQTuner.Intensity.entries.first { d -> d.id == e.getString("intensity") },
                                e.optBoolean("gentle"),
                            )
                        },
                        strength = c.optDouble("strength", 1.0).coerceIn(EQChange.STRENGTH_MIN, EQChange.STRENGTH_MAX),
                        isOn = c.optBoolean("isOn", true), fill = bands(c.optJSONArray("fill")),
                    )
                },
            ).takeIf { log -> log.changes.isNotEmpty() }
        }.getOrNull()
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
            slotLimit = if (o.has("slotLimit")) o.getDouble("slotLimit") else null,
            slotCoef = if (o.has("slotCoef")) o.getString("slotCoef") else null,
            found = o.optJSONObject("found")?.let { f ->
                val t = f.optJSONArray("tone") ?: return@let null
                FoundSound((0 until t.length()).map { t.getDouble(it) }, EQPreset.of(f.optInt("baseIndex", 0)) ?: EQPreset.SL_EQ,
                    f.optLong("date"), bands(f.optJSONArray("tuning")), f.optInt("axes", 1),
                    f.optJSONArray("chosen")?.let { c -> (0 until c.length()).map { c.getDouble(it) } }?.takeIf { it.size == 3 })
            },
            described = o.optBoolean("described", false),
            changes = changes(o.optJSONObject("changes")),
            modeBeforeChanges = if (o.has("modeBeforeChanges")) EQMode.of(o.getInt("modeBeforeChanges")) else null,
        )
    }

    companion object {
        /** Everything a profile keeps here (the factory tunings sit in their own preferences, `stock@<id>`). */
        val KEYS = listOf("list.v2", "active.v2", "activeOverSelection", "hearing.v1", "cleanBass", "musicLimit",
            "limiterBackup", "bassFixUnlocked", "bassFixSuggested", "transparencyLevel")
    }
}
