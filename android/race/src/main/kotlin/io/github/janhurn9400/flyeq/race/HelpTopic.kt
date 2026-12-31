package io.github.janhurn9400.flyeq.race

import java.text.Normalizer
import kotlin.math.ln
import kotlin.math.sqrt
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/**
 * What the help page can say something about (Max V3 TB for now). Only things seen on real clones, by the maintainer or by
 * owners, or that follow from what the headphones store. The texts are in the app. Mirror of RaceKit's `HelpTopic`.
 */
enum class HelpTopic(val key: String) {
    // Sound
    TONE("tone"), ODD_BASS("oddBass"), WEAK_SEAL("weakSeal"), ONE_SIDE("oneSide"), NOISE("noise"), QUIET("quiet"), MICROPHONE("microphone"), DELAY("delay"),
    // Connection
    PAIRING("pairing"), DROPOUTS("dropouts"), SWITCHING("switching"), POPUP("popup"), I_CLOUD("iCloud"),
    // Buttons, battery and case
    DEAD_BUTTONS("deadButtons"), CROWN_DIRECTION("crownDirection"), PAUSING("pausing"), BATTERY("battery"), CHARGING("charging"), SLEEP("sleep"), EQ_GONE("eqGone");

    companion object { fun of(key: String) = entries.firstOrNull { it.key == key } }
}

/**
 * Finds the topics a sentence is about, in German and English, best first. Two ways that miss different things: the words
 * people use for each topic, and how close the sentence is to about 900 example sentences (`shared/help-examples.json`).
 * Neither is a language model, so it answers at once and offline; it only ever picks topics, it writes nothing.
 * Mirror of RaceKit's `HelpFinder`; the words below are taken over from there, vectors `shared/fixtures/help-topics.json`.
 */
object HelpFinder {
    /** At most [limit] topics, best first; empty when it is about something else. */
    fun find(text: String, limit: Int = 3): List<HelpTopic> {
        val said = Said(text)
        if (said.line.length <= 4) return emptyList()
        val words = byWords(said, text)
        val like = byExamples(said)
        if (words.isEmpty() && (like.closeness < 0.2 || like.none >= 0.35)) return emptyList()
        val scores = HashMap<HelpTopic, Double>()
        words.take(3).forEachIndexed { place, topic -> scores[topic] = doubleArrayOf(1.0, 0.55, 0.4)[place] }
        for ((topic, share) in like.shares) scores[topic] = (scores[topic] ?: 0.0) + share
        return ranked(scores.filterValues { it >= 0.08 }).take(limit)
    }

    private fun ranked(scores: Map<HelpTopic, Double>) =
        scores.entries.sortedWith(compareBy({ -it.value }, { it.key.ordinal })).map { it.key }

    private fun byWords(said: Said, text: String): List<HelpTopic> {
        val scores = HashMap<HelpTopic, Double>()
        for ((topic, ways) in rules) {
            // The clearest thing said about it counts, more of it only breaks ties.
            val hits = ways.filter { way -> way.groups.all(said::has) }
            if (hits.isNotEmpty()) scores[topic] = hits.maxOf { it.weight } + 0.2 * (hits.size - 1)
        }
        if (!EQTuner.parse(text).lowConfidence) scores[HelpTopic.TONE] = maxOf(scores[HelpTopic.TONE] ?: 0.0, 3.4)
        val best = scores.values.maxOrNull() ?: return emptyList()
        // What is only faintly in it does not stand next to what is clearly in it.
        return ranked(scores.filterValues { it >= best - 2.5 })
    }

    // ---- Examples

    private class Like(val shares: Map<HelpTopic, Double>, val none: Double, val closeness: Double)
    private class Examples(val topics: List<HelpTopic?>, val index: Map<String, List<Int>>, val lengths: DoubleArray)

    private fun square(x: Double) = x * x

    /** How much of the eight closest examples speaks for each topic (all shares with `none` add up to 1). */
    private fun byExamples(said: Said): Like {
        val sums = DoubleArray(examples.topics.size)
        var length = 0.0
        for (piece in pieces(said.line)) {
            val hits = examples.index[piece].orEmpty()
            // What no example has makes the sentence a stranger one, too.
            val rare = square(ln(1 + examples.topics.size.toDouble() / maxOf(hits.size, 1)))
            length += rare
            for (i in hits) sums[i] += rare
        }
        if (length <= 0) return Like(emptyMap(), 0.0, 0.0)
        val closest = sums.indices.filter { sums[it] > 0 }.map { it to sums[it] / sqrt(length * examples.lengths[it]) }
            .sortedWith(compareBy({ -it.second }, { it.first })).take(8)
        val all = closest.sumOf { square(it.second) }
        val shares = HashMap<HelpTopic, Double>()
        var none = 0.0
        for ((i, close) in closest) {
            val topic = examples.topics[i]
            if (topic != null) shares[topic] = (shares[topic] ?: 0.0) + square(close) / all else none += square(close) / all
        }
        return Like(shares, none, closest.firstOrNull()?.second ?: 0.0)
    }

