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
 * Separation/clarity words ("verschmiert", "congested", "nicht getrennt", "zu wenig räumlich") map to a muddiness
 * cut (the real EQ lever for separation). Some words name things EQ can't do (soundstage width, overall volume) or
 * that are ambiguous ("blechern" = thin vs. harsh) → a [Limitation] instead of a guess (shared/eq-vocabulary.md).
 *
 * Mirror of RaceKit/Sources/RaceKit/EQTuner.swift, checked against shared/fixtures/eq-tuner.json (same cases).
 */
object EQTuner {
    enum class Mode(val id: String) { BUILD("build"), EDIT("edit") }
    enum class Direction(val id: String) { REDUCE("reduce"), BOOST("boost") }
    enum class Intensity(val id: String) { TINY("tiny"), SUBTLE("subtle"), MODERATE("moderate"), STRONG("strong") }

    /** Something a parametric EQ can't meaningfully change, so we explain instead of guessing (and skip the model). */
    enum class Limitation(val id: String) {
        SPATIAL("spatial"),     // soundstage / width / imaging — not reliably an EQ thing
        VOLUME("volume"),       // overall loudness, not tone
        AMBIGUOUS("ambiguous"), // a word with two opposite EQ readings (e.g. "blechern": thin vs. harsh) — ask instead
        DISTORTION("distortion"), // clipping / "verzerrt" — the source or the volume, not a tone EQ can clean up
    }

    /** A perceptual target. Each maps to a frequency region the apply step uses; the UI shows a friendly label. */
    enum class Target(val id: String, val centerHz: Double, val q: Double, val label: String) {
        SIBILANCE("sibilance", 7000.0, 2.2, "sibilance"),
        PRESENCE("presence", 3000.0, 1.1, "vocals / presence"),
        HARSH("harsh", 3600.0, 2.0, "harshness"),
        NASAL("nasal", 1000.0, 1.6, "nasal"),
        BOXY("boxy", 450.0, 1.4, "boxy"),
        MUD("mud", 250.0, 1.2, "muddiness"),
        BOOM("boom", 90.0, 1.4, "boom"),
        BASS("bass", 60.0, 0.8, "bass"),
        AIR("air", 11000.0, 0.7, "air / highs"),
        WARMTH("warmth", 220.0, 0.9, "warmth");

        /** Qualities you can only ever have "too much" of — the complaint is always "turn it down". */
        val fixedReduce: Boolean get() = this == SIBILANCE || this == HARSH || this == NASAL || this == BOXY || this == MUD || this == BOOM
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
        /** The words that said which way and how much ("a bit", "more"), highlighted together with [span]. */
        val cues: List<Span> = emptyList(),
    )

    /**
     * A target the user explicitly asked to leave unchanged ("keep the bass"). Not an edit — it changes nothing —
     * but the UI shows it so the user sees that this part of the wish was understood too.
     */
    data class Hold(
        val target: Target,
        val span: Span? = null,
    )

    data class Intent(
        val mode: Mode,
        /** Named base preset for [Mode.BUILD], best-effort, original case (e.g. "Electric Sound"). */
        val base: String?,
        val edits: List<Edit>,
        /** No edit recognised — the UI should ask a clarifying question instead of guessing. */
        val lowConfidence: Boolean,
        /** Set when the wish names something EQ can't do (spatial/volume) or is genuinely ambiguous. */
        val limitation: Limitation? = null,
        /** Targets the user asked to keep unchanged. Confirmation only — they add no bands. */
        val holds: List<Hold> = emptyList(),
        /**
         * The wish names this and that it should change ("a subtle change to the bass"), but not whether up or down:
         * the UI asks "more or less?" and parses again with `assuming`.
         */
        val asksDirection: Target? = null,
    )

    // MARK: - Lexicon

    private class Trigger(
        val phrases: List<String>,
        val target: Target,
        val forced: Direction? = null,
        val requiresCue: Boolean = false,
        val wordBoundary: Boolean = false,
    )

