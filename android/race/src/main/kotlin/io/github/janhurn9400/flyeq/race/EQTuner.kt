package io.github.janhurn9400.flyeq.race

/**
 * Natural-language "EQ Tuner": turns a plain-language wish ("die Vocals sind mir zu schrill, vor allem das S",
 * "too much bass", "Electric Sound als Basis, aber Vocals klarer ohne zu übertreiben") into a structured intent
 * that the app can preview and confirm. This is the deterministic **lexicon** layer: German + English synonyms,
 * a direction/intensity parser, and the matched word **spans** so the UI can highlight the words in context.
 *
 * It only recognises; it never changes a curve and never writes to the buds. On devices with an on-device model
 * (Apple Foundation Models / Gemini Nano) that model is meant to produce the same [Intent] for phrasings this
 * lexicon misses; both go through the same preview/confirm path. Nothing here is a cloud call.
 *
 * Mirror of RaceKit/Sources/RaceKit/EQTuner.swift, checked against shared/fixtures/eq-tuner.json (same cases).
 */
object EQTuner {
    enum class Mode(val id: String) { BUILD("build"), EDIT("edit") }
    enum class Direction(val id: String) { REDUCE("reduce"), BOOST("boost") }
    enum class Intensity(val id: String) { SUBTLE("subtle"), MODERATE("moderate"), STRONG("strong") }

    /** A perceptual target. Each maps to a frequency region the apply step uses; the UI shows a friendly label. */
    enum class Target(val id: String, val centerHz: Double, val q: Double, val label: String) {
        SIBILANCE("sibilance", 7000.0, 2.2, "sibilance"),
        PRESENCE("presence", 3000.0, 1.1, "vocals / presence"),
        NASAL("nasal", 1000.0, 1.6, "nasal"),
        BOXY("boxy", 450.0, 1.4, "boxy"),
        MUD("mud", 250.0, 1.2, "muddiness"),
        BOOM("boom", 90.0, 1.4, "boom"),
        BASS("bass", 60.0, 0.8, "bass"),
        AIR("air", 11000.0, 0.7, "air / highs"),
        WARMTH("warmth", 220.0, 0.9, "warmth");

        /** Qualities you can only ever have "too much" of — the complaint is always "turn it down". */
        val fixedReduce: Boolean get() = this == SIBILANCE || this == NASAL || this == BOXY || this == MUD || this == BOOM
        val defaultDirection: Direction get() = if (this == AIR || this == WARMTH) Direction.BOOST else Direction.REDUCE
    }

    /** Where in the input a triggering phrase sits, for in-context highlighting. */
    data class Span(val start: Int, val length: Int)

    data class Edit(
        val target: Target,
        val direction: Direction,
        val intensity: Intensity,
        /** "ohne zu übertreiben" / "sanft" / "not too much": gentler move, broader Q. */
        val gentle: Boolean,
        val span: Span? = null,
    )

    data class Intent(
        val mode: Mode,
        /** Named base preset for [Mode.BUILD], best-effort, original case (e.g. "Electric Sound"). */
        val base: String?,
        val edits: List<Edit>,
        /** No edit recognised — the UI should ask a clarifying question instead of guessing. */
        val lowConfidence: Boolean,
    )

    // MARK: - Lexicon

    /**
     * A trigger: any of [phrases] maps to [target]. [forced] pins the direction when the word itself implies it.
     * [requiresCue] marks a subject noun that only becomes an instruction when a direction cue is near it.
     */
    private class Trigger(
        val phrases: List<String>,
        val target: Target,
        val forced: Direction? = null,
        val requiresCue: Boolean = false,
        val wordBoundary: Boolean = false,
    )

