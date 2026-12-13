import Foundation
import Testing
@testable import RaceKit

/// Read-only settings against shared/fixtures/extra-settings.json (from tools/make_extra_settings_fixture.py).
@Suite struct ExtraSettingsTests {
    struct Fixture: Decodable {
        struct Case: Decodable { let label, settings: String; let info: String?; let expect: [[String]] }
        let cases: [Case]
    }

    static func bytes(_ hex: String) -> [UInt8] {
        stride(from: 0, to: hex.count, by: 2).map { i in
            let s = hex.index(hex.startIndex, offsetBy: i)
            return UInt8(hex[s..<hex.index(s, offsetBy: 2)], radix: 16)!
        }
    }

    @Test func sharedCases() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..").standardized
        let f = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: root.appending(path: "shared/fixtures/extra-settings.json")))
        #expect(f.cases.count >= 5)
        for c in f.cases {
            let got = ExtraSetting.read(settings: Self.bytes(c.settings), info: c.info.map(Self.bytes))
            #expect(got.map { [$0.setting.rawValue, $0.text] } == c.expect, "\(c.label)")
        }
    }

    /// None of these may become writable by accident: their ids stay out of the outgoing allowlist.
    @Test func neverWritable() {
        for s in ExtraSetting.allCases {
            #expect(BudsOption(rawValue: UInt8(s.index)) == nil, "\(s)")
            let frame = RacePacket(type: .command, id: RaceID.vendor, payload: [VendorSub.set, UInt8(s.index), 0, 0, 1]).bytes
            #expect(!OutgoingGuard.check(frame).allowed, "\(s)")
        }
    }
}
