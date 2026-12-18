import Foundation

/// The final check of "Find my sound": the found sound against the factory tuning it was found on, blind (sides
/// random, both equally loud via `PreferenceSearch.levelTrims`). It ends as soon as one side has won twice, after
/// three rounds at most. The comparisons before each judged one control; this asks whether the whole result is
/// really better than what played before, so the result page can say so honestly instead of always praising it.
/// Pure logic; vectors in shared/fixtures/blind-confirmation.json (android/race tests against the same file).
public struct BlindConfirmation: Sendable, Equatable {
    public enum Choice: String, Sendable, Codable, Equatable {
        case found, factory, same
    }

    public enum Verdict: String, Sendable, Codable, Equatable {
        /// The found sound won twice.
        case confirmed
        /// The factory tuning won twice: the found sound is probably no improvement.
        case factoryPreferred
        /// Neither won twice: the two are hard to tell apart.
        case unclear
    }

    public static let rounds = 3
    static let wins = 2

    /// Per round: the found sound plays on side A (true) or B (false). Random in the app, fixed in tests.
    public let foundOnA: [Bool]
    public private(set) var choices: [Choice] = []

    public init(foundOnA: [Bool]) {
        self.foundOnA = foundOnA
    }

    public var found: Int { choices.filter { $0 == .found }.count }
    public var factory: Int { choices.filter { $0 == .factory }.count }
    public var round: Int { choices.count }
    public var isFinished: Bool { found >= Self.wins || factory >= Self.wins || choices.count >= Self.rounds }
    /// Rounds still possible (for the progress bar).
    public var remainingAtMost: Int { isFinished ? 0 : Self.rounds - choices.count }

    /// Side of the found sound in the round playing now.
    public var currentFoundOnA: Bool { round < foundOnA.count ? foundOnA[round] : true }

    /// nil until finished.
    public var verdict: Verdict? {
        guard isFinished else { return nil }
        if found >= Self.wins { return .confirmed }
        if factory >= Self.wins { return .factoryPreferred }
        return .unclear
    }

    public mutating func answer(_ choice: Choice) {
        guard !isFinished else { return }
        choices.append(choice)
    }

    public mutating func undo() {
        if !choices.isEmpty { choices.removeLast() }
    }
}
