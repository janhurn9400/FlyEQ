import Foundation

/// Natural-language "EQ Tuner": turns a plain-language wish ("die Vocals sind mir zu schrill, vor allem das S",
/// "too much bass", "Electric Sound als Basis, aber Vocals klarer ohne zu übertreiben") into a structured intent
/// that the app can preview and confirm. This is the deterministic **lexicon** layer: German + English synonyms,
/// a direction/intensity parser, and the matched word **spans** so the UI can highlight the words in context.
///
/// It only recognises; it never changes a curve and never writes to the buds. On devices with an on-device model
/// (Apple Foundation Models / Gemini Nano) that model is meant to produce the same `Intent` for phrasings this
/// lexicon misses; both go through the same preview/confirm path. Nothing here is a cloud call.
///
/// Design notes:
/// - **Quality words** ("schrill", "dumpf", "dünn", "dröhnt", "klarer") carry their own target and direction and
///   always fire. **Subject nouns** ("Vocals", "Bass", "Höhen") only fire when a direction cue ("mehr", "zu viel",
///   …) sits near them — otherwise they are just the thing being talked about, not an instruction.
/// - **Separation / clarity** words ("verschmiert", "congested", "nicht getrennt", "zu wenig räumlich") map to a
///   muddiness cut — the real EQ lever for making elements distinct (vocabulary research, `shared/eq-vocabulary.md`).
/// - **Limitations:** some words name things a parametric EQ can't do (soundstage width, overall volume) or that are
///   genuinely ambiguous ("blechern" = thin *or* harsh). Those return a `limitation` instead of a guess, and the UI
///   explains rather than inventing a curve.
public enum EQTuner {
    public enum Mode: String, Codable, Sendable { case build, edit }
    public enum Direction: String, Codable, Sendable { case reduce, boost }
    public enum Intensity: String, Codable, Sendable { case tiny, subtle, moderate, strong }

    /// Something the user named that a parametric EQ can't meaningfully change, so we explain instead of guessing
    /// (and don't consult the on-device model either).
    public enum Limitation: String, Codable, Sendable {
        case spatial     // soundstage / width / imaging — not reliably an EQ thing
        case volume      // overall loudness, not tone
        case ambiguous   // a word with two opposite EQ readings (e.g. "blechern": thin vs. harsh) — ask instead
        case distortion  // clipping / "verzerrt" — that's the source or the volume, not a tone EQ can clean up
    }

    /// A perceptual target. Each maps to a frequency region the apply step uses; the UI shows a friendly label.
    public enum Target: String, Codable, CaseIterable, Sendable {
        case sibilance, presence, harsh, nasal, boxy, mud, boom, bass, air, warmth

        public var centerHz: Double {
            switch self {
            case .sibilance: 7000; case .presence: 3000; case .harsh: 3600; case .nasal: 1000; case .boxy: 450
            case .mud: 250; case .boom: 90; case .bass: 60; case .air: 11000; case .warmth: 220
            }
        }
        public var q: Double {
            switch self {
            case .sibilance: 2.2; case .presence: 1.1; case .harsh: 2.0; case .nasal: 1.6; case .boxy: 1.4
            case .mud: 1.2; case .boom: 1.4; case .bass: 0.8; case .air: 0.7; case .warmth: 0.9
            }
        }
        /// Short English label (UI localises). Plain, non-technical.
        public var label: String {
            switch self {
            case .sibilance: "sibilance"; case .presence: "vocals / presence"; case .harsh: "harshness"
            case .nasal: "nasal"; case .boxy: "boxy"; case .mud: "muddiness"; case .boom: "boom"
            case .bass: "bass"; case .air: "air / highs"; case .warmth: "warmth"
            }
        }
        /// Qualities you can only ever have "too much" of — the complaint is always "turn it down".
        var fixedReduce: Bool {
            switch self { case .sibilance, .harsh, .nasal, .boxy, .mud, .boom: true; default: false }
        }
        var defaultDirection: Direction {
            switch self { case .air, .warmth: .boost; default: .reduce }
        }
    }

    public struct Span: Hashable, Codable, Sendable {
        public var start: Int   // character offset into the input
        public var length: Int
        public init(start: Int, length: Int) { self.start = start; self.length = length }
    }

    public struct Edit: Hashable, Codable, Sendable {
        public var target: Target
        public var direction: Direction
        public var intensity: Intensity
        /// "ohne zu übertreiben" / "sanft" / "not too much": gentler move, broader Q.
        public var gentle: Bool
        /// Where in the input the triggering phrase sits, for in-context highlighting.
        public var span: Span?
        /// The words that said which way and how much ("a bit", "more"), highlighted together with `span`.
        public var cues: [Span]
        public init(target: Target, direction: Direction, intensity: Intensity, gentle: Bool, span: Span? = nil, cues: [Span] = []) {
            self.target = target; self.direction = direction; self.intensity = intensity
            self.gentle = gentle; self.span = span; self.cues = cues
        }
    }

    /// A target the user explicitly asked to leave unchanged ("keep the bass", "lass den Bass"). Not an edit — it
    /// changes nothing — but the UI shows it so the user sees that this part of the wish was understood too.
    public struct Hold: Equatable, Codable, Sendable {
        public var target: Target
        /// Where the "keep …" phrase sits, for in-context highlighting.
        public var span: Span?
        public init(target: Target, span: Span? = nil) { self.target = target; self.span = span }
    }

    public struct Intent: Equatable, Codable, Sendable {
        public var mode: Mode
        /// Named base preset for `build` mode, best-effort, original case (e.g. "Electric Sound").
        public var base: String?
        public var edits: [Edit]
        /// No edit recognised — the UI should ask a clarifying question instead of guessing.
        public var lowConfidence: Bool
        /// Set when the wish names something EQ can't do (spatial/volume) or is genuinely ambiguous — the UI explains
        /// instead of guessing, and the on-device model is not consulted.
        public var limitation: Limitation?
        /// Targets the user asked to keep unchanged. Confirmation only — they add no bands.
        public var holds: [Hold]
        /// The wish names this and that it should change ("a subtle change to the bass"), but not whether up or down:
        /// the UI asks "more or less?" and parses again with `assuming`.
        public var asksDirection: Target?
        public init(mode: Mode, base: String?, edits: [Edit], lowConfidence: Bool,
                    limitation: Limitation? = nil, holds: [Hold] = [], asksDirection: Target? = nil) {
            self.mode = mode; self.base = base; self.edits = edits
            self.lowConfidence = lowConfidence; self.limitation = limitation; self.holds = holds
            self.asksDirection = asksDirection
        }
    }

