package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import java.net.URI
import java.text.BreakIterator
import java.util.Base64

/**
 * A custom EQ as it is shared: parameters only, never RACE bytes (CLAUDE.md Phase 5, shared/preset-format.md).
 * The app builds the commands itself when applying, with the same limits as in the editor.
 * Mirror of RaceKit/Sources/RaceKit/SharedPreset.swift; both read and write the same links and files.
 */
data class SharedPreset(
    val name: String,
    val author: String? = null,
    /** Factory preset index 0–4 the curve is added to, null = flat. */
    val base: Int?,
    val curve: Curve,
    val theme: Int = 0,
    val chip: String = CHIP_FAMILY,
    /** The earbuds the EQ was made on, when the sharing device knew them. */
    val origin: Origin? = null,
) {
    /**
     * Where a preset was made: the earbuds' name and a fingerprint of the factory tuning it builds on. A curve is added
     * to that tuning, so on earbuds tuned differently it keeps its character but does not sound the same.
     */
    data class Origin(
        /** Model or Bluetooth name, 1–40 characters. */
        val device: String,
        /** [StockCurve.fingerprint] of the base's factory tuning on those earbuds; null when unknown or flat. */
        val tuning: Long?,
        /**
         * Model id from the community table ([CloneModels], e.g. "tb-pro3-v7") when the user picked one: earbuds with
         * the same chip can still be tuned differently, so the gallery filters by model. Lowercase a–z, 0–9, "." and
         * "-", up to 40 characters; ids the app does not know are kept (newer tables).
         */
        val model: String? = null,
    ) {
        companion object {
            internal fun cleanModel(s: String?): String? =
                s?.lowercase()?.filter { it in 'a'..'z' || it in '0'..'9' || it == '.' || it == '-' }?.take(40)?.ifEmpty { null }
        }
    }

    /** How the preset's base tuning compares with the user's own earbuds. */
    enum class TuningMatch {
        /** The curve does not build on a factory tuning. */
        FLAT,
        /** Made on the same factory tuning: sounds as intended. */
        SAME,
        /** Made on earbuds tuned differently: same character, not the same sound. */
        DIFFERENT,
        /** Not known (no origin, older preset, or the user's own tuning not read yet). */
        UNKNOWN,
    }

    /** Compares the origin's tuning with the user's factory tunings (read from their earbuds). */
    fun tuningMatch(stock: Map<EQPreset, StockCurve>): TuningMatch {
        val b = base ?: return TuningMatch.FLAT
        val theirs = origin?.tuning ?: return TuningMatch.UNKNOWN
        val mine = EQPreset.of(b)?.let { stock[it] } ?: return TuningMatch.UNKNOWN
        return if (mine.fingerprint == theirs) TuningMatch.SAME else TuningMatch.DIFFERENT
    }

    /**
     * Made for the user's earbuds: on the same model (their pick in the community table) or on exactly the same factory
     * tuning. The tuning catches users who never picked a model and models the table lists twice.
     */
    fun isMadeFor(model: String?, stock: Map<EQPreset, StockCurve>): Boolean =
        (model != null && origin?.model == model) || tuningMatch(stock) == TuningMatch.SAME

    sealed interface Curve {
        /** Bass, mids, treble in whole dB (−6…6). */
        data class Basic(val tone: List<Int>) : Curve
        /** Ten octave bands 32 Hz … 16 kHz in whole dB (−12…12). */
        data class Graphic(val gains: List<Int>) : Curve
        /** 1–10 bands: peaking, low or high shelf (switched-off bands are not shared). */
        data class Parametric(val bands: List<PEQBand>) : Curve
    }

    /** Every value inside the format's limits; names cleaned. Throws for things that cannot be repaired. */
    fun validated(): SharedPreset {
        val n = clean(name)
        if (n.isEmpty()) throw PresetError.Invalid("Name fehlt")
        val a = author?.let(::clean)?.takeIf { it.isNotEmpty() }
        if (base != null && base !in 0..4) throw PresetError.Invalid("unknown base $base")
        val c = when (curve) {
            is Curve.Basic -> {
                if (curve.tone.size != 3) throw PresetError.Invalid("basic needs 3 values, not ${curve.tone.size}")
                Curve.Basic(curve.tone.map { it.coerceIn(-6, 6) })
            }
            is Curve.Graphic -> {
                if (curve.gains.size != 10) throw PresetError.Invalid("10-band needs 10 values, not ${curve.gains.size}")
                Curve.Graphic(curve.gains.map { it.coerceIn(-12, 12) })
            }
            is Curve.Parametric -> {
                // A band switched off in the editor is not part of the sound, so it is not shared.
                val bands = curve.bands.filter { it.enabled }
                if (bands.size !in 1..AirohaPEQ.MAX_BANDS) throw PresetError.Invalid("${bands.size} bands (1–10 allowed)")
                if (!bands.all { it.frequency.isFinite() && it.gain.isFinite() && it.q.isFinite() }) {
                    throw PresetError.Invalid("invalid number in the bands")
                }
                Curve.Parametric(bands.map { b ->
                    val k = b.clamped
                    PEQBand(k.frequency.whole(), (k.gain * 10).whole() / 10, (k.q * 100).whole() / 100, k.kind)
                })
            }
        }
        val o = origin?.let { Origin(clean(it.device), if (base == null) null else it.tuning, Origin.cleanModel(it.model)) }?.takeIf { it.device.isNotEmpty() }
        return copy(name = n, author = a, theme = theme.coerceIn(0, THEME_COUNT - 1), curve = c, origin = o)
    }

    /** Whether the curve needs link version 3 / file version 2 (a shelf band). */
    internal val hasShelves: Boolean
        get() = (curve as? Curve.Parametric)?.bands?.any { it.kind != PEQBand.Kind.PEAKING } == true

    /** Whether the preset was made for the chip family FlyEQ writes to. */
    val matchesChip: Boolean get() = chip.uppercase() == CHIP_FAMILY.uppercase()

    // Link / QR (binary)

    /** `flyeq://preset?d=…` for QR codes and links. */
    fun link(): String = "$SCHEME://preset?d=${binary().base64URL()}"

    fun binary(): ByteArray {
        val p = validated()
        // Each preset uses the lowest version that holds it, so older apps read everything without shelves.
        val version = if (p.hasShelves) 3 else if (p.origin == null) 1 else 2
        val out = mutableListOf<Byte>(version.toByte())
        val mode = when (p.curve) { is Curve.Basic -> 0; is Curve.Graphic -> 1; is Curve.Parametric -> 2 }
        out += (mode or ((p.base ?: 7) shl 2)).toByte()
        out += p.theme.toByte()
        for (text in listOf(p.name, p.author ?: "")) {
            val bytes = utf8Prefix(text, 120)
            out += bytes.size.toByte()
            out += bytes
        }
        when (val c = p.curve) {
            is Curve.Basic -> c.tone.forEach { out += it.toByte() }
            is Curve.Graphic -> c.gains.forEach { out += it.toByte() }
            is Curve.Parametric -> {
                out += c.bands.size.toByte()
                for (b in c.bands) {
                    val f = b.frequency.whole().toInt()
                    val q = (b.q * 100).whole().toInt()
                    out += listOf(f.toByte(), (f shr 8).toByte(), (b.gain * 10).whole().toInt().toByte(), q.toByte(), (q shr 8).toByte())
                    if (version >= 3) out += b.kind.ordinal.toByte()
                }
            }
        }
        if (version >= 3 && p.origin == null) out += List<Byte>(6) { 0 }  // empty origin block
        p.origin?.let { o ->
            for (text in listOf(o.device, o.model ?: "")) {
                val bytes = utf8Prefix(text, 120)
                out += bytes.size.toByte()
                out += bytes
            }
            val t = o.tuning ?: 0L
            out += listOf(t.toByte(), (t shr 8).toByte(), (t shr 16).toByte(), (t shr 24).toByte())
        }
        val bytes = out.toByteArray()
        return bytes + crc8(bytes)
    }

    // File (.flyeq, JSON)

    fun fileJson(): JsonObject {
        val p = validated()
        val m = sortedMapOf<String, JsonElement>(
            "format" to JsonPrimitive("flyeq-preset"),
            "version" to JsonPrimitive(if (p.hasShelves) 2 else 1),
            "chip" to JsonPrimitive(p.chip),
            "name" to JsonPrimitive(p.name),
            "base" to (p.base?.let(::JsonPrimitive) ?: JsonNull),
            "theme" to JsonPrimitive(p.theme),
        )
        p.author?.let { m["author"] = JsonPrimitive(it) }
        p.origin?.let { o ->
            m["device"] = JsonPrimitive(o.device)
            o.model?.let { m["model"] = JsonPrimitive(it) }
            o.tuning?.let { m["tuning"] = JsonPrimitive("%08x".format(it)) }
        }
        when (val c = p.curve) {
            is Curve.Basic -> { m["mode"] = JsonPrimitive("basic"); m["tone"] = JsonArray(c.tone.map(::JsonPrimitive)) }
            is Curve.Graphic -> { m["mode"] = JsonPrimitive("graphic"); m["gains"] = JsonArray(c.gains.map(::JsonPrimitive)) }
            is Curve.Parametric -> {
                m["mode"] = JsonPrimitive("parametric")
                m["bands"] = JsonArray(c.bands.map { b ->
                    val o = sortedMapOf("frequency" to num(b.frequency), "gain" to num(b.gain), "q" to num(b.q))
                    if (b.kind != PEQBand.Kind.PEAKING) o["type"] = JsonPrimitive(b.kind.id)
                    JsonObject(o)
                })
            }
        }
        return JsonObject(m)
    }

    fun fileData(): ByteArray = PRETTY.encodeToString(JsonObject.serializer(), fileJson()).toByteArray(Charsets.UTF_8)

    companion object {
        const val CHIP_FAMILY = "AB157x"
        const val MAX_NAME_LENGTH = 40
        /** Card themes 0–9: 0–7 colour auras, 8 plain light, 9 plain dark (no aura). Older apps clamp 8/9 to 7. */
        const val THEME_COUNT = 10
        /** The colour auras (default pick for a new EQ comes from these). */
        const val AURA_THEME_COUNT = 8
        const val PLAIN_LIGHT_THEME = 8
        const val PLAIN_DARK_THEME = 9
        const val SCHEME = "flyeq"
        const val FILE_EXTENSION = "flyeq"
        /** Largest `.flyeq` file accepted (a real one is a few hundred bytes). */
        const val MAX_FILE_SIZE = 64 * 1024
        /**
         * Version 1 without, version 2 with an origin block; version 3 (2026-12-13) always has the origin block (empty
         * device = none) and a filter type byte per parametric band.
         */
        internal const val BINARY_VERSION = 3
        internal val PRETTY = Json { prettyPrint = true }

        /** Whole numbers without ".0", like the Swift encoder writes them. */
        private fun num(v: Double): JsonPrimitive = if (v == v.whole() && kotlin.math.abs(v) < 1e9) JsonPrimitive(v.toLong()) else JsonPrimitive(v)

        /** Reads a `flyeq://preset?d=…` link. */
        fun fromLink(link: String): SharedPreset {
            val d = linkData(link, "preset", 1024) ?: throw PresetError.NotAPreset
            return fromBinary(d)
        }

        fun fromBinary(b: ByteArray): SharedPreset {
            if (b.size < 6) throw PresetError.NotAPreset
            if (crc8(b.copyOf(b.size - 1)) != b.last()) throw PresetError.Checksum
            val version = b[0].toInt() and 0xFF
            if (version !in 1..BINARY_VERSION) throw PresetError.UnsupportedVersion(version)
            var i = 1
            fun take(n: Int): ByteArray {
                if (n < 0 || i + n > b.size - 1) throw PresetError.Invalid("data too short")
                return b.copyOfRange(i, i + n).also { i += n }
            }
            fun u8() = take(1)[0].toInt() and 0xFF
            val head = u8()
            val theme = u8()
            val name = String(take(u8()), Charsets.UTF_8)
            val author = String(take(u8()), Charsets.UTF_8)
            val baseBits = (head shr 2) and 0x07
            val chip = if (head shr 5 == 0) CHIP_FAMILY else "unknown (${head shr 5})"
            val curve = when (head and 0x03) {
                0 -> Curve.Basic(take(3).map { it.toInt() })
                1 -> Curve.Graphic(take(10).map { it.toInt() })
                2 -> {
                    val n = u8()
                    val width = if (version >= 3) 6 else 5
                    Curve.Parametric((0 until minOf(n, 11)).map {
                        val x = take(width)
                        val kind = if (width == 6) {
                            PEQBand.Kind.entries.getOrNull(x[5].toInt() and 0xFF)
                                ?: throw PresetError.Invalid("unknown filter type ${x[5].toInt() and 0xFF}")
                        } else PEQBand.Kind.PEAKING
                        PEQBand(
                            ((x[0].toInt() and 0xFF) or ((x[1].toInt() and 0xFF) shl 8)).toDouble(),
                            x[2].toInt() / 10.0,
                            ((x[3].toInt() and 0xFF) or ((x[4].toInt() and 0xFF) shl 8)) / 100.0,
                            kind,
                        )
                    })
                }
                else -> throw PresetError.Invalid("unknown mode")
            }
            val origin = if (version >= 2) {
                val device = String(take(u8()), Charsets.UTF_8)
                val model = String(take(u8()), Charsets.UTF_8)
                val t = take(4).foldIndexed(0L) { k, acc, x -> acc or ((x.toLong() and 0xFF) shl (8 * k)) }
                Origin(device, t.takeIf { it != 0L }, model.ifEmpty { null })
            } else null
            if (i != b.size - 1) throw PresetError.Invalid("extra data")
            if (baseBits > 4 && baseBits != 7) throw PresetError.Invalid("unknown base $baseBits")
            return SharedPreset(name, author.ifEmpty { null }, if (baseBits == 7) null else baseBits, curve, theme, chip, origin).validated()
        }

        fun fromFileData(data: ByteArray): SharedPreset {
            if (data.size > MAX_FILE_SIZE) throw PresetError.Invalid("file too large")
            val obj = parseObject(data) ?: throw PresetError.NotAPreset
            return fromJson(obj)
        }

        internal fun parseObject(data: ByteArray): JsonObject? =
            runCatching { Json.parseToJsonElement(String(data, Charsets.UTF_8)) as? JsonObject }.getOrNull()

        /** One preset object of a `.flyeq` file (or of a `.flyeqlib` collection). */
        internal fun fromJson(m: JsonObject): SharedPreset {
            fun str(k: String): String? = (m[k] as? JsonPrimitive)?.takeIf { it.isString }?.content
            fun int(k: String): Int? = when (val e = m[k]) {
                null, JsonNull -> null
                is JsonPrimitive -> if (e.isString) throw PresetError.NotAPreset else e.intOrNull ?: throw PresetError.NotAPreset
                else -> throw PresetError.NotAPreset
            }
            fun ints(k: String): List<Int> = when (val e = m[k]) {
                null, JsonNull -> emptyList()
                is JsonArray -> e.map { (it as? JsonPrimitive)?.takeIf { p -> !p.isString }?.intOrNull ?: throw PresetError.NotAPreset }
                else -> throw PresetError.NotAPreset
            }
            val format = str("format") ?: throw PresetError.NotAPreset
            val version = int("version") ?: throw PresetError.NotAPreset
            val name = str("name") ?: throw PresetError.NotAPreset
            val mode = str("mode") ?: throw PresetError.NotAPreset
            if (format != "flyeq-preset") throw PresetError.NotAPreset
            if (version !in 1..2) throw PresetError.UnsupportedVersion(version)
            val base = int("base")
            if (base != null && base !in 0..4) throw PresetError.Invalid("unknown base $base")
            val curve = when (mode) {
                "basic" -> Curve.Basic(ints("tone"))
                "graphic" -> Curve.Graphic(ints("gains"))
                "parametric" -> Curve.Parametric(when (val e = m["bands"]) {
                    null, JsonNull -> emptyList()
                    is JsonArray -> e.map { el ->
                        val o = el as? JsonObject ?: throw PresetError.NotAPreset
                        fun d(k: String) = (o[k] as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull ?: throw PresetError.NotAPreset
                        val type = o["type"]?.let { (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content ?: throw PresetError.NotAPreset }
                        val kind = if (type == null) PEQBand.Kind.PEAKING
                        else PEQBand.Kind.of(type)?.takeIf { it != PEQBand.Kind.PEAKING } ?: throw PresetError.Invalid("unknown filter type “$type”")
                        PEQBand(d("frequency"), d("gain"), d("q"), kind)
                    }
                    else -> throw PresetError.NotAPreset
                })
                else -> throw PresetError.Invalid("unknown mode “$mode”")
            }
            // A broken fingerprint only loses the comparison, never the preset.
            val tuning = str("tuning")?.takeIf { it.length == 8 }?.toLongOrNull(16)
            val origin = str("device")?.let { Origin(it, tuning, str("model")) }
            return SharedPreset(name, str("author"), base, curve, int("theme") ?: 0, str("chip") ?: CHIP_FAMILY, origin).validated()
        }

        /** The `d` parameter of `flyeq://<host>?d=…`, decoded; null if it is not such a link. */
        internal fun linkData(link: String, host: String, maxLength: Int): ByteArray? {
            val uri = runCatching { URI(link.trim()) }.getOrNull() ?: return null
            if (uri.scheme?.lowercase() != SCHEME || uri.host?.lowercase() != host) return null
            val d = uri.rawQuery?.split('&')?.firstOrNull { it.startsWith("d=") }?.removePrefix("d=") ?: return null
            if (d.length >= maxLength || !d.all { it in 'A'..'Z' || it in 'a'..'z' || it in '0'..'9' || it == '-' || it == '_' }) return null
            return runCatching { Base64.getUrlDecoder().decode(d) }.getOrNull()
        }

        /** CRC-8, polynomial 0x07, init 0. */
        fun crc8(bytes: ByteArray): Byte {
            var c = 0
            for (byte in bytes) {
                c = c xor (byte.toInt() and 0xFF)
                repeat(8) { c = if (c and 0x80 != 0) ((c shl 1) xor 0x07) and 0xFF else (c shl 1) and 0xFF }
            }
            return c.toByte()
        }

        /** Control and format characters removed, trimmed, at most 40 characters (grapheme clusters, like Swift). */
        /** UTF-8 of [text], cut to at most [max] bytes between code points (never inside a character's bytes). */
        internal fun utf8Prefix(text: String, max: Int): List<Byte> {
            val out = ArrayList<Byte>()
            for (cp in text.codePoints().toArray()) {
                val b = String(Character.toChars(cp)).toByteArray(Charsets.UTF_8)
                if (out.size + b.size > max) break
                b.forEach(out::add)
            }
            return out
        }

        fun clean(s: String): String {
            val sb = StringBuilder()
            s.codePoints().forEach { cp ->
                val t = Character.getType(cp)
                if (t != Character.CONTROL.toInt() && t != Character.FORMAT.toInt()) sb.appendCodePoint(cp)
            }
            val text = sb.toString().trim()
            val chars = BreakIterator.getCharacterInstance()
            chars.setText(text)
            var end = 0
            repeat(MAX_NAME_LENGTH) { val next = chars.next(); if (next == BreakIterator.DONE) return text; end = next }
            return text.substring(0, end)
        }
    }
}

sealed class PresetError(message: String) : Exception(message) {
    class Invalid(val why: String) : PresetError(why) {
        override fun equals(other: Any?) = other is Invalid && other.why == why
        override fun hashCode() = why.hashCode()
    }
    data class UnsupportedVersion(val version: Int) : PresetError("Format $version")
    data object NotAPreset : PresetError("not a FlyEQ preset") { private fun readResolve(): Any = NotAPreset }
    data object Checksum : PresetError("checksum") { private fun readResolve(): Any = Checksum }
}

internal fun ByteArray.base64URL(): String = Base64.getUrlEncoder().withoutPadding().encodeToString(this)

/**
 * All of a user's own EQs, for moving them to another device. Built from [SharedPreset]s only.
 * File `.flyeqlib`: `{"format": "flyeq-library", "version": 1, "presets": [...]}`; link `flyeq://library?d=…`.
 * Mirror of RaceKit/Sources/RaceKit/PresetLibrary.swift.
 */
data class PresetLibrary(val presets: List<SharedPreset>, val tuning: Tuning? = null) {
    /**
     * The Personal Tuning of the device it comes from (same person, so the other device sounds the same and slots
     * saved with it baked in are recognised). Only in a transfer, never in a shared preset. Thresholds in dBFS per
     * [HearingProfile.frequencies] (0.5 dB steps), frequencies not heard, strength 0…1 in tenths, on or off.
     */
    data class Tuning(val left: List<Double>, val right: List<Double>, val notHeard: List<Double>, val strength: Double, val enabled: Boolean) {
        fun validated(): Tuning {
            val f = HearingProfile.frequencies.toList()
            if (left.size != f.size || right.size != f.size || (left + right).any { !it.isFinite() || it !in -127.5..0.0 }
                || !strength.isFinite() || strength !in 0.0..1.0 || notHeard.any { it !in f }) throw PresetError.Invalid("personal tuning")
            fun half(v: Double) = Math.rint(v * 2) / 2
            return Tuning(left.map(::half), right.map(::half), f.filter { it in notHeard }, Math.rint(strength * 10) / 10, enabled)
        }

        internal fun binary(): List<Byte> {
            val f = HearingProfile.frequencies
            var mask = 0
            f.forEachIndexed { i, v -> if (v in notHeard) mask = mask or (1 shl i) }
            return listOf(MARKER.toByte(), (if (enabled) 1 else 0).toByte(), Math.rint(strength * 10).toInt().toByte()) +
                (left + right).map { Math.rint(-it * 2).toInt().toByte() } + mask.toByte()
        }

        companion object {
            private const val MARKER = 0x54
            internal val BINARY_COUNT get() = 4 + 2 * HearingProfile.frequencies.size

            internal fun fromBinary(b: ByteArray): Tuning {
                val f = HearingProfile.frequencies
                val n = f.size
                val u = b.map { it.toInt() and 0xFF }
                if (u.size != BINARY_COUNT || u[0] != MARKER || u[1] > 1 || u[2] > 10) throw PresetError.Invalid("personal tuning")
                val levels = u.subList(3, 3 + 2 * n).map { -it / 2.0 }
                val mask = u[3 + 2 * n]
                return Tuning(levels.subList(0, n), levels.subList(n, 2 * n), f.indices.filter { mask and (1 shl it) != 0 }.map { f[it] },
                    u[2] / 10.0, u[1] == 1).validated()
            }

            internal fun fromJson(o: JsonObject): Tuning {
                fun list(k: String) = (o[k] as? JsonArray ?: throw PresetError.Invalid("personal tuning"))
                    .map { (it as? JsonPrimitive)?.doubleOrNull ?: throw PresetError.Invalid("personal tuning") }
                return Tuning(list("left"), list("right"), list("notHeard"),
                    (o["strength"] as? JsonPrimitive)?.doubleOrNull ?: throw PresetError.Invalid("personal tuning"),
                    (o["enabled"] as? JsonPrimitive)?.booleanOrNull ?: throw PresetError.Invalid("personal tuning"))
            }
        }

        internal fun json(): JsonObject = JsonObject(sortedMapOf(
            "left" to JsonArray(left.map(::JsonPrimitive)), "right" to JsonArray(right.map(::JsonPrimitive)),
            "notHeard" to JsonArray(notHeard.map(::JsonPrimitive)), "strength" to JsonPrimitive(strength),
            "enabled" to JsonPrimitive(enabled),
        ))
    }

    fun validated(): PresetLibrary {
        if (presets.size !in 1..MAX_COUNT) throw PresetError.Invalid("1 to $MAX_COUNT EQs allowed")
        return PresetLibrary(presets.map { it.validated() }, tuning?.validated())
    }

    fun binary(): ByteArray {
        val lib = validated()
        val out = mutableListOf((if (lib.tuning == null) 1 else 2).toByte(), lib.presets.size.toByte())
        for (p in lib.presets) {
            val b = p.binary()
            if (b.size > 255) throw PresetError.Invalid("preset too large")
            out += b.size.toByte()
            out += b.toList()
        }
        lib.tuning?.let { out += it.binary() }
        val bytes = out.toByteArray()
        return bytes + SharedPreset.crc8(bytes)
    }

    fun link(): String = "${SharedPreset.SCHEME}://library?d=${binary().base64URL()}"

    /** The link, if it is short enough for a QR code that scans reliably off a screen. */
    fun qrLink(): String? = runCatching { link() }.getOrNull()?.takeIf { it.length <= MAX_QR_LINK_LENGTH }

    fun fileData(): ByteArray {
        val lib = validated()
        val obj = JsonObject(sortedMapOf(
            "format" to JsonPrimitive("flyeq-library"),
            "version" to JsonPrimitive(1),
            "presets" to JsonArray(lib.presets.map { it.fileJson() }),
        ) + (lib.tuning?.let { mapOf("tuning" to it.json()) } ?: emptyMap()))
        return SharedPreset.PRETTY.encodeToString(JsonObject.serializer(), obj).toByteArray(Charsets.UTF_8)
    }

    companion object {
        const val MAX_COUNT = 30
        const val FILE_EXTENSION = "flyeqlib"
        const val MAX_FILE_SIZE = 512 * 1024
        const val MAX_QR_LINK_LENGTH = 1100
        /** Newest link version this app reads (2: with Personal Tuning). */
        private const val BINARY_VERSION = 2

        fun isLibraryLink(link: String): Boolean = runCatching { URI(link.trim()) }.getOrNull()
            ?.let { it.scheme?.lowercase() == SharedPreset.SCHEME && it.host?.lowercase() == "library" } == true

        fun fromLink(link: String): PresetLibrary =
            fromBinary(SharedPreset.linkData(link, "library", 16 * 1024) ?: throw PresetError.NotAPreset)

        fun fromBinary(b: ByteArray): PresetLibrary {
            if (b.size < 3) throw PresetError.NotAPreset
            if (SharedPreset.crc8(b.copyOf(b.size - 1)) != b.last()) throw PresetError.Checksum
            val version = b[0].toInt() and 0xFF
            if (version !in 1..BINARY_VERSION) throw PresetError.UnsupportedVersion(version)
            val count = b[1].toInt() and 0xFF
            var i = 2
            val presets = mutableListOf<SharedPreset>()
            repeat(count) {
                if (i >= b.size - 1) throw PresetError.Invalid("data too short")
                val n = b[i].toInt() and 0xFF
                i += 1
                if (i + n > b.size - 1) throw PresetError.Invalid("data too short")
                presets += SharedPreset.fromBinary(b.copyOfRange(i, i + n))
                i += n
            }
            var tuning: Tuning? = null
            if (version == 2) {
                if (i + Tuning.BINARY_COUNT > b.size - 1) throw PresetError.Invalid("data too short")
                tuning = Tuning.fromBinary(b.copyOfRange(i, i + Tuning.BINARY_COUNT))
                i += Tuning.BINARY_COUNT
            }
            if (i != b.size - 1) throw PresetError.Invalid("extra data")
            return PresetLibrary(presets, tuning).validated()
        }

        fun fromFileData(data: ByteArray): PresetLibrary {
            if (data.size > MAX_FILE_SIZE) throw PresetError.Invalid("file too large")
            val obj = SharedPreset.parseObject(data) ?: throw PresetError.NotAPreset
            if ((obj["format"] as? JsonPrimitive)?.content != "flyeq-library") throw PresetError.NotAPreset
            val version = (obj["version"] as? JsonPrimitive)?.intOrNull ?: throw PresetError.NotAPreset
            if (version != 1) throw PresetError.UnsupportedVersion(version)
            val list = obj["presets"] as? JsonArray ?: throw PresetError.NotAPreset
            val tuning = obj["tuning"]?.let { Tuning.fromJson(it as? JsonObject ?: throw PresetError.Invalid("personal tuning")) }
            return PresetLibrary(list.map { SharedPreset.fromJson(it as? JsonObject ?: throw PresetError.NotAPreset) }, tuning).validated()
        }
    }
}

// CustomEQ ↔ SharedPreset

/** The theme the share card uses: the chosen one, else a stable pick from the id (first UUID byte, like iOS). */
val CustomEQ.effectiveTheme: Int
    get() = theme ?: (id.take(2).toIntOrNull(16) ?: 0) % SharedPreset.AURA_THEME_COUNT

/**
 * Only parameters of the active editing mode go into the preset, so it opens in the same mode. [origin] says which earbuds
 * it was made on (only for presets shared with others).
 */
fun CustomEQ.shared(author: String?, origin: SharedPreset.Origin? = null): SharedPreset = SharedPreset(
    name = name,
    author = author,
    base = base?.raw,
    curve = when (mode) {
        EQMode.BASIC -> SharedPreset.Curve.Basic(tone.map { it.whole().toInt() })
        EQMode.GRAPHIC -> SharedPreset.Curve.Graphic(bands.map { it.gain.whole().toInt() })
        EQMode.PARAMETRIC -> SharedPreset.Curve.Parametric(bands)
    },
    theme = effectiveTheme,
    origin = origin,
)

/** A new custom EQ from a received preset. */
fun CustomEQ.Companion.from(p: SharedPreset): CustomEQ {
    val base = p.base?.let(EQPreset::of)
    val eq = when (val c = p.curve) {
        is SharedPreset.Curve.Basic -> {
            val t = c.tone.map { it.toDouble() }
            CustomEQ(name = p.name, bands = ToneEQ.bands(t), mode = EQMode.BASIC, tone = t, base = base)
        }
        is SharedPreset.Curve.Graphic -> CustomEQ(name = p.name, bands = GraphicEQ.bands(c.gains.map { it.toDouble() }), mode = EQMode.GRAPHIC, base = base)
        is SharedPreset.Curve.Parametric -> CustomEQ(name = p.name, bands = c.bands, mode = EQMode.PARAMETRIC, base = base)
    }
    return eq.copy(theme = p.theme).sanitized
}

/** The bands as the editor builds them (for the curve on the card). */
val SharedPreset.displayBands: List<PEQBand> get() = CustomEQ.from(this).bands
