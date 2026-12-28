import Foundation
import Testing
@testable import RaceKit

@Suite struct HeadsetColorTests {
    /// Settings with colour `c`, and the info answer of a Max V3 TB with `flags2`.
    static func color(_ c: UInt8, project: UInt8 = 0x81, flags2: UInt8 = 0x5C) -> HeadsetColor? {
        var raw = [UInt8](repeating: 0, count: 37)
        raw[0] = 0x0A
        raw[27] = c
        return HeadsetColor(settings: raw, info: [0x09, project, 0xAF, 0x63, 0x63, 0x05, 0x00, flags2])
    }

    @Test func numbersFromTheFirmware() {
        #expect(Self.color(6) == .starlight && Self.color(7) == .blue)   // both seen on real headphones
        #expect((0...9).map { Self.color($0) } == HeadsetColor.allCases)
        #expect(Self.color(10) == nil && Self.color(0xFF) == nil)
    }

    @Test func onlyWhereTheValueMeansAColour() {
        #expect(Self.color(6, project: 0x05) == nil)                     // in-ears
        #expect(Self.color(0, flags2: 0x1C) == nil && Self.color(2, flags2: 0x1C) == .green)
        #expect(HeadsetColor(settings: [0x0A, 0x01], info: nil) == nil && HeadsetColor(settings: [], info: nil) == nil)
    }

    @MainActor static func max(color: UInt8, project: UInt8 = 0x81) -> (BudsSession, MockBuds) {
        let buds = MockBuds()
        buds.chipName = "AB1562E"
        buds.info = [0x09, project, 0xAF, 0x63, 0x63, 0x05, 0x00, 0x5C, 0x00, 0x4E, 0x5D, 0x00, 0x00]
        buds.settings[27] = color
        let s = BudsSession(transport: buds)
        s.keepAliveInterval = .zero
        s.requestTimeout = .milliseconds(300)
        return (s, buds)
    }

    @MainActor @Test func writesTheRealColour() async throws {
        let (s, buds) = Self.max(color: 7)
        try await s.refresh()
        #expect(s.canSetHeadsetColor)
        let before = buds.settings
        try await s.setHeadsetColor(.starlight)
        #expect(buds.written.contains(hex("055a0700 00210f1b000006".replacingOccurrences(of: " ", with: ""))))  // the CLI's frame
        #expect(zip(before, buds.settings).enumerated().filter { $1.0 != $1.1 }.map(\.offset) == [27])
        #expect(HeadsetColor(settings: s.settings!.raw, info: s.deviceInfo) == .starlight)
        buds.ignoreSets = true
        await #expect(throws: BudsError.verificationFailed("Headset color not applied")) { try await s.setHeadsetColor(.orange) }
    }

    @MainActor @Test func neverAcrossTheTwoModels() async throws {
        for (color, project) in [(UInt8(2), UInt8(0x81)), (0xFF, 0x81), (7, 0x80), (7, 0x91)] {
            let (s, buds) = Self.max(color: color, project: project)
            try await s.refresh()
            #expect(!s.canSetHeadsetColor)
            await #expect(throws: BudsError.rejected) { try await s.setHeadsetColor(.starlight) }
            #expect(!buds.written.contains { $0.count > 7 && $0[6] == 0x0F })
        }
        let (s, _) = Self.max(color: 7)
        try await s.refresh()
        await #expect(throws: BudsError.rejected) { try await s.setHeadsetColor(.green) }
        for v in UInt8.min...255 {
            #expect(OutgoingGuard.check(FlyccCommand.set(setting: 27, value: v)).allowed == (5...9).contains(v))
        }
    }
}