    /** Quality words first (always fire), subject nouns last (need a cue). First accepted edit per target wins. */
    private val triggers: List<Trigger> = listOf(
        Trigger(listOf("scharfe s-laut", "scharfen s-laut", "scharfe zisch", "scharfen zisch", "scharfes zisch",
               "zischel", "zisch", "sibilan", "s-laut", "ess-laut", "de-ess", "deess",
            // guitar/cymbal "fizz" is high and narrow — the sibilance notch tames it
            "fizzy", "fizz", "fizzelt", "fizzelig"), Target.SIBILANCE, Direction.REDUCE),
        // bare single-letter "s" references: only when the s stands alone (not inside "sound", "sofa", …)
        Trigger(listOf("harsh s sounds", "harsh s sound", "sharp s sounds", "sharp s sound", "das s", "the s", "scharfe s", "scharfes s",
               "sharp s", "harsh s", " s sounds", " s sound", " s-sounds", " s-sound", " s laut", " s laute", " s lauten"),
            Target.SIBILANCE, Direction.REDUCE, wordBoundary = true),
        // "blechern"/"tinny" are deliberately NOT here — they are ambiguous (thin vs. harsh), handled as a limitation.
        // Harsh "edge": a narrow notch around 3.6 kHz tames the bite without gutting the vocal presence (1–3 kHz).
        Trigger(listOf("schrill", "harsch", "aggressiv", "aufdringlich", "harsh", "piekt", "sticht", "stechen", "stechend",
            "spitz", "scheppern", "piercing", "zu scharf", "zu hart", "ohren weh", "tut weh", "tun weh",
            "hurt my ears", "glasig",
            // "scratchy/rasping/screechy" edge — same bite, instrument-centric words
            "kratzig", "scratchy", "raspel", "raspelig", "sägend", "kreischt", "kreischen", "screechy"),
            Target.HARSH, Direction.REDUCE),
        // "weniger scharf": the word on its own, so that "unscharf" (blurred) is not taken for it.
        Trigger(listOf("scharf", "scharfe", "scharfen", "scharfes"), Target.HARSH, Direction.REDUCE, wordBoundary = true),
        // "too much presence / too forward" is the whole presence region, not just the edge → broad presence cut.
        Trigger(listOf("zu present", "zu präsent", "nach vorne", "too forward", "zu forward", "shouty", "shout"),
            Target.PRESENCE, Direction.REDUCE),
        // "recessed"/"distant" vocals/mids = pull them up; clarity/detail (1-5 kHz) also lifts presence.
        Trigger(listOf("klarer", "clearer", "präsenter", "crisper", "crisp", "deutlicher", "cut through", "durchsetzen",
            "durchkommen", "buried", "vergraben", "recessed", "zurückgenommen", "distant",
            "detaillierter", "mehr details", "mehr detail", "detailreicher", "more detail", "more detailed",
            "mehr auflösung", "aufgelöster",
            "kommen nicht durch", "kommt nicht durch", "nicht durch", "nicht gut durch", "nicht perfekt durch",
            "nicht so perfekt durch", "nicht richtig durch", "nicht ganz durch", "gehen unter", "geht unter",
            "untergeht", "untergehen", "zu weit weg", "zu weit hinten"), Target.PRESENCE, Direction.BOOST),
        // Bare "clear"/"klar" ("keep the vocals clear", "klar bleiben") = keep/make presence present → boost.
        Trigger(listOf("clear", "klar"), Target.PRESENCE, Direction.BOOST, wordBoundary = true),
        Trigger(listOf("nasal", "näsel", "quäk", "quak", "honky", "honkig", "durch die nase"), Target.NASAL, Direction.REDUCE),
        Trigger(listOf("topfig", "topf", "boxy", "kastig", "wie im karton", "karton", "schachtel", "hohl", "hollow"),
            Target.BOXY, Direction.REDUCE),
        // Muddiness = the lever for separation/clarity: congested / verschmiert / nicht getrennt / zu wenig räumlich.
        Trigger(listOf("mulmig", "matschig", "matsch", "matscht", "muddy", "mumpf", "verwaschen", "verschmiert", "tubby",
            "schwammig", "congested", "nicht getrennt", "schlechte trennung", "undurchsichtig", "unübersichtlich",
            "undifferenziert", "undeutlich", "zu wenig räumlich", "wenig räumlich", "nicht räumlich",
            // separation/blur: budget buds "smear" the low-mids so instruments run together.
            "überlager", "zusammengematsch", "zusamengemantsch", "zusammengemantsch", "verschwimm",
            "verschmolzen", "verschmilzt", "keine trennung", "wenig trennung", "mangelnde trennung",
            "mehr trennung", "bessere trennung"),
            Target.MUD, Direction.REDUCE),
        Trigger(listOf("dröhn", "wummer", "boomy", "boom", "brumm", "flabby", "zu viel bauch", "wabbelig",
            "aufgebläh", "aufgeblasen", "bloated",
            // low-end "rumble/rumbling/pounding" — the loose boom region, not the deep bass
            "rumpel", "rumble", "rumbly", "grollt", "grollen", "polter", "poltert"), Target.BOOM, Direction.REDUCE),
        Trigger(listOf("dünn", "zu dünn", "kraftlos"), Target.BASS, Direction.BOOST),
        Trigger(listOf("thin"), Target.BASS, Direction.BOOST, wordBoundary = true),   // not "think", "within", "thing"
        // A plain lack of low end → boost. "no"/"ohne"/"kaum" aren't boost cues, so these need to be spelled out.
        Trigger(listOf("no bass", "kein bass", "ohne bass", "kaum bass", "wenig bass", "no low end", "no low-end",
            "no sub-bass", "kein tiefgang", "no punch", "kein punch", "kein druck", "mehr druck",
            "zu wenig druck", "mehr schub"), Target.BASS, Direction.BOOST),
        Trigger(listOf("basslastig", "bassig", "bassy", "bass-heavy", "bass heavy", "bassbetont", "bassbetonung",
            "dominanter bass", "bass dominiert", "zu viel tiefton",
            // "too boosted"/"over-boosted" = EXCESS, not a request to boost — must beat the "boost" cue below.
            "too boosted", "over-boosted", "overboosted", "overly boosted", "zu stark geboostet",
            "zu sehr geboostet"), Target.BASS, Direction.REDUCE),
        Trigger(listOf("dumpf", "muffled", "muted", "stumpf", "verhangen", "dull", "muffig", "belegt", "veiled",
            "verschleiert", "too dark", "zu dunkel"), Target.AIR, Direction.BOOST),
        Trigger(listOf("matt"), Target.AIR, Direction.BOOST, wordBoundary = true),    // not "matter", "flatter"
        Trigger(listOf("brighter", "heller", "mehr glanz", "mehr luft"), Target.AIR, Direction.BOOST),
        Trigger(listOf("grell", "zu hell", "höhenlastig", "höhenbetont", "zu höhig", "harsh highs", "spitze höhen"),
            Target.AIR, Direction.REDUCE),
        Trigger(listOf("bright"), Target.AIR, Direction.REDUCE, wordBoundary = true),
        // "body"/"fullness"/"fuller" = the low-mid fullness the app itself suggests for the ambiguous "blechern"
        // (thin) case — so a wish typed straight after that suggestion ("more body", "mehr fülle") is recognised too.
        Trigger(listOf("wärmer", "warmer", "wärme fehlt", "more body", "mehr body", "mehr fülle", "mehr fuelle",
            "more fullness", "fuller", "voller", "mehr volumen", "mehr substanz", "mehr fundament", "more warmth"),
            Target.WARMTH, Direction.BOOST),
        Trigger(listOf("kalt", "zu digital", "klinisch", "clinical", "cold", "steril"), Target.WARMTH, Direction.BOOST),
        Trigger(listOf("zu warm", "too warm", "overly warm", "zu warmer"), Target.WARMTH, Direction.REDUCE),
        // subject nouns — need a nearby direction cue
        Trigger(listOf("vocal", "vocals", "stimme", "stimmen", "gesang", "voices", "präsenz", "presence", "präsent", "present",
            "mitten", "mids", "mitteltöne", "mittelton"),
            Target.PRESENCE, null, requiresCue = true),
        Trigger(listOf("bass", "bäss", "tiefbass", "low end", "low-end", "sub-bass", "subbass", "untenrum", "unten rum",
            "tiefen", "fundament", "wumms", "punch", "schlagkraft",
            // kick / bass drum live in the same low region
            "kick", "kickdrum", "kick drum", "bassdrum", "bass drum"), Target.BASS, null, requiresCue = true),
        Trigger(listOf("höhen", "treble", "brillanz", "luftig", "luft", " air", "glanz", "obenrum",
            // "shimmer / sparkle / sheen" = the airy top octave
            "shimmer", "schimmer", "sparkle", "glitzer", "sheen"), Target.AIR, null, requiresCue = true),
        // Cymbals / hi-hats sit up in the sibilance region: "the cymbals are too loud" → tame the top sizzle.
        Trigger(listOf("becken", "cymbal", "hi-hat", "hihat", "hi hat", "zischlaut"), Target.SIBILANCE, null, requiresCue = true),
        Trigger(listOf("wärme", "warmth", "warm", "körper", "body", "fülle", "fuelle", "fullness", "substanz"),
            Target.WARMTH, null, requiresCue = true),
    )