    /** Quality words first (always fire), subject nouns last (need a cue). First accepted edit per target wins. */
    private val triggers: List<Trigger> = listOf(
        Trigger(listOf("zischel", "zisch", "sibilan", "s-laut", "ess-laut", "de-ess", "deess"), Target.SIBILANCE, Direction.REDUCE),
        // bare single-letter "s" references: only when the s stands alone (not inside "sound", "sofa", …)
        Trigger(listOf("das s", "the s", "scharfe s", "scharfes s", "sharp s", "harsh s", "s laut"),
            Target.SIBILANCE, Direction.REDUCE, wordBoundary = true),
        Trigger(listOf("schrill", "harsch", "aggressiv", "aufdringlich", "zu present", "zu präsent", "blechern",
            "tinny", "harsh", "piekt", "sticht", "stechen", "stechend", "spitz", "scheppern", "blechdose",
            "piercing", "zu scharf", "nach vorne", "too forward", "zu forward", "shouty", "shout",
            "zu hart", "ohren weh", "tut weh", "tun weh", "hurt my ears", "glasig"), Target.PRESENCE, Direction.REDUCE),
        // "recessed"/"distant" vocals/mids = pull them up; "bring forward" without a cue stays low-conf, not guessed.
        Trigger(listOf("klarer", "clearer", "präsenter", "crisper", "crisp", "deutlicher", "cut through", "durchsetzen",
            "durchkommen", "buried", "vergraben", "recessed", "zurückgenommen", "distant"), Target.PRESENCE, Direction.BOOST),
        Trigger(listOf("nasal", "näsel", "quäk", "quak", "honky", "honkig", "durch die nase"), Target.NASAL, Direction.REDUCE),
        Trigger(listOf("topfig", "topf", "boxy", "kastig", "wie im karton", "karton", "schachtel", "hohl", "hollow"),
            Target.BOXY, Direction.REDUCE),
        Trigger(listOf("mulmig", "matschig", "matsch", "muddy", "mumpf", "verwaschen", "tubby", "schwammig"), Target.MUD, Direction.REDUCE),
        Trigger(listOf("dröhn", "wummer", "boomy", "boom", "brumm", "flabby", "zu viel bauch", "wabbelig"), Target.BOOM, Direction.REDUCE),
        Trigger(listOf("dünn", "zu dünn", "kraftlos"), Target.BASS, Direction.BOOST),
        Trigger(listOf("thin"), Target.BASS, Direction.BOOST, wordBoundary = true),   // not "think", "within", "thing"
        Trigger(listOf("basslastig", "bassig", "bassy"), Target.BASS, Direction.REDUCE),
        Trigger(listOf("dumpf", "muffled", "stumpf", "verhangen", "dull", "muffig", "belegt", "veiled",
            "verschleiert", "too dark", "zu dunkel"), Target.AIR, Direction.BOOST),
        Trigger(listOf("matt"), Target.AIR, Direction.BOOST, wordBoundary = true),    // not "matter", "flatter"
        Trigger(listOf("brighter", "heller", "mehr glanz", "mehr luft"), Target.AIR, Direction.BOOST),
        Trigger(listOf("grell", "zu hell", "höhenlastig", "höhenbetont", "zu höhig", "harsh highs", "spitze höhen"),
            Target.AIR, Direction.REDUCE),
        Trigger(listOf("bright"), Target.AIR, Direction.REDUCE, wordBoundary = true),
        Trigger(listOf("wärmer", "warmer", "wärme fehlt"), Target.WARMTH, Direction.BOOST),
        Trigger(listOf("kalt", "zu digital", "klinisch", "clinical", "cold", "steril"), Target.WARMTH, Direction.BOOST),
        Trigger(listOf("zu warm", "too warm"), Target.WARMTH, Direction.REDUCE),
        // subject nouns — need a nearby direction cue
        Trigger(listOf("vocal", "vocals", "stimme", "stimmen", "gesang", "voices", "präsenz", "presence"),
            Target.PRESENCE, null, requiresCue = true),
        Trigger(listOf("bass", "bäss", "tiefbass", "low end", "low-end", "sub-bass", "subbass", "untenrum", "unten rum",
            "tiefen", "fundament", "wumms"), Target.BASS, null, requiresCue = true),
        Trigger(listOf("höhen", "treble", "brillanz", "luftig", "luft", " air", "glanz", "obenrum"), Target.AIR, null, requiresCue = true),
        Trigger(listOf("wärme", "warmth", "warm", "körper"), Target.WARMTH, null, requiresCue = true),
    )