    // MARK: - Lexicon

    /// A trigger: any of `phrases` maps to `target`. `forced` pins the direction when the word itself implies it.
    /// `requiresCue` marks a subject noun that only becomes an instruction when a direction cue is near it.
    private struct Trigger {
        let phrases: [String]; let target: Target; let forced: Direction?
        let requiresCue: Bool; let wordBoundary: Bool
        init(_ phrases: [String], _ target: Target, _ forced: Direction? = nil,
             requiresCue: Bool = false, wordBoundary: Bool = false) {
            self.phrases = phrases; self.target = target; self.forced = forced
            self.requiresCue = requiresCue; self.wordBoundary = wordBoundary
        }
    }

    /// "dünn"/"thin" is a lack of bass for the whole sound, but a thin *voice* lacks body, not sub-bass: warmth then.
    private static let thinPhrases: Set = ["dünn", "zu dünn", "kraftlos", "thin"]
    private static let voiceNouns = ["vocal", "stimme", "gesang", "voice", "sänger", "singer"]
    private static let otherNouns = ["bass", "bäss", "kick", "drum", "klang", "musik", "music", "alles", "everything"]

    /// Quality words first (always fire), subject nouns last (need a cue). First accepted edit per target wins.
    private static let triggers: [Trigger] = [
        .init(["scharfe s-laut", "scharfen s-laut", "scharfe zisch", "scharfen zisch", "scharfes zisch",
               "zischel", "zisch", "sibilan", "s-laut", "ess-laut", "de-ess", "deess",
               // guitar/cymbal "fizz" is high and narrow — the sibilance notch tames it
               "fizzy", "fizz", "fizzelt", "fizzelig"], .sibilance, .reduce),
        // bare single-letter "s" references: only when the s stands alone (not inside "sound", "sofa", …)
        .init(["harsh s sounds", "harsh s sound", "sharp s sounds", "sharp s sound", "das s", "the s", "scharfe s", "scharfes s",
               "sharp s", "harsh s", " s sounds", " s sound", " s-sounds", " s-sound", " s laut", " s laute", " s lauten"],
              .sibilance, .reduce, wordBoundary: true),
        // "blechern"/"tinny" are deliberately NOT here — they are ambiguous (thin vs. harsh), handled as a limitation.
        // Harsh "edge": a narrow notch around 3.6 kHz tames the bite without gutting the vocal presence (1–3 kHz).
        .init(["schrill", "harsch", "aggressiv", "aufdringlich", "harsh", "piekt", "sticht", "stechen", "stechend",
               "spitz", "scheppern", "piercing", "zu scharf", "zu hart", "ohren weh", "tut weh", "tun weh",
               "hurt my ears", "glasig",
               // "scratchy/rasping/screechy" edge — same bite, instrument-centric words
               "kratzig", "scratchy", "raspel", "raspelig", "sägend", "kreischt", "kreischen", "screechy"],
              .harsh, .reduce),
        // "weniger scharf": the word on its own, so that "unscharf" (blurred) is not taken for it.
        .init(["scharf", "scharfe", "scharfen", "scharfes"], .harsh, .reduce, wordBoundary: true),
        // "too much presence / too forward" is the whole presence region, not just the edge → broad presence cut.
        .init(["zu present", "zu präsent", "nach vorne", "too forward", "zu forward", "shouty", "shout"],
              .presence, .reduce),
        // "recessed"/"distant" vocals/mids = pull them up; "bring forward" without a cue stays low-conf, not guessed.
        // Clarity/detail (1-5 kHz) also lives here: more detail/resolution = lift presence.
        .init(["klarer", "clearer", "präsenter", "crisper", "crisp", "deutlicher", "cut through", "durchsetzen",
               "durchkommen", "buried", "vergraben", "recessed", "zurückgenommen", "distant",
               "detaillierter", "mehr details", "mehr detail", "detailreicher", "more detail", "more detailed",
               "mehr auflösung", "aufgelöster",
               "kommen nicht durch", "kommt nicht durch", "nicht durch", "nicht gut durch", "nicht perfekt durch",
               "nicht so perfekt durch", "nicht richtig durch", "nicht ganz durch", "gehen unter", "geht unter",
               "untergeht", "untergehen", "zu weit weg", "zu weit hinten"], .presence, .boost),
        // Bare "clear"/"klar" ("keep the vocals clear", "klar bleiben") = keep/make presence present → boost.
        .init(["clear", "klar"], .presence, .boost, wordBoundary: true),
        .init(["nasal", "näsel", "quäk", "quak", "honky", "honkig", "durch die nase"], .nasal, .reduce),
        .init(["topfig", "topf", "boxy", "kastig", "wie im karton", "karton", "schachtel", "hohl", "hollow"],
              .boxy, .reduce),
        // Muddiness = the lever for separation/clarity: "congested"/"verschmiert"/"nicht getrennt"/"zu wenig räumlich"
        // (separation sense) all read as "clean up the low-mid mud so elements separate" (shared/eq-vocabulary.md).
        .init(["mulmig", "matschig", "matsch", "matscht", "muddy", "mumpf", "verwaschen", "verschmiert", "tubby",
               "schwammig", "congested", "nicht getrennt", "schlechte trennung", "undurchsichtig", "unübersichtlich",
               "undifferenziert", "undeutlich", "zu wenig räumlich", "wenig räumlich", "nicht räumlich",
               // separation/blur: budget buds "smear" the low-mids so instruments run together (vocabulary research).
               "überlager", "zusammengematsch", "zusamengemantsch", "zusammengemantsch", "verschwimm",
               "verschmolzen", "verschmilzt", "keine trennung", "wenig trennung", "mangelnde trennung",
               "mehr trennung", "bessere trennung"],
              .mud, .reduce),
        .init(["dröhn", "wummer", "boomy", "boom", "brumm", "flabby", "zu viel bauch", "wabbelig",
               "aufgebläh", "aufgeblasen", "bloated",
               // low-end "rumble/rumbling/pounding" — the loose boom region, not the deep bass
               "rumpel", "rumble", "rumbly", "grollt", "grollen", "polter", "poltert"], .boom, .reduce),
        .init(["dünn", "zu dünn", "kraftlos"], .bass, .boost),
        .init(["thin"], .bass, .boost, wordBoundary: true),   // not "think", "within", "thing"
        // A plain lack of low end → boost. "no"/"ohne"/"kaum" aren't boost cues, so these need to be spelled out.
        .init(["no bass", "kein bass", "ohne bass", "kaum bass", "wenig bass", "no low end", "no low-end",
               "no sub-bass", "kein tiefgang", "no punch", "kein punch", "kein druck", "mehr druck",
               "zu wenig druck", "mehr schub"], .bass, .boost),
        .init(["basslastig", "bassig", "bassy", "bass-heavy", "bass heavy", "bassbetont", "bassbetonung",
               "dominanter bass", "bass dominiert", "zu viel tiefton",
               // "too boosted"/"over-boosted" = EXCESS, not a request to boost — must beat the "boost" cue below.
               "too boosted", "over-boosted", "overboosted", "overly boosted", "zu stark geboostet",
               "zu sehr geboostet"], .bass, .reduce),
        .init(["dumpf", "muffled", "muted", "stumpf", "verhangen", "dull", "muffig", "belegt", "veiled",
               "verschleiert", "too dark", "zu dunkel"], .air, .boost),
        .init(["matt"], .air, .boost, wordBoundary: true),    // not "matter", "flatter"
        .init(["brighter", "heller", "mehr glanz", "mehr luft"], .air, .boost),
        .init(["grell", "zu hell", "höhenlastig", "höhenbetont", "zu höhig", "harsh highs", "spitze höhen"],
              .air, .reduce),
        .init(["bright"], .air, .reduce, wordBoundary: true),
        // "body"/"fullness"/"fuller" = the low-mid fullness the app itself suggests for the ambiguous "blechern"
        // (thin) case — so a wish typed straight after that suggestion ("more body", "mehr fülle") is recognised too.
        .init(["wärmer", "warmer", "wärme fehlt", "more body", "mehr body", "mehr fülle", "mehr fuelle",
               "more fullness", "fuller", "voller", "mehr volumen", "mehr substanz", "mehr fundament", "more warmth"],
              .warmth, .boost),
        .init(["kalt", "zu digital", "klinisch", "clinical", "cold", "steril"], .warmth, .boost),
        .init(["zu warm", "too warm", "overly warm", "zu warmer"], .warmth, .reduce),
        // subject nouns — need a nearby direction cue
        .init(["vocal", "vocals", "stimme", "stimmen", "gesang", "voices", "präsenz", "presence", "präsent", "present",
               "mitten", "mids", "mitteltöne", "mittelton"],
              .presence, nil, requiresCue: true),
        .init(["bass", "bäss", "tiefbass", "low end", "low-end", "sub-bass", "subbass", "untenrum", "unten rum",
               "tiefen", "fundament", "wumms", "punch", "schlagkraft",
               // kick / bass drum live in the same low region
               "kick", "kickdrum", "kick drum", "bassdrum", "bass drum"], .bass, nil, requiresCue: true),
        .init(["höhen", "treble", "brillanz", "luftig", "luft", " air", "glanz", "obenrum",
               // "shimmer / sparkle / sheen" = the airy top octave
               "shimmer", "schimmer", "sparkle", "glitzer", "sheen"], .air, nil, requiresCue: true),
        // Cymbals / hi-hats sit up in the sibilance region: "the cymbals are too loud" → tame the top sizzle.
        .init(["becken", "cymbal", "hi-hat", "hihat", "hi hat", "zischlaut"], .sibilance, nil, requiresCue: true),
        .init(["wärme", "warmth", "warm", "körper", "body", "fülle", "fuelle", "fullness", "substanz"],
              .warmth, nil, requiresCue: true),
    ]