    private val boostCues = listOf("mehr", "lauter", "stärker", "kräftiger", "zu wenig", "fehlt", "fehlen",
        "mangelt", "boost", "more", "louder", "stronger", "lacking", "add", "anheb",
        "rauf", "schwach", "zu leise", "too quiet", "weak", "not enough", "nicht genug", "lacks", "underwhelming",
        "too little", "barely any", "hardly any", "increase", "raise",
        "enhance", "emphasi", "extra ", "erhöh", "verstärk", "hochdreh", "aufdreh", "hochzieh")
    // "leise" alone is NOT a boost cue: "leiser"/"quieter" means turn it DOWN. Only "zu leise" (above) means "too quiet".
    private val reduceCues = listOf("zu krass", "zu heftig", "too intense", "zu viel", "zuviel", "weniger", "raus", "runter", "nervt", "stört", "zurück",
        "zähmen", "dämpfen", "reduzier", "less", "too much", "reduce", "tame", "cut",
        "remove", "calm", "weg", "absenken", "zu stark", "overpowering",
        "übermächtig", "too strong", "excess", "übermäßig", "leiser", "quieter",
        // "not so / no such much X" = turn it down. Bare "nicht so" is left out ("nicht so dünn" = MORE bass).
        "kein so", "keine so", "keinen so", "nicht so viel", "nicht so stark",
        "not so much", "not that much", "weniger stark",
        "too loud", "zu laut", "decrease", "softer", "lighter", "attenuat", "dial back",
        "ease off", "back off", "drop the", "lower the", "lower bass", "lower treble",
        "lower vocals", "lower highs", "verringer", "senk", "abschwäch", "schwächer")
    /** "turn the bass up", "dreh die Höhen runter": the small word after the verb says which way. */
    private val turnVerbs = listOf("turn", "bring", "dial", "crank", "bump", "pull", "push", "tone", "dreh", "zieh", "schraub", "heb")
    private val turnUp = setOf("up", "hoch", "auf", "an")
    private val turnDown = setOf("down", "back", "ab")
    /** "dünn"/"thin" is a lack of bass for the whole sound, but a thin *voice* lacks body, not sub-bass: warmth then. */
    private val thinPhrases = setOf("dünn", "zu dünn", "kraftlos", "thin")
    private val voiceNouns = listOf("vocal", "stimme", "gesang", "voice", "sänger", "singer")
    private val otherNouns = listOf("bass", "bäss", "kick", "drum", "klang", "musik", "music", "alles", "everything")

