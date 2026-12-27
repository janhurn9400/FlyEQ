import Foundation
import Observation
import RaceKit

/// "Find my sound": the user's own music plays, FlyEQ plays two variants of the factory tuning that plays now (A and
/// B, equally loud, sides random) and asks which sounds better. `PreferenceSearch` picks the pairs; the result is a
/// graphic EQ from three controls (bass, vocals, treble: `SoundAxes`) on that factory tuning. The hearing compensation stays on top the whole time,
/// so the variants sound the way the EQ will. Everything is sent live (`0x0E03`, approved); nothing is written to the
/// earbuds, and Cancel or Discard plays what played before.
@MainActor
@Observable
final class SoundFinder {
    enum Phase: Equatable { case intro, running, result }
    enum Side: Equatable { case a, b }

    let model: AppModel
    /// The factory tuning the variants (and the result) build on: the one that plays now.
    let base: EQPreset
    private(set) var phase = Phase.intro
    private(set) var search = PreferenceSearch(sides: (0..<PreferenceSearch.maxComparisons).map { _ in Bool.random() })
    /// The side that plays now.
    private(set) var playing: Side?
    /// Both sides must be heard before answering.
    private(set) var heard: Set<Side> = []
    /// The result, adjustable on the result page.
    private(set) var tone: [Double] = [0, 0, 0]
    /// Result page: the factory tuning plays for comparison.
    private(set) var comparing = false
    /// The blind final check (found sound against the factory tuning), after the search when it found a preference.
    private(set) var confirmation: BlindConfirmation?
    private var previousEQ: AppModel.EQChoice?

    init(model: AppModel) {
        self.model = model
        base = model.hearingTestBase
    }

    var canStart: Bool { model.canUseHearing && model.stockCurves[base] != nil && !model.isBusyWithEarbuds }
    var canAnswer: Bool { heard.count == 2 }
    /// The blind final check is playing: found sound against factory tuning.
    var isFinal: Bool { confirmation.map { !$0.isFinished } ?? false }
    private var answered: Int { search.answered + (confirmation?.round ?? 0) }
    var comparison: Int { answered + 1 }
    /// Upper bound, the final check included (it only runs when the search found a preference).
    var maxComparisons: Int {
        if let confirmation { return answered + confirmation.remainingAtMost }
        return answered + search.remainingAtMost + BlindConfirmation.rounds
    }
    var progress: Double { Double(answered) / Double(max(maxComparisons, 1)) }
    var isCheck: Bool { !isFinal && search.current?.isCheck == true }
    /// The control the current pair is about (0 bass, 1 vocals, 2 treble): the passage should have it.
    var axis: Int? { isFinal ? nil : search.current?.axis }
    /// "Hard to hear right now" is still possible for this pair (once per control, not for the checks).
    var canSkip: Bool { !isFinal && search.canSkip }
    /// How the blind final check ended; nil when it did not run.
    var verdict: BlindConfirmation.Verdict? { confirmation?.verdict }
    var isFlat: Bool { tone.allSatisfy { $0 == 0 } }
    /// Some preference changed when its pair played again (that control was softened).
    var hadInconsistency: Bool { search.checks.contains(false) }

    // MARK: Flow

    func start() {
        guard phase == .intro, canStart else { return }
        previousEQ = model.eqChoice
        phase = .running
        play(.a)
    }

    /// Plays side A or B of the current pair.
    func play(_ side: Side) {
        if let confirmation, isFinal {
            playing = side
            heard.insert(side)
            let found = (side == .a) == confirmation.currentFoundOnA
            let trims = Self.trims(search.tone, [0, 0, 0])
            play(search.tone, [0, 0, 0], first: found, trims)
            return
        }
        guard let pair = search.current else { return }
        playing = side
        heard.insert(side)
        let firstOnA = !pair.swapped
        let trims = Self.trims(pair.first, pair.second)
        let isFirst = (side == .a) == firstOnA
        play(pair.first, pair.second, first: isFirst, trims)
    }

    /// One side of a comparison, level with the other one.
    private func play(_ a: [Double], _ b: [Double], first: Bool, _ trims: (first: Double, second: Double)) {
        model.previewSound(first ? a : b, base: base, trim: first ? trims.first : trims.second,
                           other: first ? (b, trims.second) : (a, trims.first))
    }

