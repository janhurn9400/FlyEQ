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
    - presence: vocal clarity and upper-mid harshness (~2-4 kHz); covers vocals too forward/harsh AND recessed/buried/distant vocals
    - sibilance: harsh "S"/"sch" sounds (~6-8 kHz)
    - air: treble / brightness; "dull"/"dumpf"/"muffled"/"veiled" vs "too bright"/"grell"/"harsh highs"
    - warmth: overall warm vs cold/clinical/digital

    For each distinct wish output one edit with:
    - direction: "reduce" (turn it down) or "boost" (turn it up)
    - intensity: "subtle", "moderate" or "strong"
    - gentle: true if they ask to keep it natural / not overdone

    Guidance:
    - A sentence can contain several wishes → several edits. "too much bass" → bass reduce. "mehr Wärme" → warmth boost.
    - "recessed / buried / distant / zurückgenommen vocals" → presence BOOST. "harsh / shrill / schrill vocals" → presence REDUCE.
    - "dumpf / muffled / dull / veiled" → air BOOST. "too bright / grell / harsh highs / höhenbetont" → air REDUCE.
    - NEVER invent or output frequencies or dB numbers.
    - If the wish is ONLY numbers/dB (e.g. "cut 3 dB at 3 kHz"), pure jargon ("scooped mids"), or too vague
      ("sounds cheap", "I don't like it"), set lowConfidence=true and leave edits empty — do not guess.
    - Do not guess a direction you are unsure of; prefer lowConfidence over a wrong guess.
    - mode is "build" only if the user names a base preset to start from (e.g. "Flat als Basis"), else "edit".
    """

    // @Generable mirror of EQTuner.Intent. Guided generation forces the model to fill exactly this shape, and the
    // enums constrain it to our vocabulary — no free-text targets, no invalid directions.
    @Generable
    enum GTarget: String { case sibilance, presence, nasal, boxy, mud, boom, bass, air, warmth }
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
