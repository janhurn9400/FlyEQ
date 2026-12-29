import Foundation
import RaceKit

/// Which engine produced an interpretation — drives the result badge.
public enum TunerEngine: Sendable, Equatable {
    case lexicon    // RaceKit's deterministic keyword engine — the primary, authoritative path
    case onDevice   // Apple Foundation Models — only a focused gap-filler for phrasings the lexicon can't parse
}

public struct TunerResult: Sendable, Equatable {
    public let intent: EQTuner.Intent
    public let engine: TunerEngine
    public init(intent: EQTuner.Intent, engine: TunerEngine) { self.intent = intent; self.engine = engine }
}

/// Turns a plain-language wish into an `EQTuner.Intent`, **lexicon-first**.
///
/// An automated on-device check (69 graded sentences) showed Apple's ~3B model flips boost/reduce on ~20 % of
/// cases and dumps cuts on every band for vague input — clearly worse than the deterministic lexicon, which passes
/// them all. So the lexicon is authoritative: whenever it recognises an edit, that result is used and the model is
/// never consulted. The model only runs for wishes the lexicon cannot parse at all, and even then its answer is
/// accepted only when it is focused (not vague, at most `maxModelEdits` edits), so a "panic dump" can't reach the
/// buds. Either way the result goes through the same preview/confirm path; nothing is written here.
public enum EQTunerService {
    /// Whether the on-device model is available to assist with unknown phrasings (for the entry badge).
    public static var modelAssists: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26, macOS 26, *) { return EQTunerModel.isAvailable }
        #endif
        return false
    }

    /// More edits than this from the model means it "panicked" and cut everything — distrust and stay low-confidence.
    private static let maxModelEdits = 2

    public static func interpret(_ text: String, presets: [String] = [], assuming: EQTuner.Direction? = nil) async -> TunerResult {
        let lex = EQTuner.parse(text, presets: presets, assuming: assuming)
        // The lexicon leads: if it is confident, that is the answer. The model never gets to override it.
        if !lex.lowConfidence { return TunerResult(intent: lex, engine: .lexicon) }

        // The lexicon recognised something EQ can't do (soundstage/volume) or a genuinely ambiguous word. Explain
        // that honestly instead of letting the model invent a curve for it.
        // The same when only the direction is missing: the user is asked, not the model.
        if lex.limitation != nil || lex.asksDirection != nil { return TunerResult(intent: lex, engine: .lexicon) }

        #if canImport(FoundationModels)
        if #available(iOS 26, macOS 26, *), EQTunerModel.isAvailable {
            if let m = try? await EQTunerModel.interpret(text),
               !m.lowConfidence, !m.edits.isEmpty, m.edits.count <= maxModelEdits {
                var intent = m
                // The base is a name from a list: what the lexicon found counts, the model never picks one.
                intent.mode = lex.mode
                intent.base = lex.base
                return TunerResult(intent: intent, engine: .onDevice)
            }
        }
        #endif
        // Lexicon found nothing and the model is unavailable or gave something untrustworthy → ask to rephrase.
        return TunerResult(intent: lex, engine: .lexicon)
    }
}