    /**
     * How much, as whole words ("leicht" is not in "vielleicht"). Where two overlap the longer one counts
     * ("quite a bit" over "a bit").
     */
    private val amounts: List<Pair<String, Intensity>> = listOf(
        Intensity.TINY to listOf(
            "a tiny bit", "tiny bit", "tiny", "a teeny bit", "a wee bit", "a touch", "a tad", "tad", "a hair",
            "a smidge", "a smidgen", "a hint", "a pinch", "a dash", "ever so slightly", "very slightly",
            "very slight", "very subtle", "very subtly", "very gently", "minimal", "minimally", "einen hauch",
            "hauch", "einen tick", "einen ticken", "tick", "ticken", "eine spur", "ne spur", "eine nuance",
            "eine prise", "kaum merklich", "ganz leicht", "ganz leichte", "ganz leichten", "ganz sanft",
            "ganz dezent", "ganz kleines bisschen", "ein ganz kleines bisschen", "ein klitzekleines bisschen",
            "ein klein wenig", "klein wenig",
        ),
        Intensity.SUBTLE to listOf(
            // common typos first
            "a bitt", "bitt", "abit", "a litle", "a litte", "slighly", "slighty", "sligthly", "ein bischen", "bischen", "ein bißchen", "bißchen", "bisschn", "bissle", "bissel",
            "a bit", "a little", "a little bit", "little bit", "bit", "slightly", "slight", "somewhat", "some more",
            "a notch", "small", "minor", "mildly", "kinda", "kind of", "sort of", "subtle", "subtly",
            "not much more", "not much less", "not a lot more", "not a lot less", "not a lot", "ein bisschen",
            "bisschen", "ein bisserl", "bisserl", "bissl", "bissi", "bisschen was", "etwas", "leicht", "leichte",
            "leichten", "leichter", "leichtes", "ein wenig", "kleine", "kleinen", "nicht viel mehr",
        ),
        Intensity.MODERATE to listOf(
            "quite a bit", "a good bit", "a fair bit", "a decent amount", "quite", "noticeably", "noticeable",
            "moderately", "moderate", "ein gutes stück", "ein ganzes stück", "ziemlich", "spürbar", "merklich",
        ),
        Intensity.STRONG to listOf(
            "alot", "a lot", "lots", "a ton", "tons", "loads", "much more", "much less", "much too", "far more", "far less",
            "far too", "way too", "way more", "way less", "very", "super", "mega", "really", "extreme", "extremely",
            "massive", "massively", "heavily", "hugely", "huge", "big", "significantly", "considerably",
            "substantially", "drastically", "viel zu", "viel mehr", "viel weniger", "sehr", "extrem", "extreme",
            "extremen", "extremer", "richtig", "total", "voll", "übelst", "massiv", "massive", "massiven",
            "deutlich", "erheblich", "wesentlich", "ordentlich", "kräftig", "einiges", "drastisch", "gewaltig",
        ),
    ).flatMap { (size, list) -> list.map { it to size } }.sortedByDescending { it.first.length }
    /** Start a new part of the wish, which can have its own amount ("a bit more bass and a lot less treble"). */
    private val partCuts = listOf(",", ";", ". ", " and ", " but ", " then ", " plus ", " und ", " aber ", " dann ", " jedoch ")
    /** Say that something should change, not which way. */
    private val changeWords = listOf("change", "adjust", "tweak", "alter", "modif", "fine-tune", "änder", "anpass", "justier")
    private val gentleCues = listOf("ohne zu übertreiben", "ohne sie zu übertreiben", "nicht übertreiben",
        "nicht übertrieben", "sanft", "dezent", "nicht nervig", "nicht zu viel",
        "natürlich", "subtle", "not too much", "keep it natural", "gentle", "behutsam")
    // "nicht so / nicht ganz so / not so / not as <quality>" is a softener: drops the intensity one notch.
    // Explicit magnitude phrases (below) are real reductions, not softeners, so they keep their strength.
    private val softenCues = listOf("nicht so", "nicht ganz so", "not so", "not as", "not quite so", "ned so")
    private val softenExclude = listOf("nicht so viel", "nicht so stark", "not so much", "not that much")
    /** "Leave this alone" phrases. Near a subject noun with no edit of its own, they mark a deliberate hold
     * (e.g. "keep the bass"): shown as confirmation, never as a change. */
    private val holdCues = listOf("keep the", "keep ", "leave the", "leave ", "don't touch", "dont touch",
        "do not touch", "don't change", "dont change", "do not change", "unchanged",
        "as is", "as-is", "stay the same", "stays the same", "leave alone",
        "lass den", "lass die", "lass das", "lass mal den", "behalt", "beibehalten",
        "nicht anfassen", "nicht ändern", "nicht verändern", "unverändert",
        "wie er ist", "wie es ist", "wie sie ist", "so lassen", "gleich lassen",
        "soll bleiben", "sollen bleiben", "bleiben wie")
    private val baseCues = listOf(" als basis", "als grundlage", "grundlage", "-preset", " preset", "preset ",
        "based on ", "start with ", "ausgehend von ", "starte mit ", "nimm den ", "nimm ")
    /** Casual ways to name a base ("mir gefällt X, aber …"). Name comes AFTER the cue; accepted only when it reads
     * like a preset name, not an EQ wish — otherwise "ich mag mehr Bass" would be misread as a base "mehr Bass". */
    private val casualBaseCues = listOf("mir gefällt ", "ich mag ", "ich finde ", "ich find ",
        "i like ", "i love ", "like the ", "love the ")