    private val boostCues = listOf("mehr", "lauter", "stärker", "kräftiger", "zu wenig", "fehlt", "fehlen",
        "mangelt", "boost", "more", "louder", "stronger", "lacking", "add", "anheben",
        "rauf", "schwach", "leise", "weak", "not enough", "nicht genug", "lacks")
    private val reduceCues = listOf("zu viel", "zuviel", "weniger", "raus", "runter", "nervt", "stört", "zurück",
        "zähmen", "dämpfen", "reduzier", "less", "too much", "reduce", "tame", "cut",
        "remove", "calm", "weg", "absenken", "zu stark", "overpowering",
        "übermächtig", "too strong")
    private val strongCues = listOf("viel zu", "extrem", "richtig ", "total ", "voll ", "übelst", "way too", "very",
        "really", "massiv", "deutlich zu")
    private val subtleCues = listOf("ein bisschen", "bisschen", "etwas", "leicht", "bissl", "ein wenig", "a little",
        "slightly", "a bit", "a touch", "minimal", "einen tick", "ne spur", "eine spur")
    private val gentleCues = listOf("ohne zu übertreiben", "ohne sie zu übertreiben", "nicht übertreiben",
        "nicht übertrieben", "sanft", "dezent", "nicht nervig", "nicht zu viel",
        "natürlich", "subtle", "not too much", "keep it natural", "gentle", "behutsam")
    private val baseCues = listOf(" als basis", "als grundlage", "grundlage", "-preset", " preset", "preset ",
        "based on ", "start with ", "ausgehend von ", "starte mit ", "nimm den ", "nimm ")

    /** How close (characters) a direction cue must be to a subject noun to count as its instruction. */
    private const val CUE_WINDOW = 20

    // MARK: - Parse

    fun parse(input: String): Intent {
        val lower = input.lowercase()
        // Spans only line up when lowercasing kept the length (German text does; a few scripts change it).
        val spansReliable = lower.length == input.length
        val scan = lower.toCharArray()

        var mode = Mode.EDIT
        var base: String? = null

        val fm = firstMatch(baseCues, lower)
        if (fm != null) {
            val (cue, cueStart) = fm
            mode = Mode.BUILD
            val cueEnd = cueStart + cue.length
            if (cue.contains("preset") || cue.contains("grundlage") || cue.startsWith(" als")) {
                val left = boundaryBefore(cueStart, scan)
                base = trimmedName(input.substring(left.coerceIn(0, input.length), cueStart.coerceIn(0, input.length)))
                blank(scan, left, cueEnd)
            } else {
                val right = boundaryAfter(cueEnd, scan)
                base = trimmedName(input.substring(cueEnd.coerceIn(0, input.length), right.coerceIn(0, input.length)))
                blank(scan, cueStart, right)
            }
        }
        val editText = String(scan)

        val boostPos = positions(boostCues, editText)
        val reducePos = positions(reduceCues, editText)
        val commas = scan.indices.filter { scan[it] == ',' }
        val gentle = gentleCues.any { editText.contains(it) }
        val intensity: Intensity = when {
            strongCues.any { editText.contains(it) } -> Intensity.STRONG
            subtleCues.any { editText.contains(it) } -> Intensity.SUBTLE
            else -> Intensity.MODERATE
        }

        val byTarget = LinkedHashMap<Target, Edit>()
        for (trig in triggers) {
            if (byTarget.containsKey(trig.target)) continue
            for (phrase in trig.phrases) {
                val at = indexOfPhrase(phrase, editText, trig.wordBoundary) ?: continue
                val dir: Direction
                if (trig.forced != null) {
                    dir = trig.forced
                } else if (trig.target.fixedReduce) {
                    dir = Direction.REDUCE
                } else {
                    val near = nearestDirection(at, boostPos, reducePos, CUE_WINDOW, commas)
                    if (trig.requiresCue && near == null) continue   // subject noun with no instruction → ignore
                    dir = near ?: trig.target.defaultDirection
                }
                val eff = if (gentle) Intensity.SUBTLE else intensity
                val span = if (spansReliable) Span(at, phrase.length) else null
                byTarget[trig.target] = Edit(trig.target, dir, eff, gentle, span)
                break
            }
        }

        val sorted = byTarget.values.sortedBy { it.span?.start ?: Int.MAX_VALUE }
        return Intent(mode, base, sorted.take(4), sorted.isEmpty())
    }