    private static let boostCues = ["mehr", "lauter", "stärker", "kräftiger", "zu wenig", "fehlt", "fehlen",
                                    "mangelt", "boost", "more", "louder", "stronger", "lacking", "add", "anheb",
                                    "rauf", "schwach", "zu leise", "too quiet", "weak", "not enough", "nicht genug",
                                    "lacks", "underwhelming", "too little", "barely any", "hardly any", "increase", "raise",
                                    "enhance", "emphasi", "extra ", "erhöh", "verstärk", "hochdreh", "aufdreh", "hochzieh"]
    // "leise" alone is NOT a boost cue: "leiser"/"quieter" means turn it DOWN. Only "zu leise" (above) means "too quiet".
    private static let reduceCues = ["zu viel", "zuviel", "zu krass", "zu heftig", "too intense", "weniger", "raus", "runter", "nervt", "stört", "zurück",
                                     "zähmen", "dämpfen", "reduzier", "less", "too much", "reduce", "tame", "cut",
                                     "remove", "calm", "weg", "absenken", "zu stark", "overpowering",
                                     "übermächtig", "too strong", "excess", "übermäßig", "leiser", "quieter",
                                     // "not so / no such much X" = turn it down. (Bare "nicht so" is left out: "nicht
                                     // so dünn" = MORE bass, the opposite — so only these specific magnitude phrases.)
                                     "kein so", "keine so", "keinen so", "nicht so viel", "nicht so stark",
                                     "not so much", "not that much", "weniger stark",
                                     "too loud", "zu laut", "decrease", "softer", "lighter", "attenuat", "dial back",
                                     "ease off", "back off", "drop the", "lower the", "lower bass", "lower treble",
                                     "lower vocals", "lower highs", "verringer", "senk", "abschwäch", "schwächer"]
    /// "turn the bass up", "dreh die Höhen runter": the small word after the verb says which way.
    private static let turnVerbs = ["turn", "bring", "dial", "crank", "bump", "pull", "push", "tone", "dreh", "zieh", "schraub", "heb"]
    private static let turnUp: Set = ["up", "hoch", "auf", "an"], turnDown: Set = ["down", "back", "ab"]
    /// How much, as whole words ("leicht" is not in "vielleicht"). Where two overlap the longer one counts
    /// ("quite a bit" over "a bit").
    private static let amounts: [(phrase: [Character], intensity: Intensity)] = {
        let table: [(Intensity, [String])] = [
            (.tiny, ["a tiny bit", "tiny bit", "tiny", "a teeny bit", "a wee bit", "a touch", "a tad", "tad", "a hair", "a smidge",
                     "a smidgen", "a hint", "a pinch", "a dash", "ever so slightly", "very slightly", "very slight",
                     "very subtle", "very subtly", "very gently", "minimal", "minimally", "einen hauch", "hauch", "einen tick",
                     "einen ticken", "tick", "ticken", "eine spur", "ne spur", "eine nuance", "eine prise", "kaum merklich",
                     "ganz leicht", "ganz leichte", "ganz leichten", "ganz sanft", "ganz dezent", "ganz kleines bisschen",
                     "ein ganz kleines bisschen", "ein klitzekleines bisschen", "ein klein wenig", "klein wenig"]),
            (.subtle, [// common typos first
                       "a bitt", "bitt", "abit", "a litle", "a litte", "slighly", "slighty", "sligthly", "ein bischen", "bischen", "ein bißchen", "bißchen", "bisschn", "bissle", "bissel",
                       "a bit", "a little", "a little bit", "little bit", "bit", "slightly", "slight", "somewhat",
                       "some more", "a notch", "small", "minor", "mildly", "kinda", "kind of", "sort of", "subtle", "subtly",
                       "not much more", "not much less", "not a lot more", "not a lot less", "not a lot",
                       "ein bisschen", "bisschen", "ein bisserl", "bisserl", "bissl", "bissi", "bisschen was", "etwas",
                       "leicht", "leichte", "leichten", "leichter", "leichtes", "ein wenig", "kleine", "kleinen", "nicht viel mehr"]),
            (.moderate, ["quite a bit", "a good bit", "a fair bit", "a decent amount", "quite", "noticeably", "noticeable",
                         "moderately", "moderate", "ein gutes stück", "ein ganzes stück", "ziemlich", "spürbar", "merklich"]),
            (.strong, ["alot", "a lot", "lots", "a ton", "tons", "loads", "much more", "much less", "much too", "far more", "far less",
                       "far too", "way too", "way more", "way less", "very", "super", "mega", "really", "extreme", "extremely", "massive",
                       "massively", "heavily", "hugely", "huge", "big", "significantly", "considerably", "substantially", "drastically",
                       "viel zu", "viel mehr", "viel weniger", "sehr", "extrem", "extreme", "extremen", "extremer", "richtig",
                       "total", "voll", "übelst", "massiv", "massive", "massiven", "deutlich", "erheblich", "wesentlich",
                       "ordentlich", "kräftig", "einiges", "drastisch", "gewaltig"]),
        ]
        return table.flatMap { size, list in list.map { (Array($0), size) } }.sorted { $0.0.count > $1.0.count }
    }()
    /// Start a new part of the wish, which can have its own amount ("a bit more bass and a lot less treble").
    private static let partCuts = [",", ";", ". ", " and ", " but ", " then ", " plus ", " und ", " aber ", " dann ", " jedoch "]
    /// Say that something should change, not which way.
    private static let changeWords = ["change", "adjust", "tweak", "alter", "modif", "fine-tune", "änder", "anpass", "justier"]
    private static let gentleCues = ["ohne zu übertreiben", "ohne sie zu übertreiben", "nicht übertreiben",
                                     "nicht übertrieben", "sanft", "dezent", "nicht nervig", "nicht zu viel",
                                     "natürlich", "subtle", "not too much", "keep it natural", "gentle", "behutsam"]
    /// "nicht so / nicht ganz so / not so / not as <quality>" is a softener — "not quite so harsh" wants a mild move,
    /// so it drops the intensity one notch (strong→moderate, moderate→subtle). Explicit magnitude phrases below are
    /// real reductions, not softeners, so they keep their strength.
    private static let softenCues = ["nicht so", "nicht ganz so", "not so", "not as", "not quite so", "ned so"]
    private static let softenExclude = ["nicht so viel", "nicht so stark", "not so much", "not that much"]
    /// "Leave this alone" phrases. Near a subject noun with no edit of its own, they mark a deliberate **hold**
    /// (e.g. "keep the bass"): shown as confirmation, never as a change. "keep it natural/gentle" has no target
    /// noun next to it, so it stays a gentle cue, not a hold.
    private static let holdCues = ["keep the", "keep ", "leave the", "leave ", "don't touch", "dont touch",
                                   "do not touch", "don't change", "dont change", "do not change", "unchanged",
                                   "as is", "as-is", "stay the same", "stays the same", "leave alone",
                                   "lass den", "lass die", "lass das", "lass mal den", "behalt", "beibehalten",
                                   "nicht anfassen", "nicht ändern", "nicht verändern", "unverändert",
                                   "wie er ist", "wie es ist", "wie sie ist", "so lassen", "gleich lassen",
                                   "soll bleiben", "sollen bleiben", "bleiben wie"]
    private static let baseCues = [" als basis", "als grundlage", "grundlage", "-preset", " preset", "preset ",
                                   "based on ", "start with ", "ausgehend von ", "starte mit ", "nimm den ", "nimm "]
    /// Casual ways to name a base ("mir gefällt X, aber …"). The name comes AFTER the cue and is accepted only when it
    /// reads like a preset name, not an EQ wish — otherwise "ich mag mehr Bass" would be misread as a base "mehr Bass".
    private static let casualBaseCues = ["mir gefällt ", "ich mag ", "ich finde ", "ich find ",
                                         "i like ", "i love ", "like the ", "love the "]