    // Things EQ can't meaningfully do, or genuinely ambiguous → explain, don't guess (only when no edit fired).
    private val spatialPhrases = listOf("bühne", "soundstage", "sound stage", "breitere bühne", "breiter",
        "mehr raum", "raumgefühl", "mehr weite", "stereobild", "ortung", "soundbühne")
    private val volumePhrases = listOf("lauter insgesamt", "insgesamt lauter", "mehr lautstärke",
        "zu leise insgesamt", "louder overall", "mehr volume")
    private val ambiguousPhrases = listOf("blechern", "blechdose", "tinny", "metallic", "metallisch", "metallically")
    // Distortion/clipping is the recording or the volume, not a tone — EQ can't clean it up, so we say so honestly.
    private val distortionPhrases = listOf("distortion", "distorted", "distorts", "verzerrt", "verzerrung",
        "verzerren", "clipping", "clippt", "übersteuert", "übersteuern", "zerrt")

    /** How close (characters) a direction cue must be to a subject noun to count as its instruction. */
    private const val CUE_WINDOW = 20
    // "ohne …" / "without …" rules out the quality word that follows it in the same clause (a constraint, not an
    // instruction), so the negated word must not create an edit.
    private val negationCues = listOf("ohne", "without")
    private const val NEGATION_WINDOW = 40
    // "statt X (lieber) Y" / "instead of X … Y" / "Y rather than X": the word after the cue is the ruled-out
    // alternative. Unlike "ohne", the wanted part follows in the same clause, so the scope ends at the pivot below.
    private val substitutionCues = listOf("statt ", "anstelle von", "anstelle", "instead of", "rather than", "in place of")
    private val pivotCues = listOf("lieber", "sondern", "stattdessen", "give me", "gib mir", "ich will", "ich möchte", "möchte ich")
    // Comparison — "X lauter als Y": the noun right after the cue is the reference, not a change request, so suppress it.
    // Leading space is essential: "als "/"than " alone would match inside "vocals ", "signals ", etc. — a whole-word " als ".
    private val comparisonCues = listOf(" als ", " than ", "verglichen mit", "compared to", "im vergleich zu", "gegenüber ")
    private const val COMPARISON_WINDOW = 22

    // MARK: - Parse

    /** Spoken names for "no factory tuning". */
    private val flatNames = setOf("flat", "flat eq", "flach", "neutral", "ohne basis", "no base")
    fun isFlat(base: String?): Boolean = base != null && base.lowercase() in flatNames

    // How a preset name in a wish is meant. Ruled out ("nicht Pure Voice", "statt HiFi") or only compared with
    // ("mehr Bass als Pure Voice"): not the base, and its words ("Bass" in "Ultra Bass") are no wish either.
    private val nameRuledOutBefore = listOf("nicht ", "kein ", "keine ", "ohne ", "statt ", "anstelle ", "not ", "n't ", "without ", "instead of ")
    private val nameRuledOutAfter = listOf(" nicht,", " mag ich nicht", " gefällt mir nicht", " will ich nicht", " passt mir nicht")
    private val nameComparedBefore = listOf(" als", " als bei", " als der", " than", " than with", "gegenüber", "wie bei", "compared to", "verglichen mit")
    private val nameSuffixes = listOf(" als basis", " als grundlage", " as a base", " as the base", " as base", "-preset", " preset", "-eq", " eq")

    /** Where [name] stands in [text] as words of their own; spaces and hyphens don't matter ("PureVoice", "Hi-Fi"). */
    private fun occurrences(name: String, text: CharArray): List<IntRange> {
        val word = name.lowercase().filter { it != ' ' && it != '-' }
        if (word.isEmpty()) return emptyList()
        val out = ArrayList<IntRange>()
        for (start in text.indices) {
            if (text[start] != word[0] || (start > 0 && text[start - 1].isLetterOrDigit())) continue
            var i = start
            var k = 0
            while (i < text.size && k < word.length) {
                if (text[i] == word[k]) k++ else if (text[i] != ' ' && text[i] != '-') break
                i++
            }
            if (k == word.length && (i == text.size || !text[i].isLetterOrDigit())) out += start until i
        }
        return out
    }

    /**
     * Finds the user's preset names in the wish, takes them out of [scan] (their words are no wish) and returns the
     * one meant as the base, spelled as in [presets].
     */
    private fun takeNamedPreset(presets: List<String>, scan: CharArray): String? {
        var found: Pair<Int, String>? = null
        // Longest first, so a name that contains another one wins.
        for (name in presets.sortedByDescending { it.length }) {
            for (r in occurrences(name, scan)) {
                val text = String(scan)
                val before = " " + text.substring(text.lastIndexOf(',', r.first) + 1, r.first)
                val after = text.substring(r.last + 1) + ","
                val isBase = nameRuledOutBefore.none { before.contains(it) } &&
                    nameRuledOutAfter.none { after.startsWith(it) } &&
                    nameComparedBefore.none { before.trimEnd(' ').endsWith(it) }
                var end = r.last + 1
                while (true) end += (nameSuffixes.firstOrNull { text.startsWith(it, end) } ?: break).length
                blank(scan, r.first, end)
                if (isBase && (found == null || r.first < found.first)) found = r.first to name
            }
        }
        return found?.second
    }

