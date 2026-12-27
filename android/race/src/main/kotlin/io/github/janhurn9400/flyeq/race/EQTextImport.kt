package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import java.util.Base64

/**
 * Reads EQ curves people post as text (shared/eq-import.md):
 * - Equalizer APO / AutoEQ / Squiglink parametric filters (`Filter 1: ON PK Fc 105 Hz Gain 2.4 dB Q 0.70`),
 * - AirReps Studio share codes (`AIRREPS-EQ1:<Base64 JSON>`) and, since Studio 2.0, its links (`…#eq=2.<Base64URL JSON>`).
 * The result is a parametric preset on the flat base (a Studio link made on top of the earbuds' own sound: on SL EQ); it goes through the normal import preview. Values are clamped to
 * the editor's limits; what does not fit (low/high pass, notch, more than 10 filters, switched-off filters) is counted.
 * Mirror of RaceKit/Sources/RaceKit/EQTextImport.swift, checked against shared/fixtures/eq-import.json.
 */
object EQTextImport {
    const val MAX_LENGTH = 64 * 1024
    const val AIRREPS_PREFIX = "AIRREPS-EQ1:"

    enum class Source(val id: String) { PARAMETRIC_TEXT("parametricText"), AIRREPS_CODE("airRepsCode") }

    data class Result(
        val source: Source,
        val preset: SharedPreset,
        /** The `Preamp:` line, if any. FlyEQ sets the level itself (level matching), so it is reported, not applied. */
        val preamp: Double?,
        /** Filters left out because more than 10 were given. */
        val dropped: Int,
        /** Filters of a type FlyEQ cannot play (low/high pass, notch, all pass, band pass). */
        val unsupported: Int,
        /** Filters marked OFF. */
        val switchedOff: Int,
    )

    /** Ids match the Swift cases (fixture `error`). */
    class Failure(val id: String) : Exception(id) {
        companion object {
            val NOTHING_FOUND get() = Failure("nothingFound")
            val GRAPHIC_EQ get() = Failure("graphicEQ")
            val ONLY_UNSUPPORTED get() = Failure("onlyUnsupported")
            val BROKEN_CODE get() = Failure("brokenCode")
            val TOO_LONG get() = Failure("tooLong")
        }
    }

    /** [name]: used when the text names nothing itself (e.g. the file name without extension). */
    fun parse(text: String, name: String? = null): Result {
        if (text.toByteArray(Charsets.UTF_8).size > MAX_LENGTH) throw Failure.TOO_LONG
        val trimmed = text.trim()
        val at = trimmed.indexOf(AIRREPS_PREFIX, ignoreCase = true)
        if (at >= 0) {
            val code = trimmed.substring(at + AIRREPS_PREFIX.length).takeWhile { !it.isWhitespace() }
            return airReps(code, name)
        }
        linkCode(trimmed)?.let { return airRepsLink(it, name) }
        return parametric(trimmed, name)
    }

    private val KHZ = Regex("""(?i)\bfc\s+[-+]?[\d.,]+\s*k""")