    /// The answer for the current pair; nil: no difference.
    func choose(_ side: Side?) {
        guard canAnswer else { return }
        if var confirmation, isFinal {
            let choice: BlindConfirmation.Choice = switch side {
            case nil: .same
            case let s?: (s == .a) == confirmation.currentFoundOnA ? .found : .factory
            }
            confirmation.answer(choice)
            self.confirmation = confirmation
            return next()
        }
        guard let pair = search.current else { return }
        let choice: PreferenceSearch.Choice = switch side {
        case nil: .same
        case let s?: (s == .a) == !pair.swapped ? .first : .second
        }
        search.answer(choice)
        next()
    }

    /// The passage playing does not show this control: the pair comes again later. Needs no listening first.
    func skip() {
        guard search.current != nil, canSkip else { return }
        search.answer(.skip)
        next()
    }

    /// Takes the last answer back.
    func back() {
        if var confirmation {
            if confirmation.round > 0 {
                confirmation.undo()
                self.confirmation = confirmation
            } else {
                self.confirmation = nil
                search.undo()
            }
        } else {
            guard search.answered > 0 else { return }
            search.undo()
        }
        phase = .running
        next()
    }

    private func next() {
        heard = []
        playing = nil
        if search.isFinished, confirmation == nil, search.tone.contains(where: { $0 != 0 }) {
            // A preference was found: confirm it blind against the factory tuning before the result.
            confirmation = BlindConfirmation(foundOnA: (0..<BlindConfirmation.rounds).map { _ in Bool.random() })
        }
        if search.isFinished, !isFinal {
            tone = search.tone
            comparing = false
            phase = .result
            playResult()
        } else {
            play(.a)
        }
    }

    static func make(_ model: AppModel) -> SoundFinder {
        let finder = SoundFinder(model: model)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-soundFinderResult") { finder.runSample() }
        #endif
        return finder
    }

    #if DEBUG
    /// Debug (`-soundFinderResult`, screenshots): answers every pair for a little more bass and treble.
    func runSample() {
        start()
        while phase == .running, let pair = search.current {
            play(.b)
            let likesFirst = pair.first[0] + pair.first[2] >= pair.second[0] + pair.second[2]
            choose(likesFirst == !pair.swapped ? .a : .b)
        }
        while phase == .running, isFinal {
            // The found sound wins the final check.
            play(.b)
            choose(confirmation!.currentFoundOnA ? .a : .b)
        }
    }
    #endif

    // MARK: Result

    /// Fine-tuning on the result page (the tone drop).
    func adjust(_ tone: [Double]) {
        self.tone = tone.map { min(max($0, ToneEQ.range.lowerBound), ToneEQ.range.upperBound) }
        comparing = false
        playResult()
    }

    /// Result page: the factory tuning or the found sound, equally loud.
    func compare(factory: Bool) {
        comparing = factory
        playResult()
    }

    private func playResult() {
        let trims = Self.trims(tone, [0, 0, 0])
        play(tone, [0, 0, 0], first: !comparing, trims)
    }

    /// Saves the result as a new EQ and plays it.
    func save() {
        model.addFoundEQ(tone: tone, base: base, chosen: search.tone)
    }

    /// Cancel or Discard: what played before.
    func cancel() {
        guard phase != .intro else { return }  // nothing played yet, a preview elsewhere goes on
        model.endPreview()
        model.restore(previousEQ)
    }

    /// Extra master gain for each tone setting so both play at the level of the quieter one.
    private static func trims(_ a: [Double], _ b: [Double]) -> (first: Double, second: Double) {
        PreferenceSearch.levelTrims(firstDB: AirohaPEQ.responseDB(SoundAxes.bands(a), at: PEQFit.grid),
                                    secondDB: AirohaPEQ.responseDB(SoundAxes.bands(b), at: PEQFit.grid))
    }

    /// Opens "Find my sound" (iPhone: sheet from the root view; Mac: its own window). `after`: wait for another
    /// sheet to close first.
    /// `from`: the `zoomSource` the sheet grows out of (iPhone).
    static func open(_ model: AppModel, from source: String? = nil, after delay: Duration = .zero) {
        Task { @MainActor in
            if delay > .zero { try? await Task.sleep(for: delay) }
            #if os(iOS)
            model.sheetSource = source
            model.soundFinderOpen = true
            #else
            MenuBarController.shared?.showSoundFinder()
            #endif
        }
    }
}
