import Foundation
import RaceKit

/// Which engine produced an interpretation — drives the entry badge ("On-Device AI" vs "Basis / keywords").
public enum TunerEngine: Sendable, Equatable {
    case onDevice   // Apple Foundation Models (system LLM)
    case lexicon    // RaceKit's deterministic keyword engine (always available, the safe fallback)
}

public struct TunerResult: Sendable, Equatable {
    public let intent: EQTuner.Intent
    public let engine: TunerEngine
    public init(intent: EQTuner.Intent, engine: TunerEngine) { self.intent = intent; self.engine = engine }
}

/// Turns a plain-language wish into an `EQTuner.Intent`, preferring Apple's on-device model (Foundation Models)
/// and falling back to RaceKit's lexicon. The on-device model ships with the OS (we bundle no weights); when
/// Apple Intelligence is off or the device is ineligible, the lexicon runs instead. Either way the result is the
/// same `Intent`, which flows through one preview/confirm path — nothing is written to the buds here.
public enum EQTunerService {
    /// Which engine will run right now — for the badge shown before the user types anything.
    public static var availableEngine: TunerEngine {
        #if canImport(FoundationModels)
        if #available(iOS 26, macOS 26, *), EQTunerModel.isAvailable { return .onDevice }
        #endif
        return .lexicon
    }

    /// Interpret one wish. Tries the on-device model when available; on any failure or timeout it falls back to
    /// the lexicon and reports `.lexicon` honestly (the badge then reflects what actually produced the result).
    public static func interpret(_ text: String) async -> TunerResult {
        #if canImport(FoundationModels)
        if #available(iOS 26, macOS 26, *), EQTunerModel.isAvailable {
            if let intent = try? await EQTunerModel.interpret(text) {
                return TunerResult(intent: intent, engine: .onDevice)
            }
        }
        #endif
        return TunerResult(intent: EQTuner.parse(text), engine: .lexicon)
    }
}