    // Things EQ can't meaningfully do, or that are genuinely ambiguous → explain, don't guess (only when no edit fired).
    private static let spatialPhrases = ["bühne", "soundstage", "sound stage", "breitere bühne", "breiter",
                                         "mehr raum", "raumgefühl", "mehr weite", "stereobild", "ortung", "soundbühne"]
    private static let volumePhrases = ["lauter insgesamt", "insgesamt lauter", "mehr lautstärke",
                                        "zu leise insgesamt", "louder overall", "mehr volume", "zu leise insgesamt"]
    private static let ambiguousPhrases = ["blechern", "blechdose", "tinny", "metallic", "metallisch", "metallically"]
    // Distortion/clipping is the recording or the volume, not a tone — EQ can't clean it up, so we say so honestly.
    private static let distortionPhrases = ["distortion", "distorted", "distorts", "verzerrt", "verzerrung",
                                            "verzerren", "clipping", "clippt", "übersteuert", "übersteuern", "zerrt"]

    /// How close (characters) a direction cue must be to a subject noun to count as its instruction.
    private static let cueWindow = 20
    /// "ohne …" / "without …" rules out the quality word that follows it in the same clause (e.g. "klarer, ohne sie
    /// zu schrill zu machen"): that word is a constraint, not an instruction, so it must not create an edit.
    private static let negationCues = ["ohne", "without"]
    private static let negationWindow = 40
    /// "statt X (lieber) Y" / "instead of X … Y" / "Y rather than X": the word after the cue is the ruled-out
    /// alternative. Unlike "ohne", the wanted part follows in the same clause, so the scope ends at the pivot below.
    private static let substitutionCues = ["statt ", "anstelle von", "anstelle", "instead of", "rather than", "in place of"]
    /// Ends a substitution's scope: after it comes the preferred alternative, which must not be suppressed.
    private static let pivotCues = ["lieber", "sondern", "stattdessen", "give me", "gib mir", "ich will", "ich möchte", "möchte ich"]
    /// Comparison — "X lauter als Y" / "X louder than Y": the noun right after the cue is the reference, not a
    /// change request, so it is suppressed (otherwise "die Höhen lauter als die Mitten" also boosts the mids).
    // Leading space is essential: "als "/"than " alone would match inside "vocals ", "signals ", etc. — a whole-word " als ".
    private static let comparisonCues = [" als ", " than ", "verglichen mit", "compared to", "im vergleich zu", "gegenüber "]
    private static let comparisonWindow = 22

