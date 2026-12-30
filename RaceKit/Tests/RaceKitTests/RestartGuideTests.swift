import Foundation
import Testing
@testable import RaceKit

struct RestartGuideTests {
    private let start = Date(timeIntervalSince1970: 0)
    private func at(_ s: Double) -> Date { start.addingTimeInterval(s) }

    @Test func leadsThroughTheRestart() {
        var g = RestartGuide(fixed: true, connected: true, at: start)
        g.update(connected: true, at: at(60))
        #expect(g.step == .putIn)
        g.read(.fixed)  // from before the restart: proves nothing
        #expect(g.step == .putIn)
        g.update(connected: false, at: at(61))
        #expect(g.step == .waiting(until: at(81)))
        g.update(connected: false, at: at(80))
        #expect(g.step == .waiting(until: at(81)))
        g.update(connected: false, at: at(81))
        #expect(g.step == .takeOut)
        g.update(connected: true, at: at(90))
        #expect(g.step == .checking)
        g.read(.fixed)
        #expect(g.step == .done(.active))
        g.update(connected: false, at: at(99))
        #expect(g.step == .done(.active))
    }

    @Test func tooEarlyStartsAgain() {
        var g = RestartGuide(fixed: true, connected: true, at: start)
        g.update(connected: false, at: at(1))
        g.update(connected: true, at: at(5))
        #expect(g.step == .putIn && g.tooEarly)
        g.update(connected: false, at: at(9))
        #expect(g.step == .waiting(until: at(29)) && !g.tooEarly)
        // The app slept through the end and wakes up with them connected.
        g.update(connected: true, at: at(40))
        #expect(g.step == .checking)
        g.update(connected: false, at: at(41))
        #expect(g.step == .takeOut)
    }

    @Test func saysWhatTheyHold() {
        func result(_ fixed: Bool, _ state: MusicLimiterFix.State?) -> RestartGuide.Step {
            var g = RestartGuide(fixed: fixed, connected: false, at: start)
            g.update(connected: true, at: at(20))
            g.read(state)
            return g.step
        }
        #expect(result(true, .fixed) == .done(.active) && result(false, .original) == .done(.active))
        #expect(result(true, .original) == .done(.missing) && result(false, .fixed) == .done(.missing))
        #expect(result(true, .mixed) == .done(.oneCup) && result(true, .unknown) == .done(.missing))
        #expect(result(true, nil) == .done(.unread) && result(true, .oneCupMissing) == .done(.unread))
        var again = RestartGuide(fixed: true, connected: false, at: start)
        again.update(connected: true, at: at(20))
        again.read(nil)
        again.read(.fixed)
        #expect(again.step == .done(.active))
    }
}