    private fun parametric(text: String, fallbackName: String?): Result {
        val bands = mutableListOf<PEQBand>()
        var preamp: Double? = null
        var unsupported = 0; var switchedOff = 0; var filters = 0
        var sawGraphic = false
        var comment: String? = null
        for (raw in text.lines()) {
            val line = raw.trim()
            if (line.startsWith("#")) {
                val c = line.drop(1).trim()
                if (comment == null && c.isNotEmpty()) comment = c
                continue
            }
            val lower = line.lowercase()
            if (lower.startsWith("graphiceq")) { sawGraphic = true; continue }
            if (lower.startsWith("preamp")) { preamp = number("preamp", line); continue }
            if (!lower.startsWith("filter")) continue
            val words = line.split(' ').filter { it.isNotEmpty() }
            val on = words.indexOfFirst { it.uppercase() == "ON" || it.uppercase() == "OFF" }
            if (on < 0 || on + 1 >= words.size) continue
            filters++
            val kind = when (words[on + 1].uppercase()) {
                "PK", "PEQ", "PEAKING" -> PEQBand.Kind.PEAKING
                "LS", "LSC", "LOWSHELF" -> PEQBand.Kind.LOW_SHELF
                "HS", "HSC", "HIGHSHELF" -> PEQBand.Kind.HIGH_SHELF
                else -> { unsupported++; continue }
            }
            if (words[on].uppercase() != "ON") { switchedOff++; continue }
            val rest = words.drop(on + 2).joinToString(" ")
            var f = number("fc", rest) ?: continue
            val g = number("gain", rest) ?: continue
            if (KHZ.containsMatchIn(rest)) f *= 1000
            var q = number("q", rest)
            if (q == null) {
                val bw = number("bw oct", rest)
                if (bw != null && bw > 0) q = Math.sqrt(Math.pow(2.0, bw)) / (Math.pow(2.0, bw) - 1)
            }
            val band = PEQBand(f, g, q ?: if (kind == PEQBand.Kind.PEAKING) 1.41 else 0.71, kind)
            if (!band.frequency.isFinite() || !band.gain.isFinite() || !band.q.isFinite() || band.q <= 0) continue
            bands += band.clamped
        }
        if (bands.isEmpty()) {
            if (sawGraphic) throw Failure.GRAPHIC_EQ
            if (filters > 0 && unsupported + switchedOff == filters) throw Failure.ONLY_UNSUPPORTED
            throw Failure.NOTHING_FOUND
        }
        val kept = bands.take(AirohaPEQ.MAX_BANDS)
        val name = fallbackName?.let(::cleanName) ?: comment?.let(::cleanName) ?: "Imported EQ"
        val valid = runCatching { SharedPreset(name, base = null, curve = SharedPreset.Curve.Parametric(kept)).validated() }
            .getOrElse { throw Failure.NOTHING_FOUND }
        return Result(Source.PARAMETRIC_TEXT, valid, preamp, bands.size - kept.size, unsupported, switchedOff)
    }

    /** The number after [keyword] (case-insensitive), with "," or "." as the decimal mark. */
    internal fun number(keyword: String, text: String): Double? {
        val key = Regex.escape(keyword).replace(" ", """\E\s+\Q""")
        val m = Regex("""(?i)\b$key\s*:?\s*([-+]?(?:\d+(?:[.,]\d+)?|[.,]\d+))""").find(text) ?: return null
        return m.groupValues[1].replace(',', '.').toDoubleOrNull()
    }