    // MARK: - Parse

    /// Spoken names for "no factory tuning".
    private static let flatNames: Set = ["flat", "flat eq", "flach", "neutral", "ohne basis", "no base"]
    public static func isFlat(_ base: String?) -> Bool { base.map { flatNames.contains($0.lowercased()) } ?? false }

    // How a preset name in a wish is meant. Ruled out ("nicht Pure Voice", "statt HiFi") or only compared with
    // ("mehr Bass als Pure Voice"): not the base, and its words ("Bass" in "Ultra Bass") are no wish either.
    private static let nameRuledOutBefore = ["nicht ", "kein ", "keine ", "ohne ", "statt ", "anstelle ", "not ", "n't ", "without ", "instead of "]
    private static let nameRuledOutAfter = [" nicht,", " mag ich nicht", " gefällt mir nicht", " will ich nicht", " passt mir nicht"]
    private static let nameComparedBefore = [" als", " als bei", " als der", " than", " than with", "gegenüber", "wie bei", "compared to", "verglichen mit"]
    private static let nameSuffixes = [" als basis", " als grundlage", " as a base", " as the base", " as base", "-preset", " preset", "-eq", " eq"]

    /// Where `name` stands in `text` as words of their own; spaces and hyphens don't matter ("PureVoice", "Hi-Fi").
    private static func occurrences(of name: String, in text: [Character]) -> [Range<Int>] {
        let want = name.lowercased().filter { $0 != " " && $0 != "-" }
        guard let first = want.first else { return [] }
        let word = Array(want)
        var out: [Range<Int>] = []
        for start in text.indices where text[start] == first && (start == 0 || !(text[start - 1].isLetter || text[start - 1].isNumber)) {
            var i = start, k = 0
            while i < text.count, k < word.count {
                if text[i] == word[k] { k += 1 } else if k == 0 || (text[i] != " " && text[i] != "-") { break }
                i += 1
            }
            if k == word.count, i == text.count || !(text[i].isLetter || text[i].isNumber) { out.append(start..<i) }
        }
        return out
    }

    /// Finds the user's preset names in the wish, takes them out of `scan` (their words are no wish) and returns the
    /// one meant as the base, spelled as in `presets`.
    private static func takeNamedPreset(_ presets: [String], from scan: inout [Character]) -> String? {
        var found: (at: Int, name: String)?
        // Longest first, so a name that contains another one wins.
        for name in presets.enumerated().sorted(by: { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }).map(\.element) {
            for r in occurrences(of: name, in: scan) {
                let clauseStart = (scan[..<r.lowerBound].lastIndex(of: ",") ?? -1) + 1
                let before = " " + String(scan[clauseStart..<r.lowerBound])
                let after = String(scan[r.upperBound...]) + ","
                let trimmed = String(before.reversed().drop { $0 == " " }.reversed())
                let isBase = !nameRuledOutBefore.contains { before.contains($0) }
                    && !nameRuledOutAfter.contains { after.hasPrefix($0) }
                    && !nameComparedBefore.contains { trimmed.hasSuffix($0) }
                var end = r.upperBound
                while let s = nameSuffixes.first(where: { String(scan[end...]).hasPrefix($0) }) { end += s.count }
                blank(&scan, r.lowerBound, end)
                if isBase, found == nil || r.lowerBound < found!.at { found = (r.lowerBound, name) }
            }
        }
        return found?.name
    }

