package io.github.janhurn9400.flyeq.ui

import android.content.Context
import androidx.core.content.edit
import io.github.janhurn9400.flyeq.race.EQTuner
import org.json.JSONArray
import org.json.JSONObject

/**
 * A local-only log of described wishes and what FlyEQ recognised from each, shown on the Describe settings page.
 * Mirror of the iOS `TunerHistory`: kept on the device only (SharedPreferences), never sent anywhere. The misses
 * (nothing understood) can be shared by the user from the settings page to feed the word list — opt-in, manual.
 */
object DescribeHistory {
    private const val PREFS = "describe"
    private const val KEY_HISTORY = "history.v1"
    const val KEY_KEEP = "keepHistory"
    const val KEY_ALWAYS_INTRO = "alwaysShowIntro"
    const val KEY_INTRO_SEEN = "introSeen.v1"
    private const val MAX_ENTRIES = 60

    data class Entry(val date: Long, val text: String, val summary: String, val understood: Boolean)

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, 0)

    /** On by default, like iOS. */
    fun keeps(context: Context): Boolean = prefs(context).getBoolean(KEY_KEEP, true)

    fun all(context: Context): List<Entry> {
        val raw = prefs(context).getString(KEY_HISTORY, null) ?: return emptyList()
        return runCatching {
            val arr = JSONArray(raw)
            (0 until arr.length()).map { i ->
                val o = arr.getJSONObject(i)
                Entry(o.optLong("d"), o.optString("t"), o.optString("s"), o.optBoolean("u"))
            }
        }.getOrDefault(emptyList())
    }

    fun record(context: Context, text: String, intent: EQTuner.Intent) {
        if (!keeps(context)) return
        val entry = Entry(System.currentTimeMillis(), text.trim(), describe(intent), understood(intent))
        if (entry.text.isEmpty()) return
        val next = (listOf(entry) + all(context)).take(MAX_ENTRIES)
        save(context, next)
    }

    fun clear(context: Context) = prefs(context).edit { remove(KEY_HISTORY) }

    private fun save(context: Context, entries: List<Entry>) {
        val arr = JSONArray()
        entries.forEach {
            arr.put(JSONObject().put("d", it.date).put("t", it.text).put("s", it.summary).put("u", it.understood))
        }
        prefs(context).edit { putString(KEY_HISTORY, arr.toString()) }
    }

    private fun understood(intent: EQTuner.Intent): Boolean = intent.edits.isNotEmpty() || intent.holds.isNotEmpty()

    /** A compact "+ bass · − air / highs" style line from the recognised edits and holds (locale-stable English labels). */
    private fun describe(intent: EQTuner.Intent): String {
        val parts = buildList {
            intent.edits.forEach { add("${if (it.direction == EQTuner.Direction.REDUCE) "−" else "+"} ${it.target.label}") }
            intent.holds.forEach { add("= ${it.target.label}") }
        }
        return parts.joinToString(" · ")
    }

    /** Plain text of the wishes we couldn't read, for the opt-in "share these" action. Nothing is sent automatically. */
    fun notUnderstoodExport(entries: List<Entry>): String =
        entries.filter { !it.understood }.joinToString("\n") { "• ${it.text}" }
}
