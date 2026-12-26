#if canImport(FoundationModels)
import Foundation
import FoundationModels
import RaceKit

/// On-device interpretation via Apple's Foundation Models — the same system LLM that powers Apple Intelligence,
/// shared from the OS (we ship no weights). It only ever fills an `EQTuner.Intent`; that then goes through the
/// same preview/confirm + PEQ fit + OutgoingGuard as the lexicon path, so the model can't emit anything unsafe —
/// it only picks target/direction/intensity from a fixed vocabulary.
@available(iOS 26, macOS 26, *)
enum EQTunerModel {
    /// Whether the system model is ready right now (device eligible + Apple Intelligence on + model downloaded).
    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    static func interpret(_ text: String) async throws -> EQTuner.Intent {
        let session = LanguageModelSession(instructions: Self.instructions)
        let response = try await session.respond(to: text, generating: GeneratedIntent.self)
        return EQTuner.Intent(response.content)
    }

    private static let instructions = """
    You convert a listener's everyday description of how their earbuds sound into structured EQ edits.
    The user may write in German or English, casually. Map their wish onto this fixed set of targets only:

    - bass: overall low-end weight (sub/bass)
    - boom: boomy, droning, one-note low end
    - mud: muddy / "matschig" low-mids
    - boxy: boxy / hollow lower-mids
    - nasal: nasal / honky mids
    - presence: vocal/mids clarity and upper-mid character (~2-4 kHz) — also "Mitten"/"mids"
    - sibilance: harsh "S"/"sch" sounds (~6-8 kHz)
    - air: treble / brightness
    - warmth: overall warm vs cold/clinical/digital

    DIRECTION is the most important rule, and the easiest to get wrong. A word that names a FAULT in a region is a
    complaint to turn that region DOWN. Never flip a complaint into a boost.
    - "harsh", "schrill", "shrill", "piercing", "aggressive", "zu scharf", "zu hart", "sticht", "spitz", "glasig"
      → harsh REDUCE (a narrow edge around 3–4 kHz; "vocals too harsh" is harsh REDUCE, NEVER a boost).
    - "too forward", "shouty", "too present", "zu präsent", "nach vorne" (the whole voice too upfront) → presence REDUCE.
    - "sibilant", "zischelt", the "S" too sharp → sibilance REDUCE.
    - "boomy"/"dröhnt" → boom REDUCE. "muddy"/"matschig" → mud REDUCE. "nasal" → nasal REDUCE. "boxy"/"hohl" → boxy REDUCE.
    - "too bright", "grell", "zu hell", "harsh highs", "höhenbetont" → air REDUCE.
    - "too much bass", "zu viel bass", "bassy", "basslastig" → bass REDUCE.
    - "too warm" → warmth REDUCE.
    Turn a region UP only when the user asks for MORE of it or says it is LACKING / missing / hidden:
    - "vocals recessed / buried / distant / unclear / too quiet", "bring vocals out", "make vocals clearer / präsenter",
      "vocals/mids/Mitten don't come through / kommen nicht durch / gehen unter" → presence BOOST.
    - "needs more bass", "zu wenig bass", "thin", "dünn", "no bass", "kein Bass", "lacks punch", "no punch",
      "mehr Druck", "weak/underwhelming bass" → bass BOOST. ("bass-heavy", "bassbetont", "dominanter Bass" → bass REDUCE.)
    - EXCEPTION: a thin VOICE ("vocals/Stimmen zu dünn") lacks body, not bass → warmth BOOST.
    - "dull", "dumpf", "muffled", "veiled", "verhangen", "too dark", "zu dunkel" → air BOOST.
    - "cold", "clinical", "steril", "needs more warmth", "wärmer" → warmth BOOST.
    - "more body", "fuller", "fullness", "voller", "mehr fülle", "more substance" → warmth BOOST (low-mid body).
      (These are exactly what to type after a "blechern = thin" hint; keep "keep the bass" as NO bass change.)

    SEPARATION / CLARITY: "congested", "verschmiert", "nicht getrennt", "zu wenig räumlich" (elements blur together)
    is a low-mid muddiness problem → mud REDUCE. "more detail", "mehr Details", "detaillierter" → presence BOOST.

    THINGS EQ CANNOT DO — set lowConfidence=true and leave edits EMPTY; do NOT map them onto any band:
    - soundstage / stereo width / imaging / "Bühne" / "breiter" / "mehr Raum" — spatial, not tonal.
    - overall loudness / "lauter insgesamt" — that is volume, not tone.
    - distortion / clipping / "verzerrt" / "übersteuert" — that is the source or the volume, not something EQ cleans up.
    AMBIGUOUS words (two opposite readings) — also lowConfidence=true, edits EMPTY, do NOT guess:
    - "blechern" / "tinny" / "metallic" can mean thin (lacking body) OR harsh (too much upper-mid). Don't pick one.

    intensity: "subtle", "moderate" or "strong" — from words like "a little"/"etwas"/"ein bisschen" (subtle) vs
    "way too"/"viel zu"/"extrem" (strong); otherwise "moderate".
    gentle: set true ONLY if the user explicitly asks to keep it gentle/natural/not overdone ("sanft", "dezent",
    "ohne zu übertreiben", "not too much", "keep it natural"). Words like "teilweise"/"partly"/"a bit" are NOT gentle.
    Default gentle to false.

    A sentence can contain several wishes → several edits (e.g. "vocals zu schrill, vor allem das S" → harsh
    REDUCE + sibilance REDUCE).

    mode is "build" when the user names a base preset to start from — explicitly ("Flat als Basis") OR casually
    ("mir gefällt Electric Sound, aber …", "I like X but …"); put the preset's name in base. Otherwise "edit".

    NEVER invent or output frequencies or dB numbers. If the wish is ONLY numbers/dB (e.g. "cut 3 dB at 3 kHz"),
    pure jargon ("scooped mids"), or too vague ("sounds cheap", "I don't like it"), set lowConfidence=true and leave
    edits empty — do not guess. Prefer lowConfidence over a wrong guess.
    """

