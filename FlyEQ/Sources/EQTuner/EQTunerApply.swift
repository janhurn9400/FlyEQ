import Foundation
import RaceKit

/// Turns a recognised `EQTuner.Intent` into a concrete, previewable `CustomEQ` — the bridge between the recognition
/// layer and the existing apply path (`AppModel.send` → `0x0E03`). Pure value logic: nothing is saved or sent here,
/// and no new RACE command is introduced; the resulting curve rides the same approved live path as any custom EQ.
extension EQPreset {
    /// Best factory preset for a spoken base name ("electric sound" → .electricSound). Nil if nothing matches, so the
    /// caller can fall back to the base that is already playing.
    static func matching(_ spoken: String) -> EQPreset? {
        let low = spoken.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !low.isEmpty else { return nil }
        if let exact = allCases.first(where: { $0.displayName.lowercased() == low }) { return exact }
        return allCases.first { low.contains($0.displayName.lowercased()) || $0.displayName.lowercased().contains(low) }
    }
}

extension CustomEQ {
    /// A previewable curve from a Tuner intent:
    /// - `build`: a new parametric curve on the named base (fuzzy-matched, else `currentBase`).
    /// - `edit`: the current curve with the suggested bands added (so the wish tweaks what plays now).
    /// Returns nil when the intent mapped to no edits (low confidence or a limitation like soundstage).
    static func fromTuner(_ intent: EQTuner.Intent, current: CustomEQ?, currentBase: EQPreset, name: String) -> CustomEQ? {
        let add = intent.suggestedBands
        guard !add.isEmpty else { return nil }
        switch intent.mode {
        case .build:
            let base = intent.base.flatMap { EQPreset.matching($0) } ?? currentBase
            return CustomEQ(name: name, bands: add, mode: .parametric, base: base)
        case .edit:
            if let current {
                var eq = current
                eq.bands = current.bands + add
                eq.mode = .parametric
                return eq
            }
            return CustomEQ(name: name, bands: add, mode: .parametric, base: currentBase)
        }
    }
}