    /// `presets`: the preset names of the user's earbuds. A wish that names one ("mir gefällt Pure Voice, aber …") is
    /// a `build` on it, with `base` spelled exactly like in the list.
    /// `assuming`: the answer to `asksDirection`.
    public static func parse(_ input: String, presets: [String] = [], assuming: Direction? = nil) -> Intent {
        let chars = Array(input)
        var scan = Array(input.lowercased())
        let spansReliable = scan.count == chars.count
        if !spansReliable { scan = Array(String(chars).lowercased()) }
        let named = takeNamedPreset(presets, from: &scan)
        let lower = String(scan)

        var mode: Mode = named == nil ? .edit : .build
        var base = named

        if named != nil {
            // Found by its name; the cue phrases below only guess where a name could be.
        } else if let (cue, r) = firstMatch(of: baseCues, in: lower) {
            mode = .build
            let cueStart = lower.distance(from: lower.startIndex, to: r.lowerBound)
            let cueEnd = lower.distance(from: lower.startIndex, to: r.upperBound)
            if cue.contains("preset") || cue.contains("grundlage") || cue.hasPrefix(" als") {
                let left = boundaryBefore(cueStart, in: scan)
                base = trimmedName(String(chars[left..<cueStart]))
                blank(&scan, left, cueEnd)
            } else {
                let right = boundaryAfter(cueEnd, in: scan)
                base = trimmedName(String(chars[cueEnd..<right]))
                blank(&scan, cueStart, right)
            }
        } else if let (_, r) = firstMatch(of: casualBaseCues, in: lower) {
            // Casual "mir gefällt X, aber …": accept X as a base only if it reads like a name, not an EQ wish.
            let cueStart = lower.distance(from: lower.startIndex, to: r.lowerBound)
            let cueEnd = lower.distance(from: lower.startIndex, to: r.upperBound)
            let right = boundaryAfter(cueEnd, in: scan)
            if cueEnd < right, let name = trimmedName(String(chars[cueEnd..<right])), !looksLikeEQVocabulary(name) {
                mode = .build
                base = name
                blank(&scan, cueStart, right)
            }
        }
        let editText = String(scan)

        var boostPos = positions(of: boostCues, in: editText)
        var reducePos = positions(of: reduceCues, in: editText)
        let commas = scan.indices.filter { scan[$0] == "," }
        // "nicht … genug" / "not … enough" (with the subject noun in between, e.g. "nicht präsent genug"): the
        // "enough" word, when a lack-negation sits just before it in the same clause, is a boost cue of its own.
        let enoughPos = positions(of: ["genug", "enough"], in: editText)
        let lackNeg = positions(of: ["nicht", "not ", "kaum", "zu wenig", "wenig"], in: editText)
        for ep in enoughPos where lackNeg.contains(where: { np in
            np < ep && ep - np <= 24 && !commas.contains { $0 > np && $0 < ep }
        }) {
            boostPos.append(ep)
        }
        var boostSpans = ranges(of: boostCues, in: scan), reduceSpans = ranges(of: reduceCues, in: scan)
        for turn in turnDirections(in: scan, commas: commas) {
            if turn.up { boostPos.append(turn.range.lowerBound); boostSpans.append(turn.range) }
            else { reducePos.append(turn.range.lowerBound); reduceSpans.append(turn.range) }
        }
        // A quality word that sits after an "ohne"/"without" in the same clause is explicitly ruled out, not requested.
        let negationPos = positions(of: negationCues, in: editText)
        // "statt X lieber Y": X (between the cue and the next pivot/comma) is ruled out; Y after the pivot is wanted.
        let substPos = positions(of: substitutionCues, in: editText)
        let pivotPos = positions(of: pivotCues, in: editText)
        let comparisonPos = positions(of: comparisonCues, in: editText)
        func substScopeEnd(_ np: Int) -> Int {
            var end = np + negationWindow
            if let c = commas.filter({ $0 > np }).min() { end = Swift.min(end, c) }
            if let p = pivotPos.filter({ $0 > np }).min() { end = Swift.min(end, p) }
            return end
        }
        func isNegated(_ at: Int) -> Bool {
            if negationPos.contains(where: { np in
                np < at && at - np <= negationWindow && !commas.contains { $0 > np && $0 < at }
            }) { return true }
            if comparisonPos.contains(where: { np in
                np < at && at - np <= comparisonWindow && !commas.contains { $0 > np && $0 < at }
            }) { return true }
            return substPos.contains { np in np < at && at < substScopeEnd(np) }
        }
        // How much, per part of the wish.
        let sizes = findAmounts(in: scan)
        // ", but " is one cut, not two.
        let cuts = Set(positions(of: partCuts, in: editText)).sorted().reduce(into: [Int]()) { list, p in
            if let last = list.last, p - last <= 1 { return }
            list.append(p)
        }
        // "den Bass erhöhen" is not about the "Höhen".
        let nounText = editText.replacingOccurrences(of: "erhöh", with: "erh_h")
        func part(_ p: Int) -> Int { cuts.filter { $0 < p }.count }
        let gentleParts = Set(positions(of: gentleCues, in: editText).map(part))
        let directionParts = Set((boostPos + reducePos).map(part))
        let targetParts = Set(triggers.flatMap { positions(of: $0.phrases, in: nounText) }.map(part))
        /// The amount for the word at `at`: the nearest in its own part, else one said afterwards on its own ("warmer,
        /// but just a little"), else the one before it, unless this part has a direction of its own ("a lot more bass
        /// and less treble": only the bass is a lot).
        func amount(_ at: Int) -> (range: Range<Int>, intensity: Intensity)? {
            let here = part(at)
            func inPart(_ n: Int) -> [(range: Range<Int>, intensity: Intensity)] { sizes.filter { part($0.range.lowerBound) == n } }
            if let own = inPart(here).min(by: { abs($0.range.lowerBound - at) < abs($1.range.lowerBound - at) }) { return own }
            if !targetParts.contains(here + 1), let after = inPart(here + 1).first { return after }
            guard !directionParts.contains(here) else { return nil }
            return sizes.last { part($0.range.lowerBound) < here }
        }
        /// Asked to keep it gentle, unless this part names an amount of its own.
        func isGentle(_ at: Int) -> Bool {
            let here = part(at)
            return gentleParts.contains(here) || (!gentleParts.isEmpty && !sizes.contains { part($0.range.lowerBound) == here })
        }
        /// A direction in the same part counts before a closer one next door ("less bass and mids and treble up").
        func nearby(_ list: [Int], _ at: Int) -> [Int] {
            directionParts.contains(part(at)) ? list.filter { part($0) == part(at) } : list
        }
        let wantsChange = !sizes.isEmpty || !gentleParts.isEmpty || !positions(of: changeWords, in: editText).isEmpty
        var asks: Target?
        let softened = softenCues.contains { editText.contains($0) } && !softenExclude.contains { editText.contains($0) }

        var byTarget: [Target: Edit] = [:]
        var order: [Target] = []
        let voicePos = positions(of: voiceNouns, in: editText), otherPos = positions(of: otherNouns, in: editText)
        /// Whether a word at `at` is about the voice: the nearest noun in its clause is one.
        func aboutVoice(_ at: Int) -> Bool {
            func nearest(_ list: [Int]) -> Int? {
                list.filter { p in !commas.contains { $0 > Swift.min(p, at) && $0 < Swift.max(p, at) } }.map { abs($0 - at) }.min()
            }
            guard let voice = nearest(voicePos) else { return false }
            return voice < nearest(otherPos) ?? .max
        }
        var claimed: [(range: Range<Int>, target: Target)] = []
        for trig in triggers {
            guard byTarget[trig.target] == nil else { continue }
            for phrase in trig.phrases {
                guard var at = index(of: phrase, in: nounText, boundary: trig.wordBoundary) else { continue }
                // "harsh S" is one complaint (sibilance), not harshness as well: a word inside a longer phrase that
                // already counted is taken, only another mention of it still counts.
                if claimed.contains(where: { $0.target != trig.target && $0.range.contains(at) && $0.range.upperBound >= at + phrase.count }) {
                    var open = Array(nounText)
                    for c in claimed { blank(&open, c.range.lowerBound, c.range.upperBound) }
                    guard let next = index(of: phrase, in: String(open), boundary: trig.wordBoundary) else { continue }
                    at = next
                }
                if isNegated(at) { continue }   // "ohne … schrill": ruled out, not an instruction
                let dir: Direction
                if let f = trig.forced {
                    dir = f
                } else if trig.target.fixedReduce {
                    dir = .reduce
                } else {
                    let near = nearestDirection(at: at, boost: nearby(boostPos, at), reduce: nearby(reducePos, at),
                                                window: cueWindow, commas: commas)
                    if trig.requiresCue, near == nil {
                        // Subject noun with no instruction → ignore, or ask when something about it should change.
                        guard wantsChange else { continue }
                        guard let assuming else { asks = asks ?? trig.target; continue }
                        dir = assuming
                    } else {
                        dir = near ?? trig.target.defaultDirection
                    }
                }
                let size = amount(at), gentle = isGentle(at)
                var eff = size?.intensity ?? .moderate
                if gentle, eff != .tiny { eff = .subtle }
                if softened, eff != .tiny { eff = eff == .strong ? .moderate : .subtle }
                var cues: [Span] = []
                if spansReliable {
                    if let size { cues.append(Span(start: size.range.lowerBound, length: size.range.count)) }
                    let word = (dir == .boost ? boostSpans : reduceSpans)
                        .filter { c in abs(c.lowerBound - at) <= cueWindow && !nearby([c.lowerBound], at).isEmpty && !commas.contains { $0 > Swift.min(c.lowerBound, at) && $0 < Swift.max(c.lowerBound, at) } }
                        .min { abs($0.lowerBound - at) < abs($1.lowerBound - at) }
                    // "less harsh": the "less" belongs to it when it stands in the same part of the wish.
                    if let word, trig.forced == nil || part(word.lowerBound) == part(at) { cues.append(wholeWord(word, in: scan)) }
                }
                let span = spansReliable ? wholeWord(at..<(at + phrase.count), in: scan) : nil
                claimed.append((at..<(at + phrase.count), trig.target))
                let target = thinPhrases.contains(phrase) && aboutVoice(at) ? Target.warmth : trig.target
                if byTarget[target] == nil { order.append(target) }
                byTarget[target] = Edit(target: target, direction: dir, intensity: eff, gentle: gentle, span: span, cues: cues)
                break
            }
        }

        let edits = order.compactMap { byTarget[$0] }.sorted { ($0.span?.start ?? .max) < ($1.span?.start ?? .max) }

        // Deliberate "keep X" holds: a subject noun with no edit of its own that sits next to a "leave it alone" cue.
        // They add nothing to the curve; they're shown so the user sees that this part of the wish landed too.
        var holds: [Hold] = []
        let holdPos = positions(of: holdCues, in: editText)
        if !holdPos.isEmpty {
            for trig in triggers where trig.requiresCue {
                guard byTarget[trig.target] == nil, !holds.contains(where: { $0.target == trig.target }) else { continue }
                for phrase in trig.phrases {
                    guard let at = index(of: phrase, in: nounText, boundary: trig.wordBoundary) else { continue }
                    let near = holdPos.filter { hc in
                        abs(hc - at) <= cueWindow && !commas.contains { $0 > Swift.min(hc, at) && $0 < Swift.max(hc, at) }
                    }
                    guard let hc = near.min(by: { abs($0 - at) < abs($1 - at) }) else { continue }
                    let s0 = Swift.min(hc, at), s1 = at + phrase.count
                    holds.append(Hold(target: trig.target, span: spansReliable ? wholeWord(s0..<s1, in: scan) : nil))
                    break
                }
            }
            holds.sort { ($0.span?.start ?? .max) < ($1.span?.start ?? .max) }
        }

        // Only when nothing concrete was recognised: did the user ask for something EQ can't do, or something ambiguous?
        var limitation: Limitation?
        if edits.isEmpty && holds.isEmpty {
            if ambiguousPhrases.contains(where: { editText.contains($0) }) { limitation = .ambiguous }
            else if distortionPhrases.contains(where: { editText.contains($0) }) { limitation = .distortion }
            else if spatialPhrases.contains(where: { editText.contains($0) }) { limitation = .spatial }
            else if volumePhrases.contains(where: { editText.contains($0) }) { limitation = .volume }
        }

        return Intent(mode: mode, base: base, edits: Array(edits.prefix(4)),
                      lowConfidence: edits.isEmpty && holds.isEmpty, limitation: limitation,
                      holds: Array(holds.prefix(4)),
                      asksDirection: edits.isEmpty && holds.isEmpty && limitation == nil ? asks : nil)
    }