    /**
     * [presets]: the preset names of the user's earbuds. A wish that names one ("mir gefällt Pure Voice, aber …") is
     * a build on it, with the base spelled exactly like in the list. [assuming]: the answer to `asksDirection`.
     */
    fun parse(input: String, presets: List<String> = emptyList(), assuming: Direction? = null): Intent {
        val lowered = input.lowercase()
        // Spans only line up when lowercasing kept the length (German text does; a few scripts change it).
        val spansReliable = lowered.length == input.length
        val scan = lowered.toCharArray()
        val named = takeNamedPreset(presets, scan)
        val lower = String(scan)

        var mode = if (named == null) Mode.EDIT else Mode.BUILD
        var base: String? = named

        val fm = firstMatch(baseCues, lower)
        if (named != null) {
            // Found by its name; the cue phrases below only guess where a name could be.
        } else if (fm != null) {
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
        } else {
            // Casual "mir gefällt X, aber …": accept X as a base only if it reads like a name, not an EQ wish.
            val cfm = firstMatch(casualBaseCues, lower)
            if (cfm != null) {
                val (cue, cueStart) = cfm
                val cueEnd = cueStart + cue.length
                val right = boundaryAfter(cueEnd, scan)
                val name = if (cueEnd < right)
                    trimmedName(input.substring(cueEnd.coerceIn(0, input.length), right.coerceIn(0, input.length)))
                else null
                if (name != null && !looksLikeEQVocabulary(name)) {
                    mode = Mode.BUILD
                    base = name
                    blank(scan, cueStart, right)
                }
            }
        }
        val editText = String(scan)

        val boostPos = positions(boostCues, editText).toMutableList()
        val reducePos = positions(reduceCues, editText).toMutableList()
        val commas = scan.indices.filter { scan[it] == ',' }
        // "nicht … genug" / "not … enough" (subject noun in between, e.g. "nicht präsent genug"): the "enough" word,
        // when a lack-negation sits just before it in the same clause, is a boost cue of its own.
        val enoughPos = positions(listOf("genug", "enough"), editText)
        val lackNeg = positions(listOf("nicht", "not ", "kaum", "zu wenig", "wenig"), editText)
        enoughPos.filter { ep -> lackNeg.any { np -> np < ep && ep - np <= 24 && commas.none { it > np && it < ep } } }
            .forEach { boostPos.add(it) }
        val boostSpans = ranges(boostCues, editText).toMutableList()
        val reduceSpans = ranges(reduceCues, editText).toMutableList()
        for ((range, up) in turnDirections(editText, commas)) {
            (if (up) boostPos else reducePos).add(range.first)
            (if (up) boostSpans else reduceSpans).add(range)
        }
        // A quality word after an "ohne"/"without" in the same clause is explicitly ruled out, not requested.
        val negationPos = positions(negationCues, editText)
        // "statt X lieber Y": X (between the cue and the next pivot/comma) is ruled out; Y after the pivot is wanted.
        val substPos = positions(substitutionCues, editText)
        val pivotPos = positions(pivotCues, editText)
        val comparisonPos = positions(comparisonCues, editText)
        fun substScopeEnd(np: Int): Int {
            var end = np + NEGATION_WINDOW
            commas.filter { it > np }.minOrNull()?.let { end = minOf(end, it) }
            pivotPos.filter { it > np }.minOrNull()?.let { end = minOf(end, it) }
            return end
        }
        fun isNegated(at: Int): Boolean {
            if (negationPos.any { np -> np < at && at - np <= NEGATION_WINDOW && commas.none { it > np && it < at } }) return true
            if (comparisonPos.any { np -> np < at && at - np <= COMPARISON_WINDOW && commas.none { it > np && it < at } }) return true
            return substPos.any { np -> np < at && at < substScopeEnd(np) }
        }
        // How much, per part of the wish.
        val sizes = findAmounts(editText)
        // ", but " is one cut, not two.
        val cuts = ArrayList<Int>()
        for (p in positions(partCuts, editText).distinct().sorted()) if (cuts.isEmpty() || p - cuts.last() > 1) cuts.add(p)
        // "den Bass erhöhen" is not about the "Höhen".
        val nounText = editText.replace("erhöh", "erh_h")
        fun part(p: Int): Int = cuts.count { it < p }
        val gentleParts = positions(gentleCues, editText).map(::part).toSet()
        val directionParts = (boostPos + reducePos).map(::part).toSet()
        val targetParts = triggers.flatMap { positions(it.phrases, nounText) }.map(::part).toSet()
        /**
         * The amount for the word at [at]: the nearest in its own part, else one said afterwards on its own ("warmer,
         * but just a little"), else the one before it, unless this part has a direction of its own ("a lot more bass
         * and less treble": only the bass is a lot).
         */
        fun amount(at: Int): Pair<IntRange, Intensity>? {
            val here = part(at)
            fun inPart(n: Int) = sizes.filter { part(it.first.first) == n }
            inPart(here).minByOrNull { kotlin.math.abs(it.first.first - at) }?.let { return it }
            if (here + 1 !in targetParts) inPart(here + 1).firstOrNull()?.let { return it }
            if (here in directionParts) return null
            return sizes.lastOrNull { part(it.first.first) < here }
        }
        /** Asked to keep it gentle, unless this part names an amount of its own. */
        fun isGentle(at: Int): Boolean {
            val here = part(at)
            return here in gentleParts || (gentleParts.isNotEmpty() && sizes.none { part(it.first.first) == here })
        }
        /** A direction in the same part counts before a closer one next door ("less bass and mids and treble up"). */
        fun nearby(list: List<Int>, at: Int): List<Int> =
            if (part(at) in directionParts) list.filter { part(it) == part(at) } else list
        val wantsChange = sizes.isNotEmpty() || gentleParts.isNotEmpty() || positions(changeWords, editText).isNotEmpty()
        var asks: Target? = null
        val softened = softenCues.any { editText.contains(it) } && softenExclude.none { editText.contains(it) }

        val voicePos = positions(voiceNouns, editText)
        val otherPos = positions(otherNouns, editText)
        /** Whether a word at [at] is about the voice: the nearest noun in its clause is one. */
        fun aboutVoice(at: Int): Boolean {
            fun nearest(list: List<Int>): Int? =
                list.filter { p -> commas.none { it > minOf(p, at) && it < maxOf(p, at) } }.minOfOrNull { kotlin.math.abs(it - at) }
            val voice = nearest(voicePos) ?: return false
            return voice < (nearest(otherPos) ?: Int.MAX_VALUE)
        }
        val byTarget = LinkedHashMap<Target, Edit>()
        val claimed = ArrayList<Pair<IntRange, Target>>()
        for (trig in triggers) {
            if (byTarget.containsKey(trig.target)) continue
            for (phrase in trig.phrases) {
                var at = indexOfPhrase(phrase, nounText, trig.wordBoundary) ?: continue
                // "harsh S" is one complaint (sibilance), not harshness as well: a word inside a longer phrase that
                // already counted is taken, only another mention of it still counts.
                if (claimed.any { (r, t) -> t != trig.target && at in r && r.last + 1 >= at + phrase.length }) {
                    val open = nounText.toCharArray()
                    for ((r, _) in claimed) blank(open, r.first, r.last + 1)
                    at = indexOfPhrase(phrase, String(open), trig.wordBoundary) ?: continue
                }
                if (isNegated(at)) continue   // "ohne … schrill": ruled out, not an instruction
                val dir: Direction
                if (trig.forced != null) {
                    dir = trig.forced
                } else if (trig.target.fixedReduce) {
                    dir = Direction.REDUCE
                } else {
                    val near = nearestDirection(at, nearby(boostPos, at), nearby(reducePos, at), CUE_WINDOW, commas)
                    if (trig.requiresCue && near == null) {
                        // Subject noun with no instruction → ignore, or ask when something about it should change.
                        if (!wantsChange) continue
                        if (assuming == null) { asks = asks ?: trig.target; continue }
                        dir = assuming
                    } else {
                        dir = near ?: trig.target.defaultDirection
                    }
                }
                val size = amount(at)
                val gentle = isGentle(at)
                var eff = size?.second ?: Intensity.MODERATE
                if (gentle && eff != Intensity.TINY) eff = Intensity.SUBTLE
                if (softened && eff != Intensity.TINY) eff = if (eff == Intensity.STRONG) Intensity.MODERATE else Intensity.SUBTLE
                val span = if (spansReliable) wholeWord(at until at + phrase.length, editText) else null
                claimed.add(at until at + phrase.length to trig.target)
                val target = if (phrase in thinPhrases && aboutVoice(at)) Target.WARMTH else trig.target
                val cues = ArrayList<Span>()
                if (spansReliable) {
                    size?.let { cues.add(Span(it.first.first, it.first.count())) }
                    val word = (if (dir == Direction.BOOST) boostSpans else reduceSpans)
                        .filter { c -> kotlin.math.abs(c.first - at) <= CUE_WINDOW && nearby(listOf(c.first), at).isNotEmpty() && commas.none { it > minOf(c.first, at) && it < maxOf(c.first, at) } }
                        .minByOrNull { kotlin.math.abs(it.first - at) }
                    // "less harsh": the "less" belongs to it when it stands in the same part of the wish.
                    if (word != null && (trig.forced == null || part(word.first) == part(at))) cues.add(wholeWord(word, editText))
                }
                byTarget[target] = Edit(target, dir, eff, gentle, span, cues)
                break
            }
        }

        val sorted = byTarget.values.sortedBy { it.span?.start ?: Int.MAX_VALUE }

        // Deliberate "keep X" holds: a subject noun with no edit of its own that sits next to a "leave it alone" cue.
        // They add nothing to the curve; they're shown so the user sees that this part of the wish landed too.
        val holds = ArrayList<Hold>()
        val holdPos = positions(holdCues, editText)
        if (holdPos.isNotEmpty()) {
            for (trig in triggers) {
                if (!trig.requiresCue) continue
                if (byTarget.containsKey(trig.target) || holds.any { it.target == trig.target }) continue
                for (phrase in trig.phrases) {
                    val at = indexOfPhrase(phrase, nounText, trig.wordBoundary) ?: continue
                    val hc = holdPos.filter { hcp ->
                        kotlin.math.abs(hcp - at) <= CUE_WINDOW &&
                            commas.none { it > minOf(hcp, at) && it < maxOf(hcp, at) }
                    }.minByOrNull { kotlin.math.abs(it - at) } ?: continue
                    val s0 = minOf(hc, at)
                    val s1 = at + phrase.length
                    holds.add(Hold(trig.target, if (spansReliable) wholeWord(s0 until s1, editText) else null))
                    break
                }
            }
            holds.sortBy { it.span?.start ?: Int.MAX_VALUE }
        }

        // Only when nothing concrete was recognised: did the user ask for something EQ can't do, or something ambiguous?
        var limitation: Limitation? = null
        if (sorted.isEmpty() && holds.isEmpty()) {
            limitation = when {
                ambiguousPhrases.any { editText.contains(it) } -> Limitation.AMBIGUOUS
                distortionPhrases.any { editText.contains(it) } -> Limitation.DISTORTION
                spatialPhrases.any { editText.contains(it) } -> Limitation.SPATIAL
                volumePhrases.any { editText.contains(it) } -> Limitation.VOLUME
                else -> null
            }
        }

        return Intent(mode, base, sorted.take(4), sorted.isEmpty() && holds.isEmpty(), limitation, holds.take(4),
            if (sorted.isEmpty() && holds.isEmpty() && limitation == null) asks else null)
    }