    /** The first use reads the file and takes a moment: [prepare] does it ahead, off the main thread. */
    private val examples: Examples by lazy {
        val file = HelpFinder::class.java.getResourceAsStream("/help-examples.json")!!.use { it.readBytes().decodeToString() }
        val topics = mutableListOf<HelpTopic?>()
        val all = mutableListOf<Set<String>>()
        val index = HashMap<String, MutableList<Int>>()
        for ((key, texts) in Json.parseToJsonElement(file).jsonObject.getValue("examples").jsonObject) for (text in texts.jsonArray) {
            val found = pieces(Said(text.jsonPrimitive.content).line)
            for (piece in found) index.getOrPut(piece) { mutableListOf() } += topics.size
            all += found
            topics += HelpTopic.of(key)
        }
        Examples(topics, index, DoubleArray(all.size) { i -> all[i].sumOf { square(ln(1 + all.size.toDouble() / index.getValue(it).size)) } })
    }

    fun prepare() { examples; rules }

    /** Runs of 3 to 5 letters, words and pairs of words: close also when spelled or put together differently. */
    private fun pieces(line: String): Set<String> {
        val set = HashSet<String>()
        for (n in 3..5) for (i in 0..line.length - n) set += line.substring(i, i + n)
        val words = line.split(' ').filter { it.isNotEmpty() }
        for (w in words) set += "#$w"
        for ((a, b) in words.zipWithNext()) set += "#$a $b"
        return set
    }

    // ---- Words

    /** One way to say it: a word of every group has to be in the sentence. */
    private class Way(val weight: Double, vararg lists: String) { val groups = lists.map(::Group) }

    /** Words divided by `|`: found anywhere, also inside a longer word; `_` stands for a word's start or end. */
    private class Group(list: String) {
        val stems = list.split('|').filter { it.isNotEmpty() }.map { folded(it).replace('_', ' ') }
        /** Long enough to be recognised with one wrong letter. */
        val fuzzy = stems.filter { ' ' !in it.drop(1) }.map { it.trim() }.filter { it.length >= 6 }
    }

    private class Said(text: String) {
        val line: String
        val words: List<String>

        init {
            var s = " " + folded(text).map { if (it.isLetterOrDigit() || it == '\'') it else ' ' }.joinToString("").split(' ').filter { it.isNotEmpty() }.joinToString(" ") + " "
            // One word for what has "noise" or "phone" in it and means something else.
            for ((from, to) in names) s = s.replace(from, to)
            line = s
            words = s.split(' ').filter { it.isNotEmpty() }
        }

        fun has(group: Group) = group.stems.any { it in line } || group.fuzzy.any { stem -> words.any { close(it, stem) } }
    }

    private val names: List<Pair<String, String>> = listOf(
        "active noise" to " anc", "noise cancelling" to "anc", "noise canceling" to "anc", "noise cancellation" to "anc",
        "noise cancelation" to "anc", "noise cancel" to "anc", "noise reduction" to "anc", "noise control" to "anc",
        "noise blocking" to "anc", "gerauschunterdruckung" to "anc", "noisecancelling" to "anc", "gerauschreduzierung" to "anc",
        "larmunterdruckung" to "anc", "gerauschdampfung" to "anc", "background noise" to "umgebung", "outside noise" to "umgebung",
        "ambient noise" to "umgebung", "umgebungsgerausche" to "umgebung", "aussengerausche" to "umgebung",
        "headphones" to "kopfhorer", "headphone" to "kopfhorer", "earphones" to "kopfhorer", "in case " to "falls ",
        "pops up" to "popup", "popping up" to "popup", "over ear" to "overear", "uber ear" to "overear", "in ear " to "inear ",
        "both sides" to "both", "both ears" to "both", "both cups" to "both", "both earbuds" to "both", "beiden seiten" to "beidseits",
        "beide seiten" to "beidseits", "beiden ohren" to "beidseits", "beide ohren" to "beidseits", "beide muscheln" to "beidseits",
    ).map { folded(it.first) to folded(it.second) }

    /** Lower case, without accents; "ae", "oe" and "ue" like the umlauts they stand for. */
    private fun folded(text: String): String =
        Normalizer.normalize(text.lowercase().replace('’', '\'').replace("ß", "ss"), Normalizer.Form.NFD)
            .filter { Character.getType(it) != Character.NON_SPACING_MARK.toInt() }
            .replace("ae", "a").replace("oe", "o").replace("ue", "u")