    // MARK: - Helpers

    /// Every amount in the text as whole words, the longest where they overlap, in reading order.
    private static func findAmounts(in text: [Character]) -> [(range: Range<Int>, intensity: Intensity)] {
        var out: [(range: Range<Int>, intensity: Intensity)] = []
        for (phrase, intensity) in amounts where phrase.count <= text.count {
            for at in 0...(text.count - phrase.count) where text[at] == phrase[0] {
                let r = at..<(at + phrase.count)
                guard at == 0 || !text[at - 1].isLetter, r.upperBound == text.count || !text[r.upperBound].isLetter,
                      text[r].elementsEqual(phrase), !out.contains(where: { $0.range.overlaps(r) }) else { continue }
                out.append((r, intensity))
            }
        }
        return out.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// "turn … up", "dreh … runter": where the up or down stands, within a short reach after the verb.
    private static func turnDirections(in text: [Character], commas: [Int]) -> [(range: Range<Int>, up: Bool)] {
        var words: [(range: Range<Int>, text: String)] = [], start: Int?
        for i in 0...text.count {
            if i < text.count, text[i].isLetter { start = start ?? i } else if let s = start {
                words.append((s..<i, String(text[s..<i]))); start = nil
            }
        }
        var out: [(range: Range<Int>, up: Bool)] = []
        for (i, word) in words.enumerated() where turnVerbs.contains(where: { word.text.hasPrefix($0) }) {
            for next in words[(i + 1)...].prefix(6) {
                if commas.contains(where: { $0 > word.range.lowerBound && $0 < next.range.lowerBound }) { break }
                if turnUp.contains(next.text) { out.append((next.range, true)); break }
                if turnDown.contains(next.text) { out.append((next.range, false)); break }
            }
        }
        return out
    }

    private static func ranges(of needles: [String], in text: [Character]) -> [Range<Int>] {
        let joined = String(text)
        return needles.flatMap { n in positions(of: [n], in: joined).map { $0..<($0 + n.count) } }
    }

    /// A match can be part of a word ("reduzier", "vocal" in "vocals"): the whole word is highlighted.
    private static func wholeWord(_ r: Range<Int>, in text: [Character]) -> Span {
        var lo = r.lowerBound, hi = Swift.min(r.upperBound, text.count)
        while lo < hi, !text[lo].isLetter { lo += 1 }
        while hi > lo, !text[hi - 1].isLetter { hi -= 1 }
        while lo > 0, text[lo - 1].isLetter { lo -= 1 }
        while hi < text.count, text[hi].isLetter { hi += 1 }
        return Span(start: lo, length: hi - lo)
    }

    private static func firstIndex(of phrase: String, in text: String) -> Int? {
        guard let r = text.range(of: phrase) else { return nil }
        return text.distance(from: text.startIndex, to: r.lowerBound)
    }

    /// Like `firstIndex`, but when `boundary` is set the match must be followed by a non-letter (or the end),
    /// so a bare "s" reference matches "das S" but not "the Sound".
    private static func index(of phrase: String, in text: String, boundary: Bool) -> Int? {
        // A phrase that starts with a space means "a word of its own"; the start of the text counts too.
        if phrase.hasPrefix(" "), index(of: String(phrase.dropFirst()), in: String(text.prefix(phrase.count)), boundary: boundary) == 0 { return 0 }
        if !boundary { return firstIndex(of: phrase, in: text) }
        var from = text.startIndex
        while let r = text.range(of: phrase, range: from..<text.endIndex) {
            if r.upperBound == text.endIndex || !text[r.upperBound].isLetter {
                return text.distance(from: text.startIndex, to: r.lowerBound)
            }
            from = text.index(after: r.lowerBound)
        }
        return nil
    }

    private static func firstMatch(of needles: [String], in text: String) -> (String, Range<String.Index>)? {
        var best: (String, Range<String.Index>)?
        for n in needles {
            if let r = text.range(of: n), best == nil || r.lowerBound < best!.1.lowerBound { best = (n, r) }
        }
        return best
    }

    private static func positions(of needles: [String], in text: String) -> [Int] {
        var out: [Int] = []
        for n in needles {
            var from = text.startIndex
            while let r = text.range(of: n, range: from..<text.endIndex) {
                out.append(text.distance(from: text.startIndex, to: r.lowerBound))
                from = r.upperBound
            }
        }
        return out
    }

    /// Nearest cue to `at` within `window` and in the same clause (no comma between them); nil if none qualifies.
    /// Clause scoping stops "zu viel Bass, zu wenig Höhen" from pulling the bass edit toward the höhen cue.
    private static func nearestDirection(at: Int, boost: [Int], reduce: [Int], window: Int, commas: [Int]) -> Direction? {
        func sameClause(_ p: Int) -> Bool { !commas.contains { $0 > Swift.min(p, at) && $0 < Swift.max(p, at) } }
        let b = boost.filter(sameClause).map { abs($0 - at) }.min()
        let r = reduce.filter(sameClause).map { abs($0 - at) }.min()
        let bb = (b != nil && b! <= window) ? b : nil
        let rr = (r != nil && r! <= window) ? r : nil
        switch (bb, rr) {
        case let (.some(x), .some(y)): return x <= y ? .boost : .reduce
        case (.some, nil): return .boost
        case (nil, .some): return .reduce
        default: return nil
        }
    }

    private static func blank(_ s: inout [Character], _ from: Int, _ to: Int) {
        for i in max(0, from)..<min(s.count, to) { s[i] = " " }
    }

    private static func boundaryBefore(_ i: Int, in s: [Character]) -> Int {
        var j = i
        while j > 0, s[j - 1] != "," { j -= 1 }
        return j
    }
    private static func boundaryAfter(_ i: Int, in s: [Character]) -> Int {
        let text = String(s[min(i, s.count)...])
        var end = s.count
        for stop in [",", " aber ", " jedoch", " nur ", " und ", " dann ", " mit ",
                     " ganz ", " gut", " echt", " wirklich", " ziemlich", " total ", " voll ",
                     " sehr ", " recht ", " eigentlich", " schon "] {
            if let r = text.range(of: stop) {
                end = min(end, i + text.distance(from: text.startIndex, to: r.lowerBound))
            }
        }
        return end
    }

    private static func trimmedName(_ s: String) -> String? {
        var t = s.trimmingCharacters(in: CharacterSet(charactersIn: " \t,.-"))
        for lead in ["nimm den ", "nimm ", "den ", "das ", "der "] where t.lowercased().hasPrefix(lead) {
            t = String(t.dropFirst(lead.count))
        }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " \t,.-"))
        return t.isEmpty ? nil : t
    }

    /// True if a candidate "base name" actually contains EQ vocabulary — then it is an edit wish, not a preset name.
    private static func looksLikeEQVocabulary(_ s: String) -> Bool {
        let low = s.lowercased()
        let tokens = boostCues + reduceCues + ["bass", "höhen", "höhe", "treble", "vocal", "stimm", "mitten",
                     "wärme", "warm", "luft", "glanz", "nasal", "matsch", "dröhn", "dumpf", "schrill", "hell",
                     "dünn", "präsen", "zisch"]
        return tokens.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty && low.contains($0) }
    }
}

