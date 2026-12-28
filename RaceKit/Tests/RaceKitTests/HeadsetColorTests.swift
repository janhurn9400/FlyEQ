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
}