    // @Generable mirror of EQTuner.Intent. Guided generation forces the model to fill exactly this shape, and the
    // enums constrain it to our vocabulary — no free-text targets, no invalid directions.
    @Generable
    enum GTarget: String { case sibilance, presence, harsh, nasal, boxy, mud, boom, bass, air, warmth }
    @Generable
    enum GDirection: String { case reduce, boost }
    @Generable
    enum GIntensity: String { case subtle, moderate, strong }
    @Generable
    enum GMode: String { case edit, build }

    @Generable
    struct GEdit {
        @Guide(description: "Which perceptual region to change.")
        var target: GTarget
        @Guide(description: "reduce = turn it down, boost = turn it up.")
        var direction: GDirection
        @Guide(description: "How far to move it: subtle, moderate or strong.")
        var intensity: GIntensity
        @Guide(description: "true if the user asked to keep it gentle / natural / not overdone.")
        var gentle: Bool
    }

    @Generable
    struct GeneratedIntent {
        @Guide(description: "edit = adjust the current sound; build = start from a named base preset.")
        var mode: GMode
        @Guide(description: "Name of the base preset for build mode; empty string otherwise.")
        var base: String
        @Guide(description: "One entry per distinct change requested. Empty when the wish is too vague to map.")
        var edits: [GEdit]
        @Guide(description: "true when the wish is too vague or number-only to map confidently (then leave edits empty).")
        var lowConfidence: Bool
    }
}

@available(iOS 26, macOS 26, *)
extension EQTuner.Intent {
    /// Map the model's guided-generation output onto RaceKit's shared `Intent` (the same type the lexicon returns),
    /// so both engines feed one preview/confirm path.
    init(_ g: EQTunerModel.GeneratedIntent) {
        let mode: EQTuner.Mode = (g.mode == .build) ? .build : .edit
        let edits: [EQTuner.Edit] = g.edits.compactMap { e in
            guard let t = EQTuner.Target(rawValue: e.target.rawValue),
                  let d = EQTuner.Direction(rawValue: e.direction.rawValue),
                  let i = EQTuner.Intensity(rawValue: e.intensity.rawValue) else { return nil }
            return EQTuner.Edit(target: t, direction: d, intensity: i, gentle: e.gentle, span: nil)
        }
        let base = g.base.trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(mode: mode,
                  base: base.isEmpty ? nil : base,
                  edits: edits,
                  lowConfidence: g.lowConfidence || edits.isEmpty)
    }
}
#endif