    // MARK: - Helpers

    /** Every amount in the text as whole words, the longest where they overlap, in reading order. */
    private fun findAmounts(text: String): List<Pair<IntRange, Intensity>> {
        val out = ArrayList<Pair<IntRange, Intensity>>()
        for ((phrase, intensity) in amounts) {
            for (at in positions(listOf(phrase), text)) {
                val end = at + phrase.length
                if (at > 0 && text[at - 1].isLetter() || end < text.length && text[end].isLetter()) continue
                if (out.any { it.first.first < end && at <= it.first.last }) continue
                out.add(at until end to intensity)
            }
        }
        return out.sortedBy { it.first.first }
    }

    /** "turn … up", "dreh … runter": where the up or down stands, within a short reach after the verb. */
    private fun turnDirections(text: String, commas: List<Int>): List<Pair<IntRange, Boolean>> {
        val words = Regex("\\p{L}+").findAll(text).toList()
        val out = ArrayList<Pair<IntRange, Boolean>>()
        for ((i, word) in words.withIndex()) {
            if (turnVerbs.none { word.value.startsWith(it) }) continue
            for (next in words.drop(i + 1).take(6)) {
                if (commas.any { it > word.range.first && it < next.range.first }) break
                if (next.value in turnUp) { out.add(next.range to true); break }
                if (next.value in turnDown) { out.add(next.range to false); break }
            }
        }
        return out
    }

