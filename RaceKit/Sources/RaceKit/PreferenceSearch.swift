import Foundation

/// "Find my sound": a short A/B search over the three tone controls (bass, mids, treble, ±6 dB) while the user's
/// own music plays. Pure logic; the app plays each pair through the approved live curve (`0x0E03`) and turns the
/// result into a basic-mode custom EQ on the active factory tuning (the hearing compensation stays on top).
///
/// Per control, at most three comparisons, interleaved over the controls so no single one is judged for long:
/// 1. Direction: −3 against +3 dB (6 dB apart, clearly audible). "No difference" leaves the control at 0.
/// 2. Amount: 3 against 6 dB in the chosen direction. 6 wins: done at 6. "No difference": 4.
/// 3. Only when 3 won: 3 against 1 dB. "No difference": 2.
/// Smaller steps than 2 dB are hardly audible on music, so the search stops there.
///
/// Then up to two consistency checks: the first two direction pairs that got an answer are played again, exactly
/// as before but with the sides swapped. A different answer means that preference was not reliable, and the
/// control is halved toward 0.
///
/// The two sides must play equally loud (louder tends to win); `levelTrims` gives the extra master gain for that.
public struct PreferenceSearch: Sendable, Equatable {
    public enum Choice: String, Sendable, Codable, Equatable {
        /// `Pair.first` sounds better.
        case first
        /// `Pair.second` sounds better.
        case second
        /// No audible difference, or no preference.
        case same
    }

    /// One comparison. `first` and `second` are tone settings (bass, mids, treble in dB). When `swapped`, side A
    /// plays `second` and side B plays `first`.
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
    /// Most comparisons a search can take: three per control plus the checks.
    public static let maxComparisons = 3 * axes + checkCount

    private enum Stage: Sendable, Equatable {
        case direction
        case amount(sign: Double)
        case refine(sign: Double)
        case done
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
    private var stages: [Stage] = Array(repeating: .direction, count: axes)
    private var answeredPerAxis = [0, 0, 0]
    private var directions: [Answered] = []
    private var history: [Answered] = []

    public init(sides: [Bool]) {
        self.sides = sides
    }

    public var isFinished: Bool { current == nil }
    public var answered: Int { choices.count }

    /// Upper bound of the comparisons still to come (for the progress bar).
    public var remainingAtMost: Int {
        let perAxis = stages.reduce(0) { n, s in
            switch s {
            case .direction: n + 3
            case .amount: n + 2
            case .refine: n + 1
            case .done: n
            }
        }
        let open = stages.filter { $0 == .direction }.count
        let possibleChecks = min(Self.checkCount, directions.count + open)
        return perAxis + max(0, possibleChecks - checks.count)
    }

    /// The comparison to play now; nil when finished.
    public var current: Pair? {
        let step = choices.count
        let swapped = step < sides.count ? sides[step] : false
        // Next control: the one with the fewest answers (ties: bass, mids, treble).
        if let axis = (0..<Self.axes).filter({ stages[$0] != .done }).min(by: { answeredPerAxis[$0] < answeredPerAxis[$1] }) {
            let (a, b): (Double, Double) = switch stages[axis] {
            case .direction: (-3, 3)
            case .amount(let s): (3 * s, 6 * s)
            case .refine(let s): (3 * s, 1 * s)
            case .done: (0, 0)
            }
            return Pair(axis: axis, first: with(axis, a), second: with(axis, b), isCheck: false, swapped: swapped)
        }
        // Checks: the first direction pairs with an answer, exactly as played, sides swapped.
        guard checks.count < min(Self.checkCount, directions.count) else { return nil }
        let original = directions[checks.count].pair
        return Pair(axis: original.axis, first: original.first, second: original.second, isCheck: true,
                    swapped: !original.swapped)
    }

    public mutating func answer(_ choice: Choice) {
        guard let pair = current else { return }
        choices.append(choice)
        history.append(Answered(pair: pair, choice: choice))
        let axis = pair.axis
        if pair.isCheck {
            let original = directions[checks.count]
            let consistent = original.choice == choice
            checks.append(consistent)
            if !consistent { tone[axis] = (tone[axis] / 2).rounded(.towardZero) }
            return
        }
        answeredPerAxis[axis] += 1
        switch stages[axis] {
        case .direction:
            switch choice {
            case .first: tone[axis] = -3; stages[axis] = .amount(sign: -1)
            case .second: tone[axis] = 3; stages[axis] = .amount(sign: 1)
            case .same: tone[axis] = 0; stages[axis] = .done
            }
            if choice != .same { directions.append(Answered(pair: pair, choice: choice)) }
        case .amount(let s):
            switch choice {
            case .first: tone[axis] = 3 * s; stages[axis] = .refine(sign: s)
            case .second: tone[axis] = 6 * s; stages[axis] = .done
            case .same: tone[axis] = 4 * s; stages[axis] = .done
            }
        case .refine(let s):
            switch choice {
            case .first: tone[axis] = 3 * s
            case .second: tone[axis] = 1 * s
            case .same: tone[axis] = 2 * s
            }
            stages[axis] = .done
        case .done:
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

    /// Rough loudness of a curve (dB on `PEQFit.grid`): its mean over 100 Hz … 10 kHz, where the ear is most
    /// sensitive to level (the same band `PEQFit.levelMatchedMaster` uses).
    public static func loudness(_ responseDB: [Double]) -> Double {
        let values = zip(PEQFit.grid, responseDB).compactMap { f, db in (100...10000).contains(f) ? db : nil }
        return values.reduce(0, +) / Double(max(values.count, 1))
    }

    /// Extra master gain (≤ 0 dB) for each side so both play at the level of the quieter one.
    public static func levelTrims(firstDB: [Double], secondDB: [Double]) -> (first: Double, second: Double) {
        let a = loudness(firstDB), b = loudness(secondDB)
        let floor = min(a, b)
        func round2(_ x: Double) -> Double { (x * 100).rounded() / 100 }
        return (round2(floor - a), round2(floor - b))
    }
}