    /** The word starts with the stem, give or take one letter: wrong, missing, too many, or two swapped. */
    private fun close(word: String, stem: String): Boolean {
        if (word.length < stem.length - 1 || word.firstOrNull() != stem.firstOrNull()) return false
        var i = 0
        while (i < stem.length && i < word.length && word[i] == stem[i]) i++
        if (i == stem.length) return true
        fun rest(w: Int, s: Int) = word.length - w >= stem.length - s && word.startsWith(stem.substring(s), w)
        return (i < word.length && rest(i + 1, i + 1)) || rest(i, i + 1) || (i < word.length && rest(i + 1, i)) ||
            (i + 1 < word.length && i + 1 < stem.length && word[i] == stem[i + 1] && word[i + 1] == stem[i] && rest(i + 2, i + 2))
    }

    // ---- What people say

    private const val FAIL = "nicht|nix|nichts|_kein|nimmer|_net_|_ned_|_nie_|kaputt|_tot_|defekt|broken|broke_|dead|_not_|n't_|dont_|doesnt|wont_|cant_|isnt|cannot|stuck|hangt|spinnt|streikt|_fail|problem|issue|trouble|tut sich|_no_|never|unresponsive|nothing|_quit_|ausgefallen|weiger|refus|stopp|struggl|unable|aufgehort|schwierig|fehler|error|ohne funktion|kaum"
    private const val SIDE = "_link|_rechte_|_rechts_|_rechten_|_rechter_|_left_|_right_|seite|_side|muschel|_cup|_ohr_|_ear_|einseitig|halfte|_half_|only one_|one of them|_einer von|_eine von|nur eine_|nur einer_|kanal|channel|earcup"
    private const val LOUDNESS = "lauter|leiser|louder|quieter|_laut_|_leise|loud|quiet|balance|ungleich|uneven|unterschied|weaker|schwacher|volume|lautstark|_lower|softer|dumpf|muffled|stumm|mute|silent|_still_|_ruhig|_stille"
    private const val SILENT = "_nur_|_only|_bloss_|_just_|_aus_|_off_|cut|weg_|_gone|" + FAIL
    private const val BASS = "bass|tiefton|low end|low tone|low note|low part|low section|low sound|low freq|lower freq|_lows_|die tiefen|tiefe ton|tiefen ton|subwoofer"
    private const val ODD = "komisch|seltsam|merkwurdig|weird|strange|_odd|wrong|falsch|pump|duck|wabbel|schwank|abgeschnitten|begrenz|unnatur|uberst|ubertreib|verzerr|distort|zuruckgehalten|holds back|held back|matsch|muddy|boomy|drohn|wummer|unsauber|brei|krachz|bricht|zerr|breaks up|unstable|clip|not right|nicht richtig|kaputt|broken|bad_|schlecht|dumpf|flattert|disappear|verschwind|fuzzy|choppy|unclear|undeutlich|rumble|overload|uberlad|inconsistent|zu stark|vibrier|vibrat|rattl|crackl|knister|knarz|knack|schepper|brumm|cracks|drops out|cuts"
    private const val LITTLE = "wenig|_kein|_null_|_zero|_0_|where|_wo_|kaum|schwach|fehl|dunn_|weak|_no_|_thin|_less|missing|lack|hardly|barely|ohne|without|_weg_|gone|not enough|zu gering|flach|flat|mehr bass|more bass|nicht viel|not much|verloren|lost|isn't any|not any"
    private const val DEVICE = "gerat|device|_mac_|macbook|iphone|ipad|handy|phone|laptop|computer|_pc_|rechner|tablet|windows|android|samsung|fernseher|_tv_"
    private const val COMPUTER = "_mac_|_macs_|macbook|laptop|computer|_pc_|rechner|ipad|tablet|windows"
    private const val PHONE = "iphone|handy|phone|android|smartphone|telefon"
    private const val LINK = "koppel|kopple|koppl|_pair|verbind|verbunden|connect|bluetooth|_bt_|_sync"
    private const val BUTTON = "taste|knopf|button|_crown|krone|drehrad|_rad_|radchen|_knob|_dial|wheel|drucke|druck_|_press|klick|_click|steuerung|controls|bedien|regler|touch"
    private const val ANC = "_anc|transparen|umgebungsmodus|gerauschmodus"
    private const val MYSELF = "von selbst|von selber|selbst|selber|von allein|by itself|by themselves|on its own|on their own|itself|themselves|randomly|random|einfach so|einfach|plotzlich|suddenly|standig|dauernd|_keep|grundlos|ohne grund|for no reason|out of nowhere|automatisch|automatically|all the time|immer wieder|zwischendurch|mittendrin|unerwartet|constantly"
    private const val MUSIC = "musik|music|wiedergabe|playback|song|lied|_track|podcast|spotify|_ton_|playing|_tune|melod|_titel|_audio|_sound_"
    private const val POUCH = "_case|hulle|etui|tasche|pouch|_cover"
    private const val NIGHT = "uber nacht|overnight|nachts|next morning|nachsten morgen|am morgen|am nachsten tag"