    // MARK: - Helpers

    private fun firstIndex(phrase: String, text: String): Int? {
        val i = text.indexOf(phrase)
        return if (i >= 0) i else null
    }

    /**
     * Like [firstIndex], but when [boundary] is set the match must be followed by a non-letter (or the end),
     * so a bare "s" reference matches "das S" but not "the Sound".
     */
    private fun indexOfPhrase(phrase: String, text: String, boundary: Boolean): Int? {
        if (!boundary) return firstIndex(phrase, text)
        var from = 0
        while (true) {
            val i = text.indexOf(phrase, from)
            if (i < 0) return null
            val after = i + phrase.length
            if (after == text.length || !text[after].isLetter()) return i
            from = i + 1
        }
    }

    private fun firstMatch(needles: List<String>, text: String): Pair<String, Int>? {
        var best: Pair<String, Int>? = null
        for (n in needles) {
            val i = text.indexOf(n)
            if (i >= 0 && (best == null || i < best.second)) best = n to i
        }
        return best
    }

    private fun positions(needles: List<String>, text: String): List<Int> {
        val out = ArrayList<Int>()
        for (n in needles) {
            var from = 0
            while (true) {
                val i = text.indexOf(n, from)
                if (i < 0) break
                out.add(i)
                from = i + n.length
            }
        }
        return out
    }

    /**
     * Nearest cue to [at] within [window] and in the same clause (no comma between them); null if none qualifies.
     * Clause scoping stops "zu viel Bass, zu wenig Höhen" from pulling the bass edit toward the höhen cue.
     */
    private fun nearestDirection(at: Int, boost: List<Int>, reduce: List<Int>, window: Int, commas: List<Int>): Direction? {
        fun sameClause(p: Int): Boolean = commas.none { it > minOf(p, at) && it < maxOf(p, at) }
        val b = boost.filter { sameClause(it) }.minOfOrNull { kotlin.math.abs(it - at) }
        val r = reduce.filter { sameClause(it) }.minOfOrNull { kotlin.math.abs(it - at) }
        val bb = if (b != null && b <= window) b else null
        val rr = if (r != null && r <= window) r else null
        return when {
            bb != null && rr != null -> if (bb <= rr) Direction.BOOST else Direction.REDUCE
            bb != null -> Direction.BOOST
            rr != null -> Direction.REDUCE
            else -> null
        }
    }

    private fun blank(s: CharArray, from: Int, to: Int) {
        var i = maxOf(0, from)
        val end = minOf(s.size, to)
        while (i < end) { s[i] = ' '; i++ }
    }

    private fun boundaryBefore(i: Int, s: CharArray): Int {
        var j = i
        while (j > 0 && s[j - 1] != ',') j--
        return j
    }

    private fun boundaryAfter(i: Int, s: CharArray): Int {
        val start = minOf(i, s.size)
        val text = String(s, start, s.size - start)
        var end = s.size
        for (stop in listOf(",", " aber ", " und ", " dann ", " mit ")) {
            val r = text.indexOf(stop)
            if (r >= 0) end = minOf(end, i + r)
        }
        return end
    }

    private fun trimmedName(s: String): String? {
        val trimChars = " \t,.-"
        var t = s.trim { it in trimChars }
        for (lead in listOf("nimm den ", "nimm ", "den ", "das ", "der ")) {
            if (t.lowercase().startsWith(lead)) t = t.drop(lead.length)
        }
        t = t.trim { it in trimChars }
        return if (t.isEmpty()) null else t
    }
}