    private fun ranges(needles: List<String>, text: String): List<IntRange> =
        needles.flatMap { n -> positions(listOf(n), text).map { it until it + n.length } }

    /** A cue can be part of a word ("reduzier"): the whole word is highlighted. */
    private fun wholeWord(r: IntRange, text: String): Span {
        var lo = r.first
        var hi = minOf(r.last + 1, text.length)
        while (lo < hi && !text[lo].isLetter()) lo++
        while (hi > lo && !text[hi - 1].isLetter()) hi--
        while (lo > 0 && text[lo - 1].isLetter()) lo--
        while (hi < text.length && text[hi].isLetter()) hi++
        return Span(lo, hi - lo)
    }

    private fun firstIndex(phrase: String, text: String): Int? {
        val i = text.indexOf(phrase)
        return if (i >= 0) i else null
    }

    /**
     * Like [firstIndex], but when [boundary] is set the match must be followed by a non-letter (or the end),
     * so a bare "s" reference matches "das S" but not "the Sound".
     */
    private fun indexOfPhrase(phrase: String, text: String, boundary: Boolean): Int? {
        // A phrase that starts with a space means "a word of its own"; the start of the text counts too.
        if (phrase.startsWith(" ") && indexOfPhrase(phrase.drop(1), text.take(phrase.length), boundary) == 0) return 0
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
        for (stop in listOf(",", " aber ", " jedoch", " nur ", " und ", " dann ", " mit ",
                " ganz ", " gut", " echt", " wirklich", " ziemlich", " total ", " voll ",
                " sehr ", " recht ", " eigentlich", " schon ")) {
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

    /** True if a candidate "base name" actually contains EQ vocabulary — then it is an edit wish, not a preset name. */
    private fun looksLikeEQVocabulary(s: String): Boolean {
        val low = s.lowercase()
        val tokens = boostCues + reduceCues + listOf("bass", "höhen", "höhe", "treble", "vocal", "stimm", "mitten",
            "wärme", "warm", "luft", "glanz", "nasal", "matsch", "dröhn", "dumpf", "schrill", "hell",
            "dünn", "präsen", "zisch")
        return tokens.any { it.trim().isNotEmpty() && low.contains(it) }
    }
}

// MARK: - Suggested curve (Intent → bands)

/** Suggested gain in dB — sign from direction, magnitude from intensity (tiny ~1.5, subtle ~2.5, moderate ~4, strong ~6). */
val EQTuner.Edit.gainDB: Double
    get() {
        val magnitude = when (intensity) {
            EQTuner.Intensity.TINY -> 1.5
            EQTuner.Intensity.SUBTLE -> 2.5
            EQTuner.Intensity.MODERATE -> 4.0
            EQTuner.Intensity.STRONG -> 6.0
        }
        // A broad (low-Q) band colours a wide range, so the same dB feels much bigger than on a narrow notch.
        // Scale broad targets down (to ~0.78×), leaving narrow ones (Q ≳ 1.4, e.g. sibilance/harsh) at full strength.
        val breadth = maxOf(0.78, minOf(1.0, kotlin.math.sqrt(target.q / 1.4)))
        val scaled = kotlin.math.round(magnitude * breadth * 10) / 10
        return if (direction == EQTuner.Direction.REDUCE) -scaled else scaled
    }

/** Suggested Q — the target's own Q, widened when the user asked to keep it gentle. */
val EQTuner.Edit.qValue: Double
    get() = if (gentle) target.q / 1.6 else target.q

/** One peaking band per edit, at the target's centre and Q with the suggested gain. Empty for low-conf/limitation. */
fun EQTuner.Intent.suggestedBands(): List<PEQBand> =
    edits.map { PEQBand(it.target.centerHz, it.gainDB, it.qValue) }
