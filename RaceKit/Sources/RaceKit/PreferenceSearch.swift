import Foundation

/// "Find my sound": a short A/B search over the three tone controls (bass, vocals, treble, ±6 dB; the app maps them to a curve) while the user's
/// own music plays. Pure logic; the app plays each pair through the approved live curve (`0x0E03`) and turns the
/// result into a basic-mode custom EQ on the active factory tuning (the hearing compensation stays on top).
///
/// Every comparison puts the current setting (`Pair.first`) against one change (`Pair.second`), so a step is only
/// taken when it sounds better than what is playing. (Comparing two changes, −3 against +3 dB, made people flee an
/// overdone side: on a bassy factory tuning +3 dB sounded far too much, −3 won, and −3 against −6 then drove the
/// bass down to −6 although neither was wanted.)
///
/// The first step of each direction is a full 6 dB, so A and B clearly differ (3 dB steps were too close to hear,
/// especially after level matching, and most searches ended with no preference). Per control, at most four
/// comparisons, interleaved over the controls so no single one is judged for long:
/// 1. Up: 0 against +6 dB. +6 wins: go to 6, then refine. "No difference": the control stays at 0.
/// 2. Only when 0 won: 0 against +3 dB (+6 may just have been too much). +3 wins: 3, done.
/// 3. Otherwise: 0 against −6 dB. −6 wins: go to −6, then refine. "No difference": stays at 0.
/// 4. Only when 0 won: 0 against −3 dB. −3 wins: −3. Otherwise 0.
/// Refine: 6 against 3 dB in the chosen direction. 3 wins: 3. 6 wins or "no difference": 6.
///
/// "Hard to hear right now" (`skip`, once per control): the passage playing may not show that control (a quiet part
/// and a bass comparison). The comparison is set aside, the other controls go first, and it comes again later
/// unchanged. A second skip of the same control counts as "no difference".
///
/// Then up to two consistency checks: the first two comparisons that moved a control away from 0 are played again,
/// exactly as before but with the sides swapped. A different answer means that preference was not reliable, and the
/// control is halved toward 0.
///
/// The two sides must play equally loud (louder tends to win); `levelTrims` gives the extra master gain for that.
public struct PreferenceSearch: Sendable, Equatable {
    public enum Choice: String, Sendable, Codable, Equatable {
        /// `Pair.first` (the current setting) sounds better.
        case first
        /// `Pair.second` (the change) sounds better.
        case second
        /// No audible difference, or no preference.
        case same
        /// Cannot tell with what plays right now: ask again later (once per control, then it counts as `same`).
        case skip
    }

    /// One comparison. `first` is the current tone setting, `second` the change to try (bass, vocals, treble in dB).
    /// When `swapped`, side A plays `second` and side B plays `first`.
    public struct Pair: Sendable, Equatable {
        public let axis: Int
        public let first: [Double]
        public let second: [Double]
        public let isCheck: Bool
        public let swapped: Bool
    }

    public static let axes = 3
    public static let range: ClosedRange<Double> = -6...6
    /// Consistency checks at the end.
    public static let checkCount = 2
    /// How often each control's comparison may be set aside.
    public static let skipsPerAxis = 1
    /// Most comparisons a search can take: four per control, the skips, plus the checks.
    public static let maxComparisons = (4 + skipsPerAxis) * axes + checkCount

    private enum Stage: Sendable, Equatable {
        /// 0 against ±6 dB.
        case full(sign: Double)
        /// 0 against ±3 dB, after the full step lost.
        case gentle(sign: Double)
        /// 6 against 3 dB in the chosen direction.
        case refine(sign: Double)
        case done

        /// Comparisons this control may still take.
        var remaining: Int {
            switch self {
            case .full(let s): s > 0 ? 4 : 2
            case .gentle(let s): s > 0 ? 3 : 1
            case .refine: 1
            case .done: 0
            }
        }

        /// A comparison that can still move the control away from 0.
        var canMove: Bool {
            switch self {
            case .full, .gentle: true
            case .refine, .done: false
            }
        }

        /// The change this stage plays against the current setting.
        var change: Double {
            switch self {
            case .full(let s): 6 * s
            case .gentle(let s): 3 * s
            case .refine(let s): 3 * s
            case .done: 0
            }
        }
    }

    private struct Answered: Sendable, Equatable {
        let pair: Pair
        let choice: Choice
    }

    /// Side assignment per comparison (true: swapped), drawn by the caller (random in the app, fixed in tests).
    public let sides: [Bool]
    /// The current tone setting: the answers so far, and the result once finished.
    public private(set) var tone: [Double] = [0, 0, 0]
    /// Outcome of each consistency check so far (true: same answer as the first time).
    public private(set) var checks: [Bool] = []
    public private(set) var choices: [Choice] = []
    private var stages: [Stage] = Array(repeating: .full(sign: 1), count: axes)
    private var answeredPerAxis = [0, 0, 0]
    private var skipsLeft = Array(repeating: skipsPerAxis, count: axes)
    /// The comparisons that moved a control away from 0, in order: what the checks play again.
    private var moves: [Answered] = []

    public init(sides: [Bool]) {
        self.sides = sides
    }

    public var isFinished: Bool { current == nil }
    public var answered: Int { choices.count }