// MARK: - Suggested curve (Intent → bands)

public extension EQTuner.Edit {
    /// Suggested gain in dB — sign from direction, magnitude from intensity (tiny ~1.5, subtle ~2.5, moderate ~4, strong ~6).
    /// The app places this at the target's frequency and fits it over the base; nothing is sent from here.
    var gainDB: Double {
        let magnitude: Double = switch intensity { case .tiny: 1.5; case .subtle: 2.5; case .moderate: 4; case .strong: 6 }
        // A broad (low-Q) band colours a wide range, so the same dB feels much bigger there than on a narrow notch.
        // Scale broad targets down (to ~0.78×), leaving narrow ones (Q ≳ 1.4, e.g. sibilance/harsh) at full strength.
        let breadth = max(0.78, min(1.0, (target.q / 1.4).squareRoot()))
        let scaled = (magnitude * breadth * 10).rounded() / 10
        return direction == .reduce ? -scaled : scaled
    }
    /// Suggested Q — the target's own Q, widened when the user asked to keep it gentle.
    var qValue: Double { gentle ? target.q / 1.6 : target.q }
}

public extension EQTuner.Intent {
    /// One peaking band per edit, at the target's centre and Q with the suggested gain: a starting curve the app can
    /// preview and (over a base preset) fit for the live `0x0E03` command. Empty for a low-confidence/limitation wish.
    var suggestedBands: [PEQBand] {
        edits.map { PEQBand(frequency: $0.target.centerHz, gain: $0.gainDB, q: $0.qValue) }
    }
}
