import Foundation
import Testing
@testable import RaceKit

struct BlindConfirmationTests {
    nonisolated(unsafe) static let fixture: [String: Any] = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../shared/fixtures/blind-confirmation.json").standardized
        return try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }()

    @Test func casesFromFixture() {
        #expect(Self.fixture["rounds"] as? Int == BlindConfirmation.rounds)
        for c in Self.fixture["cases"] as! [[String: Any]] {
            var check = BlindConfirmation(foundOnA: [true, false, true])
            for a in c["answers"] as! [String] { check.answer(BlindConfirmation.Choice(rawValue: a)!) }
            #expect(check.round == c["counted"] as? Int, "\(c)")
            #expect(check.verdict?.rawValue == c["verdict"] as? String, "\(c)")
        }
    }

    @Test func sidesAndUndo() {
        var check = BlindConfirmation(foundOnA: [false, true, true])
        #expect(!check.currentFoundOnA && check.remainingAtMost == 3)
        check.answer(.found)
        #expect(check.currentFoundOnA && check.remainingAtMost == 2)
        check.answer(.found)
        #expect(check.isFinished && check.remainingAtMost == 0)
        check.undo()
        #expect(!check.isFinished && check.verdict == nil && check.round == 1)
    }
}