    /// Upper bound of the comparisons still to come (for the progress bar).
    public var remainingAtMost: Int {
        let perAxis = zip(stages, skipsLeft).reduce(0) { $0 + $1.0.remaining + ($1.0 == .done ? 0 : $1.1) }
        let open = stages.filter(\.canMove).count
        let possibleChecks = min(Self.checkCount, moves.count + open)
        return perAxis + max(0, possibleChecks - checks.count)
    }

    /// The comparison playing now may be set aside ("hard to hear right now"); not for the checks.
    public var canSkip: Bool {
        guard let pair = current, !pair.isCheck else { return false }
        return skipsLeft[pair.axis] > 0
    }

    /// The comparison to play now; nil when finished.
    public var current: Pair? {
        let step = choices.count
        let swapped = step < sides.count ? sides[step] : false
        // Next control: the one with the fewest answers (ties: bass, vocals, treble).
        if let axis = (0..<Self.axes).filter({ stages[$0] != .done }).min(by: { answeredPerAxis[$0] < answeredPerAxis[$1] }) {
            return Pair(axis: axis, first: tone, second: with(axis, stages[axis].change), isCheck: false,
                        swapped: swapped)
        }
        // Checks: the first comparisons that moved a control, exactly as played, sides swapped.
        guard checks.count < min(Self.checkCount, moves.count) else { return nil }
        let original = moves[checks.count].pair
        return Pair(axis: original.axis, first: original.first, second: original.second, isCheck: true,
                    swapped: !original.swapped)
    }

    public mutating func answer(_ choice: Choice) {
        guard let pair = current else { return }
        choices.append(choice)
        let axis = pair.axis
        if pair.isCheck {
            let original = moves[checks.count]
            // Not judged: no evidence against the first answer.
            let consistent = choice == .skip || original.choice == choice
            checks.append(consistent)
            if !consistent { tone[axis] = (tone[axis] / 2).rounded(.towardZero) }
            return
        }
        answeredPerAxis[axis] += 1
        if choice == .skip {
            // Set aside: the others go first (more answers = later), the stage stays as it is.
            guard skipsLeft[axis] > 0 else { return answerStage(axis, pair, .same) }
            skipsLeft[axis] -= 1
            return
        }
        answerStage(axis, pair, choice)
    }

    private mutating func answerStage(_ axis: Int, _ pair: Pair, _ choice: Choice) {
        switch (stages[axis], choice) {
        case (.full(let s), .second):
            tone[axis] = 6 * s; stages[axis] = .refine(sign: s)
            moves.append(Answered(pair: pair, choice: choice))
        case (.full(let s), .first):
            stages[axis] = .gentle(sign: s)
        case (.gentle(let s), .second):
            tone[axis] = 3 * s; stages[axis] = .done
            moves.append(Answered(pair: pair, choice: choice))
        case (.gentle(let s), _) where s > 0:
            stages[axis] = .full(sign: -1)
        case (.refine(let s), .second):
            tone[axis] = 3 * s; stages[axis] = .done
        case (.full, .same), (.full, .skip), (.gentle, _), (.refine, _):
            stages[axis] = .done
        case (.done, _):
            break
        }
    }

    /// Takes the last answer back (replays the others).
    public mutating func undo() {
        guard !choices.isEmpty else { return }
        var replay = PreferenceSearch(sides: sides)
        for c in choices.dropLast() { replay.answer(c) }
        self = replay
    }

    private func with(_ axis: Int, _ value: Double) -> [Double] {
        var t = tone
        t[axis] = value
        return t
    }

    // MARK: Level matching

    /// How much a frequency counts for loudness (power, on `PEQFit.grid`): K-weighting as in ITU-R BS.1770 (the
    /// high-pass below ~40 Hz and the +4 dB shelf above ~1.7 kHz, as analog curves) times a music-like long-term
    /// spectrum (pink, first-order roll-off above 4 kHz). A bass boost counts too now; the plain dB mean over
    /// 100 Hz … 10 kHz it replaced left most of it out, so the bassier side played louder (and louder tends to win).
    public static let loudnessWeights: [Double] = PEQFit.grid.map { f in
        let x = f / 38.13547, q = 0.500327
        let highPass = 10 * log10(pow(x, 4) / (pow(1 - x * x, 2) + pow(x / q, 2)))
        let y = pow(f / 1681.97, 2)
        let shelf = 3.99984 * y / (1 + y)
        let music = -10 * log10(1 + pow(f / 4000, 2))
        return pow(10, (highPass + shelf + music) / 10)
    }

    /// Loudness change of a curve (dB response on `PEQFit.grid`): the weighted power mean, in dB.
    public static func loudness(_ responseDB: [Double]) -> Double {
        let w = loudnessWeights
        let power = zip(w, responseDB).reduce(0) { $0 + $1.0 * pow(10, $1.1 / 10) }
        return 10 * log10(power / w.reduce(0, +))
    }

    /// Extra master gain (≤ 0 dB) for each side so both play at the level of the quieter one.
    public static func levelTrims(firstDB: [Double], secondDB: [Double]) -> (first: Double, second: Double) {
        let a = loudness(firstDB), b = loudness(secondDB)
        let floor = min(a, b)
        func round2(_ x: Double) -> Double { (x * 100).rounded() / 100 }
        return (round2(floor - a), round2(floor - b))
    }
}