    private val rules: List<Pair<HelpTopic, List<Way>>> by lazy { listOf(
        HelpTopic.TONE to listOf(Way(2.6, "klang_|klingt|klingen|_sound_|sounds|_audio|_ton_|musik|music|tonqualitat|soundqualitat|hohen|treble|_highs|higher freq|stimmen|vocals|voices|mitten", "schlecht|bad|monoton|_rau_|metall|kraftlos|leblos|lifeless|lacks|energy|vibrant|_clarity|not clear|unklar|unsauber|intensiv|intense|dunn|thin|dumpf|dull|muffled|mull|schrill|sharp|shrill|harsh|scharf|blech|tinny|flach|flat|hohl|hollow|komisch|weird|strange|billig|cheap|weit weg|distant|undeutlich|unclear|rounded|spitz|grell|unnatur|decke|blanket|" + ODD),
                 Way(3.2, "klang|klingt|klangen|sound", "besser|better|worse|schlechter|_wall|wand_|tunnel|_box_|_dose|eimer|cheap"), Way(3.0, "dumpf|gedampft|matt_|muffled|schrill|shrill|tinny|blechern|harsh|piercing|zu spitz|grell|under water|underwater|unter wasser|zu hell|too bright|zu scharf|too sharp|watte|too dull|zu hohe|hurt my ears|tut weh|tun weh|weh in den ohren|zischlaut|s laute|sibilan|ohne energie|no energy|high pitched voices|metallisch klingt|klingt metall|sounds metallic|no clarity|voices are hard to|stimmen schwer")),
        HelpTopic.ODD_BASS to listOf(Way(5.0, BASS, ODD), Way(4.2, BASS, "laut|loud|volume|aufdreh|turn up|turned up"), Way(2.2, BASS), Way(5.4, BASS, "lauter|laut_|loud|volume|aufdreh|turn it up|beim_beat", "_weg|gone|disappear|verschwind|drop|lose|verlier|runter|less|weniger|dunn"),
                    Way(5.0, "_beat|_kick|_drum|schlagzeug", "leiser|quieter|duck|_weg|disappear|laut"),
                    Way(5.0, "stimme|gesang|vocal|voice|singer|musik|music|song", "leiser|quieter|duck|_weg|disappear|verschwind", BASS),
                    Way(4.4, "_pump|ducking|_duckt|wummert|drohnt|boomy|boxy"),
                    Way(3.6, "verzerr|distort|ubersteuer|clipping|krachz")),
        HelpTopic.WEAK_SEAL to listOf(Way(5.2, BASS, LITTLE), Way(4.4, ANC, "schwach|schlecht|kaum|wenig|weak|bad_|poor|worse|hore|hort|hear|durch|through|nicht viel|not much|still|trotzdem|not good|nicht gut|nicht richtig|nicht wirklich|isn't good|barely|hardly|block|nachgelassen|less|not as|not really|useless|nutzlos|effective|bringt nichts|trash|garbage|crap|schrott|mies|_mull_|compared|vergleich|original|like it's not"),
                     Way(3.0, ANC, FAIL), Way(4.4, "_kopf_|my head|_ohren|my ears", "rutsch|slid|slip|fall|druck|press|squeez|locker|loose|wackel|wobbl|sitz|eng_|tight|hurt|pain|schmerz"),
                     Way(4.4, "umgebung|aussen|outside|surround|everything around|alles um mich|larm|_street|strasse|_people|leute|traffic|verkehr|_bus_|_zug_|_train", "hor|hear|block|_let|durch|trotz|laut|loud|_leak|dringt"),
                     Way(4.0, "brille|glasses|_sitz|rutsch|locker|loose|_seal|abdicht|undicht|passform|polster|cushion|_pads|_pad_|bugel|headband|too tight|zu eng|zu fest|too big|zu gross|fall off|fallen runter|slip|_fit_|_fits_|lose_auf|liegen nicht|don't sit|not sit|press against")),
        HelpTopic.ONE_SIDE to listOf(Way(5.0, SIDE, LOUDNESS), Way(4.3, SIDE, SILENT), Way(6.1, "_links_|_rechts_|linke|rechte|left cup|right cup|left ear|right ear|left side|right side|one side|eine seite|one ear", "_tot_|dead_|stumm|silent"), Way(4.8, "_link|_recht|_left|_right", "verschoben|shifted|_shift|versetzt|nach links|nach rechts|to the left|to the right|mehr aus|more from"), Way(4.6, "nicht mittig|nicht in der mitte|not centered|not centred|off center|aus der mitte|einseitig|unbalanced|imbalance|unbalance|_mono_|ungleich|uneven|not even|ungleichmassig|balance|_schief_|verschieden laut|unterschiedlich laut"),
                    Way(4.6, "_nur_|_only|_just_|_bloss_", "_link|_rechts|_left_|_right_|one ear|one side|one cup|einer seite|einem ohr|eine seite|ein ohr"),
                    Way(4.6, "_andere_|the other", "lauter|leiser|louder|quieter|weaker|schwacher|softer"),
                    Way(2.0, "_links_|_rechts_|einer seite|one side|one ear|left side|right side|left ear|right ear")),
        HelpTopic.NOISE to listOf(Way(5.2, "rausch|hiss|zisch|static|_fiep|pfeif|buzz|brumm|_summt|_summen|knack|knist|crackl|_crack|popping|_pops|squeak|squeal|chirp|whistl|_hum_|humming|rattl|klapper|schepper|knarz|kratz|scratch|storger|krisel|_piep|beep|echo|clicking|quietsch|_surr|grundrausch|knatter|hintergrundger|_zirp|whine|whining|ticking|_tickt|crunch|altes radio|old radio|elektrisch|electrical"),
                  Way(4.2, "gerausch|_noise|_noisy"), Way(4.0, "verzerr|distort|ubersteuer|clipping|krachz|_kracht|zerrt")),
        HelpTopic.QUIET to listOf(Way(4.6, "zu leise|zu niedrig|zu gering|lautstarke ist gering|barely audible|kaum horbar|too quiet|sehr leise|so leise|ganz leise|total leise|viel leise|extrem leise|very quiet|really quiet|super quiet|so quiet|_soft_|not loud|nicht laut|nicht lauter|kaum laut|low volume|volume is low|volume too low|zu schwach|nothing sounds loud|not increasing|isn't loud|not get louder|n't get louder|n't get loud|n't go louder|won't go louder|geht nicht lauter|volume is so low|very low|too low|not very loud|leiser geword|leise geword|got quieter|nicht genug lautst|not enough volume|zu wenig lautst|geringe lautst|lautstarke zu gering|lautstarke ist zu|half as loud|lauter sein|_be louder|nicht laut genug|not loud enough|loud enough|laut genug|plotzlich leiser|plotzlich viel leiser|auf einmal leiser"),
                  Way(4.6, "maxim|max volume|full volume|volume all the way|volle lautst|voller lautst|voll aufgedreht|voll aufdreh|ganz laut|auf anschlag|100|volume up|turned up|turn up|aufgedreht|hochste|highest", "leise|quiet|kaum|barely|hardly|faint|low_|hear|hore|schwach|weak|minimal|" + FAIL),
                  Way(4.4, "kaum etwas hor|kaum was hor|kaum hor|hor kaum|hore kaum|hore fast nichts|fast nichts|barely hear|hardly hear|can't hear|cannot hear|cant hear|nicht horen|nichts horen|hor nichts|hore nichts|nothing to hear|don't hear|kein ton|kein sound|no sound|no audio"),
                  Way(2.4, "_leise|_quiet|_faint")),
        HelpTopic.MICROPHONE to listOf(Way(5.6, "telefon|_phone_|sprech|speak|talk", "robot|versteh|understand|unverstandlich|_hall|echo|schlecht|bad_"), Way(5.6, "mikro|micro|_mic_|_mics_|_mike_|_call_|_calls_|_calling|anruf|telefonier|telefonat|_diktat|diktier|dictat|_siri|hear me|understand me|understanding me|people on the phone|person on the phone|on the phone can|am telefon|others can't|others cannot|people can't|mich nicht hor|mich niemand|mich keiner|mich kaum|mich schlecht|versteht mich|verstehen mich|hort mich|horen mich|hore mich|hort man mich|voice messag|voice memo|voice note|sprachnachricht|meeting|_zoom|_teams_|gesprach|conversation|my voice|meine stimme|gegenuber|_caller|people say i|others say|discord|when i talk|when i speak|i sound|ich klinge|klinge ich|andere sagen|anderen sagen|wenn ich spreche|wenn ich rede|beim sprechen|ich spreche|hear my")),
        HelpTopic.DELAY to listOf(Way(5.6, "verzoger|delay|latenz|latency|_lag_|_lags|laggy|lagging|asynchron|synchron|out of sync|_sync_with|in sync|lippen|_lips|lip sync|lipsync|zeitversetzt|versetzt|hinterher|hinter dem bild|behind the picture|behind the video|verspatet|spater als|zu spat|too late|later than|passt nicht zum bild|mouth|_mund|kommt spater|kommt zu spat|kommt erst|verschoben|_nachhink|nach dem bild"),
                  Way(5.4, "video|_film|movie|_game|gaming|_spiele|_zocken|zocke|youtube|netflix|_bild_|picture|_serie", "_late|spat|_sync|behind|hinter|before|passt nicht|doesn't match|not match|slow|langsam|after the|erst nach")),
        HelpTopic.PAIRING to listOf(Way(4.0, LINK, FAIL + "|lehnt|abgelehnt|reject|_won|versuch|try|tried|muss|need|have to|jedes mal|every time|every day|taglich"),
                    Way(4.6, "find|found|show|_taucht|auftauch|auftaucht|angezeigt|_zeigt|erschein|_seh|_see_|detect|erkenn|erkannt|recogni|appear|sichtbar|visible|discover|_gesucht|pick up", "bluetooth|_liste|_list_|settings|einstellung|" + DEVICE, FAIL),
                    Way(4.4, "kopplungsmodus|pairing mode|pairing-mode|neu koppel|neu verbind|pair again|repair the dev|_re pair|unpair|entkoppel|neues gerat|new device|new phone|neues handy|neues iphone|zurucksetz|zuruckgesetzt|zuruckzusetz|setz man die zuruck|setzt man die zuruck|setze ich die zuruck|setz ich die zuruck|setze ich sie zuruck|setzt man sie zuruck|_reset|werksein|factory|_koppeln_|how do i pair|how to pair"),
                    Way(5.1, "gewechselt|neues|neuen|new_|switched to|changed", "iphone|handy|phone", FAIL + "|geht nix|verbind|connect|koppel|pair"), Way(4.7, "work with|works with|working with|funktioniert nicht mit|geht nicht mit|gehen nicht mit|laufen nicht mit|klappt nicht mit", DEVICE), Way(2.4, LINK), Way(3.3, "_won't connect|nicht verbind|nicht koppel")),
        HelpTopic.DROPOUTS to listOf(Way(4.8, "disconnect|diskonnekt|abbr|_trenn|getrennt|aussetz|setzt aus|setzen aus|setzt kurz|setzt immer|cut out|cuts out|cutting out|cut off|cuts off|cutting off|keeps cutting|_cuts|_drops|dropout|dropping|drop out|_drop_|stotter|stutter|ruckel|ruckl|_skip|choppy|stockt|_stock|unterbrech|unterbroch|interrupt|loses conn|lost conn|lose conn|losing conn|keeps losing|losing the|glitch|bricht ab|bricht immer|bricht dauernd|reisst ab|abreiss|abgeriss|bricht die|bricht weg|bricht standig|ton weg|ton ist weg|kurz weg|sekunden weg|_patchy|unstable conn|instabil|wackelkontakt|loose connection|sound goes|ton verschwindet|goes silent|in and out|connection drop"),
                     Way(4.6, "verlier|_loses|losing|_lose_", "verbindung|kontakt|signal|sound|audio|_ton_"), Way(4.5, "sound|audio|_ton_|musik|music|klang", "stops|stopped|hort auf|hort kurz|aufhor|_sturzt|_plotzlich nichts|vanish|for short|fur kurze|intermittent"), Way(4.4, "plotzlich|auf einmal|suddenly", "nichts mehr|stille|silence|kein ton|no sound|nothing"), Way(4.4, "sound|audio|_ton_|musik|music", "fur eine sekunde|for a second|for a moment|kurzzeitig|_kurz_|briefly|few seconds|paar sekunden|einen moment|weg_|vanish")),
        HelpTopic.SWITCHING to listOf(Way(5.0, "spring|wechsel|umschalt|umspring|switch|_jump|_hop|hin und her|back and forth|_swap|umgeschaltet|_schalten|_schaltet|_geht auf|klaut|steal|_grab|_zieht|bounc|flip|ubernimmt|takes over|hijack", DEVICE),
                      Way(4.6, COMPUTER, PHONE), Way(4.4, "gleichzeitig|same time|multipoint|zwei gerat|two dev|both dev|beide gerat|beiden gerat|only one dev|to one dev|nur ein gerat|mehrere gerat|multiple dev|several dev"),
                      Way(5.4, "wrong device|falsches gerat|falschen gerat|falsche gerat|other device|another device|andere gerat|anderes gerat|anderen gerat|nearby dev|different dev"),
                      Way(4.6, DEVICE, LINK, MYSELF)),
        HelpTopic.POPUP to listOf(Way(5.8, "popup|pop up|einblendung|eingeblendet|_karte_|_card_|_fenster_|aufpopp|aufplopp|_ploppt|_poppt|_window_|_bubble|_banner|_prompt|greeting"), Way(4.5, "blank|_leer|kein bild|no picture|zeigt nichts|shows nothing|no notification|no message|keine meldung|nothing appears|nichts erscheint", PHONE, LINK), Way(5.2, "iphone|handy|phone|bildschirm|screen|display", "ding was|das ding|the thing that|kleine ding|unten aufgeht|von unten|from the bottom|aufgeht"), Way(5.0, "_animation", DEVICE + "|" + LINK)),
        HelpTopic.I_CLOUD to listOf(Way(5.2, "icloud|find my|findmy|apple account|apple id|apple-id|live translation|raumklang|3d audio|3d-audio|spatial|_atmos|firmware|_update|_flash|_orten|ortung|_locate|_lost them|lost my|lost kopf|_track lost|gps|nicht original|not genuine|not original|gefalscht|counterfeit|_fake|wo ist app|wo ist netz|in wo ist|bei wo ist|raumliches audio|raumlicher klang|updaten|raumliche")),
        HelpTopic.DEAD_BUTTONS to listOf(Way(5.4, BUTTON, FAIL + "|_geht|reagier|respon|_work|ignor|_tut|_passiert|happens|klemm|jam"),
                        Way(5.0, "kann nicht|kann ich nicht|can't|cannot|cant_|geht nicht|lasst sich nicht", "lauter mach|leiser mach|lauter stell|leiser stell|turn it up|turn it down|turn up the|turn down the|volume"), Way(5.4, "lautstark|volume|lauter|leiser|_songs|_titel", "ander|verstell|_change|adjust|regel|_control|stellen|skip|spring|einstell", FAIL),
                        Way(4.8, "trageerkennung|wear detection|ear detection|ohrerkennung|in-ear", FAIL + "|_work"),
                        Way(6.3, ANC, "einschalt|ausschalt|aktivier|turn on|turn off|switch on|geht nicht an|_taste|_knopf|button", FAIL), Way(4.8, "_anc|transparen", "umschalt|wechsel|switch|toggle|_an_|_on_|aktivier|einschalt|activate|enable|turn on|_modus|_mode|" + FAIL),
                        Way(5.2, "aus dem case|out of the case|out of case|nach dem case|after the case|aus der hulle|rausnehm|taken out|take them out", FAIL + "|reagier|respon|_tot|frozen"),
                        Way(4.0, "reagier|respon|eingefror|frozen|_froze|freez|aufgehangt|_hangen_|nothing works|nichts geht|geht gar nichts|geht nichts|_neustart|restart|reboot"),
                        Way(2.6, BUTTON)),
        HelpTopic.CROWN_DIRECTION to listOf(Way(6.2, BUTTON + "|_dreh|turning|_turn_|lautstark|volume|scroll", "verkehrt|andersrum|anders rum|umgekehrt|umgedreht|vertauscht|other way|opposite|revers|backward|invert|richtung|direction|rumgedreht|falschrum|falsch rum|falsch herum|spiegelverkehrt|gegenteil|upside"),
                           Way(6.2, "lauter statt|leiser statt|louder instead|quieter instead|statt lauter|statt leiser|instead of louder|instead of up|instead of down|instead of lower|instead of quieter|wird es leiser wenn|wird es lauter wenn|wird es lauter, wenn"),
                           Way(4.9, "volume|lautstark|sound", "_up_|boost|raise|increase|_higher|hochdreh|lauter machen|lauter stell", "_down|quieter|_lower|_drops|softer|leiser|runter"), Way(6.2, "_dreh|_turn", "nach vorn|nach hinten|nach rechts|nach links|forward|backward|clockwise|away from", "lauter|leiser|louder|quieter|volume"), Way(6.2, "_dreh|_turning|turn it|turn the", "hoch|runter|_up_|_down_|lauter|louder", "leiser|quieter|lower|runter|_down_|goes down|goes up")),
        HelpTopic.PAUSING to listOf(Way(5.2, MUSIC + "|_play|spielt|_video", MYSELF, "stop|_paus|hort auf|halt an|angehalten|_geht aus|geht an|_start|spielt|play|resume|_an_"),
                    Way(4.8, "_paus|pausier"), Way(4.9, MUSIC, "geht einfach aus|geht aus_|geht immer aus|when i turn my head|wenn ich den kopf|when i move|wenn ich mich beweg"), Way(5.0, "song|lied|_track|_titel|_tune|musik|music", "_change|wechsel|nachste|next|_skip|spring|_shift|_begin", MYSELF + "|abrupt|unexpected"), Way(3.8, "trageerkennung|wear detection|ear detection|ohrerkennung"),
                    Way(4.4, MUSIC, "_stopp|_stops|stopped|hort auf|halt an|_start"),
                    Way(4.6, "absetz|abnehm|abgenomm|take them off|take off|taking them off|aufsetz|put them on|vom kopf|vom ohr", "musik|music|_play|spielt|paus|stop|weiter")),
        HelpTopic.BATTERY to listOf(Way(5.6, "_akku|batter|akkulauf|laufzeit"), Way(6.2, "_charge", "last|_long_|drains|gone"), Way(4.4, "longevity|short period|short time|how long should|how long do they|wie lange halten|wie lange soll|after a while they die|kurzer zeit leer|halten nicht|halt nicht|nicht mehr so lange|not as long"), Way(5.4, "_saft_|_strom_|_juice|_power_|ladung|_charge", "last|_long|_lang|leer|schnell|kurz|empty|fast|quick|drain|short|lose|verlier|_out|halt|hold|last|weg"),
                    Way(4.8, "drain|entlad|entleer|_dies_|_die so|die fast|die quick|die after|_die too|dying|run out|runs out|running out|_leer|_empty|goes flat|nicht lang|not last|doesn't last|don't last|last long|lasts only|only last|nur noch|halten nur|halten kaum|halt nur|halt kaum|alle halbe|stundenlang laden|recharge|constantly charg|standig laden|standig auflad|dauernd laden|jeden tag laden|oft laden|often charg|twice a day|ladebedarf|nach zwei stunden|nach 2 stunden|nach einer stunde|nach wenigen stunden|after two hours|after an hour|after a few hours|few hours")),
        HelpTopic.CHARGING to listOf(Way(6.0, "_lad_|_ladt|_laden_|_lade_|aufgelad|auflad|_charg|ladekabel|_cable|_kabel|_usb|charger|ladegerat|steckdose|plug", FAIL + "|won't|_not|even though|obwohl|trotz|_kein"),
                     Way(5.6, "turn on|turning on|power on|switch on|geht nicht an|gehen nicht an|gehn nicht an|nicht mehr an|nicht an_|einschalt|anschalt|anmach|startet nicht|starten nicht|won't start|not start|kein lebenszeichen|no sign of life|completely dead|totally dead|_dead_|mausetot|_tot_|no light|kein licht|no power|light up|leuchtet|kein strom|_led|lampchen|leuchte", FAIL)),
        HelpTopic.SLEEP to listOf(Way(5.8, POUCH, "schlaf|sleep|_aus_|ausschalt|_off_|magnet|erkenn|erkannt|detect|recogn|verbunden|_an_|blei|stay|remain|_on_|weiter|still|immer noch|wach|awake|_nacht|overnight|_connected|spiel|play|" + "problem|issue"),
                  Way(6.0, "_leer|drain|empty|dead_", POUCH), Way(5.2, "schalte|schaltet|macht man|mache ich|mach ich|turn|kriege ich|bekomme ich|krieg ich", "_aus_|_off_"), Way(5.8, "nicht aus_|nicht ab_|nicht ausschalt|nicht abschalt|won't turn off|not turn off|n't turn off|n't switch off|not switch off|never turn off|never sleep|n't sleep|not sleep|schlafen nicht|schlaft nicht|schalten sich nie|ausschalten|turn them off|power off|shut off|shut down|abschalten|auszuschalten|sleep mode|ruhemodus|schlafmodus|standby|stay on|stay connected|stays connected|bleiben an|bleiben verbunden|bleibt verbunden|immer an_|always on_|remain connected|still connected|noch verbunden|dauernd an_|bleibt an_"),
                  Way(5.9, "_akku|batter|leer|drain|empty|ladung|prozent|percent", NIGHT)),
        HelpTopic.EQ_GONE to listOf(Way(6.0, "_eq_|_eqs_|equalizer|equaliser|preset|klangprofil|soundprofil|klangeinstellung|soundeinstellung|sound setting|sound prefer|preference|audio setting|sound profile|meine einstellung|my setting|custom sound|custom setting|einstellungen_|settings_|gespeicher|saved", "_weg|verschwund|vergess|vergisst|zuruckge|zuruckse|_gone|lost|lose_|losing|forget|forgot|reset|wieder normal|nicht mehr|back to|nach dem case|after the case|disappear|vanish|missing|verlor|verlier|geloscht|delete|erased|not saved|n't save|not stay|n't stay|n't stick|nicht gespeichert|wieder standard|default|jedes mal|every time|keep|nicht behalt|ubernommen|revert|weggefallen|fehlt|neu einstell|keine wirkung|no effect|kein effekt|does nothing|changed back"),
                   Way(5.6, "klang|sound|_ton_|klingt|klingen", "wieder wie vorher|wieder normal|wieder wie fruher|back to normal|back to default|zuruckgesetzt|went back|goes back|vergessen|forgot|verstellt|nicht gespeichert|not saved|resets|wieder anders|different again|jedes mal anders|wieder standard|revert"),
                   Way(3.2, "_eq_|equalizer|equaliser")),
    ) }
}