    /** `AIRREPS-EQ1:` + Base64 of `{"v":1,"n":"name","b":[[freq, gain, q, enabled, "ls"|"hs"?], …]}`. */
    private fun airReps(code: String, fallbackName: String?): Result {
        val b64 = code.replace('-', '+').replace('_', '/').let { it + "=".repeat((4 - it.length % 4) % 4) }
        val data = runCatching { Base64.getDecoder().decode(b64) }.getOrNull()?.takeIf { it.size <= 8 * 1024 }
            ?: throw Failure.BROKEN_CODE
        val json = runCatching { Json.parseToJsonElement(String(data, Charsets.UTF_8)) as? JsonObject }.getOrNull()
            ?: throw Failure.BROKEN_CODE
        val rows = (json["b"] as? JsonArray)?.takeIf { it.isNotEmpty() } ?: throw Failure.BROKEN_CODE
        val bands = mutableListOf<PEQBand>()
        var switchedOff = 0
        for (r in rows) {
            val row = r as? JsonArray ?: throw Failure.BROKEN_CODE
            if (row.size < 3) throw Failure.BROKEN_CODE
            fun d(i: Int) = (row[i] as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull ?: throw Failure.BROKEN_CODE
            val f = d(0); val g = d(1); val q = d(2)
            val on = (row.getOrNull(3) as? JsonPrimitive)?.let { it.booleanOrNull ?: it.doubleOrNull?.let { v -> v != 0.0 } }
            if (on == false) { switchedOff++; continue }
            val kind = when ((row.getOrNull(4) as? JsonPrimitive)?.takeIf { it.isString }?.content?.lowercase()) {
                "ls", "lowshelf" -> PEQBand.Kind.LOW_SHELF
                "hs", "highshelf" -> PEQBand.Kind.HIGH_SHELF
                else -> PEQBand.Kind.PEAKING
            }
            if (!f.isFinite() || !g.isFinite() || !q.isFinite() || q <= 0) throw Failure.BROKEN_CODE
            bands += PEQBand(f, g, q, kind).clamped
        }
        if (bands.isEmpty()) throw Failure.ONLY_UNSUPPORTED
        val kept = bands.take(AirohaPEQ.MAX_BANDS)
        val n = (json["n"] as? JsonPrimitive)?.takeIf { it.isString }?.content
        val name = n?.let(::cleanName) ?: fallbackName?.let(::cleanName) ?: "AirReps EQ"
        val valid = runCatching { SharedPreset(name, base = null, curve = SharedPreset.Curve.Parametric(kept)).validated() }
            .getOrElse { throw Failure.BROKEN_CODE }
        return Result(Source.AIRREPS_CODE, valid, null, bands.size - kept.size, 0, switchedOff)
    }

    /** A Studio 2 link anywhere in the text, for the places that take links ("Paste link"). */
    fun studioLink(text: String): String? = Regex("""https://[^\s<>"')\]]*[#&]eq=2\.[A-Za-z0-9_-]+""").find(text)?.value

    /** The Base64URL part of a Studio 2 link anywhere in the text (`#eq=2.…`), or of the bare code (`2.…`, JSON inside). */
    private fun linkCode(text: String): String? =
        (Regex("""[#&]eq=2\.([A-Za-z0-9_-]+)""").find(text) ?: Regex("""2\.(eyJ[A-Za-z0-9_-]+)""").matchEntire(text))
            ?.groupValues?.get(1)

    /** Studio's usual ten bands; its links name only the bands that differ. */
    private val LINK_FREQUENCIES = listOf(32.0, 64.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0)

    /**
     * `{"n":"name","g":[gain × 10, …],"x":[[index, Hz, Q × 100, type, on], …],"b":1|0,"m":"model"}`: type 0 peaking,
     * 1 low shelf, 2 high shelf; b 1 = on top of the earbuds' own sound.
     */
    private fun airRepsLink(code: String, fallbackName: String?): Result {
        val data = code.takeIf { it.length <= 4096 }?.let { runCatching { Base64.getUrlDecoder().decode(it) }.getOrNull() }
            ?: throw Failure.BROKEN_CODE
        val json = runCatching { Json.parseToJsonElement(String(data, Charsets.UTF_8)) as? JsonObject }.getOrNull()
            ?: throw Failure.BROKEN_CODE
        fun num(e: Any?) = (e as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull ?: throw Failure.BROKEN_CODE
        val gains = (json["g"] as? JsonArray)?.takeIf { it.size in 1..AirohaPEQ.MAX_BANDS } ?: throw Failure.BROKEN_CODE
        val special = (json["x"] as? JsonArray).orEmpty().associate { r ->
            val row = (r as? JsonArray)?.takeIf { it.size >= 5 }?.map(::num) ?: throw Failure.BROKEN_CODE
            row[0].toInt() to row
        }
        val bands = mutableListOf<PEQBand>()
        var switchedOff = 0
        gains.forEachIndexed { i, e ->
            val g = num(e)
            val usualQ = if (i == 0 || i == LINK_FREQUENCIES.lastIndex) 1.0 else 1.41
            val row = special[i] ?: listOf(i.toDouble(), LINK_FREQUENCIES[i], usualQ * 100, 0.0, 1.0)
            if (!g.isFinite() || !row[1].isFinite() || !row[2].isFinite() || row[2] <= 0) throw Failure.BROKEN_CODE
            if (row[4] == 0.0) { switchedOff++; return@forEachIndexed }
            val kind = when (row[3]) { 1.0 -> PEQBand.Kind.LOW_SHELF; 2.0 -> PEQBand.Kind.HIGH_SHELF; else -> PEQBand.Kind.PEAKING }
            bands += PEQBand(row[1], g / 10, row[2] / 100, kind).clamped
        }
        if (bands.isEmpty()) throw Failure.ONLY_UNSUPPORTED
        val onTop = (json["b"] as? JsonPrimitive)?.doubleOrNull == 1.0
        val n = (json["n"] as? JsonPrimitive)?.takeIf { it.isString }?.content
        val name = n?.let(::cleanName) ?: fallbackName?.let(::cleanName) ?: "AirReps EQ"
        val valid = runCatching {
            SharedPreset(name, base = if (onTop) EQPreset.SL_EQ.raw else null, curve = SharedPreset.Curve.Parametric(bands)).validated()
        }.getOrElse { throw Failure.BROKEN_CODE }
        return Result(Source.AIRREPS_CODE, valid, null, 0, 0, switchedOff)
    }

    private fun cleanName(s: String): String? = SharedPreset.clean(s).ifEmpty { null }
}
