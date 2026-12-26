import Foundation
import Testing
@testable import RaceKit

/// "Describe a change" on an EQ that is already full: the wish must survive storing. Same cases as the Kotlin test.
struct PEQFitAddingTests {
    private let full = zip([32.0, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000], [-3.9, 4.5, -4.5, -2.5, 2.5, 0.5, 1.5, 2.5, 0.3, 0.2])
        .map { PEQBand(frequency: $0, gain: $1, q: 1.4) }
    private let harsh = PEQBand(frequency: 3600, gain: -4, q: 2), sibilance = PEQBand(frequency: 7000, gain: -4, q: 2.2)

    @Test func appendsWhileThereIsRoom() {
        #expect(PEQFit.adding([harsh], to: Array(full.prefix(9))) == Array(full.prefix(9)) + [harsh])
    }

    @Test func idleBandsMakeRoom() {
        var bands = full
        bands[9].gain = 0
        #expect(PEQFit.adding([harsh], to: bands) == Array(full.prefix(9)) + [harsh])
    }

    @Test func sameWishAgainAddsUp() {
        var bands = full
        bands[7] = harsh
        let twice = PEQFit.adding([harsh], to: bands)
        #expect(twice.count == 10 && twice[7].gain == -8)
    }

    @Test func fullEQKeepsTheWish() {
        for added in [[harsh], [sibilance], [harsh, sibilance]] {
            let got = PEQFit.adding(added, to: full)
            #expect(got.count == 10)
            #expect(PEQFit.rmsError(got, target: PEQFit.targetDB(base: nil, user: full + added)) < 0.3)
        }
    }
}
